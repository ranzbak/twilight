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
