#!/bin/bash
# Critic: faults planted in c3a419b6's file, each must be found by scl_tb.sv
cd "$(dirname "$0")"; set -f
m() { r=$(TAG=m$1 MUT="$3" J=1 FR=6 ./scl.sh $2 $2 | grep -o '^PASS\|^FAIL\|[0-9]* differences' | tr '\n' ' '); cmp -s build/scl_m$1/new.sv build/scl_x/new.sv && r="the sed changes nothing"; case $r in FAIL*) echo "found   $1 (seed $2): $r";; *) echo "MISSED  $1 (seed $2): $r";; esac; }
TAG=x J=1 FR=1 ./scl.sh 0 0 > /dev/null
m y_step 0 "s/r_hdl\[3:1\] == 3.d1/r_hdl == 4'd2/" &
m y_line 1 "s/r_hdl == 4.d1\) \? w_yb/r_hdl == 4'd2) ? w_yb/" &
m vround 2 "s/39.sd4295098368/39'sd4294967296/" & wait
m hdouble 7 "s/r_hdb2    <= w_upd && r_hk != 8.d0/r_hdb2    <= w_upd \&\& r_hk > 8'd1/" &
m tap 1 "s/&w_e0\[13:0\]/\&w_e0[13:1]/" &
m high 4 "s/r_ov0h <= r_ov0\[24:17\]/r_ov0h <= {1'b0, r_ov0[23:17]}/" & wait
