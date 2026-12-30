# EAGA (Extended AGA): one screen for RTG and for programs written for SAGA (S01, 2026-12-30)

**Decision: there is one screen unit, EAGA (`rtl/eaga`, switch `EAGA`, default 0), with one set of registers and two doors.** Apollo's SAGA addresses (`$DFF1EC` and the others) are one door, the window our driver uses
(`$B80100`) the other. Whoever writes last is shown, as on an Apollo card, where the graphics driver writes the same registers. No second fetch, FIFO, palette or raster: a screen of its own for SAGA programs
would repeat at least the 569 LUTs these and the pointer take now.
Cost: **+255 LUTs (155 to 540) and no block RAM** for what the samples and Apollo's P96 driver need. Two later parts are optional: Apollo's new pointer (+110, +0.5 block RAM) and pictures in chip RAM (+110). All of it: **+450 (275 to 840)**.
Agnus and Denise do not change.

Marks: **M** measured in image m6a (Vivado), **Y** a sketch through yosys, **C** calculated, **E** estimate, **S** a source. Yosys against Vivado on our present RTG blocks: 0.75 to 1.3 times,
but the FIFO took three times as much in the image (34 against 103).

## 1. Registers and modes

| Address | What | Decision |
|---|---|---|
| `$DFF1EC` L | picture address, any Amiga address | taken when the low word (`$1EE`) arrives, so a picture never starts with half an address |
| `$DFF1E6` W | bytes skipped after a row, signed | next row = row + width x bytes a pixel + this |
| `$DFF1F4` W | mode: high byte size, low byte format | `$0000` = the chipset's picture (S: ApolloOS, Apollo's P96 driver and `sagacard` all write 0 to switch their screen off) |
| `$DFE1E6`, `$DFE1EC`, `$DFE1F4`, `$DFE1D0`, `$DFE1D2` read | the last value written | needed: every sample saves and restores through them |
| `$DFF388` L | palette `[number,R,G,B]` | the RTG palette's RAM, one table for both |
| `$DFF204` L, read | line the screen is at, bits 19-8 | read by Apollo's P96 driver; from the raster's own counter |
| `$DFF1D0/1D2` | pointer position; every driver writes X + 16, Y + 8, and 16383 to hide it | subtracted again; bit 13 set = hidden |
| `$DFF800-83F`, `$DFF3A2/3A4/3A6` | old pointer: 16x16, 2 bit, three 12-bit colours | **yes**: `vampiregfx.card` uses it. A second door to our sprite |
| `$DFF390` W, `$DFF394` L, `$DFF3A8/3AA` | new pointer: 32x32, 8 bit, half transparent; start 0-511, then data, the address counts up; 256 colours | optional, S07: for ApolloOS and ApolloLib programs |
| `$DFD000` | the new pointer's image at an earlier address | with S07, about 10 LUTs |
| `$DFF1F6` | ApolloOS writes 1 with each pointer move, no document says why | ignored |

How they arrive. Registers up to `$DFF1FF`: a **read-only tap on the chipset's register bus** (`reg_address`, `custom_data_in` in `minimig.v`), so the CPU and the Copper both reach them.
Registers above it and the reads at `$DFE1xx`: the CPU port that Honig has (`honig_port` in `TG68K.vhd`), because the chipset sees only address bits 8-1 and would take `$DFF388` for a colour register.

**Apollo's P96 driver decides** (`vampiregfx.card` 1.56 of SAGADriver 3.4; it must run unchanged; read from its machine code). It asks `$DFF3FC` for the board; with our answer (5, V4 standalone) it uses only `$DFF1D0/1D2/1E6/1EC/1F4`, `$204`, `$388`, `$3A2-3A6` and
`$800`. Its icon switches the hardware pointer on. **`$DFF1F8` is not needed**: it is a three-wire serial line (data, clock, enable, each with the key `$4343`) that sends 144 bits per pixel clock to the V2's clock generator. That routine, `$DFF300-310` (V2 raster) and `$DFF400` (V2 palette)
are installed only for the V2 boards 1, 2 and 6. The V4 path has Apollo's size numbers built in and does not take them from the settings file. Two things outside this unit: it asks for `MEMF_FAST+MEMF_LOCAL`, which Zorro memory, as far as I know, does not have, so **it may find no memory here** (S06 checks; a small
program can set the bit); and without `vampire.resource` it leaves drawing to Picasso96's CPU routines.

**Old and new Apollo documents** (22 December against 30 December, core 12991): `$DFF390` was "screen mode adjust", now it loads the pointer; `$DFD000`, which the public ApolloOS source writes, now has "nothing there". Apollo is itself unsure of `$DFF390` or `$DFF392`: one constant. Sizes, formats and the rest are the same.

**Sizes.** All 21 of Apollo's. A small table holds the raster of each; writing the mode copies it into the present raster registers. All run at the chipset's PAL picture rate (section 3), since HDMI is
720p50; Apollo runs 12 of them at 60 Hz. The doubled ones (320x200 and so on) need nothing: the HDMI scaler enlarges. 640x200 shows each row twice.

| Format | State | Needs |
|---|---|---|
| `$01` 8 bit, `$02` R5G6B5, `$03` 1R5G5B5, `$05` A8R8G8B8 | yes | what RTG shows today |
| `$04` R8G8B8 | yes | a byte shifter behind the FIFO; it also gives 8-bit pictures a start on any pixel (today: every second) |
| `$06`, `$0E` YUV | **no, black, until the layout is known** | sources disagree: the register list says YUV888, ApolloOS and `sagacard` say 4:2:2 (ApolloOS: `yyyyuuuuyyyyvvvv`); `sagacard` does not offer it for a screen. The conversion itself: 48 LUTs, 4 DSP (Y) |
| `$08`-`$0B` Atari planar | no, black | no known Amiga program |
| 1920x1080 in 24 or 32 bit | no, black | 32 bit needs 415 MB/s of the DDR3's 435 (C); 8 to 16 bit are shown |

## 2. Who is shown

| Event | Result |
|---|---|
| A program writes a mode over a Picasso96 screen, later writes the old values back | its picture, then the P96 screen as it was: the driver's raster stays in its own table and is copied back |
| The same over an AGA screen | the old mode reads `$0000`; writing that back shows the chipset |
| A program only writes `$DFF1EC` on a P96 screen (`ZBuffer_v2`, `ModelViewer`) | works: same register. It reads the P96 picture's true Amiga address |
| Picasso96 switches screens while a program shows its own | Picasso96's screen |
| A crash or reset | reset clears the mode: chipset |

- With a P96 screen `$DFE1F4` reads size 0 with the right format (`$0002`). Apollo's list leaves size 0 undefined and no program has a reason to write it, except to restore. Not a mode of our own: it needs the driver's raster
  behind it; without one it shows the chipset. Rejected: giving Apollo's number for P96 screens of a listed size, since the user's own P96 timings would be ignored.
- The driver keeps its window, with the present meaning, so **driver 0.8 works unchanged, its pointer too,** and old Amiga disks stay usable. It also keeps `$DFF1EC` free for its other effect, the cache push (section 4).
- An 8-bit SAGA program leaves its colours in the palette, so an 8-bit P96 screen has wrong colours after it. The port cannot be read back on Apollo either (S). Accepted.

## 3. Raster, flips, HDMI

**In Apollo's modes the raster follows the chipset's vertical blank.** Programs time themselves with the chipset's interrupt (`AddVBlankInt` in every sample), while our own raster runs beside it at
a slightly different rate; a two-buffer program would tear once every few seconds. So the raster of each size is made as long as the PAL chipset's picture (312 x 7264 = 2,266,368 clocks, C; all 21 come within
400 clocks of it, and that is 749.9 lines of HDMI, inside the +-1 the TV timing allows), and the chipset's interrupt pulse sets it back to the start of its blank. P96 screens keep their own raster and interrupt.

**The picture address is taken at the end of the vertical blank, not at its start** (0.8 ms later). Then both habits are right: "write the address, wait for the blank, draw into the other buffer" and "wait for the
blank, write the address, draw into the other one". The modulo is taken with it: P96 drivers write it after the address. With three buffers any moment is right (Apollo's advice: "You can write there anytime"). No picture is ever half old, half new.

HDMI: **the scaler needs no change.** Its RTL was simulated with 8 of the 21 rasters (320x200, 304x224, 640x360, 1280x720/800/1024, 1440x900, 1920x1080): HDMI frames of 749 or 750 lines, no sync fault, line buffer never overrun; 1280x720 is right pixel for pixel; the taller ones are scaled down and their pictures were not compared.
The three sizes with one clock a pixel come out one pixel to the right, first column black. Today's 1440x900 P96 mode does the same in the same bench, so it is an old fault; S03 repairs it. Not simulated: the other 13, and any raster in step with the chipset.
An NTSC chipset (60 Hz) cannot be followed: the raster then runs free at 50 Hz, three buffers stay right, two can tear.

## 4. Memory

- **Any DDR3 address.** The address is translated once a picture, with the decode that `honig_mem` uses (four fast RAM boards and the card); a picture lies in one board. Not DDR3 and not SDRAM: black, never a wrong read.
- **Chip RAM and the SDRAM boards, last step.** `sdram_ctrl` still has the RTG port that fed the card until 12-19 and `rtg_fetch_sdram.v` still fits it: 16 to 26 LUTs in the controller, about 55 for the fetch, 35 to join (Y, Y, E). It showed 1280x720 in
  16 bit then. It adds a source to the SDRAM address, the worst path of the image, so it waits for C01 and may be dropped. Until then black. `AllocMem(MEMF_ANY)`, what all samples use, gives DDR3 first.
- **The CPU's cache is the real risk.** Fast RAM is copyback: what a program has drawn may still be in the cache, not in the memory we show. Solution with what the core has (`EXT_WRITER`, made for Honig): a store to `$DFF1EC` or `$DFF1F4` first pushes all
  changed lines, as a store to `$DFF2xx` does now (one more address in the core's compare), and while a SAGA picture outside the card is shown stores go straight to memory (`ext_busy`). Always right, no new logic in the cache.
  Price: a program that draws with the CPU in cached fast RAM is up to 9 times slower in that part (M, Masagin session). Programs that draw with Honig pay this already. Picasso96 with our driver pays nothing: the card is write-through anyway. **With Apollo's P96 driver, whose screens lie in
  fast RAM, every program pays as long as such a screen is shown**: it runs, but our driver stays the fast one. Later, if needed: copyback between flips, or write-through for the picture's own pages only (S09).
- **Bandwidth** (C): 640x360 in 32 bit 46 MB/s, 1280x720 in 16 / 32 bit 92 / 185, 1280x1024 in 32 bit 262, of about 435. Honig's speed under 1280x720x32 is half of that without a display (measured in simulation, `doc/honig-memory.md`).

## 5. What goes, is shared, stays

| Part | Decision | LUTs now (M) | after | change (range) |
|---|---|---:|---:|---|
| Row addresses (`rtg_linegen`) | shared; 28-bit address, row length from width and format, the driver's stride kept | 56 | 86 Y | +30 (20 to 60) |
| Fetch (`rtg_fetch_ddr3`) | shared; gives 32-bit words | 185 | 195 E | +10 (0 to 30) |
| FIFO and unpacking (`rtg_fifo`, colour choice in the top) | shared; 512 x 32 in the same half block RAM, byte shifter | 103 | 77 Y | -25 (-40 to 40) |
| Raster (`rtg_crtc`) | shared; follows the chipset, late address | 67 | +7 Y | +10 (10 to 30) |
| Registers, table of 21 rasters, copying, translation, read-back | new | 0 | 117 Y | +125 (100 to 170) |
| CPU port (`honig_port`) | shared; more addresses | 116 | +7 Y | +10 (5 to 50) |
| Palette | shared; second writer | in Akiko | E | +30 (20 to 50) |
| Core: push on `$DFF1EC`/`$DFF1F4` | one compare | - | E | +5 (0 to 15) |
| `$DFF204`, the line counter | new reader | - | E | +15 (10 to 25) |
| Sprite (`rtg_sprite`) | **stays**, with a second door for `$DFF800`, `$DFF3A2-3A6`, `$DFF1D0/1D2` | 158 | +43 Y | +45 (30 to 70) |
| **Needed** | | | | **+255 (155 to 540)** |
| New pointer (`$DFF390/394`, `$3A8/3AA`) | optional; shares position and counters with the sprite; +0.5 block RAM, its colours in the free half of the palette's RAM | - | +120 Y | +110 (80 to 150) |
| Chip RAM and SDRAM boards | optional, last | - | Y, E | +110 (80 to 160) |
| Old raster through BEAMCON0 (`NOCRTC`), `VideoStream` for RTG | goes; nothing has used it since the raster of our own | in the top | E | -25 (-40 to -10) |
| **All** | | | | **+450 (275 to 840)** |
| Blitter (`rtg_blit2`) | **stays** | 1,081 | | 0 |
| Honig's memory side, DDR3 scheduler | stay | 367, 1,078 | | 0 |

- **Blitter not merged into Honig**: Honig has no 8-bit target, cannot copy upwards over itself, and does no text, patterns or lines, which P96 needs. They share the memory port already. One queue for both might save 200 (E, space idea 7); that is a task on its own.
- **New pointer**: one colour look-up for the pointer and one for the picture need two clocks a pixel; the three sizes with one clock a pixel (`$11`, `$12`, `$14`) show half transparent as solid. Bit 7 of the second byte = solid: a guess that fits both sources (ApolloLib writes `$FF` for solid and `$00` for half, ApolloOS `$AA`).
- **For Natty, our audio unit compatible with Arne (A01)**: the scan-out's DDR3 port can take a second reader with one tag bit, and the address translation is a module to reuse. 16 voices need under 6 MB/s (C).

## 6. What would break this, and what I could not find out

| A program that ... | Result here |
|---|---|
| shows bitplanes, AGA sprites or the Copper's colours **over** a chunky picture | not shown: our chunky picture covers the chipset's. Whether Apollo mixes them: **not found in any document**. If it does, it needs both pictures in step: a task of its own |
| counts on 60 blanks a second in a 60 Hz mode | runs at 50 (17 % slower); on Apollo I do not know whether the interrupt follows the mode |
| shows 1280x720 in YUV, or an Atari format | black |
| changes the 8-bit palette by the Copper (Apollo's 32-bit Copper move after FMODE bit 4) | no change of colour, and the list goes wrong from there: that Copper is a change of Agnus. `$DFF1xx` by the Copper works |
| uses `$DFF380/384` (chipset palettes), PIP, zoom and scanlines (`$DFF3EC/3EE`) | as now; `$DFF380` still hits COLOR00. X01 |
| draws its own pointer the new way (ApolloLib, ApolloOS) | no pointer until S07 |
| reads other registers at `$DFE0xx`/`$DFE1xx` | not the value written; X01 |
| writes to the visible picture with the CPU | right, at write-through speed (section 4) |

Also unknown: when exactly Apollo takes `$DFF1EC` (I take "once a picture" from "write there anytime"); what it shows for undefined modes; the layout of both YUV formats. A V4 owner's probe or the Apollo team can answer all of these (I02 of Honig has the probe).
Not checked: timing in Vivado (the slices are 93 % full); the shortened line when the chipset's pulse resets the raster, through the scaler (first test of S03).

## 7. Tasks

Each is behind the switch `EAGA`, 0 = the image of today; each leaves a working image. An image is worth building after S05 and after each optional part.

| Task | What | Test | Gate |
|---|---|---|---|
| **S02** One pixel path | rows, fetch, FIFO with 32-bit words, bytes and 24 bit, any DDR3 address; the driver's registers as they are | `sim/rtg_ddr3` all legs, picture equal to the old path pixel for pixel in 8, 15, 16, 32 bit; new: 24 bit, odd start, negative modulo; 1280x1024x32 with blitter, Honig and CPU, no empty FIFO | +60 LUTs, 0 block RAM; if 1280x1024x32 or 1440x900x32 runs dry: black, as 1080p |
| **S03** Raster | table of 21 sizes, the copy, following the chipset, late address | `sim/hdmi_upsample/crtc_run.sh` with the 21 sizes in step with the PAL chipset: size, every pixel once, HDMI frame 750 +-1 lines; first column of the one-clock sizes; two-buffer flip in both orders, no torn picture; mutants: early address, no following | +90 LUTs |
| **S04** Cache (AP68080 session) | push at `$DFF1EC-1EF`/`$DFF1F4`, `ext_busy` for a picture outside the card | the core's cache bench and `sim/ddr3_cpu`: draw cached, flip, DDR3 equals the drawing when the address is taken; mutants; clock for clock the same with a P96 screen | +15 LUTs, core timing not worse |
| **S05** Registers | tap, port, read-back, palette, last writer, restore of the driver's screen, `$DFF204`, the old pointer's door | bench plays the writes of `StaticCube`, `AsmSample`, `ZBuffer_v2`, driver 0.8 and `vampiregfx.card`, in turn and mixed; half an address; a byte write; `sim/rtg_sprite` for both doors, hidden at 16383; HONIG tests unchanged | +210 LUTs; S02 to S05 together 540 at most, else stop and report |
| **S06** Programs on the board | Apollo's 10 samples and **`vampiregfx.card` 1.56, unmodified**; the samples beside our RTG versions (same pictures); a test program: 21 sizes x 5 formats, read-back, flip with 2 and 3 buffers | the owner looks; the driver finds memory and shows its pointer; P96 modes, Mesh, Garden, an AGA game as before | no RTL |
| **S07** New pointer (optional) | `$DFF390/394`, `$DFD000`, `$DFF3A8/3AA` beside the sprite; last image written is shown | `sim/rtg_sprite` for the third kind; edges; half transparent; an incomplete image, then a new start address | +150 LUTs, +0.5 block RAM |
| **S08** Chip RAM and SDRAM boards (optional) | the SDRAM port again | `sim/rtg_vram`, `sim/sdram_coherency`; 640x360x16 from chip RAM with 8 bitplanes and the blitter running | after C01; +160 LUTs; SDRAM path not worse, else drop it |
| **S09** Optional | copyback between flips or write-through by page; YUV once its layout is known; removal of the `NOCRTC` path | CPU-drawn picture 2 times faster than S04; no old line on the screen | -25 to +100 LUTs |

Then X01 (PIP, `$DFF380/384`, zoom). PIP can wait: Apollo now tells programs to use a library for it, never the registers. A picture in picture is a second reader on the same port, with its own FIFO; not sized here.

Sources: `ApolloKnowledgeBase/core/saga-registers`, our copy (62ec7f3) and 3d0baf57 of 30 December; flype44/Vampire `VIDEO/sagacard` at 0b231e3c; SAGADriver 3.4 (nothing copied); ApolloOS `arch/m68k-amiga/hidd/sagagfx` at 1424cf33 (read only, nothing copied); the samples of `MaggieLibrary-0.5.3` (MIT); `findings/rtg-review/{r9-crtc,rtg-ddr3,sched-tuning}.md`;
`findings/hdmi/native-scaler-plan.md`; `plan/honig/done/M05`, `ideas/I06`; m6a's `util_hier.rpt`. Sketches were throw-away; their sizes are in section 5.
