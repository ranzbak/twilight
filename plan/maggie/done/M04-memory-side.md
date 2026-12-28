# M04 Memory side

## Goal
`rtl/maggie/maggie_mem.v`: the three clients of `README.md` on the DDR3 controller's rtg port, which it shares with `rtg_blit2`. It translates
Amiga addresses (the card's memory and the DDR3 fast RAM boards), groups reads and writes to the same row, and makes no request while the
display's FIFO is low (`hold`).

## Reads
`STUDY.md` S3 to S5; `rtl/rtg/rtg_blit2.v` (its port), `rtl/rtg/rtg_fetch_ddr3.v` (`hold`), `rtl/ddr3/ddr3_sched.v`, `ddr3_top.v`,
`rtl/minimig/minimig_autoconfig.v` (`z3_ddr3_decode`), `rtl/soc/minimig_virtual_top.v` (`g_blit2`), `sim/rtg_ddr3/`.

## Tests first
`sim/maggie/mem` with the DDR3 model and display load of `sim/rtg_ddr3`, 1280x720 in 16 and 32 bit: random traffic of all three clients and the
blitter against a memory image; addresses outside DDR3 and at every board's edge; reset in the middle. Mutants: a response given to the wrong
client; a read that passes a write of the same client; `hold` ignored; the translation off by one board.

## Acceptance
No wrong byte in 1,000,000 requests, the display FIFO never dry, the blitter's own tests unchanged. Measured lines a second for: texture misses
alone; depth and target of a long span; all three. A table of it in `doc/maggie.md`. Out-of-context script beside M02's.

## Plan (2026-12-29)
Branch `maggie-mem`. One module, `rtl/maggie/maggie_mem.v`, between `rtg_blit2` and the island's `rtg_*` port; the blitter is its fourth client.

- **Input.** One request of `t`, `z`, `d` is taken every second clock into one register (stays with a client for up to 8 requests, then goes
  round), and is translated there. The bus moves a line in 4 clocks, so 2 clocks a request are enough, and no path runs from the controller's
  accept back to the clients.
- **Writes** go to a queue in distributed RAM, 16 lines for `z` and 16 for `d` (one 32-deep RAM). They are sent as a batch, first all of `z`,
  then all of `d`: one turn of the bus and one change of row a batch, also when both buffers lie in the same bank. A batch starts when a
  queue is full, when a read needs a queued line, or when nothing else has happened for a few clocks; it always empties both queues, and the
  input waits meanwhile.
- **A read of a queued line** is found through a small table (hash of the line, number of the batch): a false hit costs a batch, never a byte.
- **Reads** go straight to the controller; a FIFO of client numbers sends the answers back. Outside DDR3: the read is made and its data set to
  zero, the write is dropped.
- **The blitter** shares the output register, request by request, with its own answers. Both can run at once, so nothing can hang.
- **`hold`**: no request enters the output register.
- `ddr3_sched` / `ddr3_top` get one more output, `rtg_resp_rd`: today a read's data and a posted write's acknowledge look the same on this
  port, which is why the blitter never has both under way. No logic.
- **Bench**: `sim/rtg_ddr3/rtg_ddr3_tb.v` with `-DMAGGIE` (the display, the CPU, the blitter's tests and the memory model are there already);
  the three clients, their check and the speed legs in `sim/maggie/mem/`.

## Progress
- 2026-12-29: module, bench and mutants. `sim/maggie/mem/run.sh` (quick set), `full`, `mutants`, `speed`. Verilator is 13 times faster than
  iverilog here; the mutants run in iverilog, so X is looked at too.
- Found on the way: the texture client tripped over queued target lines (same hash), which cut the batches to 9 lines; with that gone
  34 -> 36 M pixels a second. In the bench: two mutants went unseen at first (the blitter's early acknowledge, the reset that does not wait), so it got
  many short checked copies and a texture client that goes on right after the reset; `xargs` had joined six legs into one.
- Tried and dropped: holding reads back until the controller's write queue is empty (4 % without a display, nothing with one).

## Result (2026-12-29)
- `full`: 1,005,361 random requests in 8 legs (board addresses in three arrangements, one with a board switched off; two legs with resets): no
  wrong byte, no underrun, all 9 planted errors found. The blitter's own legs (`sim/rtg_ddr3`: 720p32, wide, line, hooks, boards) pass, and
  through the idle module the blitter keeps its speed: fill 174.1 MB/s (174.2 without), copy 92.7 (92.7).
- Two answers to one client never come in two clocks in a row, zero answers included (checked in every leg).
- Speed: `doc/maggie-memory.md`. 35.8 M pixels a second, textured and depth tested, 16 bit, with 640x360x16 on; 28.0 with 1280x720x16; 18.8 with
  1280x720x32.
- Size, yosys only: about 440 LUTs (120 of them RAM), 533 flip-flops, no block RAM, no DSP; at most 6 LUT levels inside.
  Vivado: `tools/vivado/ooc_maggie/mem.tcl`, not run.
- For M02: reads 32 pixels ahead, see the document. For M07: `ddr3_top`'s new output `rtg_resp_rd` has to be brought to `maggie_mem`; the
  board bases and enables are the ones `TG68K.vhd` gives `z3_ddr3_decode`, and `rtg_ena` is its `z3ram_ena`.
- Not checked: Vivado, the Micron model (xsim), the board; the board decode is compared with the bench's own arithmetic, not with the VHDL.
- 2026-12-29, Vivado 2023.2, out of context, 8.73 ns (`tools/vivado/ooc_maggie/mem.tcl`): 459 LUTs (120 RAM), 533 FF, +1.36 ns. Accepted.
