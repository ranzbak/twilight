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
