# Fast RAM came up WriteThrough under MMULib (d240_v5, 2026-12-20)

## What was seen

Image d240_v5: RTG card at `$40000000` (16 MB, `$139c`/`$12`, no memory
list), then four DDR3 memory boards and the SDRAM board, placed back to back
at `$48000000`-`$57FFFFFF` and merged by the OS into one 256 MB "expansion
memory" MemHeader. MuScan: `$48000000-$57FFFFFF WriteThrough`. xSysInfo
0.23x a 68060@50; after `MuSetCacheMode 0x48000000 0x10000000 COPYBACK`
1.03x.

## How MMULib picks the cache mode of fast RAM

Sources: Aminet `util/libs/MMULib.lha` (mmu.library 47.12, 68040.library
47.1) and `docs/misc/MuManual.lha` (`Manual/mmudoc.pdf`, "The MuLib
Programmer's Manual"), downloaded 2026-12-20 and read only.

1. **Two start-up paths** (mmudoc.pdf section 12.1, "Initial MMU
   Configuration"):
   - mmu.library loaded through SetPatch by an MMULib CPU library (68040.library
     from the MMULib archive): it builds a **new** setup and clears the TTx
     registers.
   - SetPatch not loaded, or "the CPU libraries are already present": it
     **clones** the setup it finds, "including the Transparent Translation
     Registers".
2. **The new setup** (section 12.2, "The Default MMU Configuration"): "The
   exec memory lists are checked. Any memory marked as MEMF_CHIP is marked as
   cache-inhibit, non-serial and imprecise, all other memory types are marked
   as cacheable with copyback caching enabled". Then the expansion list:
   every autoconfig board is cache-inhibited "except those boards that
   indicated that they provide expansion memory. Such memory-boards have
   already been handled by the above step".
3. **WriteThrough is the "no flag" state.** MMULib `ReadMe`, release 47.5.3:
   MuScan prints "WriteThrough" when no other cache flag is set, "this is the
   default". mmudoc.pdf section 12.3, SetCacheMode: "WRITETHROUGH ... This is
   also the default."
4. **The exec boot code leaves copyback off.** `MMU.guide`, FAQ "the system is
   now slower than usual": the configuration "should contain at least one
   command, namely ClearTTX. This command is required to override the
   settings the exec boot code left in the system - namely, which left the
   copyback caches disabled."
5. **The fix for a cloned setup** (`MMU.guide` node `MMC_ClearMMU`;
   mmudoc.pdf 12.3): `ClearMMU Memory` re-runs the memory step "even if the
   MuLib was run on top of an existing MMU setup" and "marks FAST memory as
   copyback and CHIP memory as cacheinhibit imprecise nonserial". It must come
   before any SetCacheMode line, because it "will erase all settings installed
   by SetCacheMode". The archive's own `EnvArc/MMU-Configuration` starts with
   `ClearTTx` and `ClearMMU Memory Blank Motherboard`.

## Why our boards came out WriteThrough

MMULib decides by the exec memory list (MEMF_CHIP or not), not by product,
serial, size, er_Flags or the node name. Our boards already are in that list
as fast memory (that is how the OS merged them). So a new MMULib setup would
have made them CopyBack with no line at all. WriteThrough means the new setup
did not run, or something set the range afterwards:

- Most likely (inferred, unverified): **clone mode**. The board system ran
  AmigaOS 3.2's own `68040.library` 46.3 with MMULib's `mmu.library` 46.16
  (findings/ap68040/plan-v2-with-ddr3.md, 2026-09-15), and its
  `ENVARC:MMU-Configuration` holds only the RTG register line (the doc's
  `Echo >` creates the file with that one line): no `ClearTTx`, no
  `ClearMMU Memory`. mmu.library then copies whatever the CPU library and the
  exec TTx setup left, and per point 4 that is not copyback.
- Or a `SetCacheMode`/`MuSetCacheMode ... WriteThrough` line elsewhere in
  `ENV:MMU-Configuration`, `ENVARC:MMU-Configuration` or the Startup-Sequence.

Not explained: why the old flash image ran the 256 MB DDR3 board at
`$50000000` at 1.07x without a line, while the same board at `$40000000`
("DDR3 only") ran at 0.23x. In clone mode the result depends on what the CPU
library set up, which these documents don't describe. To check on the board:
`Version LIBS:68040.library FULL` (MMULib's is 47.1),
`Type ENV:MMU-Configuration`, and MuScan before and after.

The 3.2 merge into one MemHeader doesn't matter to MMULib: it walks the
memory list, whatever the headers cover. (The merge itself is what the board
showed; the Kickstart documentation for it was not checked.)

## Recommendation

**(a) Hardware/autoconfig: nothing to change.** The boards already say
"memory" in every way MMULib looks at (er_Type `ERTF_MEMLIST`, MEMF_FAST in
the memory list). No ID, flag, size or name makes a cloned setup CopyBack.
The RTG card needs nothing either: the core forces its 16 MB page write-through
in the data cache whatever the MMU says (`DC_WT_PAGE(8'h40)`,
rtl/soc/ap68040_minimig.sv; `cm_eff` in lib/AP68040-faster/rtl/ap68040_dmu.sv).
No RTL changed, so the autoconfig bench was not run.

**(b) The configuration line, without fixed addresses.** Start
`ENVARC:MMU-Configuration` with

```
ClearTTx
ClearMMU Memory
SetCacheMode 0x00b80000 0x00080000 Valid IOSpace CacheInhibit
```

`ClearMMU Memory` makes all fast RAM in the memory list CopyBack, whichever
boards the OSD enables, and leaves the RTG card (not in the memory list)
alone. Not yet tried on the board: confirm with MuScan (fast RAM ranges
should read CopyBack) and xSysInfo (about 1.03x a 68060@50).

Fallbacks, in this order:

1. By board IDs, still no addresses (decimal IDs, as in MMULib's own sample
   file; `$1399`=5017, `$11`=17, `$139c`=5020, `$10`=16):
   ```
   For 5017 17 SetCacheMode {base} {size} CopyBack
   For 5020 16 SetCacheMode {base} {size} CopyBack
   ```
   This covers the Zorro III memory boards only, not the Zorro II board.
2. Fixed addresses from ShowConfig (the one tried on the board, 1.03x):
   `MuSetCacheMode 0x48000000 0x10000000 COPYBACK` after SetPatch, valid only
   for that board set.

Remove old fixed-address lines: Paul's `MuSetCacheMode 0x40000000 0x02000000
COPYBACK` dates from the layout with the SDRAM board at `$40000000`. That
address is the RTG card now (harmless thanks to `DC_WT_PAGE`, but it also
marks the empty `$41000000-$41FFFFFF` CopyBack).

With `RTG_DDR3 = 0` images that keep the RTG screen in Zorro II RAM, the
`SetCacheMode 0x00200000 0x00800000 Valid WriteThrough` line must come after
`ClearMMU Memory`, or the screen shows stale pixels.

## Board result (2026-12-20, later): ClearMMU rejected

On cpup_v5 Paul tried `ClearTTx` + `ClearMMU Memory` + the RTG line. MuScan then showed the fast RAM
`$48000000-$57FFFFFF` CopyBack, but the whole map was rebuilt (ROM WriteThrough instead of CacheInhibit,
the RTG card CacheInhibit, chip RAM "Imprecise NonSerial", `$600000-$9FFFFF` "CopyBack I/O space") and
xSysInfo dropped to **0.17x** a 68060@50. Back to his old setup (RTG line in MMU-Configuration, plus
`C:MuSetCacheMode 0x40000000 0x02000000 COPYBACK` and `C:MuSetCacheMode 0x48000000 0x10000000 COPYBACK`
after SetPatch): **1.09x**. So doc/workbench-setup.md now recommends the MuSetCacheMode lines and warns
against ClearTTx/ClearMMU. Why the rebuilt map is slow (cleared TTRs -> table walks? the ROM or chip
attributes?) is not known.
