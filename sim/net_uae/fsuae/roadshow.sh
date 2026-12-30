#!/bin/bash
# A real TCP/IP program, Roadshow, over a2065.device in FS-UAE: with UAE's card and with ours (make.sh before it).  No window appears.
#   ROADSHOW=<unpacked Roadshow-1.15> DRIVER=<a2065.device> ./roadshow.sh [-c uae|lance] [static|files|dhcp|restart|slow|lossy|slowlossy ...]
# Both are somebody's own copies and only go to a disk that is thrown away.  Without them the test is skipped.
# The emulated card reaches this PC's loopback and nothing else (line.cpp).  BYTES: the size of a file, 5 MB.
cd "$(dirname "$0")"; here=$PWD
exec 9>&-                                # simslot.sh's lock: an emulator that runs for minutes must not keep a slot
renice -n 19 $$ > /dev/null; taskset -cp "$(($(nproc) - 2))-$(($(nproc) - 1))" $$ > /dev/null     # instead: two cores at most, for all it starts
ROADSHOW=${ROADSHOW:-$HOME/.cache/roadshow/full/Roadshow-1.15}; DRIVER=${DRIVER:-$HOME/.cache/a2065-driver/a2065.device}; FSUAE=${FSUAE:-$HOME/work/fsuae-net}
HD=${AMIGA_HD:-$HOME/.cache/fsuae-openaars/hd}; N=${BYTES:-5242880}
for f in "$ROADSHOW/Workbench/C/wget" "$DRIVER" "$FSUAE/fs-uae" "$HD/C/SetPatch"; do [ -f "$f" ] || { echo "SKIPPED: $f is not there (ROADSHOW, DRIVER, FSUAE, AMIGA_HD)"; exit 0; }; done
cards="uae lance"; [ "$1" = -c ] && { cards=$2; shift 2; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/roadshow-XXXXXX"); trap 'kill $peer 2>/dev/null; rm -rf "$tmp"' EXIT
hd=$tmp/hd; mkdir -p "$hd" build
for d in C Classes Devs L Libs Prefs S System; do cp -a "$HD/$d" "$hd/"; done
cp "$ROADSHOW"/Workbench/C/* "$hd/C/"; cp "$ROADSHOW"/Workbench/Libs/*.library "$hd/Libs/"; cp "$ROADSHOW/Workbench/Libs/020/bsdsocket.library" "$hd/Libs/"
mkdir -p "$hd/Devs/Networks" "$hd/Devs/NetInterfaces" "$hd/S"; cp -r "$ROADSHOW/Workbench/Devs/Internet" "$hd/Devs/"; cp "$DRIVER" "$hd/Devs/Networks/a2065.device"
cp "$ROADSHOW/Workbench/Storage/NetInterfaces/A2065" "$hd/Devs/NetInterfaces/dhcp"                    # as it comes: configure=dhcp
sed 's/^configure=dhcp/address=10.0.2.15\nnetmask=255.255.255.0/' "$ROADSHOW/Workbench/Storage/NetInterfaces/A2065" > "$hd/Devs/NetInterfaces/fixed"
python3 peer.py --make 2 "$N" "$hd/up.bin"
python3 peer.py "$tmp/port" >> "$tmp/peer.log" & peer=$!
while [ ! -s "$tmp/port" ]; do sleep .1; done; url=http://10.0.2.2:$(cat "$tmp/port")
get="wget -nv -t 1 -O SYS:down.bin $url/1/$N"; put="wget -nv -t 1 -O SYS:ok.txt --post-file=SYS:up.bin $url/2/$N"; back="wget -nv -t 1 -O SYS:ok.txt --post-file=SYS:down.bin $url/1/$N"
# In the background: B1 a file down, B2 a file up; "Execute S:W1" waits until it is there.
printf '%s\n' "$get" 'Echo >SYS:done1 ok' > "$hd/S/B1"; printf '%s\n' "$put" 'Echo >SYS:done2 ok' > "$hd/S/B2"
for i in 1 2; do printf '%s\n' 'Lab again' "If EXISTS SYS:done$i" "C:Delete >NIL: SYS:done$i" 'Else' 'C:Wait 1' 'Skip again BACK' 'EndIf' > "$hd/S/W$i"; done
bg1='Run Execute S:B1'; bg2='Run Execute S:B2'                 # with <NIL: the script is not read
fixed='AddNetInterface DEVS:NetInterfaces/fixed'; end=('ShowNetStatus TCP' 'ShowNetStatus INTERFACE=fixed'); bad=0
for leg in ${@:-static files dhcp restart slow lossy slowlossy}; do
	line=0:0:1; ups=2
	case $leg in
	static) cmd=("$fixed" 'ping -c 10 10.0.2.2' 'ping -c 10 -s 1400 10.0.2.2' 'ping -c 5 -s 4000 10.0.2.2'); ups=0;;
	files) cmd=("$fixed" "$get" "$back" "$put" "$bg1" "$put" 'Execute S:W1' "$back"); ups=4;;
	dhcp) cmd=('AddNetInterface DEVS:NetInterfaces/dhcp' 'ping -c 5 10.0.2.2' "$get" "$back"); ups=1;;
	restart) off='Offline a2065.device TIMEOUT 10'; on='Online a2065.device TIMEOUT 10'
		cmd=("$fixed" "$bg1" 'Wait 2' "$off" "$on" 'Wait 1' "$off" 'Wait 2' "$on" 'Execute S:W1' "$bg2" 'Wait 2' "$off" "$on" 'Wait 1' "$off" 'Wait 2' "$on" 'Execute S:W2' "$back");;
	try) IFS=';' read -ra cmd <<< "$TRY"; ups=0;;                # TRY='AddNetInterface DEVS:NetInterfaces/fixed;ping -c 3 10.0.2.2': your own lines
	slow) line=200000:0:1; cmd=("$fixed" "$bg1" "$put" 'Execute S:W1' "$back");;
	lossy) line=0:10:1; cmd=("$fixed" "$get" "$back" "$put");;
	slowlossy) line=200000:10:1; cmd=("$fixed" "$bg1" "$put" 'Execute S:W1' "$back");;
	*) echo "no such leg: $leg"; exit 2;;
	esac
	[ $leg = dhcp ] && end[1]='ShowNetStatus INTERFACE=dhcp' || end[1]='ShowNetStatus INTERFACE=fixed'
	for card in $cards; do
		echo "== $leg, card $card"; o=build/roadshow-$leg-$card.txt; : > "$tmp/peer.log"; rm -f "$tmp/stats"
		AMIGA_HD=$hd A2065_CARD=$card A2065_LINE=$line A2065_STATS=$tmp/stats A2065_TRACE=${TRACE:+$here/build/trace-$leg-$card.txt} \
			"$FSUAE/openaars/run.py" -s "${SECONDS_MAX:-400}" ${PICTURES:+-p "$PICTURES"} -c 'network_card = a2065' "${cmd[@]}" "${end[@]}" > "$o" 2>&1; rc=$?
		{ echo '-- the far side'; cat "$tmp/peer.log"; echo '-- the card'; cat "$tmp/stats"; } >> "$o"
		sed -n '/-- the far side/,$p' "$o"; grep 'packets transmitted\|NOT FINISHED' "$o"
		# TCP repairs a damaged frame without a word, so Roadshow's own counters are asked too
		[ $rc = 0 ] && ! grep 'DAMAGED\|BROKEN\|FAULT\|, [1-9][0-9]* with ERR\|checksum errors  *= [1-9]' "$o" && [ "$(grep -c 'up: every byte right' "$o")" = $ups ] && echo ok || { echo "FAILED, see $here/$o"; bad=1; }
	done
done
exit $bad
