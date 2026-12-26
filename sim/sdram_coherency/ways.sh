#!/usr/bin/env bash
# cpu_cache_new with and without its storage (WAYS=1, 0), all modes side by side.  8 jobs, on the VM:
#   tools/cloud/hzsim.sh run . . -- bash sim/sdram_coherency/ways.sh
cd "$(dirname "$0")"
N=${ROUNDS:-50}
leg() { local n=$1; shift; { env RUNTAG=$n "$@"; } > build/ways_$n.txt 2>&1; }
mkdir -p build; rm -f build/ways_*.txt
for y in 1 0; do
	leg y${y}_bg    WAYS=$y ./run.sh fast sg7 +rounds=$N &
	leg y${y}_nobg  WAYS=$y ./run.sh fast sg7 +rounds=$N +nobg &
	leg y${y}_noal  WAYS=$y MUT=noalias  ./run.sh fast sg7 +rounds=$N +nobg &
	leg y${y}_drb   WAYS=$y MUT=nodrbank ./run.sh fast sg7 +rounds=$N &
done
wait
for f in build/ways_*.txt; do echo "== $f"; cat "$f"; done
