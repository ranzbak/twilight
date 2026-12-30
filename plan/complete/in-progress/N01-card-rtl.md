# N01 Network card: the FPGA part

`rtl/net/a2065.v` (and small files beside it) after `net-contract.md`, sections 1, 2 and the UART of 3; plain Verilog-2005.
Hooks: `minimig_autoconfig.v` and its ROM, `gary.v` (select, as `sel_toccata`), `minimig.v` (data bus, INT2), `cfide.vhd` or beside it (window with address bit 20 = 0, `irq_src(5)`),
`minimig_virtual_top.v`, the OpenAARS top (`uart1_rxd` is there, unused), the switch `NET_A2065` through `tools/vivado/build_ap040.tcl` and `image_080.sh`, default 0.
The card RAM is true dual port, 16 bit, byte enables on the Amiga side, one clock if possible; 8 block RAMs, not LUTs (ask for it by name).
Budget: 300 LUTs, 10 block RAMs.  Bench `sim/net_card/run.sh`: registers from both sides, every race the contract names, UART at 114 k and 2 M with 2 % clock error both ways,
FIFO full, autoconfig with and without the card, planted errors.  Watch the read timing of the window (`cfide.vhd`, comment at `ext_wstb`).
