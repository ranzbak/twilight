# G05 Paula, the CIAs and the ports against real Amigas

Paul, 2026-12-31: "Also check other chips we have test suites for, to root out errors with the real amiga custom chip hardware."
The same way as `done/G01-agnus-suite.md`: vAmigaTS (`~/.cache/vamigats/src`, GPL-3.0, read by path, nothing of it into this repository, stays on this PC), our whole chipset in
simulation (`sim/kick`), UAE as the fast reference, and **the photos of real Amigas decide**.  Nothing in the RTL is changed: the result is a list for Paul, like G01's, each entry with its cause.

- `Paula/`: Audio 30, Drive 19, Interrupts 86, Registers 2; `CIA/`: CIA 60, TOD 33; `Mainboard/`: Ports 36, UART 22; `Memory/` 17.
- Compared: what the program reads or shows (register values, the colour clock of an interrupt, timer values), and Paula's sound output, period by period.
- Our CPU is not a 68000: a program that counts CPU clocks says nothing here; the chip's own timing is compared instead where it can be.

## Plan (2026-12-31)
Most of these programs count 68000 clocks, so `sim/kick` with our AP68080 cannot be held against the photos. Turned round instead: **our Paula, both CIAs and userio, compiled with
Verilator, sit inside UAE** in place of UAE's own (`sim/paula_uae`). UAE keeps the cycle-exact 68000, Agnus and the memory; every register access, DMA word and interrupt line of these
chips goes to our RTL at the same colour clock. Then each program draws what a 68000 Amiga with our chips would draw, and three pictures can be laid beside each other: UAE with our chips,
UAE with its own, and the reference (vAmiga's picture, and the photo, which decides).
1. The bench, and planted faults in copies of the chips that it has to find.
2. All programs, as pictures of the background colour (colour, line, colour clock) and as records: register values, INTREQ bits, timer values, samples with their clock.
3. The causes of what differs, with the photo and WinUAE 5.1's source (its CIA was measured on real machines); small benches where a cause needs one.
4. A few programs on the whole machine (`sim/kick`), to see that the chips are wired as in the bench.

## Progress

## Result
