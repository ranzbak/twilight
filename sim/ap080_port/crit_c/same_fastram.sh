#!/bin/bash
# same_fastram.sh <commit before DDR3_LINEW (21487cc4^)>: ddr3_fastram with LINEW = 0 is that commit's, register by register (yosys), for POST and LINE64 1 and 0; the same with a planted difference must fail
cd "$(dirname "$0")" || exit 1; mkdir -p build/same; R=$(cd ../../.. && pwd); git -C "$R" show "${1:-21487cc4^}:rtl/ddr3/ddr3_fastram.v" > build/same/old.v; cp "$R/rtl/ddr3/ddr3_fastram.v" build/same/new.v; cd build/same || exit 1
python3 -I - <<'P' || exit 1
t = open('old.v').read(); i = t.index('output wire           wr_took,')
t = t[:i] + "input wire lw_req, input wire lw_v, output wire lw_room, output wire lw_on,\n  " + t[i:]; j = t.index('\n);', i)
open('oldp.v', 'w').write(t[:j + 3] + "\nassign lw_room = 1'b0, lw_on = 1'b0;\n" + t[j + 3:])
n = open('new.v').read(); a = "writebuffer_req && !writebuffer_ack && !lw_on;"; assert n.count(a) == 1
open('bad.v', 'w').write(n.replace(a, "writebuffer_req && !writebuffer_ack && !(lw_on || (LINEW == 0 && lw_v && wc_v));"))
P
for p in "1 1" "0 0"; do for g in new bad; do read -r a b <<< "$p"; C="-chparam SYNC 1 -chparam L2 0 -chparam POST $a -chparam LINE64 $b"
yosys -q -p "read_verilog -sv -defer oldp.v; hierarchy -top ddr3_fastram $C; proc; opt_clean; memory_map; rename ddr3_fastram gold; design -stash g
read_verilog -sv -defer $g.v; hierarchy -top ddr3_fastram $C -chparam LINEW 0; proc; opt_clean; memory_map; rename ddr3_fastram gate; design -stash h
design -copy-from g -as gold gold; design -copy-from h -as gate gate; opt -full gold; opt -full gate; splitnets -ports gold gate
equiv_make -inames gold gate eq; hierarchy -top eq; flatten; opt -full; equiv_struct; equiv_simple -undef; equiv_induct -undef; tee -o $g.txt equiv_status" > $g.log 2>&1
echo "POST=$a LINE64=$b $g: $(grep -o "Found [0-9]* \$equiv\|[0-9]* are proven and [0-9]* are unproven" $g.txt | paste -sd' ')"; done; done
