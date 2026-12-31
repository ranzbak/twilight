# S08 EAGA: chip ram pictures

What, test and gate: `plan/complete/eaga.md` section 7, row S08.

**Correction (G02, 2026-12-30), before anything is written:** the plan to fetch through "the SDRAM port again" is slot 2 of `sdram_ctrl`, and slot 2 must never use a bank the chipset uses
(`sdram_ctrl.v:558`: bank 0 is reserved for slot 1; with 8 MB chip RAM bank 1 as well).  Pictures in chip RAM must be fetched in slot 1, behind the chipset.  First step: measure in `sim/rtg_vram`
whether slot 1 has the room (640x360, 16 bits, 60 Hz: 1.7 of 7.1 million rounds a second, calculated).

## Plan

(the implementer writes the plan here before starting)

## Progress

## Result
