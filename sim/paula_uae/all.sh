#!/usr/bin/env bash
# all.sh <vAmigaTS> [folder]...   every program of the folders, eight at a time through $SLOT (a command that waits for a turn); what is there already is left
set -uo pipefail
cd "$(dirname "$0")"; T=$1; shift
S=${SET:-chips}
for d; do find "$T/$d" -name '*.adf' | sort; done | while read -r a; do
	n=$(basename "$a" .adf); [ -s "build/$S/$n.ppm" ] && { [ -s "build/uae/$n.ppm" ] || [ "${ONLY:-}" = chips ]; } && continue
	r=${a%.adf}.retrosh; o=; grep -qs A500_OCS "$r" && o=1; s=800; [[ $a == */Drive/* ]] && s=100
	echo "OCS=$o SPEED=$s ./run.sh '$a'"
done | while mapfile -t -n 8 c && [ ${#c[@]} -gt 0 ]; do printf '%s\n' "${c[@]}" | ${SLOT:-} bash; done
