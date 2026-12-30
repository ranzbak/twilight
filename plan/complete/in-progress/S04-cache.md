# S04 EAGA: cache

What, test and gate: `plan/complete/eaga.md` section 7, row S04.

## Plan

**In the core** (`AP68080`, branch `cc-s04`), a parameter `EXT_SCREEN` (0; needs `EXT_WRITER=1`) and one input `ext_scr`: "a mode or a P96 screen is on", as written, not as shown. `ext_busy` stays one input:
the wrapper gives it the 3D engine's OR the screen's hold.

- *Which stores name a picture*: one that writes a byte of the mode (`$DFF1F4/1F5`), or, while `ext_scr` is high, of the address (`$DFF1EC-1EF`). Decoded in DC2 beside the engine's page, from the byte lanes, so
  MOVEM, MOVE16, 64-bit stores, a long word at `$DFF1F2` or single bytes need nothing extra.
- *Which values count*: a mode of Apollo's list (size 1 to 21 and a listed format; with a byte store only the written half is looked at), an address with a byte that is not 0. The value of a store is known in EX, too late for
  the decision to issue again without a longer path (ALU operand, compare, commit). So the first pass is a **question**: a naming store while memory is not known to be up to date (`xok`) is issued again, as a
  store to the engine is now; in WB its data lie in the right lanes already (`push_d`). A value that counts starts T083's push (`xrun`), any other one sets a bit that lets the same store pass the second time (`xp`).
- *Then* everything is T083: replay, write-through (`wt`), push that keeps the lines, cut by an interrupt which goes before the store, `ext_busy` holds, 2**EXT_IDLE clocks after it copyback again.
- A store whose data a unit makes (FMOVE, bit fields) is killed before the data exist: it counts as naming, whatever its value.

**Why it fits T086**: the question is the clock early that T086's look-up of the map needs, and in WB the named address is on `push_d`. T086 puts `tex`, `dst`, `zdst` into the same decode, and "mark, and push if one was
new" in the place of "push".

**Cost that must be looked at**: with no mode on, a store to `$DFF1F4` (nothing else) is issued twice, about ten clocks of clk_114. In a loop that clears the chipset's registers the store buffer hides it; for a single store the
bus cycle starts later. Section 6 of `eaga.md` wants clock for clock. To measure; the way without it costs a longer path in EX and about 25 LUTs more.

**In the superproject**: `ext_scr` through `ap68080_minimig.sv` and `TG68K.vhd`, tied to 0 in the top until S05.

**Tests first**
1. `tb/asm/t_screen.s` (directed, 4 memory modes): zeros, unlisted modes, an address with nothing on: no push, memory old; each valid way to write: memory right, stores write-through; hold, end, interrupts in the push and
   their latency.
2. `tb/unit/tb_extw.sv` with a screen: random programs that name pictures beside the engine's jobs, interrupts, line fills; "the screen" reads memory behind the cache while the picture is held; white box: no dirty bit
   while `xok`, no naming store with a value that counts leaves without it.
3. The whole machine, with the DDR3 path: draw cached, flip, DDR3 equals the drawing; zeros; a Copper flip after one CPU write. **`sim/ddr3_cpu` cannot do it**: it has the AP68040 only and runs only under xsim. `sim/kick` with
   `AP080=1 DDR3=1` has the same wrapper, `ddr3_fastram` and scheduler, and the real Copper; S05's registers are stood in for by a listener on the chipset's register bus in the bench.
4. Unchanged with the switch off: netlist of the data cache through yosys before and after, equal; all programs clock for clock.
5. Planted faults for each.

What S05 must do for it: see Result.

## Progress

## Result
