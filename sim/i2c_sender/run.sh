#!/bin/bash
# The start-up table on the I2C bus, byte by byte, against expect_*.txt (recorded from the sender with
# the full i2c_master that rtl/openaars/adv7511/i2c_sender.vhd replaced).  Needs ghdl and iverilog.
set -e
cd "$(dirname "$0")"; mkdir -p build
ghdl --synth --std=08 --workdir=build --out=verilog ../../rtl/openaars/adv7511/i2c_sender.vhd -e i2c_sender > build/dut.v 2> build/ghdl.log
iverilog -g2012 -o build/tb i2c_sender_tb.v build/dut.v
rc=0
for leg in plain:plain stretch:plain busy:plain late:plain cut:cut; do
  l=${leg%:*}
  vvp -n build/tb +$l > build/$l.txt 2> build/$l.log
  if grep -v finish build/$l.txt | cmp -s - expect_${leg#*:}.txt; then echo "PASS $l: $(<build/$l.log)"; else echo "FAIL $l: $(<build/$l.log)"; rc=1; fi
done
exit $rc
