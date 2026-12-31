# G07 Repairs in Paula and the CIAs

**Paul's yes, 2026-12-31 ("go 1,2,3"): as advised.** Before that: **waited for Paul's yes** (his word, 2026-12-31: first the list, then repairs).  The list with causes and trial repairs: `../done/G05-paula-cia.md`; bench `sim/paula_uae`.

Advice, one commit each:
1. P1 (the first pass of a sample lacks its last word), P2 (the Copper writes AUDxDAT: the sample does not play), P4 (volume 64 plays as 63) if it costs nothing.
2. C1 (the TOD alarm lacks the real CIA's slow carry: Pit-Fighter and Torvak the Warrior have no music), C2 (setting the alarm starts a stopped clock), C3 (writing the clock with the alarm's value).
3. P3 later (a channel that modulates its neighbour, ADKCON bits 0 to 7; about 50 lines).
Left: C4, C5, C7, C8; C6 if somebody needs it.

Gate for each: its programs become as the photo, no other of the 305 gets worse, a planted fault is seen; Natty's bench (sim/natty) stays right, since Natty and Paula share the sound port.
On the board: Turrican 3, Agony, Forgotten Worlds, Gods; Pit-Fighter, Torvak the Warrior; the Workbench clock for an hour.

## What was done (branch cc-g07, one commit each)

| # | Repair | Lines | Size (yosys) | Fault that must be seen |
|---|---|---|---|---|
| P1 | paula_audio_channel.v, state 2: the length is not counted there again | 1 | 0 | `len2` |
| P2 | paula_audio_channel.v, state 0: the request goes out with the step (`AUDxIR = cck`), as those after `perfin` do | 1 | 0 | `early`, `never` |
| P4 | paula_audio_mixer.v, paula_audio_volume.v: the volume's seventh bit goes into the multiplier (a DSP in Vivado: report of m6a) | 6 | 0 | `vol63` |
| C1 | cia_timerd.v: `carry_eq`, the counter is x.000 for a moment between x.FFF and x+1.000 | 4 | C1 to C3 together: | `carry` |
| C2 | cia_timerd.v: the alarm's low byte no longer starts the clock | 1 | 79 to 81 logic cells, 77 to 78 | `almstart` |
| C3 | cia_timerd.v: the interrupt comes when the clock becomes the alarm (`match` and not `match_d`), by a count or by a write | 4 | flip-flops, in each of the two CIAs | `wreq`, `level` |

Other than in the trial of G05: P2 there was `intreq = AUDxIR & cck`, which also made the first interrupt of every DMA sound one colour clock later; now only the Copper's own write changes.
C1 there needed a subtractor and a second comparator, and would have given a false alarm together with C3 when a program writes x+1.000.
C3 there, and in the first commit here, gave an interrupt at every TODLO write while the two are equal; the photo of tod3 says that a clock at 0 set to 0 again gives none (commit "the alarm's interrupt comes when the clock becomes the alarm").

New benches, seconds each, nothing of vAmigaTS in them: `sim/paula_audio/run.sh` (one channel with a small Agnus; the mixer), `sim/cia_tod/run.sh` (tests 11 to 13). `mutants` or the names above plant the faults.

### Who else sees the changed signals
- **P1**: `lenfin` one word later in the first round: Paula's interrupt, and `dmas`, with which the Agnus sets the pointer back (both together, as before). Natty takes neither; her requests come from her own counter.
- **P2**: `audint` to the interrupt controller, in one half of the clock instead of both, only from the idle state. No new access to the bus; Natty's own INTREQ writes go through the same port as before.
- **P4**: `ldata`/`rdata`, at most 128 of 8192 more. On through the filter (19 bits, full 16 bits fit) and AudioMix / natty_mix, which take CD sound at full 16 bits anyway.
- **C1, C3**: `irq` of the clock goes into ICR bit 2 of its CIA, and from there to INT2 (shared with the disk, the network) or INT6, only with its mask bit set. A program that polls ICR sees the bit without the mask, as on a real one.
- **C2**: `count_ena` only.
- Natty stands on Paula's register inputs and on the sound's sum; none of the six touches the register bus or `data_out`.

### What stays of C2
Any write to CRB with bit 7 clear also starts the clock (AMR's repair for OS 3.1.4's TODA_SAFE); a real 8520 starts at TODLO only. A program that stops the clock, sets the alarm and then clears bit 7 gets a running clock a
little early. Not on the list, and the OS was settled with it, so left.

### What stays of C3: tod3
G05 counted tod3 as right because it is as UAE's; the photo is different, and UAE is wrong there too.  Six rows, blue = no alarm, yellow = alarm; photo: blue, yellow, yellow, blue, yellow, yellow.
Before: all blue (2 right).  Now: all yellow (4 right).  The other two come from two more differences, shown in a trial (chips.sh with FAULT, not committed):
- the real interrupt comes about 15 colour clocks after the write (photo: 45 from the write to the colour, ours 30), so the program's next write goes before it; 8 colour clocks later in a trial: row 1 right;
- the start of the clock by CRB (above); without it row 4 right too, and all six are as in the photo.
Both are for Paul: the first 2 or 3 flip-flops for each CIA (the E clock into cia_timerd), the second needs OS 3.1.4's clock watched on the board.
The edge also sees a clock or an alarm that is equal for a moment while its three bytes are written one by one.  That is how a comparator works, but no photo proves it for the bytes of the alarm.

### Before and after (pictures; lines of 285 that differ from UAE's)
| Program | Before | After | |
|---|---|---|---|
| dmaaud1, dmaaud2 | 6, 6 | 0, 0 | P1 |
| audtim1, 2, 3 | 44, 57, 113 | 33, 28, 0 | P2, P1; audtim1's 49 interrupts all there (37 before) |
| audtim4, 5, 6, 7 | 159, 44, 53, 54 | 15, 33, 15, 1 | P2; audtim4: 887 of 889 interrupts (7 before) |
| dmalen0, dmatim2, dmatim5 | 4, 51, 51 | 2, 42, 45 | P1 |
| dmatim1 | 26 | 30 | better: 204 interrupts (188 before, UAE 202), 6 lines instead of 19 in the audio part; the others are the stripes that the main loop draws, whose place moves with each interrupt |
| todbug1, 3, 4 | 53, 66, 149 | 8, 21, 0 | C1; the colours are the photo's |
| tod4 | 26 | 1 | C2; the photo |
| 0alarm, 1alarm | red | green | C1 and C3: two alarms for each pass, the photo; UAE is red |
| tod3 | 0 | 91 | C3, see above: 2 rows of the photo right before, 4 now |
| tod1, todint4 | 0, 0 | 236, 131 | C3: no photo. One alarm in each pass now, none before or on UAE; the README of vAmigaTS says of tod1 "trigger an interrupt in each frame" |
| index2 (floppy drive) | 285 | 0 | C1: Kickstart 1.3 leaves an alarm of 0 on CIA-B's clock switched on; it comes at 1000 (hexadecimal), 13 frames after the start, on UAE too |
The other 273 programs with a picture are as before.  memspeed1 and 2 have never ended on this bench, before or after.

P4 is not in a picture; `sim/paula_audio` proves it.
