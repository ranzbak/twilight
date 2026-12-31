#!/usr/bin/env bash
# kick.sh: Kickstart 3.1 on the whole machine with the old and with the new rtl/minimig (vm_lib/oldrtl: git archive of the base); on the simulation VM only.
# The bus sums (+bus=1) of the two must be equal but where an alarm says why.  Logs in build/.
set -uo pipefail
cd "$(dirname "$0")"; H=$PWD; R=$(cd ../.. && pwd); T=/root/g07kick; mkdir -p build $T
mk() { rm -rf "$T/$1"; mkdir -p "$T/$1"; (cd "$R" && tar c --exclude=build --exclude=oldrtl rtl sim/kick sim/g07_ab sim/ap080_port vm_lib vm_rom tools amiga_sw/HonigFlag fpga/openaars 2>/dev/null) | tar x -C "$T/$1"; }
for m in new old alarm0; do mk $m; done
for m in old; do rm -rf $T/$m/rtl/minimig; cp -r "$R/vm_lib/oldrtl/rtl/minimig" $T/$m/rtl/; done
# the comparison itself: an alarm of 0 after a reset (as in WinUAE and vAmiga); Kickstart's vertical blank server on the 68080 writes the clock to 0 in some
# frames, so that alarm then comes under the running OS, and the sums must differ.  (An alarm one count late is not seen: the boot has no alarm at all.)
sed -i "s/8'b1111_1111;/8'd0;/" $T/alarm0/rtl/minimig/cia_timerd.v; cmp -s $T/alarm0/rtl/minimig/cia_timerd.v $T/new/rtl/minimig/cia_timerd.v && { echo "no change"; exit 1; }
leg() { # machine tag args
	local m=$1 t=$2; shift 2
	(cd $T/$m/sim/kick && EXTRA=../g07_ab/kicktap.sv JOBS=4 bash run.sh AP080=1 TAG=$t +bus=1 "$@") > "$H/build/kick_${m}_$t.log" 2>&1
	echo "$m $t: $(grep '^KICK' "$H/build/kick_${m}_$t.log")"
}
for m in new old alarm0; do leg $m boot +stop=9 +w_ms=6000 +ide=0 & done
wait
