#!/usr/bin/env bash
# chips.sh [name]   chips.so, or <name>.so with FAULT='<file of rtl/minimig without .v> <sed command>' planted in a copy; in build/
set -euo pipefail
cd "$(dirname "$0")"; R=$(cd ../.. && pwd); n=${1:-chips}; rm -rf "build/$n"; mkdir -p "build/$n"
X=()
if [ -n "${FAULT:-}" ]; then
	f=${FAULT%% *}; sed -E "${FAULT#* }" "$R/rtl/minimig/$f.v" > "build/$n/$f.v"; X=("$PWD/build/$n/$f.v")
	! cmp -s "build/$n/$f.v" "$R/rtl/minimig/$f.v" || { echo "chips.sh: FAULT changed nothing"; exit 1; }
fi
# Verilator refuses hpos[0] set in another way than hpos[8:1]: the same counter with the two parts named apart
[ -e "build/$n/agnus_beamcounter.v" ] || cp "$R/rtl/minimig/agnus_beamcounter.v" "build/$n/"
sed -i -E 's/output\s+reg\s+\[8:0\] hpos/output [8:0] hpos/; s/hpos\[8:1\] <=/hposr <=/; s/^\s*always @\(cck\)\s*$/reg [8:1] hposr; assign hpos = {hposr, cck};/; /hpos\[0\] = cck/d' "build/$n/agnus_beamcounter.v"
[[ "${X[*]:-}" == *agnus_beamcounter.v* ]] || X+=("$PWD/build/$n/agnus_beamcounter.v")
verilator --cc --build -j 3 -O3 --x-assign 0 --x-initial 0 --no-timing -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-STMTDLY -Wno-TIMESCALEMOD -Werror-IMPLICIT -Werror-PINMISSING \
	--top-module chips --Mdir "build/$n/obj" +define+MINIMIG_PS2_MOUSE -CFLAGS "-fPIC -O3" -I"$R/rtl/soc" -I"$R/fpga/openaars" -y "$R/rtl/minimig" -y "$R/rtl/fifo" +libext+.v+.sv \
	"${X[@]}" chips.sv > "build/$n/log" 2>&1 || { grep -A4 "%Error" "build/$n/log" | head -40; exit 1; }
I=$(verilator --getenv VERILATOR_ROOT)/include
g++ -shared -fPIC -O2 -fvisibility=hidden -Wl,-Bsymbolic -Ibuild/"$n"/obj -I"$I" -I"$I/vltstd" -o "build/$n.so" chips.cpp "$I/verilated.cpp" "$I/verilated_threads.cpp" "build/$n"/obj/Vchips__ALL.a -lpthread
echo "build/$n.so"
