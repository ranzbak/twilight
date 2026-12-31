# G02 8 MB chip RAM

After G01.  See "8 MB chip RAM, emulator-style" in `doc/backlog.md`: Agnus pointers 21 -> 23 bits, gary, bank mapper, `sdram_ctrl`, autoconfig without the Zorro II board, an OSD option (off by
default), a small Amiga tool that adds the memory.

## Progress
- 2026-12-30: design done, `plan/complete/chip8m.md` (merged).  Off = today: proven by yosys for Agnus to the SRAM bridge (2744 cells) and `sdram_ctrl` (1312 cells) on a trial version.
- Tasks 1-5 (option, autoconfig, gary/bridge/SDRAM, CPU decode, Amiga program) started; none touches Agnus.
- Task 6 (Agnus) waits for G01 and for Paul to have seen its list.  Task 7 (Natty through slot 1) waits for A01.

## What it is for (Paul, 2026-12-31)
"it's mostly that running the workbench on the native screen resolutions consumes chip ram quickly with a few windows open so 8mb is nice there."
- So task 6 (Agnus) is not optional: screens, windows and icons are drawn and moved by the blitter.  The option must not be usable in an image without it.
- **Main test on the board:** Workbench on a native 256-colour screen, windows opened until well over 2 MB of chip RAM is used (`Avail CHIP`), overlapped, dragged, sized, closed; a second screen in front and dragged down;
  drawers full of custom colour icons and a backdrop picture (Paul: icon sets take chip RAM too);
  the same with Kickstart 3.2.2, which Paul uses.  Everything drawn right, and the memory comes back after closing.

2026-12-31, Paul has seen G01's list: "I'm okay with that 8mb first, after that repairs".  Task 6 (Agnus) may be built; the repairs are G03.

- 2026-12-31: tasks 1 to 7 built on cc-g02 (1 to 6 merged into core-complete, 76b66708); `plan/complete/chip8m.md` section 7 has the results.  After the critic's list: the proof with the image's
  parameters, tests for the conditions AGA and 2 MB, for code above 2 MB, for the top megabyte and for the bytes from the menu to the core; `Chip8M` 1.1 (Workbench start, no gap between look and entry); 8.0 MB in the
  menu sets Fast RAM to maximum.
- Open: `region()` in the core (after S04; the lines are in section 7), an image with `CHIP8M=1` (size, timing), the board test above.
