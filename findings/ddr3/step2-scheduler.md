# DDR3 step 2: a scheduling controller (`rtl/ddr3/ddr3_sched.v`)

Branch `ddr3-sched` (off `bb2f27c1` = rtg-int2 + step 1). It replaces the
vendored `ddr3_core` + `ddr3_dfi_seq` and keeps everything else from step 1:
the PHY, the clk_114-locked PLL, the start-up read calibration, the BIST, and
the init sequence and mode registers (DLL-off, CL6/CWL6, BL8). It also keeps
the address map (RBC: col[9:3] = a[10:4], bank = a[13:11], row = a[27:14]),
because the ddr3_cpu backdoor decodes it.
`ddr3_top.NEWCTRL` = 1 (default) selects it; 0 is the vendored core.

## Peak, and what 400 MB/s means

CK = clk_ddr = 113.4375 MHz (the PHY drives CK from `clk_i`). x16 DDR moves
4 B per CK, so the peak is **453.75 MB/s** (16 B per BL8 = 4 CK), and
400 MB/s is **88 %** of it, not 45 %. The 453.75 MHz clock is the 4x
OSERDES clock, not the data rate.

## Architecture

- **Ports** (all on clk_ddr = clk_114 phase-locked; one 16-byte line per
  request; valid held until accept):
  - `p0`: line read/write. CPU fast RAM, calibration and BIST, through the
    existing `ddr3_top` mux. Its read data is HELD until the next p0 read,
    which `ddr3_fastram`'s B_DELIVER needs.
  - `p1` = `vid_*`: stream reads (scan-out).
  - `p2` = `rtg_*`: line read/write (R11 write-combine, R8 blitter).
  - p1 and p2 share `rtg_resp_rdata`, valid in the ack cycle only.
  - All three are ports of `ddr3_top`. `minimig_openaars_top` ties p1 and
    p2 off, so the logic behind them is pruned in today's image.
- **Input arbitration:** fixed priority p0 > p1 > p2, one request per clock.
  The CPU has at most one request in flight, so it cannot starve the others.
- **Read queue** (RQ, 4 entries): one queue for all ports. Column commands
  issue in order, so read data returns in order and routing needs only a
  2-bit port-id FIFO (8 deep), with no reorder buffer.
- **Write queue** (WQ, 8 entries): addresses sit in a searchable shift
  register, data and byte enables in a 144-bit x 8 distributed-RAM FIFO.
  Writes are posted: the ack comes the clock after accept.
  - RAW: a read at the RQ head that matches a queued write puts the
    controller in write mode until that write has gone out.
  - WAR: a write to a line that still has a queued read is not accepted
    until that read has issued.
- **Scheduler**, one DFI command per clock, from the head (e0) and the next
  two entries (e1, e2) of the active queue. Priority:
  1. refresh;
  2. the READ/WRITE for e0;
  3. PRE/ACT for e0;
  4. PRE/ACT for e1 or e2 (bank lookahead), only in banks no earlier entry
     uses.

  Open-page policy: a row closes only on a conflict or for refresh.
- **Per-bank state:** open, row, a 3-bit tRP/tRCD timer and a 4-bit "PRE
  allowed" timer (tRAS / tRTP / WR+tWR).
- **Global timers:** tRRD; clocks since the last column command (tCCD,
  R->W, W->R); tRFC. tFAW cannot bind: four ACTs at tRRD = 4 span 12 CK,
  more than 50 ns.
- **Timings (CK = 8.815 ns):**
  - tRCD 2, tRP 2, tRAS 5, tRRD 4, tCCD 4;
  - READ->PRE 4, WRITE->PRE 12;
  - READ->WRITE 8 (6 + 2 for DLL-off tDQSCK up to 10 ns);
  - WRITE->READ 14;
  - tRFC 33 (the step-1 value, 260 ns; 19 would do for the 2 Gb part).
- **Write batching:** reads have priority. Write mode starts when WQ >= 6,
  when RQ is empty, or on a RAW hit. It ends at WQ <= 2 when reads wait
  (or when WQ is empty). This spends the 10-clock W->R and 4-clock R->W
  bubbles once per batch, not once per line.
- **Refresh:** one credit per tREFI (882 CK). A credit is spent when both
  queues are empty, or when 4 are owed: then all banks close, REF issues,
  and tRFC follows. Postponing is legal up to 8.
- **Data path:** the same shift-register timing as `ddr3_dfi_seq`
  (tPHY_WRLAT 3, tPHY_RDLAT 3), so the PHY and the calibration see
  unchanged DFI timing.

## Expected bandwidth (before measuring)

- **Sequential lines** (scan-out): back-to-back READs every 4 CK. The next
  2 KB row is in the next bank, and its ACT is hidden by the lookahead.
  Loss is about 40 CK per refresh (PREA, tRP, tRFC 33, ACT, tRCD) per
  882 CK, so ~95 % = **~430 MB/s**.
- **Random lines:** PRE + ACT + column per line, 3 commands in 4 CK. tRRD = 4
  allows exactly one ACT per line. A bank conflict between neighbours (1 in
  8) costs tRC. Estimate 70-85 % = **~320-385 MB/s**.
- **50/50 read/write in batches of ~4-6:** two turnarounds (~14 CK) per
  batch pair of ~40 CK of data, plus row misses, so ~65-80 % =
  **~300-360 MB/s**.

So the 400 MB/s target is reached for the scan-out shape, not for random or
mixed traffic.

## Size (OOC, `tools/vivado/ooc_ddr3`, xc7a100tfgg676-2, VM)

The estimate before building was ~+700-900 LUT over step 1. Each row below
is the whole OOC design (MMCM, island, `ddr3_fastram` + `cpu_cache_new`, LFSR
stimulus). `run.tcl` takes `<outdir> 1 <newctrl> <rtgports>`.

| design | LUT | FF | slices | clk_ddr WNS / WHS | clk_114 WNS |
|---|---|---|---|---|---|
| vendored core (NEWCTRL 0) = step 1 | 1728 | 1319 | 587 | +2.009 / 0.105 | 1.208 |
| ddr3_sched, RTG ports tied off (today's image) | 2391 (+663) | 1801 (+482) | 795 (+208) | +0.234 / 0.091 | 0.849 |
| ddr3_sched, RTG ports driven (once RTG moves) | 2458 (+730) | 1808 (+489) | 832 (+245) | +0.237 / 0.092 | 1.163 |

- `ddr3_sched` alone: 1026-1088 LUT (128 of them LUTRAM: the write data
  FIFO and `b_row`, which Vivado builds as a 3-read-port RAM32M). Its FF
  count is 790-797. The vendored core + seq was 444 LUT / 372 FF.
- The budget was +1500 LUT; this uses about half.
- The worst clk_ddr path is the scheduler: `wr_mode_q` -> the row LUTRAM ->
  the 14-bit row compare -> the command choice -> the bank-timer CE, 10
  levels.
- Two cuts are already in:
  - `b_row` is written a clock after the ACT, from the DFI flops. This is
    safe without a bypass: tRCD and tRAS block the only two uses of `b_row`
    in that clock.
  - The WAR check is a clock late: a write waits at least one clock.

  Without them the slack was +0.015 ns.
- If the full image misses clk_ddr, the next cut is registered per-entry
  row-hit flags, about +30 FF.

## Results

### Island bench (sim/ddr3_island, xsim + Micron 2 Gb model, refresh live)

The bandwidth legs are `bw_tests` in the bench. They run in QUICK and full
runs, or alone with `+BWONLY`. Every read is checked against the pattern its
address was written with. MB/s = lines x 16 B over first request .. last
response.

| leg (4000 ps skew) | MB/s | % of 453.75 |
|---|---|---|
| sequential write, rtg port, 2048 lines | 438.2 | 96.6 |
| sequential stream read, vid port, 2048 lines (scan-out shape) | **434.5** | 95.8 |
| random line write in 16 MB, 1024 lines | 285.4 | 62.9 |
| random line read in 16 MB, 1024 lines (another order) | 370.0 | 81.5 |
| mix: stream read 2048 + random write 1024 + CPU port write/read, all at once | 321.9 | 70.9 |

Notes on the legs:
- The ordering leg checks, on one port: RAW (write then read at once), WAR
  (read then write at once) and a byte-enable partial write. It passes.
- Random writes are slower than random reads because WRITE->PRE is 12
  clocks against 4 for reads. With random banks, a bank comes back before
  that time more often than the 2-entry lookahead can hide.

Latency (`ext_read`, CPU port, idle):

| access | clocks | ns | step 1 |
|---|---|---|---|
| row hit | 18 | 158 | 18 |
| row miss | 22 | | 30 |

Under the mix load, a CPU read waits 151 clocks on average and 182 at most
(1.6 us). The leg's limit check is 300.

Starvation bug, found and fixed in the mix leg: the first version let a
writer that keeps the write queue full hold write mode. Every read then
waited ~7000 clocks, for the whole 1024-write run. Now:
- a batch stops after 8 writes while reads wait;
- a full write queue waits for 8 reads before the next batch;
- `check "no CPU read waits longer than 300 clocks"` guards it.

| leg | result |
|---|---|
| 4000 ps QUICK (all step-1 tests + BW legs) | 26 passed, 0 failed, 0 ERROR lines |
| `SCHEDMUTANT=1` BWONLY (row-hit check ignores the row: "an open bank is a hit") | **3 failed** as it must (stream, random, mix data) |
| `OLDCTRL=1` QUICK (vendored core, still selectable) | 20 passed, 0 failed |
| `CALSTUCK` | 4 passed (calibration fails, init_done low) |
| `MUTANT=1` QUICK (calibration one beat late) | 25 passed, **1 failed** as it must |
| full 1000 ps (grid, 64 KB patterns, DM, BW) | 28 passed, 0 failed; window P 49..52 = grid's widest run (as step 1) |
| full 4000 ps | 28 passed, 0 failed; window P 51..54 = grid (as step 1) |
| full 8000 ps | 28 passed, 0 failed; window P 55..58 = grid (as step 1) |

At every skew the BW numbers are within 1 % of the 4000 ps table. At
8000 ps (calibrated rdlat 7) the idle row hit is 19 clocks; that run's
row-miss probe read 38 clocks, probably a refresh in the way.

`run.sh` now fails a run with any "ERROR" line in its log. That covers the
Micron model's timing checks and the `DDR3_SCHED_ASSERT` checks in
`ddr3_sched` (a column command to a closed bank, read data with nothing in
flight, write data with an empty FIFO). No run of the final code has any.

### Other benches

| bench | result |
|---|---|
| sim/ddr3 (iverilog, mem_stub) | 10 passed, 0 failed |
| sim/ddr3_cpu `--ap040` (pipelined core, RUNTAG s2b, final code) | 2 passed, 0 failed |

On the ddr3_cpu leg, CPU release -> phase 8 takes 1025.2 us. Step 1 took
1020.1 us, so this is +0.5 %. The program is cache-bound with one line in
flight. The extra clock a write waits for the WAR check, and the W->R
turnaround after a write drains, eat what posting the writes gained.
`XDEFS="-d OLDCTRL"` selects the vendored core in that bench.

## Not tested

- The board.
- The full image's fit and timing. The main session is building it.
- The RTG ports with the real RTG clients: the bench drives them directly,
  and there is no `rtg_fetch_ddr3` yet.
- The p0/p1/p2 priority under real scan-out deadlines.
- Temperature drift.
- tRFC 33 is conservative for a 2 Gb part (19 is enough, +1.5 %); it is
  kept until the board is proven.
- DLL-off read-to-write spacing: READ->WRITE is 8 clocks, 2 more than
  JEDEC, for DLL-off tDQSCK up to 10 ns. Only the model has seen this.

## Board test

The steps are the same as step 1's ("Board test" in
[step1-clk114.md](step1-clk114.md)). The BIST and calibration go through
the new controller's port 0 unchanged, and the VIO bundle and
`ddr3_bist.tcl` output are unchanged.

1. BIST image: `tools/vivado/viv -mode batch -source tools/vivado/build_bist.tcl -tclargs <dir>`.
   Then `ddr3_bist.tcl <bit> "0 1 2 3 4 5 6" 28 program`. Expect:
   - the calibration `done 1 fail 0` with a window of several samples;
   - all 7 patterns clean over 256 MB.

   Repeat cold and after 30 min warm.
2. The normal image (NEWCTRL = 1 is the default), with fast RAM on DDR3
   (board 3), booting a COPY of the HDF: memory test and xSysInfo.
3. Fallback without other changes: `ddr3_top #(.NEWCTRL(0))` in
   `minimig_openaars_top.v` (the vendored core). The BIST/VIO is unchanged
   either way.
