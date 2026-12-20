# The CPU -> DDR3 path: where the clocks go (RTG window and DDR3 fast RAM)

Branch `rtg-cpupath` (from ddr3-240 8e0747a0). Faster core at 56.72 MHz (clk_cpu =
clk_114 / 2), DDR3 side on clk_114 (113.4 MHz). All cycle counts below are clk_114
(8.82 ns); one CPU clock = 2 of them.

## The problem

Board (P96 RtgBench, MOVE.L loops): RTG window writes 13.5 MB/s, reads 12.7 MB/s,
about 17 CPU clocks per long word. Since the OS maps the DDR3 boards WriteThrough
(MuScan on d240_v5), every store to DDR3 fast RAM pays the same per-store cost.

## The bench

`sim/ddr3_cpu`, `./run.sh --rtg` (RTGWIN: the openaars RTG_DDR3 map, RTG card at
$40000000 on DDR3 $F000000, DDR3 board 0 at $48000000, three extra boards),
program `asm/rtg_cpu_test.asm`. Run on the VM:

    FASTER=1 CPU_RATIO=2 RUNTAG=x XPLUS="+RTGTRACE +RTTRMAX=160" ./run.sh --rtg

`+RTGTRACE` prints `RTP phase N at t` per phase and an `RT` line per clk_114 (bridge
TS/TA, mem_req, the router's q_req/clkena, the DDR3 unit req/ack/done, the
cpu_cache_new write buffer, ddr3_fastram's read/combine state) for RTTRMAX clocks
from RTTRSKIP (600) clocks into phases 2..7. XDEFS `-d DDRGATE0` / `-d POSTWR0`
select the old behaviour of the two fixes below.

The faster core never ran in xsim before (it stalled at phase 0): xsim makes an
identifier used before its declaration a 1-bit implicit net that wins over the
later declaration, so decode's `push` was z and nothing retired.
`sim/ddr3_cpu/xsim_hoist.py` (run by run.sh on the copied core) moves those
declarations up; Verilator and Vivado synthesis are not affected.

### Sim vs board

| 1 KB, MOVE.L x4 + DBF  | board  | sim, before (g0) |
| ---------------------- | ------ | ---------------- |
| RTG window write       | 13.5   | 14.0 MB/s        |
| RTG window read        | 12.7   | 12.9 MB/s        |
| DDR3 fast RAM read     | 17.2 (xSysInfo) | 16.0 MB/s |

Close enough to trust the sim's breakdown.

## Per long-word write, RTG window (before: 32-34 clk = 16-17 CPU clocks)

From the g0 trace (store at clk 601, next store's TS at 633):

| clk     | what                                                         | clk |
| ------- | ------------------------------------------------------------ | --- |
| 601-602 | TS (one bus clock)                                           | 2   |
| 603     | bridge mem_req                                               | 1   |
| 604     | router q_req (masked two edges after clkena)                 | 1   |
| 605-608 | ap040_ram_seq waits for unit_gate, the SDRAM phase gate      | 4   |
| 609-610 | unit req, cpu_cache_new WRITE -> write buffer req            | 2   |
| 611     | ddr3_fastram takes it into the combine buffer, ack           | 1   |
| 612-614 | done_r, then x_ack_r / clkena on the next CPU edge           | 3   |
| 615-616 | TA                                                           | 2   |
| 617-632 | the core: WB waits for the bus, next store through DMU/BIU   | 16  |

Uncore 13 clk, TA 2, core 16. The DDR3 side never stalls the CPU: the combine
buffer acks in one clock, the DDR3 write goes out later.

## Per long-word read, RTG window (before: ~141 clk per 16-byte line)

The window is cacheable write-through for the core (DC_WT_PAGE), so a load miss is
a line fill, which TBI splits into four long-word transfers. ddr3_fastram holds the
last line read (rl_hit), so only the first of the four goes to the DDR3.

| piece (g1 trace)                                         | clk |
| -------------------------------------------------------- | --- |
| first long: TS 2, mem_req/q 2, setup 2, DDR3 read 17 (racc -> resp), fill -> ack 4, done -> TA 3, TA 2, core 2 | ~36 |
| each of the other three: TS 2, mem_req/q 2, setup 2, held line -> ack 6 (B_DELIVER, 16 bits a clock), done -> TA 2, TA 2, core 2 | 3 x 18 |
| core between lines: 4 loads hit the new line, DBF, miss -> TS | ~38 |

(g0: 20-22 per held-line long, the gate wait included.)

## DDR3 fast RAM (copyback) and MOVE16

Copyback stores to DDR3 fast RAM miss and allocate: each line is a four-transfer
fill like the read above, 12 clk per long once the line is in cpu_cache_new's
cache. MOVE16 to the window: four posted beats 6-10 clk apart, then the core's
next line. Code from DDR3 is I-cached (12 fetch transfers for 1000 loop
iterations; 56.4 us vs 55.2 us for the same loop in chip RAM).

## Fixes, ranked

| # | fix | write | read | cost | state |
| - | --- | ----- | ---- | ---- | ----- |
| 1 | **posted writes in the bridge** (POSTWR): TA as the bridge takes a write to fast RAM; the next transfer waits for its mem_ack | 34 -> 20 clk, **14.0 -> 21.6 MB/s** | - | ~10 LUT, 2 FF | done, default on |
| 2 | **DDR3 sequencer without the SDRAM phase gate** (ddr_gate_free) | 34 -> 28 clk, 14.0 -> 15.7 | 12.9 -> 13.9 | ~0 | done, default on |
| 3 | a store buffer for write-through stores in the core (the 16 clk the core spends per store, now the whole remaining cost) | 20 -> ~8-10 clk, ~45 MB/s | - | core change, 200+ LUT est. | **Paul**: core change |
| 4 | line burst through the bridge (TBI off for fast RAM/RTG): one request, four TAs from the held line | - | ~130 -> ~80 clk/line, ~22 MB/s | port widening in TG68K/ram_seq/ddr3_fastram, ~150-300 LUT | done (rtg-burst): 13.9 -> 23.8 MB/s, ~150 LUT |
| 5 | held line delivered 32 bits a clock (B_DELIVER is 16 bits/clk, SDRAM-style) | - | -2 clk/long, +5% | ddr3_fastram + cpu_cache_new fill path | line reads: done with 4; unit reads unchanged |
| 6 | RTG window cacheable copyback with invalidation | removes TA per store | - | changes the core's cache behaviour (display behind the cache) | **Paul**; not recommended |
| 7 | combine buffer idle timeout 15 -> 31 clk | 0 for the CPU | 0 | 1 FF | see note |

Existing switches: POSTCI / POST_CHIP / STOREBUF / SBMMU are generics of the
pipelined core (`g_pipe`) only; the faster core does not have them, so none
applies here.

Note on 7: with posting, stores come 20 clk apart, longer than the 15-clk idle
flush of the RTG combine buffer, so each store goes out as its own masked DDR3
write (the trace shows wcv dropping between stores). The CPU does not see it;
the scan-out does (four DDR3 writes per line instead of one). Raising the
timeout to 31 restores combining for this pattern. Not done: it touches
ddr3_fastram and only matters under scan-out load on the board.

## What was implemented

1. `rtl/soc/TG68K.vhd` generic `ddr_gate_free` (default 1): the DDR3 sequencer's
   `gate` is '1' instead of unit_gate. The unit port's setup cycle is kept.
2. `rtl/soc/ap68040_minimig.sv` parameter `POSTWR` (default 1), TG68K generic
   `ap040_fast_postwr` (default 1): a write whose address is in `fastram()` (Zorro
   II/III fast RAM, the DDR3 boards, the RTG card) gets TA on the bus clock after
   TS; mem_req stays up until mem_ack. A TS that comes meanwhile waits in `pq`
   (the core holds its address, attributes and data until its own TA) and starts
   when the posted write is done. Only one transfer is ever with the wrapper, so
   program order is kept: a read after a write sees it, and a write to the
   blitter's registers reaches the chipset only after the RTG write before it
   is in ddr3_fastram (where wr_idle, the blitter's fence, covers it). A bus
   error on a posted write is lost (mem_berr is tied low today).

### Results (sim, 1 KB)

| phase                     | g0 before | g1 gate free | p1 + posted |
| ------------------------- | --------- | ------------ | ----------- |
| RTG write                 | 73.2 us, 14.0 MB/s | 65.3 us, 15.7 | **47.4 us, 21.6** |
| RTG read                  | 79.6 us, 12.9 | 73.5 us, 13.9 | 73.6 us, 13.9 |
| DDR3 fast RAM write (copyback, allocating) | 128.0 us | 122.6 us | 111.0 us |
| DDR3 fast RAM read        | 64.1 us, 16.0 | 63.9 us | 63.9 us |
| MOVE16 fast RAM -> window | 64.2 us, 16.0 | 58.5 us | **47.4 us, 21.6** |

Write-through stores to DDR3 fast RAM (the OS's mapping on d240_v5) take the
same path as the RTG writes, so they get the same 34 -> 20 clk.

### Checks

- ddr3_cpu `--rtg` (FASTER): PASS in g0, g1, p1 (pattern read-back code 40,
  MOVE16 read-back code 41).
- sim/ap040_bridge (Verilator): `PROG=t_ddr3 Z3BLK=16 DDRLAT=20` PASS, with a new
  test 4: a posted write to $48020000 and at once a read of it through its chip
  RAM alias; t_ichip PASS.
- sim/rtg_ddr3 (compiles neither changed file; run for the record): legs 720p32
  and wide PASS (run.sh rc 0); MUT=nol2 and MUT=norl fail C1, MUT=nofence fails
  C2, as required.
- ddr3_cpu `--ap040`, pipelined core (ddr_gate_free 1 by default): PASS.
- ddr3_cpu `--ap040` FASTER (the pattern program, first run of the faster core on
  it now that xsim runs the core): FAILS, code 2 (byte read-back at $41000020,
  expected $00, got $C0) and too few chip-RAM write samples for the placement
  check (11 of 20). **Pre-existing**: identical with `-d POSTWR0 -d DDRGATE0`
  (both fixes off) and with `-d POSTWR0`. The backdoor mismatches it also prints
  are the regions after phase 2 that the stopped program never wrote. Not
  investigated here (the board runs DDR3 fast RAM fine); see Needs Paul.

## Needs Paul

- Fix 3 (a store buffer for write-through stores in the faster core) is the next
  big step for both the RTG window and WT-mapped DDR3 fast RAM: the core's 16 clk
  per store are now all that is left. Core change.
- Fix 4 (bursts through the bridge) for reads: done on rtg-burst, see "Line bursts
  for reads" below.
- The FASTER pattern leg's code 2 above: a byte read-back mismatch in DDR3 fast
  RAM with the faster core, pre-existing. Could be the 68020-era program (built
  -m68020, CACR/cache assumptions) or a real byte-path issue; worth one focused
  look before trusting byte stores to WT-mapped DDR3.
- Board check of the image with both fixes (RtgBench write should go from 13.5 to
  about 20 MB/s; read 12.7 -> ~13.5).

## Fix 3 done: the core's store buffer (branch rtg-storebuf, core wt-storebuf)

Paul 12-20: "implement 'A store buffer in the CPU core'".  Core parameters
`STORE_BUF` (entries, 0 = none) and `SB_LO`; TG68K generic
`ap040_fast_storebuf` (default 4) through the bridge's `STOREBUF`, with
`SB_LO` $01 there.  0 is the old behaviour, bit for bit (the new BIU client
and every new term are not built).

### What it does (lib/AP68040-faster/rtl/ap68040_dmu.sv, "store buffer")

* A store at WB is buffered when its bus write cannot fault in the core:
  translated without a fault, cachable (write-through, or a copyback store
  that is not a hit -- those stay the WB fast store), unlocked, not MOVE16,
  not an acknowledge cycle, one aligned piece (byte; word at even; long at
  a multiple of 4), physical A31-A24 >= `SB_LO`, and a free entry.  It is
  answered in its WB cycle like the copyback fast store; a write-through
  hit writes its line there (and is merged into DC2's copy, wfm).
  Everything else -- misaligned, cache-inhibited, TAS/CAS, MOVE16 -- takes
  the engine as before.
* The buffer is a FIFO of {PA, size, FC, UPA, lane data} in LUT RAM, the
  BIU's third client (engine 0, fetch 1, buffer 2).
* Order: the engine raises no bus request until the buffer is empty
  (E_BUS): load misses, cache-inhibited and locked accesses, MOVE16,
  pushes, table walks, IACK.  The fetch requests nothing while the buffer
  holds anything.  So bus transfers keep program order, a load sees a
  buffered store (from the line it updated, or from memory after the
  drain), and the RTG blitter's start ($B80xxx, below `SB_LO`, never
  buffered) goes to the bus only after every buffered pixel write
  (ddr3_fastram's wr_idle fence covers the rest, as before).
* The back end holds at WB, until the buffer is empty, every serializing
  uop (NOP, STOP, RESET, MOVEC, CINV/CPUSH, PFLUSH, PTEST) and every SR write
  (RTE, MOVE/ANDI/EORI to SR); RESET asserts RSTO only after the drain.
  Exceptions and interrupts need nothing extra: their first bus access
  (IACK, a vector or stack miss) drains first, and the handler's loads see
  the stores as any load does.
* `SB_LO` $01 on the Minimig: only Zorro III space is buffered (the RTG
  card, the DDR3 boards, the SDRAM Z3 board).  Below it are chip RAM, slow
  RAM and the ROM -- the bridge self-snoops writes there for the
  instruction cache (xinv), which a buffered store would pass: its xinv
  comes with its TS, after the store has completed, so the
  refetch-after-store would not happen -- and every device register
  (custom chips, CIAs, the RTG blitter) and Zorro II RAM.  It also keeps
  posting out of chip RAM (memory note: SDRAM posting corrupted on the
  board in 09).
* Given up, by design: a bus error on a buffered write is lost.  The
  bridge ties mem_berr low today (and its posted writes already lose
  one); a system that can answer such a write with TEA must not buffer it.

### Results (sim)

sim/ddr3_cpu `FASTER=1 CPU_RATIO=2 ./run.sh --rtg` (xsim on the VM), 1 KB
per phase; `XDEFS="-d FASTSB=0"` is the old behaviour.  New phase 9: the
same store loop into DDR3 fast RAM mapped write-through (DTT0 CM 00, the
OS's mapping on d240_v5 before Paul's MMU fix), with a read-back (code 42).

| phase                              | FASTSB=0 (POSTWR) | FASTSB=4          |
| ---------------------------------- | ----------------- | ----------------- |
| 2 RTG write (MOVE.L x4 + DBF)      | 47.25 us, 21.7 MB/s | **25.25 us, 40.6 MB/s** |
| 3 RTG read                         | 73.5 us           | 73.8 us           |
| 4 pattern write + read-back        | 140.8 us          | 115.9 us          |
| 5 DDR3 copyback write (allocating) | 111.0 us          | 110.9 us          |
| 7 MOVE16 fast RAM -> window        | 47.4 us           | 47.4 us           |
| 9 DDR3 write-through write         | 47.39 us, 21.6 MB/s | **25.25 us, 40.6 MB/s** |

Per long word: 20.9 -> 11.2 clk_114 (5.6 CPU clocks).  The core no longer
counts: the store retires at WB and the loop issues the next one; what is
left is the uncore's turn per write (the bridge's next TS waits in pq for
the posted write's mem_ack, then mem_req, the router, the unit port and the
combine buffer's ack).  Both legs PASS (codes 40, 41, 42 clean).

Core bench (tb/t_sbuf, zero wait states): 64 buffered long stores 745 ->
378 cycles.

### Checks

- tb/t_sbuf (new; the bench mirrors its memory at $01000000, and a write to
  $F298 records how many of the watched writes reached the bus first):
  four buffered stores then a cache-inhibited write (all four on the bus
  first), store then load of the same address (uncached and cached line),
  store then a cache-inhibited load of its alias, byte/word lanes, MOVE16
  of buffered data, TAS of a buffered byte, a misaligned store between
  buffered ones, a 64-store loop.  PASS in all five bus configurations
  with STORE_BUF 4 and with 0.
- Mutant `+define+AP_SBMUT_NODRAIN` (the engine does not wait for the
  drain): t_sbuf FAILS in every configuration (test 2, or test 1 with
  BCLK/2: a load or the noncachable write overtakes buffered stores).
- The core's regression (run_tests.sh's 92 programs + t_sbuf, five bus
  configurations, the IACK extras: 480 runs, Verilator):
  - STORE_BUF 0: 480/480.
  - STORE_BUF 4 with SB_LO $00, i.e. every store buffered, the bench's
    registers included (the hardest setting, not the Minimig's): 451/480.
    The 29 failures are six programs, every one a thing SB_LO $01 keeps
    away from the Minimig: audit_negx_1, audit_roxl_1, t_halt (a bus
    error on a buffered write, lost by design), audit_irq_vecpath,
    audit_irq_slowlo (the program raises IPL with a register write and
    checks at once that the interrupt was taken: the write is still in
    the buffer), t_xinv (the self-snoop passes the buffered store).
  - STORE_BUF 4 and 2 with SB_LO $01 (the Minimig's setting): t_sbuf and
    t_pins PASS in all five configurations (no other program touches the
    window).
- sim/ap040_bridge (bridge with STOREBUF 4): t_ichip PASS, `PROG=t_ddr3
  Z3BLK=16 DDRLAT=20` PASS (test 4: a write to $48020000 then a read of it
  through its chip RAM alias).
- sim/rtg_ddr3 (does not compile the core; for the record): legs rc 0;
  MUT=nol2 and MUT=norl FAIL C1, MUT=nofence FAILS C2, as required.

### Cost

Vivado OOC fit of the core as the Minimig builds it (DC1_ATC 1, 56.72 MHz,
xc7a100t-2), STORE_BUF 0 vs 4: 33,433 vs 33,320 LUTs, 13,020 vs 13,012 FFs,
WNS +0.891 vs +1.214 ns.  The difference is inside synthesis noise; what the
buffer itself adds is +50 LUT RAM in the DMU (the FIFO), +24 LUTs in the BIU
(a third client) and a few dozen LUTs of control, under 150 LUTs in all.

### Open / for Paul

- Board check: RtgBench CPU write should go from ~20 to ~35-40 MB/s; with
  write-through-mapped DDR3 fast RAM the same for its stores.
- Depth: 4 is the default.  FASTSB=2 gives 26.94 us / 38.0 MB/s on phases
  2 and 9 (4: 25.25 us / 40.6 MB/s) for ~25 LUT RAM less.
- Not done: write combining in the buffer (two stores to one long word),
  a fast path for loads that miss while it drains (they wait for the whole
  buffer), and the TEA case (a system that can end a write in TEA needs
  STORE_BUF 0 or the space below SB_LO).

## Line bursts for reads (fix 4, with 5 folded in)

Branch `rtg-burst` (from rtg-cpupath a47a20ff). Paul: "implement ... line bursts for
reads". No core change: the faster core's BIU already runs a line as a 68040 burst
when TBI is negated with the first TA (A3:A2 wrapped from the requested long word).

### Design

- **Bridge** (`ap68040_minimig.sv`, parameter `BURST`, default 1): a line read
  (SIZ = line, read) carries `mem_line` with its request. If the answer comes with
  `mem_burst`, the bridge gives TA with TBI negated and keeps `mem_req` up for three
  more beats, one TA per `mem_ack`. Any answer without `mem_burst` gets TBI, as
  before, and the core runs the line as four long-word transfers. Line writes
  (pushes, MOVE16 stores) are unchanged.
- **Wrapper** (`TG68K.vhd`, generic `ddr_burst`, default 1): `x_line` beside
  `x_size` (size stays "10", so CHIP32, Akiko, the adapter and the SDRAM sequencer
  see exactly what they saw); `x_burst_r` is registered with `x_ack_r` and goes to
  the bridge as `mem_burst`. Only the DDR3 sequencer bursts; SDRAM fast RAM, chip
  RAM (ICHIP code) and everything else answer the first long word and TBI follows.
- **Sequencer** (`ap040_ram_seq.vhd`, generic `line_burst`, the DDR3 instance only):
  a line read is one request on the line port (`l_req`/`l_ack`, line address on
  `u_wadr`), no unit port. When the line is there the done level rises with the
  critical long word and STAYS up (it ignores the router's q_req masks in
  `RS_LBEAT`); every `take` (= `x_ack_r`, the kernel took the beat) moves `rbuf` to
  the next long word, wrapping; the fourth take ends it. So the beats go out one a
  kernel edge: four TAs on four consecutive clk_cpu edges.
- **ddr3_fastram** (line port `line_req`/`line_ack`/`line_rdat`): one 128-bit DDR3
  read, past cpu_cache_new; the line comes straight from the island's held p0
  response (`port_rdata`, held until the next p0 read), 32 bits a clock through
  the sequencer's mux -- fix 5 for free, no B_DELIVER and no 128-bit copy. Order:
  writes before reads as always (the write buffer, then the RTG combine buffer,
  which now flushes on `line_req` too, then the read). The L2 is not read but stays
  correct: it is write-through and nothing but the CPU writes behind it outside
  the RTG window (inhibited there). The RTG held-line rule (rl_v, cleared by any
  write and by the blitter's rtg_wr) is updated by line reads as by unit reads.
- Old behaviour: `ddr_burst => 0` (TG68K) or `BURST = 0` (bridge); the bench's
  `XDEFS="-d DDRBURST0"` reproduces the before timings exactly (all phase stamps
  equal to the baseline run).

### Results (sim/ddr3_cpu `--rtg`, FASTER=1 CPU_RATIO=2, 1 KB phases)

| phase                                 | before (POSTWR+gate free) | bursts | |
| ------------------------------------- | ---------------- | ------------- | --- |
| 2 RTG window write                    | 47.2 us, 21.7 MB/s | 47.2 us  | = |
| 3 RTG window read (WT, every line a miss) | 73.5 us, **13.9 MB/s** | 43.0 us, **23.8 MB/s** | +71% |
| 4 pattern write + read-back           | 140.6 us          | 110.3 us | |
| 6 DDR3 fast RAM read (misses)         | 63.3 us, **16.2 MB/s** | 43.1 us, **23.7 MB/s** | +47% |
| 7 MOVE16 fast RAM -> window           | 47.2 us           | 47.2 us  | = (write-bound) |
| 12 4 KB straight-line code from DDR3 (new phase, every line an I-cache miss) | 201.0 us, 20.4 MB/s | 120.6 us, 34.0 MB/s | +67% |

839 line bursts in the run; the bench's FC-2 monitor now allows four consecutive
takes inside a burst (and fails a burst that ends early).

### Tests

- ddr3_cpu `--rtg` FASTER: PASS (codes 40/41 checked); `-d DDRBURST0`: PASS, phase
  stamps identical to the baseline.
- ddr3_cpu `BURSTMUT=1 ... --rtg` (the beat never advances: every beat is the
  critical long word): fails code 40, as required.
- ddr3_cpu `--ap040` (pipelined core, shared wrapper, no bursts): PASS.
- sim/ap040_bridge (Verilator; the port model now answers lines above 16 MB as a
  burst, `BURSTM`/`BGAP`/`BMUT`): t_ichip PASS; t_ddr3 Z3BLK=16 DDRLAT=20 PASS with
  beats 2 apart and back to back, including the new test 5 (line reads entered at
  each long word: wrapped order) and test 6 (64 lines in <= 64 requests). Controls:
  `BURSTM=0` fails test 6 only; mutant `BMUT=1` (beats unwrapped) fails test 5.
- sim/rtg_ddr3: legs 720p32, wide and the new `line` (every CPU read through the
  line port) PASS; new check C3 (a CPU write, then at once a read of it); mutant
  `MUT=nolflush` (the line read does not flush the combine buffer) fails C3 4/4;
  nol2/norl fail C1 and nofence fails C2 as before.

### Cost

Vivado 2023.2 OOC synthesis (xc7a100t): ap040_ram_seq (aw 28) 291 -> 417 LUT,
170 -> 176 FF with `line_burst` 1 (identical with 0); ddr3_fastram 1331 -> 1334 LUT,
815 -> 817 FF. Bridge and TG68K: a beat counter, mem_line, tbi_n, x_burst_r (~5 FF,
~10-20 LUT, not synthesised: the bridge OOC is the whole core). About **150 LUT,
13 FF** in all.

### The FASTER `--ap040` code 2 ($41000020: expected $00, got $C0)

Not memory and not the byte path: the byte READ is right ($C0 is the pattern), the
*expected* value is wrong. FT trace (`XPLUS="+FTRACE +FTPH=2"`): at the top of
`rd_line` (`move.l d0,d1` at $476), two kernel clocks after the loop's DBRA, the
core reads d0 as 0 -- d0 had just been written by `addq.l #1,d0` retired in the
SECOND slot (WB1, $4D2, paired with the BNE before it). d1 = 0, so the program's
expected byte is 0. The same instruction a line earlier, 6 clocks after the DBRA
(fetch bubble), read d0 right. With dual issue off (`XDEFS="-d FASTSINGLE"`) the
whole pattern program PASSES. So: a faster-core dual-issue bug -- a slot-2 result
not forwarded (reads 0) to an instruction that issues two clocks later behind a
taken DBRA. Same with and without bursts (the timing just has to line up). Not
fixed here (core pipeline, not this path). Worth a focused core fix: it can
corrupt any program on the board, not only DDR3 code.
