# M01 The rules of a span, as a software model with test vectors

## Goal
One program that computes, bit by bit, what a job does, and writes the vectors for M02, M03 and M06.

## Reads
`STUDY.md` S1; `maggie_softspan.c`, `maggie_internal.h`, `maggie_draw.c`, `maggie_drawspans.c` of MaggieLibrary 0.5.3.

## To make
`tools/maggie/model.c` (or .py if fast enough) with all modes the unit will have: point and bilinear, depth test and no depth write,
16 and 32 bit target, copy, add, multiply, wrap and clamp, mip choice, light and light colour, continued jobs, texels that are see-through.
`doc/maggie.md`: the rule of every mode in words and formulas, each marked official, from the library, or our guess.

## Tests first
A comparison with the library's own C span function, compiled on the PC outside this repository after reading it, on at least 100,000
random spans in the point-sampled modes. A planted error in each mode must be found.

## Acceptance
0 different pixels in the modes the library's model has. Vectors are made by one command and are not committed if over 200 KB.

## Plan (2026-12-29)
A library in C with a register interface (`mag_write()`), so that the benches of M02, M03 and M06 can link it; the same file prints vectors. The
comparison includes the library's two C files from outside the repository (`SoftPixels()`, and `DeCompressDXT1()`, which makes the texels it reads).

## Result (2026-12-29)
- `tools/maggie/model.c`, `model.h`; the rules with their origin: `doc/maggie.md`.
- `tools/maggie/ref_test.sh <library> 1000000`: 1,000,000 spans, 25,140,802 pixels, **0 different** in target, depth and end values: depth
  off / on / no write, 16 and 32 bit, wrap and clamp, all mip levels, single and continued jobs (`<` 20 s without the mutants).
- 19 planted errors, one or more in every compared rule, all found within 20,000 spans.
- Not compared, because the library's function has none of it: bilinear, add, multiply, second-order steps. They are guesses (`doc/maggie.md`).
- Vectors: `gcc -O2 -DMODEL_MAIN tools/maggie/model.c`, 40 batches = 280 KB, not committed.
