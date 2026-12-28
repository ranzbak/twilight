# M02 Pixel pipeline: texel, light, depth, blend

## Goal
`rtl/maggie/maggie_tex.v` (texture cache of 16-byte lines, DXT1 decode, mip address) and `maggie_pix.v` (filter, light, depth, blend, line
buffers for depth and target), one pixel a clock when nothing misses. Parameters `BILINEAR`, `BLEND`, `MIP`, default 1.

## Needs
M01 (rules and vectors).

## Tests first
`sim/maggie/pix`: Verilator against M01's vectors, with random waits on every port. Mutants: depth compare turned round, one line buffer flush
left out, a see-through texel drawn, a wrong rounding.

## Acceptance
All vectors equal. `tools/vivado/ooc_maggie/run.tcl` in the style of `tools/vivado/ooc_blit/run.tcl`, 8.73 ns, with and without `BILINEAR`; the
main session runs it. Complete: 2,500 LUTs or less and +0.5 ns.

## If the gate fails
Once more pipelined; then `BILINEAR` = 0; then stop and tell the owner.
