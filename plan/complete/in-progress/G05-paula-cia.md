# G05 Paula, the CIAs and the ports against real Amigas

Paul, 2026-12-31: "Also check other chips we have test suites for, to root out errors with the real amiga custom chip hardware."
The same way as `done/G01-agnus-suite.md`: vAmigaTS (`~/.cache/vamigats/src`, GPL-3.0, read by path, nothing of it into this repository, stays on this PC), our whole chipset in
simulation (`sim/kick`), UAE as the fast reference, and **the photos of real Amigas decide**.  Nothing in the RTL is changed: the result is a list for Paul, like G01's, each entry with its cause.

- `Paula/`: Audio 30, Drive 19, Interrupts 86, Registers 2; `CIA/`: CIA 60, TOD 33; `Mainboard/`: Ports 36, UART 22; `Memory/` 17.
- Compared: what the program reads or shows (register values, the colour clock of an interrupt, timer values), and Paula's sound output, period by period.
- Our CPU is not a 68000: a program that counts CPU clocks says nothing here; the chip's own timing is compared instead where it can be.

## Progress

## Result
