# S02 EAGA: pixel path

What, test and gate: `plan/complete/eaga.md` section 7, row S02.

## Plan

`rtl/eaga/`, used by `minimig_virtual_top.v` with `EAGA = 1` in place of `rtg_linegen` + `rtg_fetch_ddr3` + `rtg_fifo`; with 0 those stay, unchanged.

| File | Does |
|---|---|
| `eaga_regs.v` | the driver's registers, as in `rtg_linegen`; S05 adds Apollo's |
| `eaga_rows.v` | address of each row, 28 bits; the driver's stride or a signed modulo; the split |
| `eaga_fetch.v` | reads 16-byte lines ahead, writes them whole into the FIFO, marks in the parity bits: where a row starts, where it ends. The second reader (Natty) with one tag bit |
| `eaga_unpack.v` | FIFO 512 x 36 (the same half block RAM), byte shifter, colour |
| `eaga_yuv.v` | YUV to RGB, its five constants |
| `eaga_pixel.v` | all of it, with the Amiga address to DDR3 address translation |

Why it is small although it does more: a DDR3 line comes at most every fourth clock and four 32-bit words take four clocks, so the old response FIFO (24 LUT RAM cells, 96 LUTs) is one register;
the FIFO's room is counted in lines; the row marks travel with the data, so the reader has no row counter.
The colour pipe moves only with the pixels and is filled in the blank, so YUV may take five steps without the raster knowing.

Tests: `sim/eaga` (`same`: old and new path side by side, cut out of the top; `pixel`: every format against a model; `decode`: against `TG68K.vhd`'s decode; `mutants`; `size.sh`),
`sim/rtg_ddr3` and `sim/honig/mem` with `EAGA=1` (real controller, blitter, Honig, CPU).

## Progress

- 12-30: RTL written; `same`, `pixel`, `decode` pass; size: see `sim/eaga/size.sh`; `sim/rtg_ddr3` takes `EAGA=1` and `SIM=vl`.

## Result
