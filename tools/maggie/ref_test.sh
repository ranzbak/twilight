#!/usr/bin/env bash
# The model against the library's own span function, then the same with an error planted in each rule of the model.
#   ref_test.sh <MaggieLibrary-0.5.3 directory> [spans]
# Builds outside this repository, in ~/.cache/maggie-ref; compiles maggie_softspan.c and maggie_dxt1.c of the library and nothing else of it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); lib=$(cd "$1" && pwd); n=${2:-200000}
out=~/.cache/maggie-ref; mkdir -p "$out"/{proto,exec,graphics}
cat > "$out/exec/types.h" <<'H'
#pragma once
#include <stdint.h>
#include <stddef.h>
typedef uint32_t ULONG; typedef int32_t LONG; typedef uint16_t UWORD; typedef int16_t WORD; typedef uint8_t UBYTE; typedef void *APTR;
struct Library { int x; }; struct SignalSemaphore { int x; }; struct ExecBase; struct GfxBase;
H
: > "$out/proto/exec.h"; : > "$out/exec/semaphores.h"; : > "$out/graphics/gfxbase.h"
RULE=-DMAG_LIBRARY_DEPTH    # the one rule where the unit differs on purpose: equal depth passes (doc/maggie.md); all others are compared as they are
build() { # model.c, program: the 68000 register names of the parameters are dropped
  gcc -std=gnu11 -O2 -w $RULE -DSOFT_C_ONLY '-D__asm(x)=' -I"$out" -I"$lib" -I"$lib/include" -I"$here" "$here/ref_test.c" "$1" -lm -o "$2"
}
build "$here/model.c" "$out/ref"
"$out/ref" "$n"
bad=0
mut() { # name, sed expression
  sed -E "$2" "$here/model.c" > "$out/mut.c"
  cmp -s "$here/model.c" "$out/mut.c" && { echo "MUTANT $1: the expression changes nothing"; bad=1; return; }
  build "$out/mut.c" "$out/mut"
  if "$out/mut" 20000 > "$out/mut.log"; then echo "MUTANT $1: NOT FOUND"; bad=1; else echo "mutant $1: found ($(head -1 "$out/mut.log" | cut -c1-60))"; fi
}
RULE="" mut "depth: equal passes (the unit's rule)" 's/^(#define DEPTH_PASSES.*)$/\1 /'
mut "no depth write ignored"          's/draw \&\& !\(m->mode \& MAG_NOZWRITE\)/draw/'
mut "depth written without the test"  's/if \(draw \&\& \(m->mode \& MAG_ZTEST\)\)/if (draw)/'
mut "see-through texel drawn"         's/return c0 > c1 \|\| i != 3/return 1/'
mut "equal colours: four colours"     's/return c0 > c1/return c0 >= c1/'
mut "colour 2 is two thirds"          's/\{8, 0, 5, 3\}/{8, 0, 6, 2}/'
mut "middle colour"                   's/\{8, 0, 4, 4\}/{8, 0, 5, 4}/'
mut "light without + 1"               's/c \* \(light \+ 1\)/c * light/'
mut "light colour without + 1"        's/\& 255\) \+ 1\) >> 8/\& 255)) >> 8/'
mut "light taken rounded"             's/m->run\.light >> 8/(m->run.light + 128) >> 8/'
mut "565 rounded up"                  's/mag_put\(m, a, \(rgb >> 8/rgb |= 0x070307, mag_put(m, a, (rgb >> 8/; s/rgb >> 8 \& 0xf800\) \|/rgb + 0x10000 >> 8 \& 0xf800) |/'
mut "clamp: below 0 wraps"            's/clamp \&\& \(int32_t\)c < 0/0/'
mut "clamp: above 1 wraps"            's/clamp \&\& c >> 24/0/'
mut "mip: a level too sharp"          's/int l = 24;/int l = 25;/'
mut "mip: smaller step counts"        's/\| \(\(int32_t\)dv < 0/\& ((int32_t)dv < 0/'
mut "mip: a run of its own level"     's/^    if \(first\) \{/    m->run.size = mag_level(du, dv, m->size \& 15, m->size \& MAG_MIPMAP); if (first) {/'
mut "mip: offset of the level"        's/o \+= 1u << \(2 \* top - 1\)/o += 1u << (2 * top - 2)/'
mut "continued job starts again"      's/int first = .*/int first = 1;/'
mut "depth pointer not carried on"    's/m->run\.zdst \+= 2/m->run.zdst += 2 * !(m->len \& MAG_CONTINUE)/'
exit $bad
