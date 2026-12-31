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

- 2026-12-31: `sim/paula_uae` works: UAE with our Paula, CIAs and ports in it, half a minute for each program, twice (UAE alone, then ours). Pictures beside vAmiga's and
  the photos. The two logs of a sample's bytes are alike but for a fixed 3 colour clocks (1 to 2 of those are the way of measuring).
- The lead from the 8 MB task (audio channel restarted, "one word further"): **ours is wrong, UAE is right**. `restart.s` and `loops.s`: the restart itself is right (same
  line, same first word), but the first pass of every sample is one word short: `paula_audio_channel.v` counts the length down in state 1 (the word that is thrown away)
  and again in state 2. In the manual's state diagram (figure 5-8) the transition 101 to 010 has no `lencount`. Later passes have the right length. Not the DMACON timing.
- 2026-12-31, 06:00: all folders done, 303 of 305 programs compared (296 different names); the list is below.

## For Paul: the list of differences
Our Paula, the two CIAs and the ports as they are today, against photos of real Amigas and against UAE. **Nothing is repaired.** The details are in "Part 2" below.

In short: interrupts, the serial port and the sound DMA are good, better than UAE in a few places. The real faults are small and in two places: how a sound channel starts, and the clock
counter (TOD) of the CIAs with its alarm.

### Worth repairing

| # | What a program sees | How sure | A repair touches (rtl/minimig) | Risk for old games and demos | Advice |
|---|---|---|---|---|---|
| P1 | **The first time a sound sample plays, its last two bytes are missing**, and it repeats that much too early. From the second round on it is right. This is the "one word further" that the 8 MB task saw | certain: the state diagram in the Hardware Reference Manual, and UAE | paula_audio_channel.v line 335, one word (the length is counted down twice at the start) | low: only the first round changes. The notes in paula_audio.v name Turrican 3, Agony, Forgotten Worlds and Gods for this unit: listen to those once | repair |
| P2 | **The Copper writes a sound value itself** (AUDxDAT, without sound DMA): the interrupt comes, but the sample never plays and no second interrupt follows. When the CPU writes it, it works | certain: photos of audtim1 to 7 | paula_audio_channel.v line 127, `& cck` added | low: nothing changes for DMA sound or for the CPU's writes | repair, with P1 |
| P3 | **A channel that controls the volume or the pitch of its neighbour** (ADKCON bits 0 to 7) does nothing here: it is heard as a sound of its own instead, and the neighbour stays as it was | certain: the manual; the file says itself "attached modes are not supported" | paula.v (pass the bits on), paula_audio.v, paula_audio_channel.v: some 50 lines, a few dozen logic cells for each channel | low: only programs that set those bits | repair when someone has time; few programs use it |
| C1 | **The alarm of the CIA clock** at a moment the counter passes a multiple of 4096: a real CIA fires for an older value too, because its carry is slow. We do not. MiSTer names two games without music because of it: **Pit-Fighter and Torvak the Warrior** | certain: four photos (todbug1, 3, 4; todbug2 stays right) | cia_timerd.v line 173, one line (tried in simulation: exactly as the photos in all four). MiSTer's own change is larger and also makes the counter read wrong for a moment, which is not needed for these photos | low to middle: OS 3.1.4 was once sensitive here (its clock gained time): look at the Workbench clock for an hour | repair |
| C2 | **Setting the alarm starts a stopped clock.** Writing the low byte of the alarm is taken as the start signal for the counter | certain: photo of tod4 | cia_timerd.v line 103, `tlo && !crb7` | low, the same file and test as C1 | repair, with C1 |
| C3 | **The clock is written with the very value of the alarm** (or the alarm with the value of the clock): a real CIA gives its interrupt at once, we wait for the next time round | certain that an interrupt comes: photos of 0alarm and 1alarm; WinUAE does it on the write of the low byte | cia_timerd.v line 173 again | low to middle: it can only add interrupts | repair, with C1 |

### Real, but small: repair only if you want to

| # | What a program sees | How sure | A repair touches | Risk | Advice |
|---|---|---|---|---|---|
| P4 | Full volume (64) is played as 63: 1.6 % or 0.14 dB softer, nobody hears it | certain: the manual; measured for all values | paula_audio_mixer.v | very low | with P1, if it costs nothing |
| C4 | A program switches a CIA interrupt off while it is waiting to be served: a real CIA goes on asking until its register is read, we stop at once | certain: photo of ciaack1 | cia_int.v, a stored bit 7 | middle: more interrupts than today for programs that are careless with it | leave, unless a game is found |
| C5 | A CIA timer gives its interrupt 2 to 3 E clocks (3 to 4 microseconds) too early after a start; its period is right | certain: photo of timer1; how much exactly, 2 or 3, cannot be seen | cia_timera.v, cia_timerb.v, cia_int.v | middle: Risky Woods and Crystal Kingdom Dizzy were repaired in these files. The CPU here is so much faster that the first 4 microseconds say little | leave |
| C6 | The port registers of the CIAs give back what is on the outside, also for bits that the program made outputs. A real one gives back what was written | certain: photos aprab3, bprab3 | ciaa.v, ciab.v, two lines each | low | optional |
| C7 | The free pins of CIA B: "data carrier detect" and "data set ready" always read as connected (0). A real Amiga with nothing in the port reads 1 | certain: photo bprab0 | minimig.v line 1011 | middle: terminal programs may now count on it | leave |
| C8 | The clock of CIA A counts about 50 colour clocks (14 microseconds) too late in the frame, that of CIA B about as much too early in the line | certain in direction: photos todcntA1, todcntB1; the size is an average | ciaa.v, ciab.v, a delay | low to middle (The Cure and OS 3.1.4 were settled here) | leave |

### Not built at all (known, and on purpose or never needed)
- **Analogue joysticks and paddles** (POT0DAT, POT1DAT): always 0. A real Amiga counts the lines, also with nothing connected (photos pot0dat3, 4, 6, cmp0hi). The button bits beside them
  read "not pressed" always, where a real one reads 0 after a measurement was started (photos potgo1, 2). Ours is the friendlier one. Leave.
- **The CNT and SP pins of the CIAs** and so the serial register of CIA B and a timer that counts pulses of the printer port (photos cnt2, ser1 to 7). UAE has not got them either. Leave.
- **Disk**: the firmware delivers whole tracks from ADF files, so what a program can see of a real drive is made up: DSKBYTR has no data byte and always says "byte ready" (needed by Kick Off 2) and
  "sync found"; the index pulse comes every 10 frames, not at a place on the track; the drive is "ready" at once, also without a disk; a sync interrupt comes once a frame while the motor runs.
  Loaders that read the disk byte by byte with the CPU, and protections that measure a track, cannot work; no ADF holds what they need. One thing is simply missing: **a disk read of
  length 0 gives no "block finished" interrupt**; a real one gives it at once (photo read1). By reading the code, not by running it.
- **A clean silence** (AMR's change): when the sound DMA stops, our output goes to 0 at once; a real Amiga plays the word to its end and holds the last value. After a very short stop we stay
  silent up to one and a half words longer. On purpose, against clicks. Leave.

### Good: nothing to do
- **Interrupts** (INTENA, INTREQ, their levels and moments, clearing in every order, the vertical blank): 69 of 86 programs give the same picture as UAE; three of the rest come from C4 and C5, the others
  are one instruction apart, at a limit where a real one also flickers.
- **Serial port, sending**: ours is better than UAE. In 21 of 22 programs they differ; in those looked at beside the photo (txirq) ours shows the photo's picture and UAE loses interrupts.
- **Sound DMA**: the turns, the periods below 124, length 0, restart, and the interrupts: with P1 and P2 repaired in a copy they come where UAE's come, and in dmatim5 where vAmiga's come, where UAE is wrong.
- **CIA timers**: one shot, start by writing the high byte, reload, B counting A, reading while they run. **Clock**: the latch while reading (latch1 to 9).

### What is needed from Paul
Which may be repaired? My advice: **P1 with P2 (and P4)** as one small commit, **C1 with C2 and C3** as another, then P3 when there is time. All in all fewer than 20 lines without P3. P1, P2, C1 and C2 have
already been tried in a copy of the files (`sim/paula_uae`, set `r_all`): the pictures become those of UAE or of the photo.

## Part 2: details

### How it was compared
FS-UAE with the cycle-exact 68000 runs each program twice: alone, and with our Paula, CIAs and ports (Verilator) in place of its own. Same CPU, same Agnus, so a difference is a difference of
these chips. Then vAmiga's picture and the photo of a real Amiga. Accuracy: our interrupts reach UAE 1 to 3 colour clocks later than its own by the way of measuring; smaller differences than that were not counted.

**Can the bench see faults?** Four were planted in copies: a sound period one longer (every interrupt of `loops` one colour clock later for each period), a CIA timer one longer (`timer1`: from
-15 to -10 colour clocks), an alarm one off (`0alarm`: 12 lines), a wrong volume step (`volume.sv`). All were seen.

### Counts
Our chips against UAE's own, whole pictures; every line of the picture must be the same to count as "same":

| folder | programs | compared | same | different | why they differ |
|---|---|---|---|---|---|
| Paula/Audio | 30 | 30 | 9 | 21 | P1: dmaaud1, 2. P2: audtim1 to 7. P3: irqmod2 to 4 (dmamod1 to 4: same picture, but the sound is not in it). irqaud1, irqmod1, dmatim1 to 6, dmalen0: 2 to 3 clocks, the measuring |
| Paula/Interrupts | 86 | 86 | 69 | 17 | below |
| Paula/Registers | 2 | 2 | 2 | 0 | |
| Paula/Drive | 19 | 19 | 10 | 9 | says nothing, below |
| CIA/CIA | 60 | 60 | 28 | 32 | C5, C6, C7 |
| CIA/TOD | 33 | 33 | 16 | 17 | C1, C2, C8 (C3: ours and UAE alike, the photo not) |
| Mainboard/Ports | 36 | 36 | 15 | 21 | 20 analogue inputs, 1 keyboard |
| Mainboard/UART | 22 | 22 | 1 | 21 | UAE is wrong: below |
| Memory | 17 | 15 | 15 | 0 | says nothing, below |

"Different" does not mean "ours is wrong": in the serial programs ours is the better one.

### Sound
- **P1.** `sim/paula_uae/loops.s`, dmaaud1, dmaaud2. In state 1 the word that is thrown away is counted (line 335, `lencount = ~lenfin`), and in state 2 the first real word again. Figure 5-8 of the
  manual has the count only from 000 to 001 and at a word's end. With `lencount = 1'b0` there, the bytes of `loops` are UAE's. dmaaud1: every interrupt exactly one word early (8.95 lines) without it, UAE's picture with it.
- **P2.** The state machine steps in the half of the colour clock with `cck` = 1. The Copper writes in that half, so AUDxDAT is seen in the other: `intreq` sets the interrupt's bit there at once, and when the
  step comes the bit forbids it ("interrupt pending"), so the channel stays idle. The CPU writes in the other half and has no trouble. In `agnus_copper.v` and `minimig_m68k_bridge.v` the halves are the same as in
  the bench. audtim1: UAE 49 interrupts, ours 37, with `& cck` 49. In audtim2 to 7 ours missed up to 882 of 889; with the repair all but 1 or 2 are there, 3 colour clocks later than UAE's (the measuring).
- **P3.** irqmod2 to 4 (40 lines): the interrupts of channel 1, whose pitch channel 0 should set, come at another pace: 213 in UAE, 69 with ours. The pictures of dmamod1 to 4 do not show the sound.
- **P4.** `volume.sv`: 128 of 8192 at most, for volume 64 only.
- UAE is wrong, ours is right: dmatim5 (vAmiga's picture = ours with P1 and P2).

### CIAs
- **C1.** Bits seen in the photos: todbug1 9 7 5 3 1 0, todbug2 7 5 1, todbug3 10 9 8 7 6 5 2, todbug4 blue. Ours: 0; 7 5 1; 5; black. With the one line of `r_all` all four are the photos'. UAE 3.3 itself
  misses one bit in todbug2 and in todbug3.
- **C2.** tod4: in the photo only the first row is yellow; ours has rows 4 to 6 as well. With the repair UAE's picture, but for 1 line.
- **C3.** 0alarm, 1alarm: green in the photo (twice as many alarms), red with ours and with UAE 3.3. Not tried in a copy.
- **C4.** ciaack1: 158 interrupts of the CIA in UAE that we do not give; the photo is UAE's. `irq` of ours falls with the mask; a real one keeps bit 7 until the register is read.
- **C5.** timer1 (yellow begins at 132 in the photo, 159 in UAE, 75 with ours, in small pixels, 20 to an E clock), timer2 to 5c, autostart1 to 4, cont1 to 4, ciaa1 to 3, ciab1, ciab2, cnt3b to d: the same picture,
  a little earlier. UAE is itself 1 E clock too late.
- **C6.** aprab3 and bprab3: DDR = output, 0 written, the pin held high from outside. Photo 0; ours the pin (also SEL, POUT, BUSY).
- **C7.** bprab0 to 2, bprab4: bits CD, CTS, DSR.
- **C8.** todcntA1: photo line 5 clock 207, ours 6/45, UAE 5/32. todcntB1: photo 5/113, ours 5/63, UAE 5/51. todirqA1: photo 6/88, ours 6/123. todirqB1: photo 6/105, ours 5/140. toddelay2 and 3 show the
  same for CIA B in a second way: read at clock 39 and 59 of a line, a real one has not counted that line yet (3), ours has (4). The rest (todint2, 3, todpulse1a, 1b, 2b, tod2) are this too.
- cnt2, ser1 to 7, cnt1: the photos differ from ours and from UAE in the same way: neither has CNT and SP.

### Interrupts, serial port, ports
- Interrupts that differ: ciaack1 (C4), intreqcia0 and 5 (C4, C5), basicint2 and 6, int2 to 4, double0 to 6 (the interrupts are 1 or 2 clocks later, the measuring: one instruction earlier or later at the limit), flicker, flicker2 (the real
  machine changes between both pictures).
- Serial: tbeirq1 to 6, tsre0 to 9. Share of the picture that differs from vAmiga's: about 0.10 for ours, up to 0.22 for UAE. txirq2, 3 and 5 decide it: the photo shows
  the second group of interrupts, ours has it, UAE loses it (52 of 272 in txirq3, 110 of 330 in txirq5).
- Ports: joy0dat, joy1dat, joytest1 and the button bits are the same. The 20 others are the analogue inputs: POT0DAT and POT1DAT are 0; POTGOR reads $5500 at rest (photo potgo0: $0500) and after a START
  (photo potgo1, 2: $0000). noack1 differs because the bench has no keyboard.

### What was left out, or says nothing
- **Drive** (19): the disks in this bench are UAE's, so these pictures say nothing about `paula_floppy.v`; what is said above about disks comes from reading it (and photo read1).
- **Memory** (17): nothing of these chips takes part; memspeed1 and 2 were not run, the 15 others are the same, as they must be.
- 7 programs exist twice under the same name (old copies of ciab1, cnt1 to 6): run once.
- **Not checked**: the programs on our whole machine (`sim/kick`); that the chips are wired in the bench as in `minimig.v` was only read, line by line. The keyboard, serial input, the disk on real tracks,
  the filter and the mixer behind Paula. Nothing was heard, only bytes and clocks compared. No repair was tried on a game, and none on the FPGA. That P1 changes nothing for Turrican 3 and the
  others is an expectation.
