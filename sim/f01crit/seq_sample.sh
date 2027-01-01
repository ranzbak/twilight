#!/usr/bin/env bash
cd "$(dirname "$0")"; B=$HOME/.cache/f01crit/sample; mkdir -p $B; (cd ../scl_seq; sed '/^one() {/,$d' run.sh > build/prep.sh; INSLOT=1 bash -c '. build/prep.sh' run.sh)
sed -n '/^module scl_seq /,/^endmodule/p' ../../rtl/openaars/adv7511/pal_to_hd_upsample.sv > $B/new.sv
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style --top-module tb --Mdir $B/obj seq_sample.sv ../scl_seq/build/old.sv $B/new.sv > $B/vl.log 2>&1 || tail $B/vl.log
nice -n 19 $B/obj/Vtb | grep -v '^-'
