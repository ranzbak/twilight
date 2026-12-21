# DDR3 scheduler tuning for the RTG blitter (ddr3_sched)

Branch `rtg-sched` (from `rtg-blit2` 395624e2). `blit-engine2.md` ended with:
"At 720p32 and for fill, the time goes to read/write turnarounds against the
scan-out and to `hold`." This note tunes `rtl/ddr3/ddr3_sched.v` for that.
Nothing in `rtl/rtg` changed.

## What was wrong

At 720p32 the scan-out needs a 32-bit word every pixel clock: one 16-bit word
per DDR3 clock. `rtg_fetch_ddr3` hands out at most one word per clock and has
only 8 lines in flight. So inside a line it can only keep up, never catch up.
Every read the scheduler serves late leaves a gap in the FIFO. Only the line
blank fills that gap again.

During a fill at 720p32 (bench counters, `RTG_DDR3 STATS`):

- 4571 write->read turnarounds for 7674 line writes: 1.7 writes per turn.
  Each turn costs TWTR + TRTW (14 + 8 clocks).
- `low` (FIFO under half, the blitter's `hold`) was on 31 % of the time.

The cycle went like this:

1. The scan-out's read queue empties.
2. One or two queued writes start write mode at once.
3. The next scan-out read waits for the turnaround.
4. The FIFO drops under 512 and `hold` stops the blitter.
5. With the blitter stopped, single leftover writes cause the same
   ping-pong again.

A plain bigger WB_MAX makes it worse (`b16`: 106 MB/s, 8683 turns): the reads
wait longer, the FIFO drains sooner, and `hold` is on 57 % of the time.

## Change

One new rule, plus a new default:

- **RD_AGE = 32**: a write batch also ends once a read has waited RD_AGE
  clocks in it. The scan-out's reads then stay inside its 8-line cover.
- **WB_MAX = 8 -> 16**: with reads bounded by age, the batches can be long.

The logic is one 6-bit saturating counter (`rage_q`, cleared in read mode and
whenever the read queue is empty) and one compare. `wr_mode_d` is the mode
choice, pulled out of the clocked block. `wb_q`/`rb_q` grew from 4 to 5 bits
(saturating), so WB_MAX can go up to 31. **Old behaviour**: `RD_AGE = 0,
WB_MAX = 8`. One difference remains: `wb_q` used to wrap at 16, and now it
saturates. That moves the 720p32 fill by 0.1 MB/s (127.1 -> 127.2).

Tried and dropped, because they gain nothing once RD_AGE is in (see the table):

- **WR_MIN / WR_AGE**: an idle read side gathers N writes before a batch.
  Alone (`m4`) it was the first big win (157.7). With RD_AGE and WB_MAX 16 it
  is equal or worse (`a32m1b16` vs `a32m4b16`).
- **RD_N**: end a batch when N reads wait. It costs 8 MB/s at 720p32.

## Sweep (sim/rtg_ddr3, iverilog, fill / copy in MB/s, the 2560 x 48 SUMMARY blits)

Columns:

- WR_MIN/AGE and RD_N existed only during the sweep.
- "fill turns" is write->read turnarounds during the fill.
- "low %" is the share of the fill time with `hold` on.
- "FIFO lowest" is the scan-out FIFO's lowest level over the frame. 1024 is
  full; the blitter holds under 512. It is the underrun margin.

Every run: 0 underruns, 0 blit, CPU and coherency errors.

| tag | WB_MAX | RD_AGE | WR_MIN/AGE | WQ_HI/LO | RD_N | 720p32 fill | copy | fill turns | fill low % | FIFO lowest | 720p16 fill | copy | FIFO lowest |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| def | 8 | off | 1/0 | 6/2 | - | 127.2 | 87.8 | 4571 | 31.4 | 449 | 251.2 | 137.5 | 938 |
| m4 | 8 | off | 4/16 | 6/2 | - | 157.7 | 90.1 | 1068 | 18.4 | 318 | 250.9 | 136.8 | 940 |
| a16m4 | 8 | 16 | 4/16 | 6/2 | - | 147.9 | 88.2 | 1398 | 0.0 | 846 | 240.8 | 132.9 | 950 |
| a24m4 | 8 | 24 | 4/16 | 6/2 | - | 156.2 | 87.5 | 1212 | 0.0 | 705 | 248.9 | 136.7 | 949 |
| a28m4 | 8 | 28 | 4/16 | 6/2 | - | 156.3 | 87.5 | 1208 | 0.0 | 582 | 250.0 | 136.7 | 944 |
| a32m4 | 8 | 32 | 4/16 | 6/2 | - | 159.8 | 89.7 | 1165 | 5.0 | 451 | 250.6 | 137.4 | 951 |
| a36m4 | 8 | 36 | 4/16 | 6/2 | - | 157.3 | 90.3 | 1067 | 18.6 | 435 | 250.6 | 136.7 | 944 |
| a40m4 | 8 | 40 | 4/16 | 6/2 | - | 157.3 | 90.3 | 1067 | 18.6 | 407 | 250.6 | 136.4 | 944 |
| a48m4 | 8 | 48 | 4/16 | 6/2 | - | 157.3 | 90.3 | 1067 | 18.6 | 370 | 250.7 | 137.1 | 939 |
| a56m4 | 8 | 56 | 4/16 | 6/2 | - | 157.3 | 90.3 | 1067 | 18.6 | 355 | 251.4 | 136.5 | 934 |
| a32 | 8 | 32 | 1/0 | 6/2 | - | 154.8 | 88.6 | 1654 | 7.6 | 458 | 250.8 | 136.4 | 943 |
| a32m2 | 8 | 32 | 2/16 | 6/2 | - | 154.8 | 88.6 | 1654 | 7.6 | 459 | 250.3 | 136.5 | 946 |
| a32m3 | 8 | 32 | 3/16 | 6/2 | - | 159.4 | 89.8 | 1162 | 5.8 | 455 | 250.7 | 137.5 | 947 |
| a32m6 | 8 | 32 | 6/16 | 6/2 | - | 160.0 | 89.5 | 1166 | 5.0 | 455 | 250.1 | 136.6 | 951 |
| a32m8 | 8 | 32 | 8/16 | 6/2 | - | 160.0 | 89.5 | 1166 | 5.0 | 450 | 250.1 | 136.8 | 948 |
| a32m4w8 | 8 | 32 | 4/8 | 6/2 | - | 159.5 | 89.6 | 1174 | 6.1 | 447 | 250.3 | 136.7 | 943 |
| a32m4w32 | 8 | 32 | 4/32 | 6/2 | - | 159.6 | 89.6 | 1148 | 5.8 | 449 | 250.3 | 136.7 | 946 |
| a32m4b6 | 6 | 32 | 4/16 | 6/2 | - | 122.6 | 88.1 | 1405 | 33.1 | 387 | 234.3 | 133.6 | 949 |
| a32m4b12 | 12 | 32 | 4/16 | 6/2 | - | 173.7 | 90.9 | 876 | 0.0 | 654 | 262.0 | 141.8 | 947 |
| a32m4b16 | 16 | 32 | 4/16 | 6/2 | - | 174.1 | 90.8 | 869 | 0.0 | 666 | 259.5 | 140.0 | 944 |
| a48m4b16 | 16 | 48 | 4/16 | 6/2 | - | 155.0 | 92.3 | 759 | 30.7 | 429 | 281.8 | 146.6 | 937 |
| a32m4h4 | 8 | 32 | 4/16 | 4/2 | - | 159.9 | 89.5 | 1167 | 5.0 | 457 | 250.6 | 136.2 | 946 |
| a32m4h8 | 8 | 32 | 4/16 | 8/2 | - | 159.4 | 89.7 | 1172 | 5.6 | 442 | 250.6 | 137.0 | 946 |
| a32m4l0 | 8 | 32 | 4/16 | 6/0 | - | 160.7 | 89.0 | 1117 | 5.0 | 442 | 250.3 | 137.4 | 949 |
| a32m4l4 | 8 | 32 | 4/16 | 6/4 | - | 154.3 | 88.7 | 1668 | 7.2 | 468 | 250.6 | 136.1 | 950 |
| b16 | 16 | off | 1/0 | 6/2 | - | 106.3 | 94.2 | 8683 | 57.1 | 433 | 285.1 | 148.5 | 926 |
| b4 | 4 | off | 1/0 | 6/2 | - | 71.9 | 68.8 | 13444 | 54.7 | 436 | 210.0 | 123.4 | 944 |
| a20b16 | 16 | 20 | 4/16 | 6/2 | - | 158.4 | 89.9 | 1149 | 0.0 | 832 | 254.5 | 138.9 | 950 |
| a24b12 | 12 | 24 | 4/16 | 6/2 | - | 168.4 | 89.8 | 979 | 0.0 | 835 | 255.5 | 138.8 | 948 |
| a24b16 | 16 | 24 | 4/16 | 6/2 | - | 169.1 | 89.6 | 969 | 0.0 | 836 | 255.5 | 138.7 | 942 |
| a24b24 | 24 | 24 | 4/16 | 6/2 | - | 169.1 | 89.6 | 967 | 0.0 | 837 | 255.5 | 138.9 | 942 |
| a28b12 | 12 | 28 | 4/16 | 6/2 | - | 173.3 | 88.3 | 878 | 0.0 | 732 | 256.0 | 139.3 | 946 |
| a28b16 | 16 | 28 | 4/16 | 6/2 | - | 175.2 | 90.6 | 843 | 0.0 | 734 | 255.7 | 139.1 | 947 |
| a32b20 | 20 | 32 | 4/16 | 6/2 | - | 174.1 | 90.8 | 869 | 0.0 | 669 | 259.5 | 139.7 | 945 |
| a32b24 | 24 | 32 | 4/16 | 6/2 | - | 174.1 | 90.8 | 869 | 0.0 | 669 | 259.5 | 139.7 | 939 |
| n4b16 | 16 | off | 4/16 | 6/2 | 4 | 166.4 | 89.9 | 1016 | 0.0 | 847 | 256.6 | 139.4 | 947 |
| a32n4b16 | 16 | 32 | 4/16 | 6/2 | 4 | 166.3 | 89.9 | 1018 | 0.0 | 854 | 256.5 | 139.4 | 947 |
| a40n4b16 | 16 | 40 | 4/16 | 6/2 | 4 | 166.3 | 89.9 | 1018 | 0.0 | 847 | 256.4 | 140.6 | 944 |
| a48n4b16 | 16 | 48 | 4/16 | 6/2 | 4 | 166.3 | 89.9 | 1018 | 0.0 | 847 | 256.7 | 140.5 | 943 |
| a63n4b16 | 16 | 63 | 4/16 | 6/2 | 4 | 166.4 | 89.8 | 1016 | 0.0 | 853 | 256.7 | 140.4 | 943 |
| a63n4b24 | 24 | 63 | 4/16 | 6/2 | 4 | 166.4 | 89.9 | 1016 | 0.0 | 854 | 256.7 | 139.6 | 947 |
| a48n3b16 | 16 | 48 | 4/16 | 6/2 | 3 | 149.1 | 87.4 | 1368 | 0.0 | 747 | 256.3 | 139.6 | 948 |
| a32m1b16 | 16 | 32 | 1/0 | 6/2 | - | 174.2 | 92.7 | 869 | 0.0 | 672 | 260.6 | 141.1 | 944 |
| a32m2b16 | 16 | 32 | 2/16 | 6/2 | - | 174.2 | 92.6 | 869 | 0.0 | 665 | 260.5 | 141.7 | 945 |
| a32m6b16 | 16 | 32 | 6/16 | 6/2 | - | 173.9 | 90.8 | 869 | 0.0 | 675 | 260.9 | 141.5 | 945 |
| a32l0b16 | 16 | 32 | 4/16 | 6/0 | - | 174.2 | 90.5 | 868 | 0.0 | 675 | 260.5 | 142.1 | 942 |


**Chosen**: `a32m1b16` = RD_AGE 32, WB_MAX 16, WQ_HI 6, WQ_LO 2 (unchanged).

- `a28b16` is 1 MB/s faster at 720p32 and has more margin (734), but it is
  5 MB/s slower at 720p16.
- `a48m4b16` reaches 282 at 720p16 but drops to 155 at 720p32 (`low` 31 %).
  The scheduler cannot tell the two modes apart. With 720p16 the FIFO is full
  and reads could wait far longer. See Next.
- WQ_HI and WQ_LO hardly matter.
- WB_MAX above 16 changes nothing: RD_AGE ends the batches first.

## Before / after (final tree, VM)

| leg | fill before | fill after | copy before | copy after | FIFO lowest before -> after | underruns |
|---|---|---|---|---|---|---|
| 720p32 | 127.1 | **174.2** (+37 %) | 87.8 | 92.7 | 449 -> 672 | 0 |
| 720p16 | 251.4 | **260.6** | 137.5 | 141.1 | 941 -> 944 | 0 |
| wide (1920 @ 1 word/clk) | 109.9 | **166.5** (+51 %) | 92.2 | 91.0 | -> 724 | 0 |
| noscan | 432.4 | 432.4 | 214.5 | 214.5 | - | - |
| line (720p32, line port) | 127.8 | 173.2 | 87.4 | 90.1 | -> 667 | 0 |
| boards | PASS | PASS | | | | |

- **Before**: `blit-engine2.md`; the 720p32/720p16 rows were re-run here.
- **Bus use during the 720p32 fill**: 70.4 % -> 80.7 %, with 4571 -> 869
  turnarounds. `hold` was on 31 % of
  the time and is now never on.
- **Copy at 720p32** is bus-bound: a copy moves every byte twice, and the
  scan-out takes ~43 % of the bus.
- **Board P96Speed** (before: RectFill 0.18, ScrollRaster 0.12, BltBitMap
  0.39) was not run. Expect the biggest gain at 32 bit and wide modes.

**Mutants** (final tree): each one fails as required.

- nol2: C1.
- norl: C1.
- nofence: C2.
- early: wrong bytes.
- nolflush: C3.
- boff: decode errors.

**CPU path** (sim/ddr3_cpu, FASTER=1 CPU_RATIO=2, xsim):

- `--rtg`: PASS, and every program phase stamp is identical before and after
  (RTG write ~40.6 MB/s, read, code from DDR3 unchanged). That bench has no
  scan-out or blitter, so the reads never wait behind a batch.
- `--ap040`: the same result before and after: the same phase stamps and the
  same failure. The failure is code 9 plus 120 backdoor words, the xsim
  artefact fixed in core 2f6c097, which is not in this worktree's core.
- **rtg_ddr3 CPU legs** (with scan-out): unchanged (write 78.9, read
  28.4 / 29.0 MB/s).

**Size**: `tools/vivado/ooc_sched/run.tcl`, ddr3_sched alone, out of
context, routed at 8.73 ns, 2 ns I/O delays:

| | LUT | FF | LUTRAM | WNS |
|---|---|---|---|---|
| before (395624e2) | 1002 | 797 | 130 | +0.125 |
| after | 1034 | 805 | 130 | +0.285 |

That is +32 LUT and +8 FF. The WNS change is placement noise.

## Risks

- **A CPU read now waits behind up to 16 writes** (before: 8), but never
  longer than RD_AGE = 32 clocks after it is queued. Before, it waited up to
  8 writes, about 32 clocks plus the turnaround. So the worst case is about
  the same. The CPU benches show no change, but they have no blitter. A CPU
  read during a big fill on the board is the case to watch.
- **All tuning is in sim against a DFI model.** The bench's model has the
  scheduler's own timing and a fixed read latency (DLAT 4). On the board
  the read latency is the PHY's.
- **The margin at 720p32 grew** (FIFO lowest 449 -> 672, threshold 512).
  The `wide` leg has 724.
- **RD_AGE is tuned to the fetch's 8-line cover at one word a clock.** A
  deeper fetch FIFO (`rtg_fetch_ddr3`, not touched here) would let RD_AGE
  grow.

## Next (not done)

- **A scan-out urgency input**: the scheduler cannot tell 720p16 (the FIFO
  is full, reads can wait ~100 clocks) from 720p32 (the FIFO is at its
  rate). A p1 "FIFO above 3/4" signal from `rtg_fetch_ddr3` could switch
  RD_AGE between 32 and 63. On the sweep that is worth ~+20 MB/s at 720p16
  (`a48m4b16`: 282). It needs an `rtl/rtg` change and a new ddr3_top port.
- **The fetch's 8 lines in flight** decide 720p32. More lines in flight
  (a bigger response FIFO) would let longer batches through.

## Reproduce

```
cd sim/rtg_ddr3
./run.sh 720p32 720p16 wide noscan line boards          # the defaults
XDEFS="-DSCHED_WB_MAX=8 -DSCHED_RD_AGE=0" RUNTAG=old ./run.sh 720p32   # the old scheduler
P=3 ./sweep.sh sweep.txt 720p32 720p16                  # neighbours, one line each in build/sweep_sweep.txt
```

The bench prints `RTG_DDR3 STATS` for the two SUMMARY blits: clocks, bus use,
reads per port, writes, write->read turns, `low` %, and the FIFO lowest
level.
