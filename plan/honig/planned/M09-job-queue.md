# M09 A deeper queue in front of the registers

## Goal
The CPU hands over many jobs and works on in its cache while the unit draws. A FIFO of register **writes** (register, word enables, 32 bits) in one block RAM in front of
`honig_regs`: 512 writes, about 60 to 100 jobs. `honig_regs` and everything behind it stay as they are, order and continued jobs included. `reg_busy` then means: FIFO full.

## Why
Metamorphosis, counted by its session (estimates at 100 CPU clocks a job, unit's speed from M06's logs): 6.2 pictures a second without the unit, 7.3 with one waiting job, 7.5 with full overlap (slowest scene 3.2, 4.4, 4.7). So 2 to 7 % for it: M07 and M08 come first; up to 26 ms a picture of standing still.
Its rows come in bursts for a band of 8 rows. 16 jobs help with long rows, 64 cover most bands.

## Only for programs that ask for it
Apollo's library never waits for the unit, and its programs clear the depth buffer of the next picture with the CPU right after the last job. With one job waiting that is late by a
row or two at most; with 100 jobs waiting the clear would run into the old picture. So after a reset the queue is one job deep, as now, and a bit of our own in `$DFF264` switches the
deep queue on. A program that does so waits for busy = 0 before it touches the target, the depth buffer or a texture that queued jobs use.
Busy = anything in the FIFO, waiting, running or not yet in memory.

## Needs
M06 (same files). M05: the fence must cover the stores in front of the job's own write, not wait until the CPU has no store at all under way, or a busy CPU holds the unit up.

## Tests first
M06's scene through the FIFO, switched on and off, gives the same pictures; FIFO full and empty; reset and switching off with writes in it; busy never low too early. Mutants: a write lost
when it is full; busy without the FIFO; a word write that takes the other half along.

## Acceptance
About 40 LUTs and 1 RAMB36. Clocks the CPU stands still for bursts of 8 to 200 jobs, with and without, in a table.

## Notes
- 2026-12-29: the bit in `$DFF264` above is one of ours, which Paul does not want for later compatibility (I05). Without it a deep queue is unsafe for programs that never wait for the unit. Ask Paul before starting.
- 2026-12-29: Metamorphosis is stopped; its figures no longer count as a reason.
- Measured on m2c by the Masagin session: handing over a span (4 registers) costs the CPU 4 clocks with the unit idle (22 for spans of 200 pixels), 11 to 15 while it draws one, 26 to 33 when one waits already.
