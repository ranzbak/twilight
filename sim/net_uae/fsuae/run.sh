#!/bin/bash
# The real driver in FS-UAE, first with UAE's card, then with ours (make.sh, nettest.sh before it).  No window appears (openaars/run.py).
#   DRIVER=<a2065.device> ./run.sh [uae|lance ...]        traces: build/trace-uae.txt, build/trace-lance.txt
cd "$(dirname "$0")"; here=$PWD
FSUAE=${FSUAE:-$HOME/work/fsuae-net}; DRIVER=${DRIVER:-$HOME/.cache/a2065-driver/a2065.device}; bad=0
for card in ${@:-uae lance}; do
	echo "== $card"
	A2065_CARD=$card A2065_TRACE=$here/build/trace-$card.txt "$FSUAE/openaars/run.py" -s "${SECONDS_MAX:-180}" ${PICTURES:+-p "$PICTURES"} -c 'network_card = a2065' \
		"$here/build/nettest $DRIVER ${COUNT:-200}" | tee "build/out-$card.txt"
	grep -q 'RESULT ok' "build/out-$card.txt" || bad=1
	grep -m5 FAULT "build/trace-$card.txt" && bad=1
done
exit $bad
