# DDR3 - QMTech XC7A100T core board, 256 MB MT41K128M16 (x16, 2 Gbit), all bank 16.
#
# Pin locations are a mechanical conversion of the vendor file
#   QMTECH_XC7A75T-100T-200T_Core_Board/Software_XC7A100T/DDR3.ucf
# (identical to the pin list in that board's MIG example, mig.prj), with one
# change: the IOSTANDARD is SSTL15 / DIFF_SSTL15, not the vendor's SSTL135.
# Bank 16 VCCO on this board is 1.5 V, so 1.35 V signalling is not what the
# bank can drive; the vendor file mis-states the rail.
#
# There are 47 DDR3 pins, not 48: the module strap CS# low on the PCB, so the
# controller's ddr3_cs_n has no package pin.  Both the vendor UCF and the
# vendor MIG project omit it as well.
#
# rtl/ddr3/ddr3_dfi_phy.v (vendored, lib/core_ddr3_controller) hard-codes
# IOSTANDARD("SSTL135") / ("DIFF_SSTL135") in its 19 OBUF / OBUFDS / IOBUFDS
# instances.  An IOSTANDARD set here overrides the instance parameter, so the
# RTL is left untouched; synthesis/implementation emits a mismatch warning and
# the routed checkpoint must be checked to confirm this file won
# (report_property [get_ports {ddr3_dq[0]}] -> IOSTANDARD SSTL15).
#
# SLEW FAST and IN_TERM UNTUNED_SPLIT_50 follow the upstream reference design
# (core_ddr3_controller examples/arty_a7/arty_revb.xdc) and the vendor MIG
# output: the split-50 input termination is on DQ and both halves of DQS only.

# Row / column address A[13:0]
set_property -dict {PACKAGE_PIN E17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[0]}]
set_property -dict {PACKAGE_PIN G17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[1]}]
set_property -dict {PACKAGE_PIN F17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[2]}]
set_property -dict {PACKAGE_PIN C17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[3]}]
set_property -dict {PACKAGE_PIN G16  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[4]}]
set_property -dict {PACKAGE_PIN D16  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[5]}]
set_property -dict {PACKAGE_PIN H16  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[6]}]
set_property -dict {PACKAGE_PIN E16  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[7]}]
set_property -dict {PACKAGE_PIN H14  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[8]}]
set_property -dict {PACKAGE_PIN F15  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[9]}]
set_property -dict {PACKAGE_PIN F20  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[10]}]
set_property -dict {PACKAGE_PIN H15  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[11]}]
set_property -dict {PACKAGE_PIN C18  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[12]}]
set_property -dict {PACKAGE_PIN G15  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_addr[13]}]

# Bank address BA[2:0]
set_property -dict {PACKAGE_PIN B17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_ba[0]}]
set_property -dict {PACKAGE_PIN D18  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_ba[1]}]
set_property -dict {PACKAGE_PIN A17  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_ba[2]}]

# RAS#
set_property -dict {PACKAGE_PIN A19  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_ras_n]

# CAS#
set_property -dict {PACKAGE_PIN B19  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_cas_n]

# WE#
set_property -dict {PACKAGE_PIN A18  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_we_n]

# CKE (clock enable)
set_property -dict {PACKAGE_PIN E18  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_cke]

# ODT (on-die termination)
set_property -dict {PACKAGE_PIN G19  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_odt]

# RESET#
set_property -dict {PACKAGE_PIN H17  IOSTANDARD SSTL15      SLEW FAST} [get_ports ddr3_reset_n]

# CK differential clock, P
set_property -dict {PACKAGE_PIN F18  IOSTANDARD DIFF_SSTL15 SLEW FAST} [get_ports ddr3_ck_p]

# CK differential clock, N
set_property -dict {PACKAGE_PIN F19  IOSTANDARD DIFF_SSTL15 SLEW FAST} [get_ports ddr3_ck_n]

# DM, one data mask per byte lane
set_property -dict {PACKAGE_PIN A22  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_dm[0]}]
set_property -dict {PACKAGE_PIN C22  IOSTANDARD SSTL15      SLEW FAST} [get_ports {ddr3_dm[1]}]

# DQ data bus
set_property -dict {PACKAGE_PIN D21  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[0]}]
set_property -dict {PACKAGE_PIN C21  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[1]}]
set_property -dict {PACKAGE_PIN B22  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[2]}]
set_property -dict {PACKAGE_PIN B21  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[3]}]
set_property -dict {PACKAGE_PIN D19  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[4]}]
set_property -dict {PACKAGE_PIN E20  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[5]}]
set_property -dict {PACKAGE_PIN C19  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[6]}]
set_property -dict {PACKAGE_PIN D20  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[7]}]
set_property -dict {PACKAGE_PIN C23  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[8]}]
set_property -dict {PACKAGE_PIN D23  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[9]}]
set_property -dict {PACKAGE_PIN B24  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[10]}]
set_property -dict {PACKAGE_PIN B25  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[11]}]
set_property -dict {PACKAGE_PIN C24  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[12]}]
set_property -dict {PACKAGE_PIN C26  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[13]}]
set_property -dict {PACKAGE_PIN A25  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[14]}]
set_property -dict {PACKAGE_PIN B26  IOSTANDARD SSTL15      SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dq[15]}]

# DQS differential strobe, P, one per byte lane
set_property -dict {PACKAGE_PIN B20  IOSTANDARD DIFF_SSTL15 SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dqs_p[0]}]
set_property -dict {PACKAGE_PIN A23  IOSTANDARD DIFF_SSTL15 SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dqs_p[1]}]

# DQS differential strobe, N, one per byte lane
set_property -dict {PACKAGE_PIN A20  IOSTANDARD DIFF_SSTL15 SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dqs_n[0]}]
set_property -dict {PACKAGE_PIN A24  IOSTANDARD DIFF_SSTL15 SLEW FAST IN_TERM UNTUNED_SPLIT_50} [get_ports {ddr3_dqs_n[1]}]

# SSTL15 inputs need a reference of VCCO/2.  Bank 16 has no external VREF pin
# routed on this board, so the bank's internal reference generator supplies it.
# (The vendor MIG project sets <InternalVref>1</InternalVref> for the same reason.)
set_property INTERNAL_VREF 0.75 [get_iobanks 16]

#-----------------------------------------------------------------------------
# Island clocks
#-----------------------------------------------------------------------------
# rtl/ddr3/ddr3_pll.v, PLLE2_BASE.  With DDR3_CLK114 = 1 (the default,
# findings/ddr3/step1-clk114.md) its reference is clk_114 (clocks.xdc), the
# Minimig MMCM's CLKOUT0 through its BUFG, CLKFBOUT_MULT 12 -> VCO 1361.25 MHz:
#   CLKOUT0 /12 = 113.4375 MHz  clk_ddr       controller + PHY fabric clock, DDR3 CK
#   CLKOUT1 /3  = 453.75 MHz    clk_ddr4x     OSERDES/ISERDES bit clock
#   CLKOUT2 /7  = 194.46 MHz    clk_ddr_ref   IDELAYCTRL reference
#   CLKOUT3 /3  = 453.75 MHz    clk_ddr4x_90  as clk_ddr4x at 90 deg, DQS strobe
# (DDR3_CLK114 = 0: reference clk_50, 100 / 400 / 200 / 400@90 MHz, and
# ddr3_clk100.xdc must be read after this file.)
# These are renames of the clocks Vivado derives from the PLL attributes; the
# ratios and the phase come from the primitive, not from this file.
set ddr3_pll ddr3_island/u_pll/u_plle2
create_generated_clock -name clk_ddr      [get_pins $ddr3_pll/CLKOUT0]
create_generated_clock -name clk_ddr4x    [get_pins $ddr3_pll/CLKOUT1]
create_generated_clock -name clk_ddr_ref  [get_pins $ddr3_pll/CLKOUT2]
create_generated_clock -name clk_ddr4x_90 [get_pins $ddr3_pll/CLKOUT3]

# All four are derived from clk_114, so Vivado times every path between them
# and the Minimig clocks as synchronous, and that is the point: the fast RAM
# port (rtl/ddr3/ddr3_fastram.v SYNC = 1) is registered on both sides and
# needs no exception.  clk_ddr and clk_114 have the same period; their skew is
# the cascaded PLL's static phase error plus the two BUFG trees, all of which
# the timer includes.  NO clock group and NO max-delay here: anything that
# masked a clk_114 <-> clk_ddr path would hide a real setup/hold failure.
# clk_ddr4x / clk_ddr4x_90 / clk_ddr_ref reach only the PHY's SERDES, IOB
# flops and IDELAYCTRL, as before.

#-----------------------------------------------------------------------------
# T at the pads
#-----------------------------------------------------------------------------
# The output enable of the 18 DQ and DQS pads passes the OSERDESE2 without a
# clock (DATA_RATE_TQ = BUF), so nothing else bounds its way from the flip-flops
# (ddr3_dfi_phy.v dqs_out_en_n_q, one per pad).  The strobe's first edge is
# 2.75 ns after the first word, and where the next one would be T must have
# switched it off.  The strobe's own way, CLK -> OQ -> pad, is 1.85 ns in the
# slow corner, so 4.45 ns here = 2.6 ns later.  Switching off is the slow
# direction; on is 0.7 to 0.85 ns faster, so at most 1.9 ns later.  The
# shortest way seen is 4.0 ns.  No lower bound: T may switch on 1 ns before
# the data, and off with its end; a flip-flop, the SERDES and the pad take
# 0.8 ns longer than that by themselves.
# The build's ddr3_te.rpt has the figures of every pad.
set_max_delay -datapath_only 4.450 \
    -from [get_cells -hier -filter { NAME =~ "*ddr3_island/u_phy/dqs_out_en_n_q_reg*"}] \
    -to   [get_ports {ddr3_dq[*] ddr3_dqs_p[*] ddr3_dqs_n[*]}]

#-----------------------------------------------------------------------------
# The island reset
#-----------------------------------------------------------------------------
# --- board reset, dll_28 -> clk_ddr -------------------------------------------
# gen_reset (myReset, clocked by clk_28 = dll_28) drives reset_n, which reaches
# the island only as ddr3_top's arst_w = ~reset_n | ~pll_locked, the
# ASYNCHRONOUS preset of its own four-stage reset synchroniser rst_sync_q.  That
# is an asynchronous assert with a synchronous, clk_ddr-synchronised release,
# which is precisely the structure a recovery/removal check must not be applied
# to: the assert edge is intentionally unrelated to clk_ddr, and the release
# is re-timed by rst_sync_q itself.  So this one is a genuine false path rather
# than a bounded one.
set_false_path -from [get_clocks dll_28] \
    -to [get_cells -hier -filter { NAME =~ "*ddr3_island/rst_sync_q_reg*"}]

#-----------------------------------------------------------------------------
# Reviewed CDC waiver: the island reset, dll_28 -> clk_ddr
#-----------------------------------------------------------------------------
# CDC-10 on myReset/nresetLoc_reg -> ddr3_island/rst_sync_q[0]/PRE: the
# "combinational logic before a synchronizer" is ddr3_top.v's
# arst_w = ~reset_n | ~pll_locked, the two-input OR that every reset
# synchroniser with two asynchronous sources has to have.  Both inputs are
# static levels that change once at power-up, seconds apart, so the OR cannot
# glitch; and a glitch would only assert a reset that is released
# synchronously by the four-stage chain anyway.  The false path above removes the
# recovery/removal check for the same reason.
create_waiver -type CDC -id {CDC-10} \
    -from [get_pins -of_objects [get_cells -hier -filter { \
              NAME =~ "*myReset/nresetLoc_reg"}] -filter {REF_PIN_NAME == C}] \
    -to   [get_pins -of_objects [get_cells -hier -filter { \
              NAME =~ "*ddr3_island/rst_sync_q_reg*"}] -filter {REF_PIN_NAME == PRE}] \
    -description {ddr3_top.v reset synchroniser: arst_w = ~reset_n | ~pll_locked is the mandatory OR of two asynchronous, static reset sources; the release is re-timed by the four-stage rst_sync_q chain on clk_ddr.}
