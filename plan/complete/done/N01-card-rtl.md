# N01 Network card: the FPGA part

`rtl/net/a2065.v` (and small files beside it) after `net-contract.md`, sections 1, 2 and the UART of 3; plain Verilog-2005.
Hooks: `minimig_autoconfig.v` and its ROM, `gary.v` (select, as `sel_toccata`), `minimig.v` (data bus, INT2), `cfide.vhd` or beside it (window with address bit 20 = 0, `irq_src(5)`),
`minimig_virtual_top.v`, the OpenAARS top (`uart1_rxd` is there, unused), the switch `NET_A2065` through `tools/vivado/build_ap040.tcl` and `image_080.sh`, default 0.
The card RAM is true dual port, 16 bit, byte enables on the Amiga side, one clock if possible; 8 block RAMs, not LUTs (ask for it by name).
Budget: 300 LUTs, 10 block RAMs.  Bench `sim/net_card/run.sh`: registers from both sides, every race the contract names, UART at 114 k and 2 M with 2 % clock error both ways,
FIFO full, autoconfig with and without the card, planted errors.  Watch the read timing of the window (`cfide.vhd`, comment at `ext_wstb`).

## Contract questions (2026-12-30: what the contract leaves open, and the reading that is built)
1. **A core without the card does not read 0 at 0xFFEF0000.**  An unchanged build cannot: `cfide.vhd` does not look at address bit 20, so the access lands on 0xFFFFFF00,
   the SD engine's receive register, and the read takes two bytes out of its FIFO.  The firmware must compare with exactly $A265, once, before any SD operation is under way,
   and must not touch another card register when the answer is different.
2. Before UCFG bit 0 is set: the receiver runs (step 33 after reset), so the HELLO comes in while the boot log goes out.  The send FIFO is held empty: bytes written then are lost.
   Setting the bit does not wait for the debug UART: let its last character leave first (100 us).
3. IRQPEND shows the conditions themselves, not masked with IRQEN; IRQEN can be read back.  RXMARK is 0 after reset; bit 1 needs at least one byte whatever RXMARK says.
4. UDATA2 read with fewer than two bytes takes nothing, value undefined.  UDATA / UDATA2 written without room: the byte that does not fit is dropped, without a count.
5. EVENT 4 is set once, at the start of an Amiga reset (also at power-up), not for as long as it lasts; the same clock clears bits 3:0.
6. A byte with a framing error is counted and dropped; a long break counts once.
7. STOP written while STOP is already 1 changes only INEA (as in UAE) and sets EVENT.STOP again.  After INIT, CSR0 keeps STOP = 1 until the firmware clears it with CSR0C.
8. The ROM entry: device number 100 of the chain is reused, the nibbles come from `a2065.v` (the serial number is the MAC address).  The old Zorro III Ethernet entry in the ROM
   is left alone and unread.  The card comes after the Toccata, so it is only offered where the Toccata is (8 MB Zorro II Fast RAM set in the OSD, 68020 or higher).
9. A UDATA2 read takes one clk_28 more than the other accesses.
10. The window is beside `cfide.vhd` (in `minimig_virtual_top.v`), which is unchanged; with the card, cfide sees neither the request nor the address of an access to it.

## Progress, 2026-12-30
- Built: `rtl/net/a2065.v`, `a2065_ram.v`, `a2065_uart.v`; hooks in `minimig_autoconfig.v`, `gary.v`, `minimig.v`, `minimig_virtual_top.v`, the OpenAARS top; `NET_A2065=1` in the environment
  of `build_ap040.tcl` (`image_080.sh` passes it on in `XENV`), default 0.
- Bench: `sim/net_card/run.sh [card|top|teeth|size]`.  `card`: the card alone, against a cycle model of the contract's order of precedence; `top`: the real `minimig_virtual_top`,
  `cfide.vhd` and autoconfig chain, with bus models for the CPU and the OSD CPU, NET_A2065 = 1 and 0; `teeth`: 33 planted faults.
- Result: all legs pass, also with clk_28 0.3 ns late; all 33 faults found.  Every combination of Amiga write (STOP, other) and firmware write (EVENT, CSR0, CSR0C) fell in the same clock more
  than 40 times, point 1 of section 6 (a second STOP in the clock that clears the first) among them.
- Size (yosys, xc7, card alone): 380 LUT cells, which it estimates at 289 logic cells after pairing; 303 flip-flops; 39 CARRY4; 9 RAMB36 + 1 RAMB18 = 9.5 block RAMs.
- NET_A2065 = 0: `minimig_autoconfig` proven equivalent to the version before (yosys `equiv_status -assert`), `sim/autoconfig` prints the same; `gary`, `minimig` and the top only by reading and the `top` leg.
- Section 6, rules 7 and 8: tested with STOP = 1 and INIT, STRT, TDMD pending, and with "INIT read, STOP, new INIT, late clear" at 52 distances.
- Not done: Vivado (timing, block RAM mapping), a real driver, the firmware against this RTL.

After the critic (2026-12-30): legs for the nine faults the bench missed; `no_rw_check` out of the card RAM; the clock crossing written down in `wizard.xdc` and `cfide.vhd`;
a pull-up on `uart1_rxd` for both v5 boards, **also in images with NET_A2065 = 0**, whose only change it is.  UDATA2 written with one place free: the first (high) byte goes in, the second is lost.
Size looked at once: a registered read mux would save about 16 logic cells of 289 and make register reads a clock older; not done.

## Seen on the way, not changed
`minimig_autoconfig.v`, `z3_base_wr`: on the real bus the select comes clocks before the write strobe, and that counts as "a read", so the flag never holds back a 48 write that follows a 44 write.
A system that writes register 44 before 48 for a Zorro III board would still configure the next Zorro II card (the Toccata) at the wrong base.  Kickstart does not seem to (the Toccata is found on the board);
`sim/autoconfig` misses it because it raises select and strobe together.
