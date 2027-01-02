#!/usr/bin/env bash
# hzsim.sh - run simulation legs on a short-lived Hetzner Cloud VM (Paul, 2026-12-19: EUR 50 credit for tests; 2026-12-28: EUR 25 more; 2026-12-31: EUR 20 more, twice, two VMs).
# A second VM: HZSIM_DIR=~/.cache/minimig-hz2 before any of the commands below; the ledger and the budget are shared.
#
#   hzsim.sh up [--type ccx43] [--hours 3]   create the VM (one per HZSIM_DIR), install iverilog/verilator/ghdl, wait until ready
#   hzsim.sh run <worktree> <subdir> -- <cmd>
#                                         rsync <worktree> (no .git, no */build/) to the VM, run <cmd> in <subdir> under one
#                                         of SLOTS sim slots, print its output, fetch <subdir>/build back into <subdir>/build
#                                         one run per worktree at a time: a second waits (local flock, ~/.cache/minimig-hz/run-<name>.lock)
#   hzsim.sh vivado                       copy /opt/Xilinx/Vivado/2023.2 (30 GB, ~5 min) to the VM for xsim legs; they need
#                                         LD_LIBRARY_PATH=/root/lib/tinfo5 (libtinfo.so.5 shim; the X11 libs come with up)
#   hzsim.sh status                       VM, deadline, load, cost so far, budget left
#                                         (never cat the files of HZSIM_DIR: the private key is one of them)
#   hzsim.sh down                         delete server + key + firewall, verify via the API, close the ledger row
#   hzsim.sh extend <hours>               move the deadline (never past created + 8 h)
#   hzsim.sh snapshot                     save the idle VM (tools + Vivado, /root/wt emptied) as the template for later `up`s;
#                                         take it from a small type (ccx13, 80 GB disk): a snapshot only restores onto a disk
#                                         at least as big as its source's. HZSIM_FRESH=1 up ignores it.
#   hzsim.sh reap                         delete template snapshots unused for 24 h (Paul 2026-12-20; ~EUR 0.012/GB/month);
#                                         run hourly by the user timer minimig-hz-snap-reap.timer
#
# Safety: labels topor=ephemeral + expires, so the existing topor-hz-reap.timer deletes it too; a local watchdog (watch) runs
# `down` 5 min before the deadline, or 5 min before a billed hour ends while the VM is idle; firewall = ssh from here only. The API token is read from its file, never printed.
# Billing is per started hour: keep a live VM busy, `down` about 5 min before the next hour when the queue is empty.
set -euo pipefail
TOKEN_FILE=${HZ_TOKEN_FILE:-$HOME/.config/topor/hcloud-token}
D=${HZSIM_DIR:-$HOME/.cache/minimig-hz}; mkdir -p "$D"; chmod 700 "$D"
SHARED=$HOME/.cache/minimig-hz        # one ledger and one lock per worktree for all VMs
STATE=$D/state.env LEDGER=$SHARED/ledger.tsv KEY=$D/id_ed25519 KH=$D/known_hosts
BUDGET_EUR=${HZSIM_BUDGET_EUR:-135}
IMAGE=ubuntu-26.04 LOCATION=fsn1 MAX_HOURS=8
SLOTS=${HZSIM_SLOTS:-15}            # sims at once on the VM (ccx43 = 16 dedicated vCPUs)
SELF=$(readlink -f "$0")

api() { # method path [json]
  local auth; auth="Authorization: Bearer $(<"$TOKEN_FILE")"
  curl -sS -f -X "$1" -H "$auth" -H 'Content-Type: application/json' ${3:+--data "$3"} "https://api.hetzner.cloud/v1$2"
}
die() { echo "hzsim: $*" >&2; exit 1; }
st() { [ -f "$STATE" ] && grep -m1 "^$1=" "$STATE" | cut -d= -f2-; }
ssh_vm() { ssh -i "$KEY" -o UserKnownHostsFile="$KH" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 \
  -o ServerAliveInterval=30 -o BatchMode=yes root@"$(st IP)" "$@"; }
SNAPL=minimig-sim-snap
touch_snap() { api PUT "/images/$1" "$(jq -nc --arg l "$SNAPL" --arg t "$(date +%s)" '{labels:{owner:$l, last_used:$t}}')" >/dev/null || true; }
spent() { [ -f "$LEDGER" ] && awk -F'\t' '$6!=""{s+=$6} END{printf "%.2f", s+0}' "$LEDGER" || echo 0; }
committed() { [ -f "$LEDGER" ] && awk -F'\t' -v m=$MAX_HOURS '{s+=($6!="")?$6:$3*m} END{printf "%.2f", s+0}' "$LEDGER" || echo 0; } # open rows at their most

cmd_up() {
  local type=ccx43 hours=3
  while [ $# -gt 0 ]; do case $1 in --type) type=$2; shift 2;; --hours) hours=$2; shift 2;; *) die "up: $1?";; esac; done
  [ -z "$(st NAME)" ] || die "a VM is already up: $(st NAME) ($(st IP)); use it or 'down' first"
  (( hours >= 1 && hours <= MAX_HOURS )) || die "--hours 1..$MAX_HOURS"
  local price; price=$(api GET "/server_types?name=$type" | jq -r --arg l $LOCATION \
    '.server_types[0].prices[]|select(.location==$l)|.price_hourly.gross')
  local planned; planned=$(awk -v p="$price" -v h="$hours" -v s="$(committed)" 'BEGIN{printf "%.2f", s+p*h}')
  awk -v x="$planned" -v b="$BUDGET_EUR" 'BEGIN{exit !(x<=b)}' || die "budget: spent and committed $(committed) + $hours h x $price > EUR $BUDGET_EUR"
  local name=minimig-sim-$(date +%s) exp=$(( $(date +%s) + hours*3600 ))
  local labels; labels=$(jq -nc --arg e "$exp" --arg n "$name" '{topor:"ephemeral", owner:"minimig-sim", expires:$e, server:$n}')
  [ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N '' -C minimig-sim -f "$KEY"
  : >"$KH"
  local myip; myip=$(curl -s -4 https://api.ipify.org)
  local kid fid js sid ip
  kid=$(api POST /ssh_keys "$(jq -nc --arg n "$name" --rawfile k "$KEY.pub" --argjson l "$labels" \
    '{name:$n, public_key:($k|rtrimstr("\n")), labels:$l}')" | jq -r .ssh_key.id)
  fid=$(api POST /firewalls "$(jq -nc --arg n "$name" --arg ip "$myip/32" --argjson l "$labels" \
    '{name:$n, labels:$l, rules:[{direction:"in", protocol:"tcp", port:"22", source_ips:[$ip]}]}')" | jq -r .firewall.id)
  local img=$IMAGE snap ud
  # a failed lookup falls back to the plain image (the key and firewall already exist: never die here)
  snap=$( { [ -n "${HZSIM_FRESH:-}" ] || api GET "/images?type=snapshot&label_selector=owner%3D$SNAPL" | jq -r '.images|sort_by(.created)|last|.id // empty'; } 2>/dev/null || true)
  if [ -n "$snap" ]; then img=$snap; touch_snap "$snap"; echo "from snapshot $snap"; fi
  [ -n "$snap" ] && ud='#cloud-config
runcmd: [ [mkdir, -p, /root/slots, /root/wt], [touch, /root/ready] ]' || ud='#cloud-config
package_update: true
packages: [iverilog, verilator, ghdl, python3, make, g++, rsync, jq, util-linux, libx11-6, libxrender1, libxft2, libfontconfig1, libxext6, libxi6, libxtst6]
runcmd: [ [mkdir, -p, /root/slots, /root/wt], [touch, /root/ready] ]'
  js=$(api POST /servers "$(jq -nc --arg n "$name" --arg t "$type" --arg i "$img" --arg loc $LOCATION --argjson k "$kid" \
    --argjson f "$fid" --argjson l "$labels" --arg u "$ud" \
    '{name:$n, server_type:$t, image:$i, location:$loc, ssh_keys:[$k], firewalls:[{firewall:$f}], labels:$l, user_data:$u}')")
  sid=$(jq -r .server.id <<<"$js"); ip=$(jq -r .server.public_net.ipv4.ip <<<"$js")
  printf 'NAME=%s\nSID=%s\nKID=%s\nFID=%s\nIP=%s\nTYPE=%s\nPRICE=%s\nCREATED=%s\nEXPIRES=%s\nSNAP=%s\n' \
    "$name" "$sid" "$kid" "$fid" "$ip" "$type" "$price" "$(date +%s)" "$exp" "$snap" >"$STATE"
  printf '%s\t%s\t%s\t%s\t\t\n' "$name" "$type" "$price" "$(date -Is)" >>"$LEDGER"
  setsid nohup "$SELF" watch "$name" >>"$D/watchdog.log" 2>&1 </dev/null &
  echo "created $name ($type, EUR $price/h, deadline $(date -d @"$exp" '+%T')); waiting for setup..."
  local i; for i in $(seq 1 90); do ssh_vm test -f /root/ready 2>/dev/null && break; sleep 10; done
  ssh_vm test -f /root/ready || { echo "setup not done after 15 min; deleting"; cmd_down; exit 1; }
  ssh_vm 'iverilog -V 2>&1 | head -1; verilator --version; ghdl --version | head -1; nproc'
  echo "ready: $name $ip"
}

cmd_run() { # worktree subdir -- cmd
  local wt sub; wt=$(readlink -f "$1"); sub=$2; shift 2; [ "${1:-}" = -- ] && shift
  [ -n "$(st NAME)" ] || die "no VM up"
  [ -d "$wt/$sub" ] || die "no $wt/$sub"
  local r=/root/wt/$(basename "$wt")
  # two folders of the same name would overwrite each other on the VM (2026-12-31: "core2" of two agents)
  local own; own=$D/wt-$(st NAME)-$(basename "$wt")
  [ -f "$own" ] || echo "$wt" >"$own"
  [ "$(<"$own")" = "$wt" ] || die "$(basename "$wt") on this VM belongs to $(<"$own"); give your copy another name"
  # one run per worktree: the rsync --delete below would wipe a running leg's build dir (12-20: xsim hung 70 min)
  local lk; exec {lk}>"$SHARED/run-$(basename "$wt").lock"
  flock -n $lk || { echo "hzsim run: waiting for the other run on $(basename "$wt")" >&2; flock $lk; }
  rsync -a --delete -e "ssh -i $KEY -o UserKnownHostsFile=$KH -o BatchMode=yes" \
    --exclude=.git --exclude='/build/' --exclude='*/build/' --exclude='/lib/AP68040*/' "$wt/" "root@$(st IP):$r/" >/dev/null
  # the command, quoted for the remote shell, runs under the first free slot (flock per slot file)
  local q; q=$(printf '%q ' "$@")
  ssh_vm "cd $r/$sub && mkdir -p build && while :; do for s in \$(seq 1 $SLOTS); do
      exec 9>/root/slots/\$s; if flock -n 9; then nice -n 5 bash -c $(printf '%q' "$q"); rc=\$?; exit \$rc; fi; done; sleep 2; done" \
    && rc=0 || rc=$?
  rsync -a -e "ssh -i $KEY -o UserKnownHostsFile=$KH -o BatchMode=yes" "root@$(st IP):$r/$sub/build/" "$wt/$sub/build/" >/dev/null || true
  return $rc
}

cmd_vivado() { # xsim on the VM (Paul 2026-12-19: private use, licence OK; xsim needs no licence file)
  [ -n "$(st NAME)" ] || die "no VM up"
  if ssh_vm test -f /opt/Xilinx/.minimig-complete; then echo "Vivado already on the VM"; else
  ssh_vm 'mkdir -p /opt/Xilinx/Vivado /root/lib/tinfo5 && ln -sf /lib/x86_64-linux-gnu/libtinfo.so.6 /root/lib/tinfo5/libtinfo.so.5'
  nice -n 19 rsync -a -e "ssh -i $KEY -o UserKnownHostsFile=$KH -o BatchMode=yes" /opt/Xilinx/Vivado/2023.2 "root@$(st IP):/opt/Xilinx/Vivado/" && ssh_vm touch /opt/Xilinx/.minimig-complete
  fi
  ssh_vm 'LD_LIBRARY_PATH=/root/lib/tinfo5 /opt/Xilinx/Vivado/2023.2/bin/xsim -version | head -1'
}

cmd_status() {
  echo "spent EUR $(spent) of $BUDGET_EUR (closed rows)"
  [ -n "$(st NAME)" ] || { echo "no VM up"; return; }
  local h; h=$(( ($(date +%s) - $(st CREATED)) / 3600 + 1 ))
  echo "$(st NAME) $(st TYPE) $(st IP): $h started hour(s), ~EUR $(awk -v p="$(st PRICE)" -v h=$h 'BEGIN{printf "%.2f",p*h}'), deadline $(date -d @"$(st EXPIRES)" '+%T')"
  ssh_vm 'uptime; ls /root/wt' || true
}

cmd_extend() {
  local hours=$1 n; n=$(st NAME); [ -n "$n" ] || die "no VM up"
  local c; c=$(st CREATED)   # deadlines sit on billed-hour boundaries (the watchdog downs 5 min before)
  local exp=$(( c + ( ($(date +%s) + hours*3600 - c + 3599) / 3600 ) * 3600 )) cap=$(( c + MAX_HOURS*3600 )); (( exp <= cap )) || exp=$cap
  api PUT "/servers/$(st SID)" "$(jq -nc --arg e "$exp" --arg n "$n" '{labels:{topor:"ephemeral", owner:"minimig-sim", expires:$e, server:$n}}')" >/dev/null
  sed -i "s/^EXPIRES=.*/EXPIRES=$exp/" "$STATE"; echo "deadline $(date -d @"$exp" '+%T')"
}

cmd_watch() { # name: local watchdog. Down 5 min before the deadline, and 5 min before any billed hour ends while
  # nothing runs in /root/wt on the VM (idle). Paul 2026-12-19: never leave a VM running.
  local name=$1 now e c b busy
  while :; do
    [ "$(st NAME)" = "$name" ] || exit 0
    now=$(date +%s); e=$(st EXPIRES); c=$(st CREATED)
    if (( now >= e - 300 )); then echo "$(date -Is) deadline: down $name"; exec "$SELF" down; fi
    b=$(( c + ( (now - c) / 3600 + 1 ) * 3600 ))
    if (( now >= b - 300 )); then
      # a /root/wt/*/.hold file (a build not fetched yet) counts as busy; an ssh failure is never idle (the deadline still applies)
      busy=$(ssh_vm 'n=$(ls /root/wt/*/.hold 2>/dev/null | wc -l); for p in /proc/[0-9]*; do case $(readlink $p/cwd 2>/dev/null) in /root/wt/*) n=$((n+1));; esac; done; echo $n' 2>/dev/null || echo 1)
      if [ "${busy:-0}" = 0 ]; then echo "$(date -Is) idle at the end of a billed hour: down $name"; exec "$SELF" down; fi
    fi
    sleep 60
  done
}

cmd_snapshot() { # the idle VM -> template snapshot; older templates deleted once the new one is available
  local sid; sid=$(st SID); [ -n "$sid" ] || die "no VM up"
  ssh_vm 'n=0; for p in /proc/[0-9]*; do case $(readlink $p/cwd 2>/dev/null) in /root/wt/*) n=$((n+1));; esac; done; [ $n = 0 ]' || die "VM busy in /root/wt"
  ssh_vm 'rm -rf /root/wt /root/slots /root/ready; sync'
  local id i; id=$(api POST "/servers/$sid/actions/create_image" "$(jq -nc --arg l "$SNAPL" --arg t "$(date +%s)" \
    '{type:"snapshot", description:"minimig-sim: iverilog/verilator/ghdl + Vivado 2023.2", labels:{owner:$l, last_used:$t}}')" | jq -r .image.id)
  for i in $(seq 1 180); do [ "$(api GET "/images/$id" | jq -r .image.status)" = available ] && break; sleep 10; done
  [ "$(api GET "/images/$id" | jq -r .image.status)" = available ] || die "snapshot $id not available after 30 min"
  ssh_vm 'mkdir -p /root/slots /root/wt && touch /root/ready'
  for i in $(api GET "/images?type=snapshot&label_selector=owner%3D$SNAPL" | jq -r --argjson k "$id" '.images[]|select(.id!=$k)|.id'); do
    api DELETE "/images/$i" >/dev/null && echo "deleted old snapshot $i"; done
  api GET "/images/$id" | jq -r '.image|"snapshot \(.id): \(.image_size|.*100|floor/100) GB, disk \(.disk_size) GB"'
}

cmd_reap() { # template snapshots unused for 24 h; a VM up from one keeps it (down refreshes last_used)
  local now; now=$(date +%s)
  api GET "/images?type=snapshot&label_selector=owner%3D$SNAPL" | jq -r '.images[]|"\(.id) \(.labels.last_used // 0)"' |
  while read -r id t; do
    [ -n "$(st SNAP)" ] && [ "$(st SNAP)" = "$id" ] && continue
    if (( now - t > 86400 )); then api DELETE "/images/$id" >/dev/null && echo "$(date -Is) reaped snapshot $id (unused since $(date -d @"$t" -Is))"; fi
  done
}

cmd_down() {
  local n sid; n=$(st NAME); sid=$(st SID); [ -n "$n" ] || { echo "no VM up"; return 0; }
  [ -n "$(st SNAP)" ] && touch_snap "$(st SNAP)"
  api DELETE "/servers/$sid" >/dev/null || true
  local i; for i in $(seq 1 30); do api GET "/servers/$sid" >/dev/null 2>&1 || break; sleep 4; done
  api GET "/servers/$sid" >/dev/null 2>&1 && die "server $sid still exists"
  api DELETE "/ssh_keys/$(st KID)" >/dev/null || echo "warn: key $(st KID) not deleted"
  for i in $(seq 1 10); do api DELETE "/firewalls/$(st FID)" >/dev/null 2>&1 && break; sleep 3; done
  local h cost; h=$(( ($(date +%s) - $(st CREATED) + 3599) / 3600 )); cost=$(awk -v p="$(st PRICE)" -v h=$h 'BEGIN{printf "%.2f",p*h}')
  awk -F'\t' -v OFS='\t' -v n="$n" -v t="$(date -Is)" -v c="$cost" '$1==n && $5==""{$5=t; $6=c} {print}' "$LEDGER" >"$LEDGER.tmp" && mv "$LEDGER.tmp" "$LEDGER"
  rm -f "$STATE" "$KEY" "$KEY.pub" "$D/wt-$n-"*;   # (each VM a key of its own)
  echo "deleted $n (verified), $h h, EUR $cost; spent EUR $(spent) of $BUDGET_EUR"
}

case ${1:-} in up|run|status|down|extend|watch|vivado|snapshot|reap) c=$1; shift; "cmd_$c" "$@";; *) sed -n 2,17p "$SELF"; exit 1;; esac
