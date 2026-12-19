#!/usr/bin/env bash
# RTG video memory bench (rtg_vram_tb.v): the scan-out and a CPU writing the
# framebuffer through the real sdram_ctrl, before and after the R4 bank stripe.
#
#   ./run.sh                 STRIPE 0 (before) and the built stripe, 720p16, one frame each
#   ./run.sh 8 12 +rd        these stripe bits, extra plusargs (see rtg_vram_tb.v)
#
# The stripe bit of the build is RTG_STRIPE in rtl/soc/minimig_virtual_top.v.
# VideoStream_sim.v is VideoStream.vhd in Verilog, checked against its
# ghdl --synth netlist (GHDL 4.1) by vs_equiv_tb.v first.  Needs ghdl,
# iverilog/vvp.  Runs at nice 19, at most two vvp at once.
set -e
cd "$(dirname "$0")"
mkdir -p build
R=../../rtl
ghdl -a --std=08 --workdir=build $R/rtg/VideoStream.vhd
ghdl --synth --std=08 --workdir=build --out=verilog VideoStream > build/VideoStream.v
# The model's RAS_clk (a 1 ps toggle) times the internal precharge of writes
# with auto-precharge; at 100 ps steps the bench runs some 50 times faster and
# that precharge starts at most 0.1 ns late (the clock period is 8.8 ns).
sed 's/^\( *always RAS_clk = \)#0.5 /\1#100 /' ../../lib/models/AS4C16M16SA.v > build/AS4C16M16SA_fast.v
grep -q "RAS_clk = #100 " build/AS4C16M16SA_fast.v
# VideoStream_sim.v against the ghdl netlist of the real VideoStream.vhd
iverilog -g2012 -o build/vs_equiv vs_equiv_tb.v VideoStream_sim.v build/VideoStream.v
nice -n 19 vvp -n build/vs_equiv | grep "^VS_EQUIV" | tee /dev/stderr | grep -q PASS
BUILT=$(sed -n 's/^localparam RTG_STRIPE *= *\([0-9]*\).*/\1/p' $R/soc/minimig_virtual_top.v)
BITS=""
while [ $# -gt 0 ] && [[ $1 =~ ^[0-9]+$ ]]; do BITS="$BITS $1"; shift; done
BITS=${BITS:-"0 ${BUILT:-0}"}
for b in $BITS; do
  iverilog -g2012 -gspecify -DSOC_SIM -Dsg7 -DFAST -DSTRIPE=$b -o build/tb_$b -s rtg_vram_tb \
    rtg_vram_tb.v VideoStream_sim.v build/AS4C16M16SA_fast.v \
    $R/sdram/sdram_ctrl.v $R/sdram/cpu_enable_cadence.v $R/sdram/cpu_cache_new.v \
    $R/sdram/dpram_inf_256x32.v $R/sdram/dpram_inf_be_1024x32.v $R/sdram/dpram_inf_generic.v
done
echo $BITS | tr ' ' '\n' | xargs -P 2 -I{} sh -c "nice -n 19 vvp -n build/tb_{} $* > build/stripe_{}.log 2>&1"
rc=0
for b in $BITS; do
  grep -h "^RTG_VRAM\|^FAIL\|ERROR" build/stripe_$b.log | head -20
  grep -q "^RTG_VRAM TB: PASS" build/stripe_$b.log || rc=1
  ! grep -q "ERROR" build/stripe_$b.log || rc=1    # the SDRAM model's timing checks
done
exit $rc
