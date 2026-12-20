# RTG video memory on the DDR3 (RTG_DDR3)

Paul, 12-19: "take 16MB from the DDR3 chip and make it RTG memory, and give
the 16MB SDRAM to the fast ram, but put it at the end, since it's slower.
Keep the chipset on SDRAM, only move RTG."

`RTG_DDR3 = 1` (default in `rtl/soc/minimig_openaars_top.v`, needs
`HAVEDDR3`): the RTG card's 16 MB are DDR3 `$F000000-$FFFFFFF`. `RTG_DDR3 =
0` builds the old SDRAM-RTG image (A/B and fallback). Xilinx primitives stay
in the DDR3 PHY; everything here is plain RTL.

## 1. Address map, autoconfig, OSD

| board (configuration order) | Amiga address | memory |
| --- | --- | --- |
| Zorro II fast RAM (FAST setting) | `$200000` | SDRAM, as before |
| RTG card, `$139c`/`$12`, 16 MB, not linked as memory | `$40000000` (fixed decode, as before) | DDR3 `$F000000` |
| DDR3 board, `$1399`/`$11` serial 3, **128 MB** (was 256) | where the OS puts it, latched (`$48000000` in the bench) | DDR3 `$0000000` |
| SDRAM Zorro III board, `$139c`/`$10`, 16 MB fast RAM, **last** | where the OS puts it, latched as `z3ram2_base` (`$50000000` in the bench) | SDRAM `$1000000` (was board 1's) |
| Toccata | as before | |

- The OS allocates from boards in the order they were configured (equal
  priority), so the SDRAM board comes after the DDR3 board.
- The SDRAM board reuses autoconfig device slot `010` (board 2, which only
  64 MB platforms use; `ram_64meg` must be 0) and ROM entry `001`. Its base
  is latched from register 44 like the DDR3 board's
  (`minimig_autoconfig.v`). `TG68K.vhd` decodes it against that base, and
  `ap68040_minimig.sv` makes it a third cacheable window.
- The OSD's "SDRAM Z3 board: RTG / Fast RAM" setting no longer applies:
  `minimig.v` forces `z3ram_rtg`. The RTG card is always offered, and the
  SDRAM board is always fast RAM.
- "DDR3 only" offers the RTG card and the DDR3 board, with no SDRAM board.
- 112 MB of the DDR3 were unused (`$8000000-$EFFFFFF`): a 240 MB board does
  not exist in Zorro III sizes. Section 1a fills them with three more boards.

## 1a. 240 MB: four DDR3 fast RAM boards (DDR3_EXTRA_BOARDS)

Paul, 12-20: "make it 240MB". `DDR3_EXTRA_BOARDS = 3` (default in the
openaars top with `RTG_DDR3`) adds three DDR3 boards after the 128 MB one,
each half the size of the one before, biggest first in the chain:

| board (configuration order) | Zorro III ID | DDR3 | Amiga address in the bench (OS packing up) |
| --- | --- | --- | --- |
| RTG card, 16 MB, not linked | `$139c`/`$12` | `$F000000` | `$40000000` (fixed decode) |
| DDR3 board 0, 128 MB | `$1399`/`$11` serial 3 | `$0000000` | `$48000000` |
| DDR3 board 1, 64 MB | `$1399`/`$11` serial 5 | `$8000000` | `$50000000` |
| DDR3 board 2, 32 MB | `$1399`/`$11` serial 6 | `$C000000` | `$54000000` |
| DDR3 board 3, 16 MB | `$1399`/`$11` serial 7 | `$E000000` | `$56000000` |
| SDRAM board, 16 MB fast RAM, last | `$139c`/`$10` | SDRAM | `$57000000` |

With the 8 MB Zorro II board that is 264 MB of fast RAM; "DDR3 only" gives
240 MB. `1` = 192 MB (128 + 64), `0` = the single 128 MB board, as before
(`sim/autoconfig` output for the existing DUTs is unchanged).

- Autoconfig (`minimig_autoconfig.v`, `Z3RAM3_EXTRA`): all DDR3 boards are
  device `011`; a 2-bit `ddr_idx` counts which one is offered. Boards 1-3
  are board 0's ROM image with the size code (register 00) and serial
  (register 24) replaced on the way out, so the ROM is unchanged. Each
  board latches its own base from register 44 (`z3ram3x_base`, 3 x 8 bits)
  and has its own configured bit (`z3ram3x_cfg`). A shut-up (register 4C)
  moves on to the next DDR3 board the same way.
- Decode (`TG68K.vhd`, entity `z3_ddr3_decode` at the top of the file):
  each board compares only A31..A(log2 size) with its latched base, the
  selects are OR'd into `sel_z3ram3`, and the DDR3 address is a constant
  board offset OR'd with the low address bits (the boards are size aligned
  in the DDR3). No pipeline stage. With 0 extra boards it is the old
  decode.
- Cache window (faster core, `ap68040_minimig.sv`): the board-3 256 MB
  block compare became a 16-bit mask of the 256 MB blocks (A31-A28) that
  hold a configured DDR3 board (`cz3_blk`, registered on clk_cpu). With the
  OS packing boards up, boards 1-3 land in `$5xxxxxxx` and would otherwise
  be uncached. The pipelined core (`lib/AP68040`, a submodule) still gets
  only board 0's block: on it boards 1-3 can be uncached (slow, not wrong).
- Where the OS puts the boards does not matter to the hardware: every base
  is latched. `sim/rtg_ddr3 boards` runs both a packing-up placement
  (`$48/$50/$54/$56`) and a hole-filling one (`$48/$44/$42/$41`).

## 2. CPU access and coherency

The CPU reaches the window through the same unit port as the DDR3 board:
`TG68K.vhd` routes `sel_rtgddr` to `ap040_ram_seq` and then to
`ddr3_fastram` on p0, with `ddraddr = {F, a[23:0]}`.

- **68040 L1.** The window is write-through, as before (`DC_WT_PAGE $40`
  when `z3ram_rtg`). The driver pushes the data cache before a blit, as
  before.
- **ddr3_fastram's L2** (`cpu_cache_new`) is cache-inhibited for the
  window (`RTG_WIN`), because the blitter writes behind it.
- **Write combining** (new, `ddr3_fastram`). Stores to one 16-byte line
  gather in a combine buffer and are acked at once. The buffer goes out as
  one masked write on:
  - a store to another line, or one outside the window;
  - any read, which keeps program order;
  - 15 idle clocks.

  Without it every longword store was a DDR3 burst of its own, and a CPU
  store stream took the bus from the scan-out (underruns at 720p32).
- **Held read line** (new). The controller holds the last p0 line, so the
  further units of an L1 line fill come from there: an L1 line fill is four
  units, which would otherwise be four DDR3 reads. The held line is dropped
  on any CPU write and on any blitter write (`rtg_wr`). It is also not taken
  when a write came in while its read was out.
- **Fence.** The blitter starts only when `ddr3_fastram.wr_idle` is high:
  nothing in the combine buffer and no CPU write on its way. From then on
  the controller's own RAW ordering covers every later read.

## 3. Scan-out

`rtl/rtg/rtg_fetch_ddr3.v` is the DDR3 counterpart of `rtg_fetch_sdram`,
with the same `rtg_linegen` and `rtg_fifo` around it, on scheduler port p1.

- It issues 16-byte reads, up to eight in flight. Four covered only ~0.86 of
  a word a clock at the idle latency.
- Delivery is one word a clock into the 1024-word FIFO. It requests only
  while everything in flight still fits.
- An epoch bit drops reads that were in flight at the frame reset.
- At 720p 32 bit the display takes one word a clock (227 MB/s) for 85 % of
  every line. The FIFO therefore only refills in the line blank, and the
  blitter's write batches cost the reads their bus turnarounds. So
  **`low`**: while the FIFO is under 512 words in a frame, the blitter makes
  no new request (`rtg_blit_ddr3.hold`). Without it a long fill under-ran
  the scan-out by line 33 of the first frame.

## 4. Blitter

`rtl/rtg/rtg_blit_ddr3.v` connects `rtg_blit`'s line port to scheduler port
p2. Writes are posted, and up to four reads are in flight. p2's ack mixes
read data and write acks, so the two are never pending at once: `rtg_blit`
never mixes them anyway. The engine is unchanged.

Since rtg-blit2 the default is `rtl/rtg/rtg_blit2.v` instead (BLIT2 in
minimig_virtual_top.v): the same registers and rules, straight on p2 with a
64-bit datapath, copy 2.4x faster without scan-out (findings/rtg-review/blit-engine2.md).

## 5. What sdram_ctrl gives back

With `RTG_DDR3` there is no RTG fetch slot request (`rtgce = rtg_ramreq =
0`), `BLIT` is 0 (no `bl_*` port), and `RTG_STRIPE` is 0. Synthesis removes
that logic. `WCOMB` stays 1, which keeps the Zorro II write rate, as the
coordinator asked. `WCOMB = 0` stays selectable in `minimig_virtual_top.v`.
LUT figures: see the end of this note.

## 6. Driver (`amiga_sw/rtg/minimig.card`)

Memory setup is unchanged otherwise. `FindConfigDev($139c, $12)` finds the
card at `$40000000`, `CardAddress` ORs `$1000000` (the fetch uses only
`offset[23:0]`), and the `AllocBase == 0` blitter hook holds as before.

One addition: the RTG ID register `$B8010E` reads `$8321` with
`RTG_DDR3`. When bit 0 is set and no card is found (FAST below Maximum),
the driver no longer falls back to Zorro II fast RAM, which the display
can no longer read. Picasso96 then reports no board instead of showing
garbage. This is a 4-instruction change in the `.alloc` path; FillRect and
BlitRect are untouched.

## Simulation: sim/rtg_ddr3

`./run.sh [720p32 720p16 wide noscan boards]`, `MUT=nol2|nofence|norl|boff`.

The `boards` leg is a separate build (`-DBOARDS`): `z3_ddr3_decode` is cut
out of `TG68K.vhd` and turned into Verilog by `ghdl --synth` (128 MB + 3
extra boards), it drives `ddr3_fastram`'s CPU port, and the memory model
keeps every line written over the whole 256 MB. Per placement it writes a
distinct pattern to 126 points (offset 0, the last longword and every
address bit alone, in each DDR3 board and the RTG window), then reads them
all back through the controller and checks the model at the DDR3 address
the map gives. Two points on one DDR3 address therefore fail. It also
checks that no board answers in the holes, at the SDRAM board, in 24-bit
space or when unconfigured. Result: 252 points, 0 errors, PASS.
`MUT=boff` moves board 3 by 16 MB onto the RTG window: 144 errors, FAIL.

The bench (iverilog) runs the real `ddr3_sched` behind a DFI memory model,
with:

- `ddr3_fastram` on p0, driven like `ap040_ram_seq`;
- `rtg_linegen` + `rtg_fetch_ddr3` + `rtg_fifo` on p1;
- `rtg_blit` + `rtg_blit_ddr3` on p2.

Each run covers one measured frame with these checks:

- every scan-out word is checked;
- underruns are counted;
- CPU writes and reads are checked;
- every blit byte is checked against a memmove model (fills, copies,
  unaligned, scroll up/down/right, invert);
- coherency checks C1 and C2 (below);
- a stress phase runs fills and CPU writes together to the end of the
  frame.

Clock 113.44 MHz, row-hit read latency DLAT 4.

| leg | fill 2560x48 | copy 2560x48 | CPU write | CPU read | underruns | FIFO min | result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 720p32 (1280x720 32 bit, 1504x754) | 127 MB/s | 87 MB/s | 78.9 MB/s | 28.4 MB/s | 0 | 451 | PASS |
| wide (1920 words a line at 1/clk, 2200x754) | 110 MB/s | 86 MB/s | 78.9 MB/s | 28.3 MB/s | 0 | 446 | PASS |
| 720p16 | 251 MB/s | 87 MB/s | 78.9 MB/s | 29.0 MB/s | 0 | 944 | PASS |
| noscan | 432 MB/s | 89 MB/s | 89.4 MB/s | 29.8 MB/s | - | - | PASS |

Notes on the figures:

- The fill rate under scan-out is set by the `low` hold. Small and narrow
  fills reach 180-440 MB/s.
- Copy is bound by the engine: 8 beats a line plus assembly.
- CPU write is bound by the bench's CPU, about 4 clocks a longword.

For comparison, the SDRAM-RTG path at 720p **16** bit (sim/rtg_vram,
r8/r11) gave fill 35.5, copy 25.1 and CPU writes 32.5 MB/s (25.7 in the
active lines).

Mutants, all must fail (720p32):

- `MUT=nol2`: the window is not cache-inhibited in `ddr3_fastram`. Fails C1
  (read, fill, read sees the old line).
- `MUT=nofence`: the blitter does not wait for `wr_idle`. Fails C2 (CPU
  stores combine and the controller is held off for 64 clocks; the copy
  must carry them).
- `MUT=norl`: the held read line survives blitter writes. Fails C1.

Other benches:

- `sim/autoconfig`: the new RTG_DDR3 table passes 4/4, and the existing
  sweeps are unchanged. The 240 MB table (section 1a: IDs, sizes, order,
  every latched base and configured bit, both write orders, DDR3 only, a
  shut-up 64 MB and 16 MB board) passes 6/6.
- `sim/ddr3_island` (`./run.sh 4000 -- QUICK`, VM, xsim): all PASS, 0
  ERROR lines.
- `sim/ddr3_cpu --ap040` (VM, xsim, pipelined core): PASS, "2 passed, 0
  failed". The `FASTER=1 CPU_RATIO=2` variant stops at once with "fetch:
  the table predecode of xxxx". It does the same on the base commit
  d164236c, so it is a bench problem and not this change.

`MUT=nol2` also shows why write combining matters: without the window
(no combining) the scan-out under-runs (113,593 underruns), and CPU writes
fall to 45 MB/s.

## Amiga side

1. Copy the new `amiga_sw/rtg/minimig.card` to `LIBS:Picasso96/` (it still
   works on the old image).
1. FAST at Maximum (or Boards "DDR3 only"). ShowConfig then shows:
   - the RTG card, product `$12`, at `$40000000`, 16 MB, not counted as
     memory;
   - the DDR3 board, 128 MB;
   - the SDRAM board, 16 MB fast RAM, after it.
1. The `SetCacheMode 0x00200000 0x00800000 Valid WriteThrough` line for
   Zorro II is no longer needed for RTG (the screen is never there now).
1. `DDR3First` still works: it finds the board by its serial and size.

## Untested

- The whole thing on the board: timing closure of the new p1/p2 paths and
  the `wc_merged` mux at 113 MHz.
- The real 68040 store pattern into the window (the bench's CPU is a task).
- Picasso96 with the new `$8321` ID, and the `.alloc` refusal path.

## Resources (Vivado 2023.2 OOC synthesis, xc7a100t-2)

The figures come from a module-level OOC synthesis (`synth_design -mode
out_of_context`). The Altera RAM wrappers are black boxes there, so the
block RAMs are the same on both sides of each comparison.

| module | LUT (of which LUTRAM) | FF |
| --- | --- | --- |
| sdram_ctrl WCOMB=1 BLIT=1 (old image) | 1814 | 1160 |
| sdram_ctrl WCOMB=1 BLIT=0 (RTG_DDR3) | 1608 | 1148 |
| sdram_ctrl WCOMB=0 BLIT=0 (option) | 1279 | 775 |
| ddr3_fastram RTG_WIN=0 | 1159 | 615 |
| ddr3_fastram RTG_WIN=F | 1310 | 814 |
| rtg_fetch_ddr3 (replaces rtg_fetch_sdram, 51 / 42) | 198 (94) | 59 |
| rtg_blit_ddr3 (replaces rtg_blit_sdram, 18 / 0) | 177 (88) | 14 |

Changes relative to the old image:

- sdram_ctrl gives back 206 LUT and 12 FF (its blitter port). Its RTG
  fetch slot is also gone, which only shows in the full image, because
  `rtgce` is a port here.
- The new DDR3 side costs:
  - ddr3_fastram: +151 LUT, +199 FF;
  - fetch: +147 LUT, +17 FF;
  - blit: +159 LUT, +14 FF.
- Net estimate: about +250 LUT (180 of them LUTRAM) and +220 FF.

`WCOMB = 0` would save a further 329 LUT and 373 FF. The cost is the
Zorro II and SDRAM-board CPU write rate. r11 measured the SDRAM path
without scan-out at 75.6 MB/s with combining and 27.8 MB/s without.

The full-image delta comes from the image build of the commit.
