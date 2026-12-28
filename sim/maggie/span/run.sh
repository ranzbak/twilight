#!/bin/bash
# maggie_regs + maggie_span against the model.
#   run.sh [jobs] [seeds]      random work and M01's vector file, 20 seconds
#   run.sh mut                 the planted errors of mutants.txt, all of which must be found; JOBS_PAR=<n> at a time (2), 100 seconds
set -e
cd "$(dirname "$0")"
R=../../..; B=$R/build/maggie_span; mkdir -p $B
gcc -O2 -c $R/tools/maggie/model.c -o $B/model.o
gcc -O2 -DMODEL_MAIN $R/tools/maggie/model.c -o $B/model
build() {   # directory, regs, span
    verilator --cc --exe --x-initial unique --build -j 1 -O3 -CFLAGS ${OPT:--O1} -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-BLKSEQ --top-module tb_top --Mdir "$1" -o tb \
        "$PWD/tb_top.v" "$2" "$3" "$PWD/$R/rtl/maggie/maggie_lod.v" "$PWD/tb.cpp" "$(realpath $B/model.o)" > "$1.log" 2>&1 || { tail -30 "$1.log"; return 9; }
}
if [ "$1" != mut ]; then
    build $B/obj $PWD/$R/rtl/maggie/maggie_regs.v $PWD/$R/rtl/maggie/maggie_span.v
    for s in $(seq 1 "${2:-4}"); do $B/obj/tb rnd "${1:-20000}" "$s"; done
    for s in 1 2; do $B/model 200 $s > $B/vectors.txt; $B/obj/tb file $B/vectors.txt; done
    exit 0
fi

# planted errors: name | file | sed
mutant() {
    IFS='|' read -r name file expr <<< "$1"
    local D; D=$B/mut$(cksum <<< "$1" | cut -d' ' -f1); mkdir -p "$D"
    cp $R/rtl/maggie/maggie_regs.v $R/rtl/maggie/maggie_span.v "$D"
    sed -i "$expr" "$D/maggie_$file.v"
    if cmp -s "$D/maggie_$file.v" $R/rtl/maggie/maggie_$file.v; then echo "NOT PLANTED: $name"; return 1; fi
    OPT=-O0 build "$D/obj" "$PWD/$D/maggie_regs.v" "$PWD/$D/maggie_span.v" || { echo "DOES NOT BUILD: $name"; return 1; }
    if timeout 60 "$D/obj/tb" rnd 2000 1 > "$D/log" 2>&1; then echo "MISSED: $name"; return 1; fi
    echo "found: $name -- $(grep FAIL "$D/log" | head -1)"
}
export -f mutant build; export R B
grep . mutants.txt | tr '\n' '\0' | xargs -0 -n 1 -P "${JOBS_PAR:-2}" bash -c 'mutant "$1"' _ && echo "all $(grep -c . mutants.txt) planted errors found"
