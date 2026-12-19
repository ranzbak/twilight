# CPU address -> bplpt LUTRAM: clk_114 -> dll_28 timing failure (2026-12-19)

## The failure
Scaler builds (QMTech XC7A100T, Vivado 2023.2): `openaars_virtual_top/tg68k/addr_reg[*]`
(clk_114) -> `bpd1/bplptl_reg_0_7_*/DP/I`, `bpd1/bplpth_reg_*` (dll_28) at a requirement of
8.815 ns (one clk_114 cycle). Default effort -0.132 ns; routed checkpoint
`build/dcp/scaler_s6hi_routed.dcp` -0.173 ns, 14 levels, 78% routing.

## Why it was single-cycle
cpu.xdc / cpu_r2.xdc already give the wrapper address 2 cycles into `$tg68_mem`
(`openaars_virtual_top/{sdram,minimig,g_ddr3_fastram...}/*`). Vivado names some chipset RAMs
outside that hierarchy: the bitplane pointer LUTRAMs became `bpd1/bplpt{h,l}_reg_*` and the
Gayle sector buffers `PORT0/SECBUF/mem_reg_*`, `g_port1.PORT1/SECBUF/mem_reg_*`. On the
checkpoint, addr -> dll_28 has 7496 endpoints: 7332 at 17.63 ns (worst slack +5.77), and
exactly these 164 at 8.815 ns (160 bplpt, 4 SECBUF).

## Is the path functional?
The reported data path is not. It runs addr -> reg_address (CPU register decode) -> blitter
pointer LUTRAM read select -> Agnus address_out -> gary chip select -> RAM1 data_out ->
custom_data_in -> bplpt write data. The CPU address reaches reg_address only when no DMA
engine owns the bus (agnus.v priority mux), and then dbr = 0, so gary's custom_data_in is the
CPU's write data, not ram_data_out. bplpt's write data is `dma ? newpt : data_in`: newpt
comes from the bitplane engine's own pointers, data_in is the CPU data. So the CPU address
never steers bplpt write data at a capture with the write enable up. What it does steer for
real is the register decode (write enable, LUTRAM write address `reg_address_in[4:2]`), and
every other dll_28 consumer of the address (gary/bridge decodes, CIA, Gayle, ...).

## The budget, measured
`sim/chip32/br_mon.vh` (`-DBR_MON`, real minimig_m68k_bridge, gary, sram bridge, sdram_ctrl
and the clock-enable copy; the wrapper's S_state machine transcribed): for every dll_28 edge,
clk_114 cycles since the wrapper's addr / data_write / strobes last changed. Std leg
(`+lat=12`) and Fast leg (`+fast +gate_fast +lat=12`), both PASS (4586 / 4940 checks):

| dll_28 edges                                   | addr min | data min | strobes min |
|---|---|---|---|
| every edge (a register that loads each edge)   | 4        | 4        | 4           |
| clk7_en with hwr/lwr/hwr2/lwr2 (register write)| 32       | 32       | 32          |
| clk7_en with rd (read side effects)            | 32       | 32       | 32          |
| any edge with rd/hwr/lwr up                    | 20       | 20       | 20          |

Every histogram bin is a multiple of 4: the wrapper launches addr on the clk_114 edge after
ena7WRreg, which the cadence puts at sdram ph14 -> that edge is itself a dll_28 edge (ph1 is
locked 6 clk_114 after the clk7_cnt = 0 dll_28 edge, PH_MON's "6 2 14 10"). So any dll_28
consumer has a full dll_28 period (4 clk_114, 35.26 ns), and a CPU register write such as
BPLxPT has 32 cycles, because the bridge's hwr/lwr need l_as and the dtack round first.
In the RTL (TG68K.vhd S_state) addr, data_write and the strobes are assigned only under
ena7WRreg or ena7RDreg (ph6, also a dll_28 edge), so the transcription holds for them.

## Fix
cpu_r2.xdc (the faster-core build) and cpu.xdc: the existing pair applied once more with
`-to [get_clocks dll_28]`, so it reaches every dll_28 cell whatever Vivado calls it:

    set_multicycle_path -setup -start 2 -from <wrapper addr*> -to [get_clocks dll_28]
    set_multicycle_path -hold  -start 1 -from <wrapper addr*> -to [get_clocks dll_28]

2 cycles, not the measured 4: the number the existing rule already uses, and it leaves room
for a 2-cycle move of the ena7wr cadence phase. No RTL change: the path is not functional,
and its real budget is 4 to 32 cycles.

## On the checkpoint (scaler_s6hi_routed.dcp, constraint sourced after open)
- clk_114 -> dll_28 setup WNS: -0.173 -> +0.749 (now `sdram/init_done_reg -> mycfide/shift_reg/CLR`)
- hold WHS clk_114 -> dll_28: +0.091 before and after
- addr -> dll_28: 7496 endpoints, all at 17.63 ns, worst slack +5.77; the 164 newly covered
  are bpd1/bplptl 120, bpd1/bplpth 40, PORT0 SECBUF 2, g_port1.PORT1 SECBUF 2. Nothing else
  changed: the pair only adds dll_28 destinations, all of which see addr at most once per
  dll_28 period.
- data_write -> dll_28 stays single-cycle (all pass, worst +1.63 into minimig/).

## Not done
- The real TG68K.vhd was not simulated (sim/chip32 transcribes S_state).
- A full build: must show clk_114 -> dll_28 clean and the 164 endpoints at 17.63 ns.
