# EAGA (Extended AGA): one screen for RTG and for programs written for SAGA (S01, 2026-12-30, second version)

**Decision: one screen unit, EAGA (`rtl/eaga`, switch `EAGA`, default 0), with one raster, fetch, FIFO and palette and two sets of registers in front:** Apollo's addresses (`$DFF1EC` and the others) and the window our
driver uses (`$B80100`). Whoever took the screen last is shown, as on an Apollo card. A second screen would repeat at least the 569 LUTs these parts take now.
Cost: **+470 LUTs (305 to 820), +435 flip-flops, 4 DSP, no block RAM** for what the samples, Apollo's P96 driver and the MPEG player RiVA need. The new pointer (+110) and pictures in chip RAM (+110) come after it. All of it: **+665 (425 to 1,120)**.
Agnus and Denise do not change, and old software must not notice EAGA (section 6).

Marks: **M** measured in image m6a (Vivado), **Y** a sketch through yosys, **C** calculated, **E** estimate, **S** a source. Yosys against Vivado on our present RTG blocks: 0.75 to 1.3 times, but the FIFO took three times as much (34 against 103).

## 1. Registers and modes

| Address | What | Decision |
|---|---|---|
| `$DFF1EC` L | picture address, any Amiga address | taken when the low word (`$1EE`) arrives |
| `$DFF1E6` W | bytes skipped after a row, signed | next row = row + width x bytes a pixel + this |
| `$DFF1F4` W | mode: high byte size, low byte format | valid only if size (0-21) and format are both in Apollo's list; **everything else counts as 0** |
| `$DFE1E6/1EC/1F4/1D0/1D2` read | the last value written | every sample saves and restores through them |
| `$DFF388` L | palette `[number,R,G,B]` | the RTG palette's RAM, one table for both |
| `$DFF204` L, read | line the screen is at, bits 19-8 | from the raster's counter, for Apollo's P96 driver |
| `$DFF1D0/1D2` | pointer: drivers write X + 16, Y + 8; 16383 hides it | subtracted again; a value outside -2048 to 2047 = hidden (S07; before: bit 13 set) |
| `$DFF800-83F`, `$DFF3A2/3A4/3A6` | old pointer: 16x16, 2 bit, three colours | a second door to our sprite; `vampiregfx.card` uses it |
| `$DFF390` W, `$DFF394` L, `$DFF3A8` W, `$DFF3AA` L; `$DFD000-7FF` | new pointer: 32x32, 256 colours of its own, solid or half transparent; its image at an earlier address | built (S07), section 2a |
| `$DFF1F6`, `$DFF1F8` | an unexplained 1 from ApolloOS; the V2's clock generator | ignored |

**How they arrive.** The chipset's register bus has only address bits 8-1 and shows CPU reads as `$FFFF` (`agnus.v:176`, `gary.v:117`), so:
- **CPU: only through Honig's port** (`honig_port` in `TG68K.vhd`), which knows the whole address and the direction. Writes to `$DFF1D0-1F6` go on to the chipset as today and are only listened to, so their timing stays; ours from `$DFF200` up, `$DFD000-7FF` and the reads at `$DFE1xx` are answered by the port and never reach the chipset.
- **Copper: a read-only tap** on `reg_address`/`custom_data_in` in `minimig.v`, only while `dbr` = 1. No other DMA shows these addresses.

**`vampiregfx.card` 1.56 must run unchanged** (read from its machine code). With our board number (5) it uses only the registers above. It asks for `MEMF_FAST+MEMF_LOCAL`, which Zorro memory, as far as I know, does not have, so **it may find no memory here** (S06; a small program can set the bit).
Without `vampire.resource` it leaves drawing to Picasso96's CPU routines. Old and new Apollo documents differ in `$DFF390` (or `$392`) and `$DFD000` only.

**Sizes.** All 21 of Apollo's, from a small table, all at 50 Hz (Paul); Apollo runs 13 of them at 60. The HDMI scaler enlarges the small ones; 640x200 shows each row twice.

| Format | State |
|---|---|
| `$01` 8 bit, `$02` R5G6B5, `$03` 1R5G5B5, `$04` R8G8B8, `$05` A8R8G8B8 | yes. `$04` needs a byte shifter behind the FIFO, which also lets 8-bit pictures start on any pixel |
| `$06` YUV 4:2:2 | **yes** (S02): 16 bits a pixel, bytes Y0 U Y1 V (S: RiVA). **Guess:** BT.601 with Y 16 to 235, Y = 0 black. RiVA's own conversion does this (takes 16 from Y; its text leaves 601 or 709 open); nothing shows what Apollo's hardware does. One set of constants |
| `$0E` | black: its layout is in no source |
| `$08`-`$0B` Atari; 1920x1080 in 24 or 32 bit | black (Paul). 1080p in 8 to 16 bit is one row of the table, so it stays |

## 2. Who is shown

**A program takes the screen** with a write of `$DFF1F4` with size not 0, or, over a P96 screen, with `$1EE` (its address in the driver's raster). **The driver takes it** with a write of ON = 1, or with the low word of its start address while ON is 1.
The second condition is mine: moving a hidden P96 screen must not end a program's picture. **Size 0 gives it back**: to the P96 screen if ON is 1, else to the chipset. A program's picture needs a valid mode **and** an address, not 0, that EAGA can show. A picture at the driver's own address is the driver's, split line and all: so a program that writes back what it had read leaves nothing behind.

| Event | Shown |
|---|---|
| Program over AGA, ends with 0 or the old values (`$0000`) | its picture, then the chipset |
| Program over a P96 screen, ends with 0 or the old values (`$0002`, old address) | its picture, then the P96 screen |
| Program starts over AGA; P96 opens a screen; the program ends with 0 | program; P96; still P96. If it goes on flipping in between: its address in the P96 raster, as on Apollo's card |
| Program shown; P96 closes its screen (ON = 0) or only pans while ON = 0 | still the program |
| Size 0 with a valid format over a P96 screen (`$0006`: RiVA on a screen 500 or wider) | the P96 raster and row step, that format, the program's address |
| The same without a P96 screen | the chipset |
| RiVA ends: `$0002`, buffers freed, screen closed | for a moment its freed memory as 565; then the next P96 screen's start address, or ON = 0 and the chipset (followed through driver 0.8, `SetPanning` and `SetSwitch`) |
| Reset: Ctrl-Amiga-Amiga, the OSD's, the button | the chipset |
| The CPU's RESET instruction (a reboot by software) | the program's mode and address go, the picture under way is shown to its end (20 ms at most); a P96 screen stays on until the driver or one of the other resets switches it off, as before EAGA |
| P96 opens a screen on the chipset's raster (tool type NOCRTC: ON is never written) | as with ON = 1 |

- With a P96 screen `$DFE1F4` reads size 0 with its format, `$DFE1EC` the true address of its picture.
- **Limits, accepted:** a player that ends with `$0002` on a P96 screen that stays open leaves its last address shown until the driver's next panning (the same on Apollo's card). RiVA closes its screen at once. A player that sets a size but never writes `$DFF1E6`, as RiVA does with `$0106` and `$0306`, gets the modulo the program before it left.
- **Also accepted (S05):** a program's format of size 0 over a P96 screen may not have more bytes a pixel than that screen: the driver's row length is what is read, so the right part of each row would be missing. An address outside the card and the DDR3 boards (chip RAM, the SDRAM board) leaves the P96 screen or the chipset's picture on. With `EAGA_CHIP=1` (S08) chip RAM is shown like any other place.
- **More limits (critic of S05), accepted:**
  - An address stays valid after its program has ended, as in Apollo's register: programs may switch the mode off and on again without writing it, and `StaticCube` writes the old one back after the mode. So a mode written alone over AGA later shows that memory; of the 65,536 values of `$DFF1F4` 231 are valid modes with a size.
  - `$0001` to `$0006` and the other formats alone at `$DFF1F4` change the format of a P96 screen until the driver's next panning. RiVA needs it so.
  - One register for the CPU and the Copper: if a Copper writes `$1EC` or `$1EE` between the two halves of the CPU's address, the address is a mix of both, until the next write. On Apollo's card, as far as I know, no better.
  - The hold (section 4) stays on after a high word alone until the low word, a mode of size 0 without a format, or the driver comes.
  - Old pointer: its half height in 640x200 and its early end at the top edge are repaired (S07).
    It has the image and the colours of the P96 pointer: after a program wrote them, ours is wrong until the driver sets its image again (Picasso96 does so when the pointer changes). Only Apollo's own P96 driver is known to use it, and that one never runs beside ours.
- **A picture never begins with half of a write.** The raster's "address may change" time is lengthened while a register has just changed, at most 16 clocks (0.14 us); writes without any pause after that give that one picture black.
- **RiVA on a 320x240 P96 screen** writes `$0306` (320x256): 16 rows too many, the next buffer's memory at the bottom. A V4 does the same, since 320x240 is size 2 there too. Good enough; screens of 640 and more are right.
- The driver's own copies: start address, control, format, stride, words, split line and address, the eight raster values, ON, DISP, IE. Its registers stay and a selector chooses, so **driver 0.8 works unchanged, its pointer too**.
- An 8-bit program leaves its colours in the palette, so an 8-bit P96 screen has wrong colours after it. Accepted.

## 2a. The new pointer (S07)

What Apollo says (`ApolloKnowledgeBase/core/saga-registers/pointer.md`, `ApolloLib`, the SDL patch of VCMI, PrismRTG): `$DFF390` W = where the image goes on, 0 to 511 (a long is two pixels, 16 longs a row); `$DFF394` L = two pixels, the place goes one up with each; a pixel is `{colour, transparency}`, colour 0 is transparent, `$FF` solid, `$00` half transparent; `$DFF3A8` W = a colour's number, `$DFF3AA` L = 0RGB; the place at `$DFF1D0/1D2` as for the old one, 16383 in both hides it (here in one of them is enough). No register switches it on.

| Left open there | Built, and why |
|---|---|
| Which pointer is shown | The one whose image was written last. For the old and the P96 pointer their colours count as before; a colour of the new one alone chooses nothing (`ApolloLib` writes 256 of them before the image). In Apollo's sizes P96's new image does not take the pointer from the program (Intuition goes from busy to arrow when it likes) |
| A program that writes a place and no image (`ApolloDemo` with `ApolloMouse`) | In Apollo's sizes P96's image stands at its place, as the one pointer of their card would. Without a place written: none |
| A program ends (Apollo's size to 0) | P96's pointer is back, at its own place, without waiting for the mouse. **A guess against Apollo's card**, where the program's image probably stays until the system writes one; a program that goes through size 0 and on has to write its image again. `ApolloPointer` on the Workbench goes on working |
| The system's mouse moves under a program | In Apollo's sizes it changes nothing, for the old pointer neither |
| `$DFF390` or `$DFF392` | `$DFF390`: the only one that worked in their test, and ApolloOS uses it. `$DFF392` is answered and ignored |
| `$DFD000-7FF` (cores up to about 13012; now nothing is there) | The same image, 2 bytes a pixel, row after row; older `ApolloLib` and VCMI write it |
| Values between `$00` and `$FF` | Bit 7 = solid. **A guess**: the documents say "opaque or 50 %, no real alpha" and name `$FF` and `$00` only. ApolloOS writes `$AA`, which is solid here |
| 50 % | The mean of the 8-bit colours, rounded down, in every size and format, also at a clock a pixel |
| Place over a P96 screen | One pointer with one place, as on their card: the last one written, the P96 driver's (with its ENA) or `$DFF1D0`'s. In Apollo's sizes only `$DFF1D0`'s |
| P96's double size | Not for this one |
| Hot spot | Not in hardware: `ApolloLib` has the fields and does not use them; a program subtracts it from the place |

- Image and colours count at once, from the next line on; the place at the next picture. Writing 512 longs takes longer than a blank, so a new image can be seen half done for one picture, as on Apollo's card.
- **The Copper** (S09, FMODE bit 4) writes `$DFF390`, `$DFF394`, `$DFF3A8`, `$DFF3AA` and the old pointer's colours `$DFF3A2-3A6`, by 16 and 32 bits, and the place `$DFF1D0/1D2`. Apollo's pages say that it reaches them and nothing more, so the simplest was built:
  - One place in the image and one colour's number for the CPU and the Copper together, as each is one register. A program that lets both write an image or colours in the same moment gets them mixed; nothing hangs. A list writes `$DFF390` or `$DFF3A8` first and does not rely on what was there.
  - Each word counts by itself (`$DFF394` a pixel, `$DFF396` a pixel and the place goes on), as from the CPU.
  - It chooses the pointer shown as the CPU does: the last image written, or the old one's colours. So a list that colours the old pointer in every picture brings it back in every picture.
  - Image and colours count as from the CPU, from the next line on (the old one's colours at once), so on a picture in step with the chipset's a list can change them on the way down.
  - `$DFF800` (the old image) and `$DFD000` are above `$DFF4FF`: the CPU's only.
- A word written to `$DFF3AC` is the port's too: `$DFF3AA` is not a multiple of four, and a long there leaves the CPU as two words (`sim/ap080_port`, legs `eaga`, `eaga16`). Before S07 the second one reached the chipset, as a mirror of `$DFF1AC`, a colour of AGA's. Reads there and longs at `$DFF3AC` go to the chipset as before.
  The bus with EAGA on differs from S05 in these writes of a word or a byte and in nothing else; what S05 changed is in section 1.
- Over a black picture (a format or address not supported) and over the chipset's own screen there is no pointer, as with the old one.
- P96's image and colours stay untouched, so ours is right again as soon as the driver writes its image.
- **Limits, left as they are** (second reader, 2026-12-31; 1,201 random pictures found no other):
  - A program that clears its image after its size has gone (not in the same picture) leaves an invisible pointer on the Workbench until P96's next image or a reset (`randomlate`, fails on purpose). It looks like `ApolloPointer`, whose pointer must stay.
  - P96 sets its image between a program's image and its size: P96's image at the program's place, or none until the program's next place (`randomearly_0`, `randomearly_1`, fail on purpose). Apollo's card has one image for all and would show the wrong one too.
  - After a program with the old 16x16 pointer P96's comes back at the next mouse move, not at once.

## 3. Raster, flips, HDMI

**In Apollo's modes the raster follows the chipset's vertical blank.** Programs time themselves with that interrupt; a raster beside it would tear a two-buffer program every few seconds. The table's rasters are as long as 312 chipset lines (2,266,368 clocks of clk_114, or up to 1,400 less), and the pulse sets the raster
back to the start of its blank.

**When it follows: once eight chipset pictures in a row took 2,266,368 (312 lines) to 2,274,559 clocks (313 and a bit)**, one compare of the counter's upper bits. That holds 312 and 313 lines and nothing else (a line is 7,264 clocks), and nothing shorter than a raster of the table, whose last line would be cut. Eight, so that software that makes every third picture longer does not throw the raster in and out of step (each time a cut picture).
The review's rule, 312 lines only, would have excluded the normal case: **ordinary PAL here has 313 lines** (2,273,632). Reset sets the long frame (`agnus_beamcounter.v:366`) and Kickstart 3.1 writes `$A300` to `VPOSW` (seen in `sim/kick`: 142,102 clk7 a frame).
312 came from the old P96 way through BEAMCON0, which forces short frames; the HDMI clock is matched to that. So HDMI frames have 752 lines while EAGA follows (C), outside the 750 +-1 of the P96 modes, but the same as every AGA picture on this board today.
Interlace alternates the two and is followed as well.

NTSC, DblPAL, other programmed rasters, a stopped beam: the raster runs free at 50 Hz. Three buffers stay right, two can tear. Cost of a switch: to free, nothing visible; back to following, one cut picture and up to 3 HDMI frames of another length, as a P96 mode change now. After the restart the sync must come later than the pulse can fall (8,000 clocks).

**An Apollo picture's address is taken at the end of the vertical blank**, 0.8 ms after its start, together with modulo and format. Then "write, wait for the blank, draw" and "wait for the blank, write, draw" are both right. **Limit, accepted:** the first flip in the second order may tear once, when the cache push (up to 1.5 ms, M in T083) holds the write past that point.
**A mode written in the blank** (the size is taken at its start, the rest at its end) gives one black picture; over a P96 screen that screen's own picture, whole, until the new size is taken.
**In the driver's raster the address is taken early, after the first line of its blank, as today**, the driver's own and a program's that flips over a P96 screen (size 0). Limit, accepted: written later in the blank it is shown a picture later. RiVA flips from a timer among 16 buffers and does not tear by it.

HDMI: **the scaler needs no change.** 8 of the 21 rasters ran through its RTL, free: 749 or 750 lines a frame, no sync fault, line buffer never overrun; 1280x720 right pixel for pixel. The three sizes with one clock a pixel come out one pixel to the right, first column black; today's 1440x900 P96 mode does the same, so S03 repairs an old fault.

## 4. Memory

- **Any DDR3 address**, translated once a picture with `honig_mem`'s decode. Chip RAM: S08, the switch `EAGA_CHIP` (`in-progress/S08-chip-ram-pictures.md`); without it, and for the SDRAM boards always, such an address leaves the picture of the chipset or of P96 on the screen. `AllocMem(MEMF_ANY)`, what the samples use, gives DDR3 first.
- **The CPU's cache.** Fast RAM is copyback, so a drawing may still be in the cache. **Only a store of the CPU can start a push** (`ap68080_dcache.sv` 662-683). S04: a store of a valid mode to `$DFF1F4`, or to `$DFF1EC-1EF` while a mode or a P96 screen is on, pushes all changed lines and turns write-through on;
  EAGA then holds it with `ext_busy`, taken from the mode and address **written**, not the ones shown, for as long as they name a picture outside the card. Clearing the registers pushes nothing. Over a P96 screen a size 0 with a valid format counts too (RiVA's `$0006`). An address in the card's memory pushes nothing if the store carries its top byte;
  a mode does, the core does not know the address: with a picture in the card and the same mode written every picture that is one walk through the cache and 1.2 ms of write-through each time.
  **The hold goes by halves, the picture does not (S05):** the address shown is taken whole, with `$DFF1EE`. The core pushes for the high word already, and for a low word of 0 it does not push; so from a write of `$DFF1EC` to that of `$DFF1EE` EAGA holds, wherever the high word points. A high word, any pause with drawing, a low word of 0: the right picture. When the driver takes the screen in between, that half is forgotten with the rest.
- **Limit: a Copper write to `$1EC`/`$1F4` starts no push.** A program that lets the Copper set its pictures must write `$DFF1EC` or `$DFF1F4` once with the CPU after the mode is set; from then on write-through holds and the Copper's flips are right.
- **More limits of S04:** a driver that opens its screen **after** the program has written its address and mode is not seen by the core: lines of that picture may still be in the cache until the program's next write of either register (RiVA writes both for every picture).
  An address of which only the low word is written, as 0, is no name. So **S05 must let the hold follow each half as it is written**. If it waited for the low word, this order would show an old picture: the high word, more than 1.2 ms of pause with drawing, a low word of 0. The CPU write that starts it for a Copper must name a picture in Fast RAM.
- **The image needs `EAGA_COH=1` and `HONIG_COH=1`.** Without them the core pushes nothing, and pictures drawn through the cache can be old.
- **With `EAGA_COH` a store to `$DFF1F4` costs the CPU some clocks even with no mode set** (the core waits for its value). So "clock for clock as before" holds for software that does not write there; one that clears the whole register block pays (critic: about 2,850 clocks in 156 ms of nothing but such writes). Accepted with S04.
- Price: drawing with the CPU in cached fast RAM is up to 9 times slower (M, Masagin). Programs that draw with Honig pay this already; P96 with our driver pays nothing; with Apollo's P96 driver, whose screens lie in fast RAM, every program pays.
- **The cure is T086's map, and it is one mechanism with S04**: first S04 (everything write-through), then T086 with the picture's blocks as marks. What T086 must do is in `planned/H01-write-through-per-block.md`. The largest picture (1280x1024x32) is 80 blocks of 64 KB, 81 if not aligned.
- **With H01** (core `EXT_MAP`, build switch `CORE_MAP=1`; off = S04) only the blocks of the picture and of the 3D engine's jobs are write-through, and the limits above change:
  after a new mode everything is write-through as with S04, until the CPU **flips** (a store of the address with the mode on and its length known); from then on only the pictures' blocks. A flip between pictures that are marked, and the same mode again, push nothing;
  a picture in the card costs nothing, with a mode as well. A Copper's or a driver's picture is pushed by the core itself, and everything stays write-through until the CPU flips.
  **Limit:** the Copper's *first* flip after a flip by the CPU: its push begins with the Copper's write and must be done when EAGA takes the address, at the end of the blank (0.8 ms after its start; 16 KB of changed lines take 0.4 ms, 64 KB 1.5): one picture may tear once. A program in which only the Copper flips never meets it.
  **What EAGA gives beside `eaga_scr` and `eaga_hold`** (`minimig_virtual_top.v`):
  - `eaga_n[6:0]`: the picture's length in blocks of 64 KB, rounded up: `ceil((lines x bytes from line to line) / 65536)`, 1 to 127. It counts from the block of the address; the core marks one more, for an address that is not aligned.
  - `eaga_all`: high whenever `eaga_n` does not count, **whether `eaga_hold` is high or not** (the mode may come before the address): the length is being added up; it is over 127 blocks; the modulo makes a line's step negative; the address, mode or modulo was written last by the Copper or by a driver.
    It rises **at the latest 16 clocks of clk_114 after the CPU's write of mode or modulo has been acknowledged** and falls when `eaga_n` counts. It does **not** rise for the CPU's write of the address (upper half), which ends "the Copper wrote it", nor for a mode or modulo that is the one it has (RiVA writes `$DFF1F4` with every picture).
  - Both from the registers as written, not as shown, and steady in clk_114.
  - The top gives the core `eaga_hold` in bit 0 of the length while `eaga_all` is high. `eaga_all` is high all day with Workbench's screen, and a job of Honig alone must not make everything write-through then (found in `sim/kick`, `eaga.c` step 19, with the real signals).
- **Bandwidth** (C): 640x360x32 46 MB/s, 1280x720 in 16 / 32 bit 92 / 185, 1280x1024x32 262, of about 435.

## 5. What goes, is shared, stays

| Part | Decision | LUTs now (M) | change (range) | flip-flops |
|---|---|---:|---:|---:|
| Row addresses (`rtg_linegen`) | shared; 28-bit address, the driver's stride kept | 56 | +30 Y (20 to 60) | -50 |
| Fetch (`rtg_fetch_ddr3`) | shared; 32-bit words | 185 | +10 E (0 to 30) | +30 |
| FIFO and unpacking (`rtg_fifo`) | shared; 512 x 32 in the same half block RAM, byte shifter | 103 | -25 Y (-40 to 40) | +40 |
| YUV to RGB | new; 4 DSP | 0 | +50 Y (40 to 70) | +30 |
| Raster (`rtg_crtc`): follows, late address, table of 21 rasters, chipset picture length; the selectors behind it in the top | shared | 72 | **+171 built (S03): 101 raster, 70 selectors** | +55 |
| Registers, translation, read-back | new | 0 | +65 E (40 to 110) | +155 |
| Copper tap, two writers in turn | new | 0 | +25 Y (15 to 35) | +45 |
| Who is shown, valid or not (the selectors are in S03's figure) | new | 0 | +15 E (10 to 50) | +56 |
| CPU port (`honig_port`): address, direction, listening | shared | 116 | +30 Y (15 to 60) | +20 |
| Palette, second writer | shared | Akiko | +30 E (20 to 50) | +40 |
| `$DFF204` | new reader | - | +15 E (10 to 25) | +20 |
| Old pointer's door in `rtg_sprite` | shared | 158 | +45 Y (30 to 70) | +5 |
| Core: push at `$DFF1EC`/`$DFF1F4` | a compare with the value | - | +10 E (5 to 20) | +10 |
| **Needed (S02 to S05)** | | | **+471 (336 to 791)** | **+456** |
| New pointer (S07) | shares position and counters with the sprite; +0.5 block RAM | - | **+143 built**: sprite 89, port and place 14, colour register 40 | +66 |
| Chip RAM (S08, `EAGA_CHIP`) | the SDRAM's sound port by `natty_mem`, 16-bit words in `eaga_fetch` | - | +51 Y | +37 Y |
| Old raster through BEAMCON0, `VideoStream` for RTG (S09) | goes | in the top | -25 E (-40 to -10) | ? |
| **All** | | | **+666 (456 to 1,091)** | **+631** |

- **Blitter (`rtg_blit2`, 1,081 M) not merged into Honig**: Honig has no 8-bit target, cannot copy upwards over itself, and has no text, patterns or lines.
- **New pointer**: section 2a. Half transparent works in the sizes with a clock a pixel too.
- **For Natty**: the scan-out's DDR3 port takes a second reader with one tag bit, which S02 reserves.

## 6. Old Amiga software

**Gate of S02 to S08: with no EAGA mode set, everything is the same clock for clock as with `EAGA=0`.** Bench: `sim/kick` (whole machine, `AP080=1 DDR3=1`), built twice; Kickstart 3.1 to the boot screen, then a ROM of our own with bitplanes, sprites, Copper, blitter and interrupts that clears and fills `$DFF000-1FE`, with the CPU and with the Copper.
Compared on every clk_28: `red`, `green`, `blue`, `_hsync`, `_vsync`, `_cpu_ipl`, `_cpu_dtack`, `dbr`, `reg_address`, `custom_data_in`, `ram_address`, `_ram_we` of `minimig`; on every clk_114 the SDRAM pins. A mutant that answers `$DFF1F4` in the port must fail.

**Known exception (S04), accepted by the coordinator:** with `EAGA_COH` the CPU issues a store to `$DFF1F4` twice while no mode is on, because its value is known only at the end of the pipeline. No other store and no chipset access of
its own changes. Measured in `sim/kick` (`ROM=eaga`, clk_114, with against without): 1,000 stores to `$DFF1F4` in a loop 97,056 both; 100 times `$DFF1C0-1FA` cleared 290,688 both, the store buffer hides it; 100 times a store
to `$DFF1F4` and a read of `$DFF006` behind it 20,768 instead of 20,576, 2 clocks a store.

| Old software that ... | Result |
|---|---|
| clears `$DFF000-1FE`, on AGA or over a P96 screen | size 0, address 0: nothing changes |
| fills it with `$FFFF`, or a Copper list runs into junk | not a listed mode: counts as 0 |
| writes a valid mode by accident (231 of 65,536) | still nothing: the address must also lie in a fast RAM board or the card. A CPU store of such a value costs one push (up to 1.5 ms) |
| writes both by accident | **a wrong picture until the next write or reset.** A machine without fast RAM cannot get there (with `EAGA_CHIP=1` it can: every address below the end of chip RAM is a picture). No further condition closes it: Apollo's programs neither set FMODE bit 4 nor read `$DFE1F4` first |
| uses mirrors of chipset registers at just our addresses above `$DFF200`, `$DFE1xx` or `$DFD000` | the access is ours. I know of none |
| writes COLOR00 or COLOR01 of an AGA machine through the mirror `$DFF380/382` (S09) | the long there is `$00RRGGBB` with the number on top, for the chipset's table, as on Apollo's card. Reads there, every other mirror (`$DFF384`, `$DFF580`, `$DF1380`), ECS and OCS are as before. I know of no program that does it. By 16 or 32 bits only: Apollo's page has it as a 32-bit port, so what a write of a byte does is undefined. A colour set there does not show in HRTmon's copy of the registers |
| uses the mirrors `$DFF37C/37E`, `$DFF38C/38E`, `$DFF3B0-3C2` or `$DFF3D0-3E2` **while a mode or a P96 screen is on** (X01) | nothing happens: they are the registers of Apollo's overlay windows, and a program for those would else switch the chipset to 60 Hz. Without such a screen they are mirrors as before |
| Kickstart 1.3 to 3.2 at start-up | no ROM names our registers by address; loops are for the bench to show |

## 7. What would break this, and what I could not find out

- Bitplanes, sprites or Copper colours **over** a chunky picture: not shown. Whether Apollo mixes them is in no document I found. If it does: a task of its own.
- A program that counts on 60 blanks a second runs 17 % slower.
- Apollo's Copper above `$1FF` and its 32-bit move (FMODE bit 4, S09): of those addresses `$DFF380`, `$DFF388`, the pointers' `$DFF390-396` and `$DFF3A2-3AC`, Honig's `$DFF250-28F` and Natty's `$DFF296-29C` and `$DFF400-4FF` take the word, any other is passed over without harm. `$DFF000-1FE` works, by 16 and 32 bits.
- `$DFF384`, PIP, zoom, scanlines, other reads at `$DFE0xx`/`$DFE1xx`: not built, X01 says why.
- Unknown: when exactly Apollo takes `$DFF1EC`; its YUV matrix; `$0E`. A V4 owner's probe can answer these (I02 of Honig).
- Not checked: Vivado (the slices are 93 % full); 13 rasters; any raster in step with the chipset, 313 lines above all (first test of S03).

## 8. Tasks

Each is behind `EAGA`, leaves a working image and passes the gate of section 6. **LUT gates count with yosys**, new files minus the ones they replace: `yosys -p "read_verilog -sv <files>; synth_xilinx -family xc7 -flatten -top <block>; stat -tech xilinx"`, "Estimated number of LCs" + 4 for each RAM32M (VHDL first through `ghdl --synth --out=verilog`).
**S02 to S05 together: 620**; more = stop and report. Slices and WNS: the coordinator, in Vivado, after S05.

| Task | What | Test | Gate (block) |
|---|---|---|---|
| **S02** Pixel path | rows, fetch, FIFO with 32-bit words, 24 bit, YUV, any DDR3 address; reader tag for Natty | `sim/rtg_ddr3` all legs, equal to the old path in 8, 15, 16, 32 bit; 24 bit, odd start, negative modulo; YUV against a model, `$00800080` black; 1280x1024x32 with blitter, Honig and CPU, FIFO never empty | +110 (`eaga_pixel` with the fetch); if 1280x1024x32 or 1440x900x32 runs dry: black |
| **S03** Raster | table, copy, following, length, late address. **Starts from B01's scaler** (ring of 12,288 words) once merged | `crtc_run.sh`: 21 sizes free (750 +-1 lines) and in step with 312 and 313 lines (as the chipset's own picture); interlace, PAL to NTSC and back, DblPAL, no pulse; first column; two-buffer flip in both orders; mutants: early address, no following, only 312 followed | +130 (`eaga_raster`) |
| **S04** Cache (AP68080 session) | push, `ext_busy` for a picture outside the card | the core's cache bench, `sim/ddr3_cpu`: draw cached, flip, DDR3 equals the drawing; zeros push nothing; a Copper flip after one CPU write; mutants | +20 (`ap68080_dcache`), core timing not worse |
| **S05** Registers | port, tap, read-back, palette, who is shown, `$DFF204`, old pointer | the writes of `StaticCube`, `AsmSample`, `ZBuffer_v2`, driver 0.8, `vampiregfx.card` and RiVA (with its end), in turn and mixed: every row of section 2; **each alias by read and by write**; half an address; byte writes; CPU and Copper at once; `sim/rtg_sprite`; HONIG tests unchanged | +360 (`eaga_regs`, `honig_port`, `rtg_sprite`, palette) |
| **S06** Board | Apollo's 10 samples, `vampiregfx.card` 1.56 and RiVA-0.55-apollo, unmodified; a test program: sizes x formats, read-back, flips | Paul looks. P96 modes, Mesh, Garden as before. **Old software:** AGA: Nexus 7, The Cure, Banshee, Super Stardust; OCS: Desert Dream, Turrican II, Lemmings, Pinball Dreams | no RTL |
| **S07** New pointer, **built** | `$DFF390/394`, `$DFD000`, `$DFF3A8/3AA`; the last image written is shown | `sim/eaga/run.sh new`: edges, half transparent, an incomplete image | +150 (`rtg_sprite`), +0.5 block RAM |
| **S08** Chip RAM, last | slot 1 behind everybody else, by the sound port, for all chip RAM there is | `sim/eaga/chip_same.sh`, `chip_port.sh`, `sim/kick/eagatest.sh 256 768 1024 1536 2048` | after C01 **and G02**; +51 (fetch, `natty_mem`); `sdram_ctrl` and Agnus unchanged |
| **S09** Clean-up | the `NOCRTC` path goes | all RTG benches | 0 or less |

After S04: H01/T086. Then X01.

Sources: `ApolloKnowledgeBase/core/saga-registers` (62ec7f3, 3d0baf57); flype44/Vampire `sagacard` 0b231e3c; SAGADriver 3.4 and RiVA 0.55 (read only, nothing copied); ApolloOS `sagagfx` 1424cf33; the samples of `MaggieLibrary-0.5.3`; `findings/rtg-review/{r9-crtc,rtg-ddr3}.md`; T083, T086 in AP68080; m6a's `util_hier.rpt`.
