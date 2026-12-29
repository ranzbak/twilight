# M07 In the design

## Goal
`localparam MAGGIE = 0` in `rtl/soc/minimig_virtual_top.v`, as `BLIT2`; the registers in the fast decode of `rtl/soc/TG68K.vhd`; posted writes in
`rtl/soc/ap68080_minimig.sv`; M05's signals; build scripts.

## Acceptance
MAGGIE = 0: the netlist's function and the LUTs as before. MAGGIE = 1: Kickstart boots in simulation; one image fits and meets timing; the netlist check of the
CPU passes; Ink, Mesh, Gravity and Masagin run as before.

## Busy in $DFF002 (2026-12-29)
An assembler program for Maggie that Paul gave us waits with `btst #6,$DFF002`: the blitter's busy bit, bit 14 of DMACONR, also stands for the unit. So a CPU read of
`$DFF002` gets the unit's `busy` ORed into bit 14, **in the CPU wrapper's read path, not in Agnus** (Agnus stays as it is until its tests exist). Same signal as bit 0 of
`$DFF264`: a waiting job, and with M09 a queued one, counts. Test: start a job, read `$DFF002` in the next instruction, it must say busy.
