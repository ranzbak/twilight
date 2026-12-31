# B03: the DDR3's start, seen and safe

Why: image i6a stayed black on one of three loads (2026-12-31, `I01-images.md`); before it p2b, p2d, p9a, p9b.  The cause is not proven.  The critic of H02 A (cc-h02crit, third report) ruled out the logic, the crossings and the clock's start as he could check them; the best fit left is the DDR3's calibration: when it fails, `init_done` stays low and the CPU waits for ever at its first access to the DDR3, while the firmware (in SDRAM) works.

1. `inflight` (`rtl/ddr3/ddr3_fastram.v`) and `wpend` (`rtl/rtg/rtg_blit2.v`) have no reset; the DDR3 island has one.  A hard reset between the acceptance of a request and its answer leaves the port dead until the next load.  Clear both with the island's own reset.  Bench: a failing case first.
2. The calibration's result (done, failed, first and last good step) can be read by the firmware and stands in its boot log on UART1, one line; a warning line when it failed or the window is small.
3. A calibration that fails is tried again, a few times, and then given up as now.  Same behaviour when it succeeds.
4. Behind it: what a dead machine is to be asked, in `doc/`: the critic's ladder (firmware reboot, hard reset, readback, reload, power).

To measure on the board (waits for Paul's word): i6a loaded many times over a running i4c; on a dead one the ladder.
