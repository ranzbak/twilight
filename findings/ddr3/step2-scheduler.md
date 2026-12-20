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

## Size

The estimate before building was ~+700-900 LUT over step 1. The OOC numbers
are below.

## Results

(filled in below)
