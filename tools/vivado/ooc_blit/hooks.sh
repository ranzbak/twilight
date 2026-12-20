#!/bin/bash
# OOC size of rtg_blit2 per hook (findings/rtg-review/hw-hooks.md): each
# configuration through run.tcl, 4 at a time; build/<name>/summary.txt,
# build/hooks.txt the table.  Needs Vivado 2023.2 (the cloud VM).
cd "$(dirname "$0")"
mkdir -p build
V=${VIVADO:-/opt/Xilinx/Vivado/2023.2/bin/vivado}
declare -A C=(
  [base]="FASTREG=0 TMPL=0 PATT=0 P2C=0 LINE=0"
  [fast]="FASTREG=1 TMPL=0 PATT=0 P2C=0 LINE=0"
  [tmpl]="FASTREG=1 TMPL=1 PATT=0 P2C=0 LINE=0"
  [patt]="FASTREG=1 TMPL=0 PATT=1 P2C=0 LINE=0"
  [p2c]="FASTREG=1 TMPL=0 PATT=0 P2C=1 LINE=0"
  [line]="FASTREG=1 TMPL=0 PATT=0 P2C=0 LINE=1"
  [all]="FASTREG=1 TMPL=1 PATT=1 P2C=1 LINE=1"
  [no_tmpl]="FASTREG=1 TMPL=0 PATT=1 P2C=1 LINE=1"
  [no_patt]="FASTREG=1 TMPL=1 PATT=0 P2C=1 LINE=1"
  [no_p2c]="FASTREG=1 TMPL=1 PATT=1 P2C=0 LINE=1"
  [no_line]="FASTREG=1 TMPL=1 PATT=1 P2C=1 LINE=0"
)
N=${*:-base fast tmpl patt p2c line all no_tmpl no_patt no_p2c no_line}
for n in $N; do
  while [ $(jobs -r | wc -l) -ge ${PAR:-4} ]; do sleep 5; done
  ( cd build && mkdir -p $n && cd $n && $V -mode batch -nojournal -log vivado.log -source ../../run.tcl -tclargs . new ${C[$n]} > /dev/null 2>&1 ) &
done
wait
for n in $N; do echo "$n: $(cat build/$n/summary.txt 2>/dev/null || echo FAILED)"; done | tee build/hooks.txt
