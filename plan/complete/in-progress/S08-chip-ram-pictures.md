# S08 EAGA: chip ram pictures

What, test and gate: `plan/complete/eaga.md` section 7, row S08.  **First step (measure and design, no RTL): done 2027-01-01, branch cc-s08.  Waits for a decision: build it or drop it.**

**Correction (G02, 2026-12-30):** the plan to fetch through "the SDRAM port again" is slot 2 of `sdram_ctrl`, and slot 2 must never use a bank the chipset uses (bank 0; with 8 MB chip RAM bank 1 as well).
Pictures in chip RAM must be fetched in slot 1, behind the chipset.

## In short

- **Room: enough.** Slot 1 always has at least 48 % of its rounds free, 3.4 of 7.1 million a second, whatever the chipset does: Agnus uses at most every second round. 640x360 in 16 bits needs 1.44 million at our 50 Hz.
- **It fits** up to 640x400 in 16 bits with a large reserve; up to 848x480 in 16 bits and 1024x768 in 8 bits in every load measured.
- **Cheap: about 80 LUTs** (yosys, a trial version: 79), 37 flip-flops, no block RAM. No change in `sdram_ctrl`, none in Agnus.
- **Use: little but real.** Of the programs on this PC that show SAGA pictures, two and a game engine put them in chip RAM. On our machine they run with nothing to see.
- **Advice: build it, small and last in line;** drop it if the image does not fit or misses its timing.

## 1. What slot 1 has free (measured)

Whole machine (`sim/kick`, `ROM=slots`, recorder `slots.sv`): 42 steps, each a picture long, in four set-ups (2 MB and 8 MB chip RAM with everything above 2 MB; Turbo Kickstart off and on), 168 recordings.
Free rounds in per cent, from all four; "Agnus" is bitplanes, sprites, blitter, Copper and sound:

| Screen | CPU idle | CPU writes or copies chip RAM | CPU reads ROM | CPU copies SDRAM Fast RAM (2 MB) | blitter A-D, Copper list, 4 channels, CPU writing | the same, blitter in front of the CPU |
|---|---:|---:|---:|---:|---:|---:|
| none | 97 | 76-81 | 90-91 | 80 | - | - |
| hires, 4 planes, FMODE 3, pointer (as Workbench) | 89 | 70-74 | 82-83 | 72 | 48 | 48-49 |
| lores, 8 planes, FMODE 3, 8 sprites of 64 | 87 | 69-73 | 80-81 | 71 | 48-49 | 48-49 |
| hires, the same | 80 | 64-68 | 73-74 | 66 | 48 | 48-49 |
| super hires, the same | 67 | 58-60 | 62 | 59 | 48 | 48-49 |
| hires, 4 planes, FMODE 0, 8 sprites of 16 | 65 | 57-59 | - | - | 48 | 48-49 |

- The poorest single chipset line of all has 48 % free as well. The longest time without a free round is 7 rounds (1 us), and then the CPU copies SDRAM Fast RAM.
- Why 48: a round is half a colour clock, Agnus and the CPU on the chip bus together get at most one access a colour clock. Refresh takes the other 2 %.
- 2 MB or 8 MB makes no difference that matters: 48 % at the least in both.
- **Not in these figures:** a real Workbench (the row "as Workbench" stands for it; the run with Kickstart was stopped at 0.7 s, before its picture, to free this PC; up to there 80 % free),
  and three users that go before or beside a picture: Natty (11 MB/s at most, one round in ten), CD sound (one in 600), the OSD's CPU (the bench has a stub for it, so its share is not known). For them the table below has its reserve.

## 2. Which sizes fit

Million rounds a second at 50 Hz, for each of Apollo's sizes on our raster (`eaga_raster.v`), against the recordings round by round, with the FIFO of today (124 lines, 1,984 bytes), worst of 168 recordings x 4 positions:

- **yes** (bold): also when somebody else takes every fourth round, in the worst case half of what is free
- yes: in every recording
- quiet: on a Workbench screen with the CPU idle, not in every load
- no: not there either

| Size | | 8 bit | 15/16 bit, YUV | 24 bit | 32 bit |
|---:|---|---|---|---|---|
| 1 | 320x200 | 0.20 **yes** | 0.40 **yes** | 0.60 **yes** | 0.80 **yes** |
| 2 | 320x240 | 0.24 **yes** | 0.48 **yes** | 0.72 **yes** | 0.96 **yes** |
| 3 | 320x256 | 0.26 **yes** | 0.51 **yes** | 0.77 **yes** | 1.02 **yes** |
| 4 | 640x400 | 0.80 **yes** | 1.60 **yes** | 2.40 yes | 3.20 quiet |
| 5 | 640x480 | 0.96 **yes** | 1.92 yes | 2.88 quiet | 3.84 no |
| 6 | 640x512 | 1.02 **yes** | 2.05 yes | 3.07 quiet | 4.10 no |
| 7 | 960x540 | 1.62 **yes** | 3.24 quiet | 4.86 no | 6.48 no |
| 8 | 480x270 | 0.41 **yes** | 0.81 **yes** | 1.22 **yes** | 1.62 yes |
| 9 | 304x224 | 0.21 **yes** | 0.43 **yes** | 0.64 **yes** | 0.85 **yes** |
| 10 | 1280x720 | 2.88 quiet | 5.76 no | 8.64 no | 11.52 no |
| 11 | 640x360 | 0.72 **yes** | 1.44 **yes** | 2.16 yes | 2.88 quiet |
| 12 | 800x600 | 1.50 **yes** | 3.00 quiet | 4.50 no | 6.00 no |
| 13 | 1024x768 | 2.46 yes | 4.92 no | 7.37 no | 9.83 no |
| 14 | 720x576 | 1.30 **yes** | 2.59 yes | 3.89 no | 5.18 no |
| 15 | 848x480 | 1.27 **yes** | 2.54 yes | 3.82 no | 5.09 no |
| 16 | 640x200 (rows twice) | 0.80 **yes** | 1.60 **yes** | 2.40 yes | 3.20 quiet |
| 17 | 1920x1080 | 6.48 no | 12.96 no | 19.44 no | 25.92 no |
| 18 | 1280x1024 | 4.10 no | 8.19 no | 12.29 no | 16.38 no |
| 19 | 1280x800 | 3.20 quiet | 6.40 no | 9.60 no | 12.80 no |
| 20 | 1440x900 | 4.05 no | 8.10 no | 12.15 no | 16.20 no |
| 21 | 720x405 | 0.91 **yes** | 1.82 yes | 2.73 quiet | 3.65 no |

The bound is about 52,000 lines of 16 bytes a picture, 2.6 million rounds a second: the sound port never takes two rounds in a row (`aud_slot1req`), and the CPU's accesses do not keep to the chipset's half. Without that
bound 640x480 and 640x512 in 24 bits would fit too; not worth a change in `sdram_ctrl`.
**Buffer:** today's FIFO is more than enough. In the bold sizes of 16 bits it never falls below 116 of 124 lines; with 32 lines everything marked yes but 1024x768 in 8 bits still fits.

## 3. What Apollo's card does, and who needs it

- **No limit.** Chip, Fast and video RAM are the same chips at the same speed; the chunky plane is "a linear framebuffer in any RAM" (knowledge base, `core/saga-registers/chunky-plane.md`, `hardware/v4-generic/memory.md`).
  No page, register text or source on this PC names a size or format that chip RAM does not allow. Its advice is `MEMF_ANY`. So an author never notices that his picture lies in chip RAM.
- **Programs on this PC that write `$DFF1EC`**, and where their picture lies:

| Where | Programs |
|---|---|
| any memory or Fast RAM (here: DDR3, works) | Apollo's P96 driver 1.56, ApolloLib and ApolloDemo, SAGAModes, the Maggie library's C samples, TrackRacer, MaggieZoom, IceDrake, TheBadDemo, `saga_example`, PrismRTG, the Duke3D port |
| **chip RAM** | **AmiWorms** (640x480, 8 bit, three pictures in a chip section); the **shell template** of the same author, in two versions (320x256, 8 bit), from which other programs start |
| **chip RAM first**, Fast RAM only when that is full | **SandCastle's game player** for the V4 (640x400, 16 bit, two pictures; "the V4's extra chip memory"), so every game made with it |
| not found out | the VCMI port, le3d, `mandel` |

  All three would be in bold in the table. Read in their sources only: whether they run on our machine otherwise is not tested.
- **Today** the address counts as outside: the P96 screen or the chipset's picture stays, the program runs on unseen.
- Without hardware: a chip section can be made an ordinary one by one bit in the program file; SandCastle asks at run time, there only its author can help.

## 4. Design

**The way.** `eaga_fetch` stays as it is up to the request; in a picture in chip RAM its requests go to the sound port of `sdram_ctrl` instead of the DDR3.

| Part | Change |
|---|---|
| `eaga_pixel.v` | `in_chip`: $000000-$1FFFFF, with `chip8m` to $7FFFFF; taken at the picture's start like the board |
| `eaga_fetch.v` | `c_req`, `c_addr` out; 8 words of 16 bits in, two of them one word of the FIFO (the only real cost: a 32-bit choice before the FIFO); the next line is asked for after the eighth word |
| `natty_mem.v` | a third user of the sound port, by the hand-over that is there: after each burst Natty or CD sound goes first if it waits |
| `eaga_prog.v` | an address in chip RAM is shown |
| `minimig_virtual_top.v` | the wires; `EAGA_CHIP`, 0 by default: 0 leaves all of it out |
| `sdram_ctrl.v`, Agnus | **nothing** |

**Place in line:** chipset, refresh, the OSD's CPU, the CPU's writes and reads, then sound and picture. So the chipset keeps its clock-for-clock behaviour also while such a picture is on, and nobody waits longer than today, except sound: one line.
Behind the CPU is enough: in no recording was there more than 1 us without a free round, and the FIFO lasts about 70 us at 640x400 in 16 bits. No "urgent" signal needed.

**When the FIFO runs dry** (the sizes marked quiet or no): `eaga_unpack` goes on with the words it has, so pixels repeat, the right part of the row is missing, the next row is right. After more than seven such rows at once the
picture is shifted until the next one begins. Nothing waits for the picture, so nothing can hang. A burst still under way at a picture's end falls into the blank and is dropped.
No check of size and format: a program that asks for 1280x720 in 16 bits from chip RAM gets a broken picture, as the table says.

**The CPU's cache:** nothing to do. The core never keeps chip RAM data (`ap68080.sv`, `region()`: `data = fast`; only code), its stores there go out over the chip bus in order, and a store to `$DFF1EC` comes behind them.
The blitter and the Copper write straight to the SDRAM. This is simpler than Fast RAM. `hold` in `eaga_prog` stays as it is: no write-through for such a picture.

**Cost** (yosys, trial version in a scratch folder, written to count LUTs, **not simulated**):

| Block | before | with | |
|---|---:|---:|---:|
| `eaga_pixel` with the fetch | 313 | 377 | +64 |
| `natty_mem` (`COH=1`) | 137 | 151 | +14 |
| `eaga_prog` | 123 | 124 | +1 |
| together | | | **+79 LUTs, +37 flip-flops, 0 block RAM, 0 DSP** |

Expect 70 to 110 in Vivado. i12t has 50,676 LUTs and 15,632 of 15,850 slices (98.6 %): 80 LUTs should find room, but nobody can promise it; the trial image decides. Timing: the sound port's address gets one more source in the LUT it has; the FIFO's input one more.
**Cheaper:** there is no useful smaller form. Leaving out 8 MB, or sizes over 640x400, saves 3 to 5 LUTs: the cost is in the data path, which every size needs.
**Not included:** pictures in SDRAM Fast RAM (Zorro II, the SDRAM Zorro III board). `MEMF_ANY` gives DDR3 first; it would need the combined writes to be waited for. Nobody asked for it.

## 5. Advice

**Build it, as the last part before the clean-up, when an image has room for it.** For: the register model is then complete, such pictures no longer stay invisible without a word, it is small, touches neither Agnus nor the SDRAM controller, and the bandwidth question is
answered. Against: two known programs and one engine, none of them tried here, and every LUT counts at 98 % of the slices. It should push nothing else out: if the trial image needs more than one build to meet timing, leave it out, switch 0.
If it is dropped: a line in the EAGA text ("pictures must lie in Fast RAM") and a line in `EagaTest`.

**If it is built, the test:** `EAGA_CHIP=0` the same netlist as before; `sim/kick`: pictures of a bold, a "yes" and a "no" size beside step 135 and 145, compared with the memory word for word, with Natty and CD sound, 2 and 8 MB, flips by CPU and Copper, chip to
DDR3 and back; recordings of `slots.sv` with and without the picture: Agnus's and the CPU's letters the same; wrong on purpose: bank bit missing, hand-over in the middle of a burst, no drop at the picture's end. `EagaTest`: one picture in chip RAM.

## Progress

- 2027-01-01: bench files `sim/kick/slots.c`, `slots.sv`, `slots_fit.c` (README there), measured on VM 1; design above. No RTL.
- The four logs of the 8 MB runs end in "KICK FAIL: 0 resets, not 8": PARAM bit 2, which then chose the memory above 2 MB, is memtest's "with resets" for the bench. The recordings are complete (last step $70). It is bit 3 now.

## Result
