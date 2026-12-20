# DDR3 island, DDR3_CLK114 = 0 ONLY: the old 100 MHz island off clk_50,
# asynchronous to clk_114, reached through rtl/ddr3/ddr3_cdc.v.
#
# Not in any build script: the default (DDR3_CLK114 = 1) has no clock domain
# crossing and must NOT read this file (the cells below would not exist, and
# set_max_delay with an empty -from is a hard error).  To go back to the old
# island: set the minimig_openaars_top generic DDR3_CLK114=0 and add this file
# to the XC7A100T fileset AFTER ddr3.xdc (it uses ddr3.xdc's clock names).
# Moved here unchanged from ddr3.xdc (2026-12, findings/ddr3/step1-clk114.md);
# only the clock names follow ddr3.xdc: clk_ddr100 -> clk_ddr, clk_ddr400 ->
# clk_ddr4x, clk_ddr200 -> clk_ddr_ref, clk_ddr400_90 -> clk_ddr4x_90.

# The island shares only the 50 MHz reference with the Minimig clock tree, and
# only two things actually cross between the two: the asynchronous board reset,
# and the Zorro-III fast RAM handshake of rtl/ddr3/ddr3_cdc.v.  Both are
# constrained explicitly below.
#
# clk_ddr4x / clk_ddr4x_90 / clk_ddr_ref are in the asynchronous group because
# they have NO fabric crossings whatsoever: 400 MHz and 400 MHz@90 exist only
# inside ddr3_dfi_phy, where they are the OSERDESE2/ISERDESE2 bit clocks and
# clock nothing but those primitives and their IOB flops, and 200 MHz drives
# only the PHY's IDELAYCTRL (REFCLK_FREQUENCY 200).  No register in the Minimig
# clock tree can be reached from them, so grouping them away costs nothing.
#
# clk_ddr is deliberately NOT in the group any more.  It is the one island
# clock with fabric crossings, and set_clock_groups outranks set_max_delay
# (UG903 "Constraints precedence"), so while it was in the group every single
# clk_114 <-> clk_ddr path was simply UNCONSTRAINED: the bus bounds below
# used to be reported by report_exceptions as "Totally overridden path by CG"
# and neither the placer nor the router ever saw them.  The island's own BIST
# passes over the full 256 MB, so the memory and the PHY are sound; the CDC is
# the one piece of the fast-RAM path that neither the simulation nor static
# timing was covering.  With clk_ddr out of the group, every path in and out
# of it is timed and each is given the exception it actually needs, below.
#
# What that leaves timed and unexcepted: clk_ddr against clk_ddr4x /
# clk_ddr4x_90 / clk_ddr_ref (PLL siblings, timed before this change too --
# clocks inside a single -group stay mutually timed -- and the PHY's
# CLK/CLKDIV relationships depend on it), and clk_ddr against clk_50, its
# own PLL reference, which clocks no fabric register in this design.
set_clock_groups -asynchronous \
  -group {clk_ddr4x clk_ddr_ref clk_ddr4x_90} \
  -group {clk_114 dll_28 clk_sd_114 clk_148 clk_50}

#-----------------------------------------------------------------------------
# Zorro-III fast RAM clock domain crossing
#-----------------------------------------------------------------------------
# rtl/ddr3/ddr3_cdc.v, instantiated as `g_cdc.cdc` inside rtl/ddr3/ddr3_fastram.v
# (itself instantiated as g_ddr3_fastram.ddr3_fastram_i inside
# minimig_virtual_top).  The module header states the invariant these
# constraints depend on: the payload registers on each side are only written
# while the two toggles agree, i.e. while the far side is idle, so they are
# stable for the whole round trip through both two-flop synchronisers.  Only
# the toggles are synchronised; the buses are quasi-static.
#
# Every cell name below was read out of the synthesised netlist of this exact
# build (get_cells -hier on the post-synthesis design), not guessed.  The two
# synchroniser first stages carry ASYNC_REG = "TRUE" in the RTL, so opt_design
# neither merges them into the second stage nor pulls them into an SRL; the
# -to lists nevertheless match BOTH stages of each synchroniser, so that the
# exception still has a valid endpoint and still covers the real crossing even
# if a future tool version does absorb a stage.
#
# All patterns end in a bare `*` rather than `[*]`: -filter =~ is a Tcl
# `string match`, in which [...] is a character class, so "..._reg[*]" would
# match "..._reg" followed by one literal asterisk and find nothing.
#
# NO CONTROL FLOW HERE.  Vivado's XDC reader rejects `if` / `foreach` -- and it
# does so in IMPLEMENTATION as well as synthesis ("CRITICAL WARNING:
# [Designutils 20-1307] Command 'if' is not supported in the xdc constraint
# file"), silently dropping the guarded constraint.  So these are unconditional.
#
# Consequence for the fallback build (minimig_openaars_top.v HAVEDDR3 = 0):
# the cells below do not exist, and set_max_delay with an empty -from is a hard
# ERROR ([Vivado 12-4739] "No valid object(s) found"), not a warning.  Synthesis
# is unaffected -- implementation-specific constraints are deferred, not
# evaluated -- so the fallback SYNTHESISES fine; a fallback IMPLEMENTATION must
# disable this file, e.g.
#   set_property is_enabled false [get_files .../ddr3.xdc]
# or comment out the exceptions below.
#
# Check every rule here with
#   report_exceptions            (all of them must be listed, none of them may
#                                 say "Totally overridden path by CG")
#   report_exceptions -ignored   (none of them may say "Non-existent path")
# tools/vivado/build_ila.tcl writes both reports.

# --- 1. request payload, clk_114 -> clk_ddr -------------------------------
# req_rd_r / req_wr_r / req_adr_r / req_wd_r are written only in the cycle the
# source flips req_tgl, and not touched again until the response comes back.
# The destination cannot look at them until req_tgl has crossed its own two-flop
# synchroniser, so they have been stable for at least two clk_ddr edges by
# then and edge-to-edge timing is meaningless.  What DOES matter is that the
# 177 bits arrive within one destination period of each other, otherwise the
# island would latch a half-old address or a torn write payload -- exactly the
# kind of corruption the Amiga is showing.  -datapath_only drops the clock
# skew/uncertainty term and keeps the pure combinational bound, and 10.000 ns
# is one clk_ddr period.
set_max_delay -datapath_only 10.000 -to [get_clocks clk_ddr] -from [get_cells -hier -filter { \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_rd_r_reg"   || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_wr_r_reg*"  || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_adr_r_reg*" || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_wd_r_reg*"}]

# --- 2. response payload, clk_ddr -> clk_114 ------------------------------
# rdata_r is written on the same clk_ddr edge that flips ack_tgl, and the
# source cannot see that flip for two clk_ddr plus two clk_114 edges, so the
# same argument applies in the other direction.  8.815 ns is one clk_114 period
# (113.4375 MHz).
set_max_delay -datapath_only 8.815 -to [get_clocks clk_114] -from [get_cells -hier -filter { \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/rdata_r_reg*"}]

# --- 3. the two toggle synchronisers ----------------------------------------
# These are the only bits that genuinely cross asynchronously, and they are the
# reason the buses may be treated as quasi-static.  Each is a single bit into an
# ASYNC_REG two-flop chain, so the correct constraint is not "don't care" but
# "bounded": the first stage may go metastable, and the budget for it to settle
# is whatever is left of the destination period after the wire delay.  Bounding
# the wire at one destination period and letting the placer keep the two stages
# in one slice is what makes the MTBF argument hold.
set_max_delay -datapath_only 10.000 \
    -from [get_cells -hier -filter { NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_tgl_reg"}] \
    -to   [get_cells -hier -filter { NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_sync_reg*"}]
set_max_delay -datapath_only 8.815 \
    -from [get_cells -hier -filter { NAME =~ "*ddr3_fastram_i/g_cdc.cdc/ack_tgl_reg"}] \
    -to   [get_cells -hier -filter { NAME =~ "*ddr3_fastram_i/g_cdc.cdc/ack_sync_reg*"}]

# --- 4. init_done, clk_ddr -> clk_114 -------------------------------------
# ddr3_core's init_done_o (clk_ddr) is sampled by ddr3_fastram's own
# ASYNC_REG two-flop init_sync, which then releases the cache reset through a
# 256-cycle settling counter (ddr_ready).  It is a level that goes high once
# after calibration and never changes again, so a metastable first stage costs
# at most one extra clk_114 cycle of reset; the crossing only needs bounding,
# not timing.  Same rule as 3, in the clk_ddr -> clk_114 direction, one
# clk_114 period.  This crossing was invisible while clk_ddr sat in the
# asynchronous group.
set_max_delay -datapath_only 8.815 -from [get_clocks clk_ddr] \
    -to [get_cells -hier -filter { NAME =~ "*ddr3_fastram_i/init_sync_reg*"}]

#-----------------------------------------------------------------------------
# Reviewed CDC waivers
#-----------------------------------------------------------------------------
# report_cdc is a STRUCTURAL check: it looks for a two-flop chain with nothing
# in front of it and calls everything else unsafe.  It cannot see a handshake.
# The two structures below are safe for reasons that live in the protocol, not
# in the netlist, so they are recorded as reviewed waivers rather than left as
# noise that hides the next real finding.  Both were read off the routed
# checkpoint of this build (report_cdc -details), and the endpoint lists are
# derived, not hard-coded, so they follow the placer.
#
# Check with
#   report_cdc                (no Critical row for clk_114 <-> clk_ddr)
#   report_cdc -show_waiver   (the waived rows, with these descriptions)
#   report_waivers

# --- W1. the request payload bus, clk_114 -> clk_ddr ----------------------
# 273 endpoints inside ddr3_core: CDC-1 ("1-bit unknown CDC circuitry", the
# address bits that reach clock-enable pins of the sequencer's registers),
# CDC-13 ("1-bit CDC path on a non-FD primitive", the 128 write-data bits that
# reach the write FIFO's distributed RAM) and CDC-10 ("combinational logic
# before a synchronizer", the address bits into u_seq/addr_q which happens to
# be two flops deep).  None of them is a synchroniser and none of them needs to
# be: the far side only looks at this bus while req_valid is high, which
# happens at least two clk_ddr edges after the source flipped req_tgl and
# stopped writing the bus (rule 3 above, and the CDC INVARIANT in
# rtl/ddr3/ddr3_cdc.v).  The skew across the 177 bits is what matters and rule
# 1 bounds it at one destination period.
set ddr3_cdc_payload_src [get_pins -of_objects [get_cells -hier -filter { \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_rd_r_reg"   || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_wr_r_reg*"  || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_adr_r_reg*" || \
    NAME =~ "*ddr3_fastram_i/g_cdc.cdc/req_wd_r_reg*"}] -filter {REF_PIN_NAME == C}]
set ddr3_cdc_core_dst [get_pins -of_objects [get_cells -hier -filter { \
    NAME =~ "ddr3_island/u_core/*"}] -filter {DIRECTION == IN}]
create_waiver -type CDC -id {CDC-1} \
    -from $ddr3_cdc_payload_src -to $ddr3_cdc_core_dst \
    -description {ddr3_cdc.v toggle handshake: the request payload is written only while the far side is idle and is read only while req_valid is high, at least two clk_ddr edges later; skew is bounded by set_max_delay -datapath_only 10.000 in ddr3.xdc rule 1.}
create_waiver -type CDC -id {CDC-10} \
    -from $ddr3_cdc_payload_src -to $ddr3_cdc_core_dst \
    -description {ddr3_cdc.v toggle handshake: ddr3_core/u_seq/addr_q is not a synchroniser, it is the sequencer's address register loaded from a bus that is stable for the whole request; see rule 1 and the CDC INVARIANT in rtl/ddr3/ddr3_cdc.v.}
create_waiver -type CDC -id {CDC-13} \
    -from $ddr3_cdc_payload_src -to $ddr3_cdc_core_dst \
    -description {ddr3_cdc.v toggle handshake: the 128 write-data bits land in ddr3_dfi_seq's write FIFO (distributed RAM), pushed on the cycle the core accepts the request, by which time the bus has been stable for several clk_ddr periods.}

