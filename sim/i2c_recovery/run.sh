#!/bin/bash
# The OSD firmware's I2C master (rtl/host/i2c_master_mmio.sv) with the firmware's sequences.  Needs Verilator.
#   ./run.sh [fwseq|recovery|vol]   default: all three; each must say ALL TESTS PASSED
cd "$(dirname "$0")"; mkdir -p build; rc=0
for t in ${1:-fwseq recovery vol}; do
  verilator --binary --timing -j 2 --build-jobs 2 -Wno-fatal -Wno-lint -Wno-style --top-module tb_i2c_$t --Mdir build/$t tb_i2c_$t.sv ${MMIO:-../../rtl/host/i2c_master_mmio.sv} > build/$t.log 2>&1 &&
    timeout 120 build/$t/Vtb_i2c_$t > build/$t.txt 2>&1
  r=$(grep "TESTS PASSED\|TEST FAILED\|FAIL" build/$t.txt | tail -1); echo "$t: ${r:-FAIL, see sim/i2c_recovery/build/$t.log}"; [[ $r == ALL* ]] || rc=1
done
exit $rc
