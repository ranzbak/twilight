# The store buffer's `--ap040` code 9: an xsim artefact, not a core bug

2026-12-21, branch rtg-sbfix (core wt-sbfix).  sim/ddr3_cpu
`FASTER=1 CPU_RATIO=2 ./run.sh --ap040` with the store buffer on (core
9d35f61, STORE_BUF 4, SB_LO $01) failed: code 9 "counter loop,
just-written location", "DDR3 array contents wrong in 90 places", and
"chip-RAM WRITE acknowledge placement: 0 of 14".  `-d FASTSB=0` passed.

## Root cause

The back end's register-file read mux (`lib/AP68040-faster/rtl/
ap68040_backend.sv`, before the fix):

    always_comb begin
        for (int i = 0; i < NRP; i++) rrd[i] = fv[rra[i]] ? frd[i] : brd[i];
        if (!DUAL) begin frd[5] = '0; brd[5] = '0; rrd[5] = '0; end
    end

The dead `if (!DUAL)` branch writes `frd[5]`/`brd[5]`, which the loop
reads.  A variable written within an always_comb is excluded from its
implicit sensitivity (IEEE 1800 9.2.2.2.1), so **xsim does not re-evaluate
`rrd[5]` when only `frd[5]`/`brd[5]` change**.  `rrd[5]` is the second
slot's operand A (`rra[5] = ain_s.a_reg`), read as a pair enters AG
(`ag_a1q`).  When the read address changes, the block runs before the
register file's data follows it, and nothing wakes it again: `rrd[5]`
keeps the previous register's value.  Synthesis and Verilator fold the
dead branch away (DUAL = 1) and were never affected; Verilator even warns
(ALWCOMBORDER, "Always_comb variable driven after use: 'frd'").

The failing instance, ddr3_cpu_test.asm phase 5 (the counter loop), fourth
pass, per-clock trace (`+AGTRACE`, AG 188, the pair `move.l d0,d5` +
`lea 4(a0),a0` entering AG, the lea in the second slot):

    rra5=8 fv8=1 frd5=4100200c brd5=4100200c rrd5=5eed0004   <- rrd5 is cycle 187's (rra5=4: D4)

`ag_a1q` took $5EED0004, the lea wrote A0 = $5EED0008 (WB1 r8=5eed0008),
`move.l d0,(a0)` stored $5EED0005 to $5EED0008 (undecoded), and
`move.l (a0),d3` read $FFFFFFFF there: code 9 with "address" $5EED0008.

Why only with the store buffer: it changes the timing.  The fetch is held
while the buffer holds a store, which put a bubble between `movea.l a0,a1`
and the pair in that pass (AG empty while the pair entered, so only
`ain_*` changed that clock -- no later event re-ran the block).  Passes 1
to 3 had the same pair enter behind a full AG and read A0 right.

## The other failure lines, accounted for

* **DDR3 array wrong in 90 (or 120) places.**  The bus writes of phase 5
  (`FT ... TS`/`BUS WR` lines, agtr.log): $41002000..$4100200C correct,
  then $5EED0008 (the stale A0), then the mailbox.  $41002010..$410020FC
  (60 long words, 120 words) were never written: the agtr run reports
  exactly 120, all `xxxx` (never-written model memory).  The 90 of the
  first run (cpuint, ap040_on.log) are the same 15 lines: there the model
  returned a repeating junk line {XXXC6770, 00000000, 5EED0003, 5EED0004}
  for never-written addresses, whose two `5EED` halves happen to equal the
  expected high words -- 8 - 2 = 6 wrong words a line, x 15 = 90.  Nothing
  else in the array was wrong (the check covers the pattern, misaligned,
  MemHeader and counter regions).
* **chip-RAM WRITE acknowledge placement 0 of 14 (need >= 20).**  Not a
  placement fault: 0 were off the grid, but the program stopped in phase 5,
  before the chip-RAM phases, so only 14 chip writes happened.  After the
  fix: 32 writes, 0 off the grid, judged and passing.

## Fix

Core 2f6c097 (wt-sbfix): the mux reads frd/brd only --

    always_comb
        for (int i = 0; i < 6; i++) rrd[i] = (i < NRP) ? (fv[rra[i]] ? frd[i] : brd[i]) : 32'd0;

-- the same logic for DUAL = 1 (and rrd[5] = 0 for DUAL = 0, as before).

Guards, so it cannot come back silently:
* core `tb/build_sim.sh`: `-Werror-ALWCOMBORDER` (the old block fails the
  build; the fixed core has no other instance);
* `sim/ddr3_cpu/xsim_hoist.py` (run on every FASTER leg's core copy) now
  also refuses an always_comb that reads a variable before writing it: on
  the old core it names exactly `ap68040_backend.sv:480 frd, brd`, on the
  fixed one nothing.

## Tests

* `storebuf-xsim-test.sv` (here): the old block's shape (a register file's
  output port into an array slice, a loop over it, a dead branch writing
  the element read) vs the fixed form, only the read address changing each
  clock.  xsim 2023.2: **old form stale 193 of 200, fixed form 0**.  (A
  write to a *different* element than the one read is not stale: 0/0.)
* sim/ddr3_cpu `FASTER=1 CPU_RATIO=2 ./run.sh --ap040`, store buffer on
  (default FASTSB 4), core 388e120 + only this fix: **PASS**, "2 passed,
  0 failed", DDR3 backdoor PASS, phase 8 at 628,813,617 ps.  Without the
  fix (same core, same bench): FAIL code 9, three times (cpuint ap040_on,
  agtr, agtr2 -- the last two with the trace probe, which only observes).
* sim/ddr3_cpu `--rtg`, store buffer on: **PASS**, "2 passed, 0 failed".
  RTG write (phase 2) 25.25 us / 1 KB = **40.6 MB/s**, DDR3 write-through
  write (phase 9) 25.25 us = 40.6 MB/s -- unchanged (21.7 MB/s without the
  buffer, cpu-path.md).
* Core suite (Verilator) `tb/run_tests.sh`: **490/490** with STORE_BUF 0,
  **490/490** with STORE_BUF 4 / SB_LO $01 (fixed core).  The OLD core
  (9d35f61 + c5199c8, ALWCOMBORDER demoted) with STORE_BUF 4: 490/490 and
  **cycle-identical** to the fixed core in every run -- Verilator's
  semantics (as synthesis's) never had the fault, so no Verilator test can
  fail "before".
* `tb/asm/t_sbcnt.s` (new, in the suite): the counter loop at $01002000
  (buffered write-through), read-back of the previous and the just-written
  long word, then memory through the noncachable alias.  Passes on the old
  core too (Verilator), in the five bus configurations, in the board
  configuration (S1C 011, LOOP_PRED/EARLY_RES/FPU_PIPE 0, DC1_ATC 1), and
  with 1..16 wait states on every mirror transfer (a temporary +slowhi
  plusarg, not kept).
* sim/ap040_bridge (Verilator): t_ichip **PASS**; PROG=t_ddr3 Z3BLK=16
  DDRLAT=20 **PASS**.

## Affected versions / images

No board image: the construct is in every DUAL core, but only xsim
mis-evaluates it.  The image on Paul's board (store buffer on) does not
have this fault.  Every FASTER=1 xsim result could have been hit by it
(rrd[5] only: the second slot's operand A); the storebuf branch's own
`--rtg` numbers stand (re-run here, same 40.6 MB/s).

## Debug aid kept

`sim/ddr3_cpu/ddr3_cpu_tb.sv` `+AGTRACE` (FASTER): one line per core clock
in phase FTPH, AGMAX lines, then $finish -- AG's base operand, the EX
writes, the second slot's register read (rra5/fv/frd/brd/rrd/ag_a1q) and
the store buffer.  Use with `+FTRACE`.
