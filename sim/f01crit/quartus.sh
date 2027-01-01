#!/usr/bin/env bash
# F01 critic: do the four changes build in Quartus 20.1 (analysis and synthesis of each unit, old and new)?   ./quartus.sh [family]
Q=/opt/Intel/intelFPGA_lite/20.1/quartus; cd "$(dirname "$0")"; W=$PWD/../..; B=$HOME/.cache/f01crit/quartus; F=${1:-Cyclone V}; REF=8e61af11
one() { # top, files
	local top=$1; shift; for v in old new; do local d="$B/${F// /}_$top.$v"; rm -rf "$d"; mkdir -p "$d"; : > "$d/q.qsf"
	{ echo "set_global_assignment -name FAMILY \"$F\""; echo "set_global_assignment -name TOP_LEVEL_ENTITY $top"; echo "set_global_assignment -name NUM_PARALLEL_PROCESSORS 1"; echo "set_instance_assignment -name VIRTUAL_PIN ON -to *"; } >> "$d/q.qsf"
	for f; do if [ $v = old ]; then (cd $W; git show $REF:$f) > "$d/$(basename $f)"; else cp $W/$f "$d/"; fi
		case $f in *.sv) k=SYSTEMVERILOG_FILE;; *) k=VERILOG_FILE;; esac; echo "set_global_assignment -name $k $(basename $f)" >> "$d/q.qsf"; done
	cp $W/rtl/openaars/adv7511/osd_font.mem "$d/"; echo 'PROJECT_REVISION = "q"' > "$d/q.qpf"
	(cd "$d"; nice -n 19 $(ls $Q/bin/quartus_map $Q/linux64/quartus_map 2>/dev/null | head -1) q > map.log 2>&1); echo "$F $top $v: $(grep -hE '^ *; (Estimate of Logic|Total logic elements|Total registers|Total block memory|Total MLAB|Logic utilization|Dedicated logic registers|Total combinational)' "$d"/q.map.rpt "$d"/output_files/q.map.rpt 2>/dev/null | tr -s ' ' | sort -u | tr '\n' ' ')"; grep -E "^Error|Uninferred|Inferred" "$d/map.log" | cut -c 1-220 | sort | uniq -c | head -3; done; }
M=rtl/minimig A=rtl/openaars/adv7511
[ -n "$SKIP" ] || one kbd_release_gate $M/amiga_keyboard.v
[ -n "$SKIP" ] || one denise_sprites $M/denise_sprites.v $M/denise_sprites_shifter.v $M/denise_bitplane_shifter.v
[ -n "$SKIP" ] || one denise_bitplanes $M/denise_bitplanes.v $M/denise_bitplane_shifter.v
[ -n "$SKIP2" ] || one osd_text $A/osd_text.v
[ -n "$SKIPS" ] || one pal_to_hd_upsample $A/pal_to_hd_upsample.sv $A/bram_tdp.v
