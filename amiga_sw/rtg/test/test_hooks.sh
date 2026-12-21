#!/usr/bin/env bash
# minimig.card 0.6's engine hooks (BlitTemplate, BlitPattern, BlitPlanar2Chunky,
# DrawLine) under vamos (amitools, python3.10), no board: hooks_test.asm logs
# the register writes, test_hooks.py replays them on a model of the engine and
# compares the pixels with Picasso96's, and checks 0.8's deferred cache push
# (its order against the starts, status reads and Picasso96's routine, and
# the lines it pushes) from the same log (see test_hooks.py).
#
#   INC_ASM=<NDK include_i> ./test_hooks.sh
set -u
cd "$(dirname "$0")"
INC_ASM=${INC_ASM:-$HOME/NDK_3.9/Include/include_i/}
TMP=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] || rm -rf "$TMP"' EXIT
python3 test_hooks.py gen "$TMP" ../minimig.card.asm || { echo "test_hooks: FAIL (gen)"; exit 1; }
vasmm68k_mot -quiet -nowarn=1012 -m68040 -Fhunkexe -kick1hunks -nosym -no-opt -DCARDTEST=1 \
  -I "$TMP" -I .. -I "$INC_ASM" -o "$TMP/hooks_test" hooks_test.asm \
  || { echo "test_hooks: FAIL (assembly)"; exit 1; }
(cd "$TMP" && timeout 600 python3.10 -c "from amitools.tools.vamos import main; import sys; sys.argv=['vamos','-m','8192','-C','68040','hooks_test']; sys.exit(main())" >out 2>&1) \
  || { echo "test_hooks: FAIL (vamos)"; tail -20 "$TMP/out"; exit 1; }
python3 test_hooks.py check "$TMP"
