#!/usr/bin/env bash
# honig.sh [plain|blitf|blitfteeth|coh|teeth|cohteeth|eaga|eagateeth|earegs|earegsteeth|copper|copperteeth|cophonig|cophonigteeth|cophcrit|pip|pipteeth|map|mapteeth]...: the span unit in the whole machine (honig.c, README.md).  JOBS_T legs at a time (default 4); ONLY=<pattern>: the legs whose name has it.
# coh legs need a core with EXT_WRITER: CORE080=<folder> in the environment, or lib/AP68080.
# eaga legs: the CPU's cache and a picture for the screen unit (eaga.c); earegs legs: that unit's registers, pointer and resets (earegs.c); a core with EXT_SCREEN.  map legs: honig.c and eaga.c, a core with EXT_MAP.  Logs: build/kick/mg_*.log.
# KICK=<run.sh arguments> in the environment: for every leg, also of natty.sh.  The image: KICK="POST=1 COH=1 ECOH=1 CMAP=1 NATTY=1"
set -uo pipefail
cd "$(dirname "$0")"
L=../../build/kick; mkdir -p "$L"; rm -f "$L"/mg_*.res
free() { while (( $(jobs -rp | wc -l) >= ${JOBS_T:-4} )); do wait -n; done; }
leg() { # <tag> <PASS, or the pattern of the FAIL> <run.sh arguments>
	local t=$1 must=$2 got; shift 2; [[ $t =~ ${ONLY:-} ]] || return 0
	JOBS=2 ./run.sh AP080=1 DDR3=1 TAG="mg_$t" +fast=3 +slow=3 +turbo=3 +beat=100000 "$@" ${KICK:-} > "$L/mg_$t.txt" 2>&1
	got=$(grep "^KICK" "$L/mg_$t.log" || tail -n 1 "$L/mg_$t.txt")
	if [ "$must" = PASS ]; then [[ $got == "KICK PASS"* ]] && r=ok || r=BAD
	else [[ $got =~ KICK\ FAIL.*($must) ]] && r=ok || r="BAD (not: $must)"; fi
	# +unsafe silences the core's own check: the steps 41 and 4b lose 128 lines each, one more is a fault
	[ $t != cophcritm ] || grep -q "^dcache: 256 lines" "$L/mg_$t.log" || r="BAD (not 256 lines dropped)"
	echo "$r $t: ${got%; first milestone*} $(grep -o '([0-9.]* ms of Amiga time)' "$L/mg_$t.log")" | tee "$L/mg_$t.res"
}
for a in "${@:-plain}"; do case $a in
plain) leg plain PASS HONIG=1 ROM=honig & free ;;
teeth)
	leg x_busy  "test 03"  HONIG=1 ROM=honig FAULT=mgbusy & free
	leg x_resp  "test|no instruction|time" HONIG=1 ROM=honig FAULT=mgresp +w_total=100 & free
	# FAULT=mgfence survives here (README.md): sim/honig/port finds it
	leg x_push  "test (0[45]|1)"  HONIG=1 ROM=honig_coh & free ;;          # no push, and the cache knows nothing
blitf) leg blitf PASS HONIG=1 ROM=blitf +param=1 +dstall=60 & free ;;
blitfteeth)                        # (KICK with POST=1)
	leg x_bltlong "the RTG blitter waits"  HONIG=1 ROM=blitf +param=1 +dstall=60 FAULT=bltlong & free        # for a pause in the CPU's stores
	leg x_bltnone "goes before"  HONIG=1 ROM=blitf +param=1 +dstall=60 FAULT=bltnone & free ;;      # not for the combine buffer
coh) leg coh PASS HONIG=1 COH=1 ROM=honig_coh & free ;;
cohteeth)
	leg x_stb   "test (05|1)"  HONIG=1 COH=1 ROM=honig_coh FAULT=mgstb & free
	leg x_close "two clocks running"  HONIG=1 COH=1 ROM=honig_coh FAULT=mgclose & free ;;       # a strobe while the write waits
eaga) leg eaga PASS HONIG=1 COH=1 ECOH=1 ROM=eaga & free ;;
eagateeth)
	leg x_scroff  "test 11"  HONIG=1 COH=1 ECOH=1 ROM=eaga FAULT=scroff & free         # no store names a picture
	leg x_scrany  "test 10"  HONIG=1 COH=1 ECOH=1 ROM=eaga FAULT=scrany & free         # any value does
	leg x_scrlow  "test 15"  HONIG=1 COH=1 ECOH=1 ROM=eaga FAULT=scrlow & free         # the address never counts
	leg x_scrhold "test 12"  HONIG=1 COH=1 ECOH=1 ROM=eaga FAULT=scrhold & free        # write-through ends 1.2 ms after the name
	leg x_eclose  "two clocks running"  HONIG=1 COH=1 ECOH=1 ROM=eaga FAULT=mgclose & free ;;     # the strobe's rule is watched here too
map)
	leg map  PASS HONIG=1 COH=1 ECOH=1 CMAP=1 ROM=eaga & free
	leg mapc PASS HONIG=1 COH=1 ECOH=1 CMAP=1 ROM=honig_coh & free ;;
mapteeth)
	leg x_mapoff "test 19"  HONIG=1 COH=1 ECOH=1 CMAP=1 ROM=eaga FAULT=mapoff & free        # every store goes through
	leg x_allow  "test 1[1-8]"  HONIG=1 COH=1 ECOH=1 CMAP=1 ROM=eaga FAULT=allow & free     # a length that is not known, a picture of the Copper's
	leg x_mark   "test 1|simulation stopped"  HONIG=1 COH=1 ECOH=1 CMAP=1 ROM=eaga FAULT=mark & free ;;        # no block is ever marked (the core itself says so and stops)
earegs) leg earegs PASS HONIG=1 COH=1 ECOH=1 ROM=earegs & free ;;
earegsteeth)                                                                         # a wire each in minimig_virtual_top.v
	w() { leg x_$1 "test $2" HONIG=1 COH=1 ECOH=1 ROM=earegs FAULT=$1 & free; }
	w eboards 21; w ecard 62; w efmt 10; w eline 30; w etear 30; w eapp 44; w edoors 41; w eprst 60; w erst 60; w edbr 50
	w enpwe 46; w enpwin 47; w enpa 47; w ehalf 47; w enpend 46 ;;
copper) leg copper PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=copper & free
	for c in 8 0; do leg copper_chip$c PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=copper +chip=$c +fmode=0 & free; done ;;      # ECS and OCS
copperteeth)
	c() { leg x_$1 "$2" HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=copper FAULT=$1 & free; }
	c cfar "not alone"; c cbits "test 41"; c clong "test 2"; c ctap "test 10"; c cbus "no register is named"; c cpal "test 10"
	# (cbit4: the colours land in COLOR00, and the bench takes some for a command, a reset)
	c cpl "test 50"; c cbit4 "test 51|no instruction"; c crest "not alone|test 51"; c cmirror "test 53"; c cnext "test 53"; c cread "test 53"
	c pxhit "test 38"; c pxa "test 38"
	leg x_cecs "test 60" HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=copper FAULT=cecs +chip=8 +fmode=0 & free ;;
pip) leg pip PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=pip & free
	leg pip_chip8 PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=pip +chip=8 +fmode=0 & free ;;      # ECS
pipteeth)
	p() { leg x_$1 "$2" HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=pip FAULT=$1 ${NOWATCH:++nowatch} & free; }
	# (the bench looks at each word of the CPU's and is mostly the first to see it; NOWATCH=1 leaves the finding to pip.c)
	t() { if [ -n "${NOWATCH:-}" ]; then p $1 "test $2"; else p $1 "is at register .$3"; fi; }
	[ -n "${NOWATCH:-}" ] || t fkey - 1e0      # (registers that nothing shows: only the watch can find it)
	t fnone 81 1d0; t fgate 80 1fe; t fwide 82 1fe; t fpal 82 18c; t fwr 82 17c; t fpage 82 1fe; t fscr 81 1d0
	p kfpage "test 81" ;;      # (no watch sees it)
cophonig)
	leg cophonig  PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=cophonig & free
	leg cophonigm PASS HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophonig & free ;;
cophcrit)
	leg cophcrit  PASS HONIG=1 COH=1 ECOH=1 NATTY=1 ROM=cophcrit & free
	leg cophcritm PASS HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophcrit & free ;;
cophonigteeth)
	h() { leg x_$1 "test $2" HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophonig FAULT=$1 & free; }
	h hxstb 2; h hxall 31; h hxname 30; h hxend 2      # (a word in the same clock as the CPU's: sim/honig w1, by chance never here)
	for f in "hxhit has lost the word" "hxa not the word" "hxtwice class 3"; do leg x_${f%% *} "${f#* }" HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophonig FAULT=${f%% *} & free; done      # (the count of the words in tb_kick.sv finds them)
	leg x_hxdrop "has lost the word" HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophcrit FAULT=hxdrop +param=35 & free      # (in cophonig no word waits)
	leg x_dropped "test 4b|simulation stopped" HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophcrit FAULT=dropped +param=35 & free      # (the core says so itself and stops)
	leg x_hxstay "test 4a" HONIG=1 COH=1 ECOH=1 CMAP=1 NATTY=1 ROM=cophcrit FAULT=hxstay +param=35 & free ;;
*) echo "honig.sh: $a?"; exit 2 ;;
esac; done
wait
! grep -q "^BAD" "$L"/mg_*.res || {      # (not cat | grep -q: with pipefail a BAD could get lost)
  echo "=== HONIG FAILED"; exit 1; }
echo "=== HONIG OK"
