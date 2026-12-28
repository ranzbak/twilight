# M07 In the design

## Goal
`localparam MAGGIE = 0` in `rtl/soc/minimig_virtual_top.v`, as `BLIT2`; the registers in the fast decode of `rtl/soc/TG68K.vhd`; posted writes in
`rtl/soc/ap68080_minimig.sv`; M05's signals; build scripts.

## Acceptance
MAGGIE = 0: the netlist's function and the LUTs as before. MAGGIE = 1: Kickstart boots in simulation; one image fits and meets timing; the netlist check of the
CPU passes; Ink, Mesh, Gravity and Masagin run as before.
