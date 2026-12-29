#!/usr/bin/env bash
# For the VM: this bench and sim/ap080_port side by side, logs in build/
cd "$(dirname "$0")/../../.."; mkdir -p build
JOBS=2 bash sim/honig/port/run.sh > build/port.log 2>&1 &
JOBS=2 LEGS=${LEGS:-all} bash sim/ap080_port/run.sh > build/ap080_port.log 2>&1 &
wait; tail -n 30 build/port.log build/ap080_port.log
mkdir -p build/logs; cp sim/ap080_port/build/*.log sim/honig/port/build/*.log build/logs/
sim/ap080_port/build/obj_mg/tb +prog=sim/ap080_port/build/t_honig.hex +honig +turbo=1 +aga=1 +trace > build/logs/trace.log 2>&1
