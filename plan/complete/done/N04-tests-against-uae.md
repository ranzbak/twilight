# N04 Tests against UAE and the data sheet

By someone who did not write N01-N03 and does not read their code: only `net-contract.md`, the Am7990 data sheet's rules and UAE.
1. `sim/net_uae/`: UAE's `a2065.cpp` compiled on the PC as the reference (outside the repository's sources: read it from `~/work/fsuae-openaars`, do not copy it in), driven by a script
   of Amiga accesses and network packets; the same script on (a) `lance.c` with a model of the logic, (b) later the real RTL.  Compared: every register read, descriptor, buffer, interrupt.
   Random scripts with a seed, and the sequence real drivers use: STOP, CSR1-3, INIT, wait for IDON, STRT with INEA, ring of 8 to 16 descriptors, wrap, no free descriptor, chained buffers, loopback.
2. A list of the places where UAE and the data sheet differ, and which one the driver needs.
3. FS-UAE with our `lance.c` in place of its own, as a build of its own in `~/work/fsuae-net` (a copy; leave `~/work/fsuae-openaars` alone), ready for `a2065.device` when Paul has one.
Start with 1 against a small stand-in for `lance.c`, so that the bench is proven (planted errors) before N02 is ready.

## Result, 2026-12-30

All three steps done, on `lance.c` of c9ba0c75 (cc-n02) and `a2065.v` of dea95948 (cc-n01). How to run it, what is compared and the UAE / data sheet / driver table: `sim/net_uae/README.md`.

- Contract: 14 points found where it contradicted UAE or the data sheet, or was open; all decided in section 6 of the contract.
- `lance.c` against UAE: 31 directed tests, 2,000 random scripts with three timings each (2.25 million accesses, 89,784 receive descriptors, 64,770 frames sent), the real driver's script: no difference.
- `lance.c` on the real `a2065.v`, beside the model: 31 directed tests, 60 random scripts, the driver's script: no difference.
- Found in `lance.c` 5a2a55a4 and fixed in 1ff4ded0: a second STOP was lost when STOP and INIT were cleared together, the new INIT was then ignored (test `race-init`; rule 8 of the logic came from it).
  Also: OWN without STP waited for ever (now rule 12 of the firmware).
- The bench itself: 50 of 50 planted errors in the stand-in and the model are found by the check named in `mutants.txt`, and both planted errors in a scratch copy of `a2065.v`.
- FS-UAE (`~/work/fsuae-net`) with a2065.device 2.16, 200 pings: 199 right, 0 damaged, 1 lost with our card, and the same with UAE's card.
- Accepted: after a STOP up to 39 words of a frame still go into the old receive buffer.

Not covered: no copy of the data sheet was at hand, that column is from memory. Serial line, IRQPEND, autoconfig and two accesses in one clock (N01's own bench).
Compared with the contract only, not with UAE: the exclusions listed by name in `uae_ref.cpp`. No TCP/IP stack, no throughput, nothing on the board.

Second run, 2026-12-30, on `lance.c` of 6013ba5e (cc-n02: bounded loops, time budget) and `a2065.v` of ada0c865 (cc-n01, after the critic): the same tests, no difference; FS-UAE 200 pings: 199 right, 1 lost.
New test `one-call-ends`: the Amiga writes STOP, STOP and INIT, or resets before every access of the firmware, or gives every descriptor back at once. One call must end, and the card must work afterwards.
The `lance.c` of c9ba0c75 fails it (endless loop at STOP). 52 of 52 planted errors found.

## N04b: Roadshow 1.15 through a2065.device in FS-UAE, 2026-12-30

`sim/net_uae/fsuae/roadshow.sh`, 7 legs on UAE's card and on ours (`lance.c` of 6013ba5e, `card.cpp` for the logic): all 14 right.
- Pings of 56, 1,400 and 4,000 bytes; 5 MB down, up and both at once (and 8 times 15 MB down and up a card); DHCP; the device offline and online four times in the middle of transfers;
  200 KB/s; 1 % of the frames lost; both. Every byte compared, no checksum error, no descriptor with ERR, no BABL, CERR or MERR.
- MISS only without a speed limit, when 17 to 21 frames come at once for 16 descriptors (more often with our card); none at 200 KB/s. TCP repairs it.
- At 200 KB/s all 4 transmit descriptors wait most of the time with our card, and the receive ring has never fewer than 14 free.
- `NetShutdown` and `RemoveNetInterface FORCE` never come back with a2065.device 2.16, `NetShutdown` with either card: not our fault; Roadshow's guide warns of such drivers. Roadshow stopped and started is therefore not tested.
- UAE's own A2065 loses disk interrupts under load (`uae_int_requested` without a lock; 3 of 6 downloads stopped): repaired in our patch, 16 of 16 right afterwards.
- Planted: a flipped bit in what the firmware writes is found by Roadshow's checksum counter only, so the script asks for it.
