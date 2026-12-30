# M07 In the design

## Goal
`localparam HONIG = 0` in `rtl/soc/minimig_virtual_top.v`, as `BLIT2`; the registers in the fast decode of `rtl/soc/TG68K.vhd`; posted writes in
`rtl/soc/ap68080_minimig.sv`; M05's signals; build scripts.

## Acceptance
HONIG = 0: the netlist's function and the LUTs as before. HONIG = 1: Kickstart boots in simulation; one image fits and meets timing; the netlist check of the
CPU passes; Ink, Mesh, Gravity and Masagin run as before.

## Busy in $DFF002 (2026-12-29)
An assembler program for Maggie that Paul gave us waits with `btst #6,$DFF002`: the blitter's busy bit, bit 14 of DMACONR, also stands for the unit. So a CPU read of
`$DFF002` gets the unit's `busy` ORed into bit 14, **in the CPU wrapper's read path, not in Agnus** (Agnus stays as it is until its tests exist). Same signal as bit 0 of
`$DFF264`: a waiting job, and with M09 a queued one, counts. Test: start a job, read `$DFF002` in the next instruction, it must say busy.

## The mirrors of the chipset (2026-12-29)
Agnus looks at address bits 8 to 1 only, and has no read/write line: today `$DFF250` to `$DFF28F` are mirrors of `$DFF050` to `$DFF08F` (blitter pointers), and a **read** of
`$DFF3FC` is a write of `$FFFF` to FMODE (`rtl/minimig/gary.v:117`). So with the unit in, no access to `$DFF250`-`$DFF28F`, `$DFF3EA` and `$DFF3FC` may reach the chipset,
reads too. Tests: FMODE and BLTxPT keep their values.

## Progress (2026-12-29)
- `4f0a9c37`: the unit behind `HONIG` (default 0; `HONIG=1` with `AP080=1` for `tools/vivado/build_ap040.tcl`). `honig_port` in `rtl/soc/TG68K.vhd` answers the registers
  at clk_114; the write that starts a job waits for `wr_idle` of `ddr3_fastram`.
- `7a81498d`: `HONIG_COH=1` as well: the unit's writes go to the core's data cache (`EXT_WRITER`, core `f02a905` or later). A define, as an older core has no such ports.
- `sim/honig/port` and `sim/ap080_port` (legs honig*): the port against the real `honig_regs`, 12 planted errors, all found.
- `sim/kick/honig.sh`: the whole machine and the real DDR3 scheduler, the 9 cases of `flag.c` in the card and in Fast RAM; without `HONIG_COH` the CPU has to push its cache
  around a job, with it not. A job that does not wait for the CPU's last write is found by `sim/honig/port` only.
- Kickstart 3.1, `DDR3=1 +fast=3 +turbo=3`: first disk access at 776.79 ms with `HONIG=0`, 776.63 ms with 1.
- With `HONIG_COH=1` the memory test of `sim/kick` passes too: without and with interrupts, and the resets with Turbo off and on.

| What the CPU pays | clk_114 clocks |
|---|---|
| a register write that starts nothing, in a loop | 9 |
| a job of 1 pixel: address, start | 26 |
| a run of 16 pixels that goes on: dV, light, start | 30 |
| a job with all 17 registers written | 159 |

512 x 256 pixels, 32 bit, no RTG screen, million pixels a second: copy 47, bilinear 46, bilinear and depth 32, multiply 35, add 35, bilinear multiply 34; the same in Fast RAM.

Not done: posted register writes (they would take the 9 down), an RTG screen on beside the unit in this bench, the LUT and netlist checks (Vivado).

## Images (2026-12-29, XC7A100T-2)

| Image | Switches | LUTs | Slices | WNS (ns) | CPU netlist against the source | Board |
|---|---|---:|---:|---:|---|---|
| m1a | `HONIG=1` | 48,961 | 96.3 % | 0.000 | equal: 181 programs, 24 random seeds | boots; HonigFlag ran |
| m2c | and `HONIG_COH=1` | 49,322 | 97.0 % | +0.029 | equal: 181 programs, 24 random seeds | boots 07:07; HonigFlag: all tests ok |
| m3a | and `FPU_BANK=2` | 49,534 | 92.8 % | +0.002 | equal in all four memory modes | boots; samples and Gravity run on it |
| m4b | m3a, new Toccata, core `e79716e` | 49,479 | 97.2 % | +0.020 | equal in all four memory modes | not loaded |
| m6a | m4b, buffers in block RAM, Paula FIFO flags in registers, DDR3 read data on the falling edge (`8575dcfe`) | 48,479 | 93.3 % | +0.005 | equal in all four memory modes | not loaded yet |

m1a and m2c: one mode of the memory port only (`+wait=rand`) at first. Other placements missed the timing: m1b -0.075, m2a -0.008, m3c, m4c -0.095; never load those. Ink, Mesh, Gravity and Masagin have not been run on these images yet.
