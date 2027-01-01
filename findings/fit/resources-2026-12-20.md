# Where the FPGA goes (2026-12-20, image s2_v5 = RTG R8-R12 + DDR3 step 2)

Build: VM, build_ap040.tcl, commit ac05eae1 (branch ddr3-sched). Timing met: WNS +0.231, WHS +0.040.
Device: 52,835 LUT (83.3%), 33,461 FF (26%), slices 15,496 (97.8%), RAMB36 80 + RAMB18 49, DSP 65.
Reports: ~/build_vm/s2_v5/deep/{util_hier14,control_sets,control_sets_hier}.rpt.

## Packing
- 3.4 LUTs per used slice (of 4): slices are ~85% packed, so 97.8% slices is not "full".
  The BIST variant (+2.2k LUT) placed at 99.24% slices and met timing.
- 1,247 control sets (minimum 1,215); UG949 guideline < ~7.5% of slices (~1,190): slightly over, not the limit.
  Unused register sites in used slices: 2,315.
- Real headroom: ~10.5k LUT; the risk is timing closure, not space.

## Biggest blocks (LUT)
| block | LUT | note |
|---|---|---|
| CPU ap68040 | 32,824 | 62% of the device |
|   FPU (ap040_fpu) | 9,663 | not removed without Paul; its register file alone 2,190 LUT |
|   decode + useq + fetch | 8,076 | fetch incl. BTB, ATC, predecode ROM |
|   data side (dmu) | 5,708 | D-cache + ATC 1,243 |
|   integer register files (rff 2,155 + rfb 1,039) | 3,194 | multi-port LUTRAM banks: one bank 796 LUT for 22 LUTRAM = read muxes |
|   mul/div | 939 | 4 DSP |
| Minimig chipset | 7,133 | Agnus 1,820 (beam counter 857), Denise 1,932 (sprites 1,153), Paula 858 |
| HDMI path (pal_to_ddr) | 3,478 | upsampler 1,809 + 2,800 FF |
| second-level CPU caches | 2,130 | sdram_ctrl cpu_cache_new 1,189 + ddr3_fastram cpu_cache 941 |
| RAM sequencers (ap040_ram_seq x2) | 864 | |
| RISC-V OSD CPU (VexOsd) | 1,394 | |
| DDR3 step 2 (ddr3_sched + PHY) | 1,192 | |
| R8 blitter engine | 323 | |
| PS/2 keymap ROM in LUTs | 259 | could be an inferred block ROM |

## Candidates if room is needed (not done; Paul decides)
1. FP register file 2,190 LUT -> LUTRAM/BRAM style (keeps the FPU). **Wrong (2026-12-24): does not save this; see branch lutsave.**
2. Integer register file read muxes 3.2k LUT: check the bank replication (write x read ports).
3. The two second-level CPU caches (2.1k LUT) behind a 68040 with its own caches: measure what they buy.
4. Agnus beam counter 857 LUT: many compare registers, check for duplicates.
5. Small ROMs in LUTs (keymap 259) -> inferred BRAM (vendor-neutral).

## The Agnus beam counter's LUTs (2027-01-01, image i14u): mostly a name, no saving there
In i14u 745 LUTs are named `AGNUS1/bc1`. 579 of them have only the optimiser's name (`agnus_beamcount_LUTn`), and many of the
other 166 are named after other blocks' signals (intena, adkcon, CPU1, slot1_addr). So candidate 4 above is off: do not expect
~700 LUTs from a rewrite of the counter.

Whose are the 579? An estimate from the placement: each goes to the block with the most cells in the same slice (417 cells), or
in the slices around it (162).
- By chip: Agnus 321, Denise 73, Paula 42, outside the three 143. Tried on named cells in the same slices this is right for 79% (552 of 700).
- By block it is right for only 54% (379 of 700), so these are an indication, not figures to plan with:
  - blitter (`bl1`) 91
  - the beam counter itself 81
  - sprite DMA (`spr1`) 79
  - copper (`cp1`) 35
  - CPU core 29
  - bitplane DMA (`bpd1`) 26
  - Denise bitplanes (`bplm0`) 24
  - Denise HAM (`ham0`) 19
  - Paula audio (`ad1`) 19
  - Paula floppy (`pf1`) 18
  - `USERIO1` 18
  - Denise sprites (`sprm0`) 17
  - disk DMA (`dsk1`) 14, `amiga_clk` 14, `hostcpu` 10
  - all others together 85, each below 10

## Rewrites measured alone in Vivado (2027-01-01, each block by itself; an image can differ)
All with AreaOptimized_high, before and after. The "default" figures from the same sessions are not used: after an area run the next
"default" run in that session gave the area result again, so old against new would compare two settings (the FPU's -561 was that).
| block | LUTs before -> after | registers before -> after |
|---|---|---|
| FPU with its interface (state frame without registers of its own) | 6,813 -> 6,628 | 3,360 -> 3,126 |
| bit field unit | 679 -> 594 | 179 -> 173 |
| RAM sequencer, SDRAM | 312 -> 151 | 169 -> 111 |
| RAM sequencer, DDR3 | 335 -> 162 | 179 -> 122 |
| firmware's I2C master (before 90333278, which adds ~8 LUTs by yosys) | 258 -> 76 | 204 -> 73 |
