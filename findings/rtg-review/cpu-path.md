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
| 4 | line burst through the bridge (TBI off for fast RAM/RTG): one request, four TAs from the held line | - | ~130 -> ~80 clk/line, ~22 MB/s | port widening in TG68K/ram_seq/ddr3_fastram, ~150-300 LUT | not done (> small) |
| 5 | held line delivered 32 bits a clock (B_DELIVER is 16 bits/clk, SDRAM-style) | - | -2 clk/long, +5% | ddr3_fastram + cpu_cache_new fill path | not done |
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
- Fix 4 (bursts through the bridge) for reads: over the small-change budget.
- The FASTER pattern leg's code 2 above: a byte read-back mismatch in DDR3 fast
  RAM with the faster core, pre-existing. Could be the 68020-era program (built
  -m68020, CACR/cache assumptions) or a real byte-path issue; worth one focused
  look before trusting byte stores to WT-mapped DDR3.
- Board check of the image with both fixes (RtgBench write should go from 13.5 to
  about 20 MB/s; read 12.7 -> ~13.5).
