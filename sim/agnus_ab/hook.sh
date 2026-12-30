#!/usr/bin/env bash
# hook.sh: does the mode for G02 work?  Small copies of Agnus with address_out [22:1] and the port chip8m stand in for the 8 MB one.
set -euo pipefail
cd "$(dirname "$0")"
try() { # <PASS|FAIL> <chip8m> <sed command for agnus.v> [G02]
	mkdir -p build/hook_src; cp ../../rtl/minimig/agnus*.v build/hook_src
	sed -i -e 's/output  reg \[20:1\] address_out,/output  reg [22:1] address_out,/' -e 's/^  input  turbo, .*/&\n  input  chip8m,/' -e "$3" build/hook_src/agnus.v
	local r; r=$(SRC=build/hook_src TAG=hook G02=${4:-1} G02_PORT=', .chip8m(chip8m)' OPT=-O1 ./run.sh random=0 only=7 chip8m="$2" | tail -1) || true
	echo "expected $1: $r"; [[ $r == "AGNUS_AB $1"* ]]
}
try PASS 0 ''                                                                     # wide, the new bits always 0
try FAIL 0 "s/address_out = address_bpl;/address_out = {2'b01, address_bpl};/"      # a new bit that is there with the option off
try PASS 1 "s/address_out = address_bpl;/address_out = {2'b01, address_bpl};/"      # and with it on
try FAIL 1 "s/address_out = address_bpl;/address_out = {2'b01, address_bpl[20:2], 1'b0};/"    # the old bits still count
try FAIL 0 '' 0                                                                   # wide, but run without G02=1
