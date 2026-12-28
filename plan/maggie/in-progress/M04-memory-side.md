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
