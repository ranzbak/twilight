# The FASTER `--ap040` code 2: an xsim artefact, not a dual-issue bug

2026-12-20, branch rtg-dualfix (core wt-dualfix).  Follow-up of cpu-path.md
"The FASTER `--ap040` code 2" (burst branch): in the pattern program,
`move.l d0,d1` at the top of `rd_line` read D0 as 0 two clocks after the
DBRA, D0 written by `addq.l #1,d0` in the second slot.

## Root cause

The core's logic is right.  **xsim does not re-evaluate a continuous
assignment when only a module signal read inside a called function
changes** -- the LRM's operands of `wire x = f(a, b)` are `a` and `b`; a
function body's reads of module signals are not in its sensitivity
(`always_comb` is defined to include them, `assign` and `always @*` are
not).  Icarus behaves the same.  Synthesis and Verilator flatten the
function into the logic, so the board and the core's own bench (Verilator)
never saw it.

The failing read, `lib/AP68040-faster/rtl/ap68040_backend.sv:547` (before
the fix):

    wire [31:0] ag_a = ag_u.a_upd ? ag_updv : opnd(ag_u.a_src, ag_u.a_reg, rrd[3], ...);

`opnd` calls `bcast`, which reads `exw_reg/exw_val` and the second slot's
`exw1_v/exw1_reg/exw1_val` from the module.  Per-clock trace (xsim,
`+FTCLK`) of the failing pass, the clock the MOVE sits in AG:

    ag=1 pc 476 (move.l d0,d1) a_src REG d0  rrd3=c0de0007  ag_a=00000000
    ex: pc 4ce (bne) + slot 2 addq: exw1_v=1 d0=c0de0008

`ag_a` must be `c0de0008` (forwarded) or at worst `c0de0007`; xsim
evaluated it when `ag_u` changed, before `exw1_*` settled, and never again.
DC1 took the 0.  With dual issue off (`FASTSINGLE`) `exw1_v` is constant 0,
which is why that run passed.

Seven continuous assignments in the core call a function that reads module
signals (all were exposed in xsim, only `ag_a` happened to break the
pattern program):

| file:line (before) | signal | function | reads |
| --- | --- | --- | --- |
| ap68040_backend.sv:408, 409 | `yw_b`, `yw_x` | `yw` | DC1/DC2/EX stage uops |
| ap68040_backend.sv:419 | `ag_interlock` | `pend_dc`, `pend_w` | DC1/DC2/EX stage uops |
| ap68040_backend.sv:547, 549 | `ag_a`, `ag_b` | `opnd` -> `bcast` | EX writes, both slots |
| ap68040_backend.sv:555 | `ag_b1` | `bcast` | EX writes, both slots |
| ap68040_dmu.sv:753 | `hzf` | `st_byte` | `m2_line`, `m2_bm` (store->load hazard) |

Evidence:
* `dual-issue-xsim-test.sv` (here, 30 lines): a function reading a module
  signal that changes alone; continuous assignment / `always @*` /
  `always_comb` stale: xsim 2023.2 199/199/0 of 200, Icarus 12 199/199/0,
  Verilator 5.032 0/0/0.
* An in-bench check (tb probe, not kept) comparing `ag_a` with the same
  expression formed in the tb: **209 stale values** over the FASTER pattern
  run before the fix, **0** after.
* sim/ddr3_cpu FASTER `--ap040`: code 2 before; PASS after, every phase
  stamp identical to the failing run up to its failure (no cycle moved:
  the fix changes no logic).

## Fix

Core (wt-dualfix): the seven become `logic x; always_comb x = ...;` --
the same netlist, nothing added to any path, vendor-neutral.  A comment at
`yw_b` and `hzf` says why.

Bench: `sim/ddr3_cpu/xsim_hoist.py` (run on the core copy of every FASTER
leg) now refuses, by name and line, any continuous assignment that calls a
module function reading module signals: it lists exactly these seven on the
old core and nothing on the fixed one.

## Tests

* sim/ddr3_cpu `FASTER=1 CPU_RATIO=2 ./run.sh --ap040` (xsim, VM): before
  FAIL code 2 ($41000020 expected $00 got $C0); after **PASS**, "2 passed,
  0 failed", phase 8 at 720,771,697 ps (also with the new xsim_hoist check).
* sim/ddr3_cpu `./run.sh --ap040` (pipelined core): **PASS**.
* sim/ap040_bridge `./run.sh` (t_ichip, Verilator): **PASS**.
* Core tb, new `tb/asm/t_s1fwd.s` (17 cases: ADDQ/SUBQ/ADD.B/EOR/NEG/SWAP/
  MOVEQ on Dn, ADDQ/SUBQ on An, the head reading the register or loading
  through it; DBRA, BNE on the second slot's flags, BRA, a mispredicted
  forward BMI on the second slot's result; 0-2 instructions between; each
  loop at both alignments and against a NOP-serialized reference; a bench
  counter of second-slot commits, $F2F8, proves the writer pairs, 20-24 of
  24 passes): PASS in all five bus configurations, tb default and board
  configuration (LOOP_PRED=0 EARLY_RES=0 DC1_ATC=1 S1C=011), **before and
  after** the fix, cycle for cycle the same -- the hardware never had the
  fault, so no Verilator test can fail "before".  Teeth: a mutant without
  the second slot's EX forwarding (bcast's exw1 term) fails case 1 in all
  five configurations.
* Core regression `tb/run_tests.sh` (fixed core): the 475 existing runs
  PASS (every program and audit leg, 5 bus configurations); t_s1fwd's 5 runs PASS (run in the
  same five configurations after a test-program fix): 480/480.

## Speed

None: the logic is unchanged.  Core tb `run_bench.sh` programs, before =
after to the cycle: Dhrystone 2.1 836.0 cycles/iteration (tb default
configuration), 871.0 (board configuration; 37.06 DMIPS at 56.72 MHz);
Whetstone 384,771 cycles/loop.  t_s1fwd's cycle counts are identical too.
Nothing is added to any path: the expressions are unchanged, only their
process kind (not checked by a synthesis run).

## Affected versions / images

No core version and no board image: the hardware (and Verilator) never had
the fault.  The construct is old (`ag_a = ... opnd(...)` since 24b3253,
2026-10-04; the second slot in `bcast` since 3b853ce, 2026-10-22, so every
DUAL core including 06b05c3 and 9a6ea95), but only xsim mis-evaluates it.
What was affected: **every sim/ddr3_cpu FASTER=1 leg** (xsim, since
a47a20ff on rtg-cpupath) -- AG operands, the AG interlock and the DMU's
store->load hazard could be stale there, so a FASTER xsim result from
before this fix (cpu-path.md, the burst branch's legs) proves less than it
says: re-run the ones that matter on top of it.  GLNET legs (Vivado's
netlist) were never affected.

## Commits

Core c5199c8 (wt-dualfix, on 9a6ea95): rtl/ap68040_backend.sv (yw_b, yw_x,
ag_interlock, ag_a, ag_b, ag_b1), rtl/ap68040_dmu.sv (hzf), tb/asm/t_s1fwd.s,
tb/run_tests.sh, tb/tb_ap68040.sv ($F2F8, $F2E8 bit 2).  Superproject
(rtg-dualfix): the submodule, sim/ddr3_cpu/xsim_hoist.py, this file and
dual-issue-xsim-test.sv.
