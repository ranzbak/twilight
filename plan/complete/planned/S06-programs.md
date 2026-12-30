# S06 EAGA: programs

What, test and gate: `plan/complete/eaga.md` section 7, row S06.

**RiVA, what to expect (2026-12-30):**
- Unmodified RiVA keeps its 16 YUYV buffers in Fast RAM.  Before H01 is in, all stores of the CPU are write-through while it plays, the decoder's too: a low frame rate then is no fault of S03 to S05.
- With the buffers in the card's memory `ext_busy` stays low (`eaga_prog.v:121`), but the core does not know that an address is the card's: each write of `$DFF1EC` while a mode is on still starts a push
  of the changed lines (up to 1.5 ms) and write-through for 2**17 clocks (1.2 ms) after it.  Up to 2.7 ms of a picture's 50.  Test it as a case of its own.

- Question for Paul with the EAGA image: should `$DFF3FC` (Apollo's board ID and clock multiplier) answer, and with what?  Real programs know a Vampire by it; today our core does not answer there.

## Plan

(the implementer writes the plan here before starting)

## Progress

## Result
