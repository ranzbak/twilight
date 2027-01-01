# X01 The other EAGA screen features

Step 1 (2027-01-01): measured and designed on paper. No hardware source changed, nothing simulated, no Vivado, board not touched.

## In short

- **Build nothing large now.** The table's 1,150-2,300 LUTs become **0 to 25**. The space goes to V01.
- **The 8-bit pointer is already there** (S07; its Copper door is S09). **So are the identity registers that programs read** (`$DFF3FC`, `$DFF3EA`). Both can be struck.
- **The other status registers have no real user.** Leave them out for good.
- **Overlay windows are real but rarely used:** five programs or examples on this PC, and not Apollo's own shipped graphics driver. One window costs about 340 LUTs, two about 590 (estimates on top of yosys counts). Not before V01; afterwards one window, if there is room and somebody wants it.
- **RiVA does not need an overlay window.** At best a picture in a window goes from 87 to about 68 ms, which is what full screen already takes. The aim is 50 ms.
- **Two small things for a decision** (section 5): overlay programs run on our machine today without showing a window, and some of their writes land in the chipset.

How sure: **M** = measured or counted here, **R** = read in sources or our RTL, **G** = guess.

## 1. What is there already

| Feature | State | Cost left |
|---|---|---|
| 32x32 pointer, 256 colours, half transparent (`$DFF390/394/3A8/3AA`, `$DFD000`) | S07, on the board since i9a; Copper S09; EagaTest `COPPER` (S10) written, board run open | 0 |
| Core number `$DFF3FC` = `$0510` (V4 Standalone, factor 16), `$DFF3EA` = 12847 | built with Honig | 0 |
| Screen registers read back at `$DFE1C0-1FE`; beam line `$DFF204` | S05 | 0 |
| Second DMACON, INTENA, INTREQ at `$DFF202/21C/21E` | Natty | 0 |
| Colour ports `$DFF380/388`, 32-bit Copper move | S09 | 0 |

The "8-bit pointer" of the table *is* Apollo's new pointer. I found no other one in the sources.

Readers of the core number (R): the Maggie library, ApolloControl, VControl, ApolloExplorer, CPUMon, PrismRTG, TrackRacer, MaggieZoom, DOpus4Vamp, ApolloRadio, ModelViewer, VCMI, DockAwesome.

## 2. Status, identity and small registers

An address that nothing takes goes to the chipset, which looks at address bits 8-1 only: `$DFF2xx/3xx` are mirrors of `$DFF0xx/1xx`. A CPU *read* of a write-only chipset register also acts as a write of `$FFFF`. (R, our RTL)

| Registers | On Apollo's card | Used by | On our machine today | Cost (yosys) | Advice |
|---|---|---|---|---|---|
| `$DFF3F0-3F6` chip ID | meaning in no document I found | DOpus4Vamp's info window prints it | `$DFF3F0` gives our wheel counter, the rest 0; nothing breaks | not counted, value unknown | never |
| `$DFF3F8/3FA` SPI | "reserved" | nobody found | 0 | - | never |
| `$DFE000-1BE` read-back of classic registers | the last value written | one debugging snippet of ApolloDevPac | as on a real A1200: the read disturbs the register | 41 LUTs, 25 FF, half a BRAM, or about 116 LUTs without BRAM; the snoop of CPU and Copper comes on top | never |
| `$DFF230-23E` sprite collision detail | one bit per other sprite; the source itself says "not confirmed", when it clears is unknown | nobody (two lists of register names) | 0 | 108 LUTs, 64 FF, without the wiring in Denise | never |
| `$DFF212` mouse wheel | signed counter, buttons 4 and 5 | XMouseD-SAGA, ApolloWheel | 0: wheel dead in those two; our `WheelDriver` does the job | about 10 (G) | no |
| `$DFF220-226` USB pads | bit 0 = connected | ApolloLib and its demo, AmiWorms, IceDrakeScene, VControl, ControllerTest | 0 = "no pad", the right answer; see note | about 5 (G) | no |
| `$DFF3EC/3EE` screen control: OCS only, zoom, scanlines | settings | ApolloControl, ApolloOS ROM | writes do nothing | not counted | never: our scaler and the OSD's screen effects do this |
| `$DFF384` sprite colours | not known whether its sprites have a table of their own | nobody | mirror of COLOR02 | half a BRAM and a second colour path in Denise | never |

Note on the pads: a read of `$DFF220-226` writes `$FFFF` to the disk registers it mirrors. Two reads of `$DFF224` in a row would arm a disk *write* by DMA (R, not simulated). The programs in the table read `$DFF220/222` only; ApolloOS reads all four. I found no program that reads `$DFF224` twice in a row. The fence of section 5 could cover it for about 10 LUTs.

## 3. Overlay windows (Apollo's "PIP")

### What the card does

Source: the knowledge base's page on PIP (clone at 3d0baf5), ApolloLib, the ApolloPiP example, DockAwesome's notes, the 2021 `sagacard` driver source. (R)

| | Window 1 | Window 2 |
|---|---|---|
| Registers, write only | `$DFF3D0-3E2` | `$DFF3B0-3C2` |
| Palette for 8 bit | `$DFF38C` | `$DFF37C` |

- Start and stop in screen pixels; programs add about 16 to X and take 1 from Y.
- Picture: 32-bit address anywhere in RAM, a modulo, and the row length in bytes. Length 0 = off.
- Formats: 8 bit, 565, 555, YUV `$06`, YUV444 `$0E`. Not 24 or 32 bit.
- Transparency: one fixed value per format (`$FF`, `$F81F`, `$7C1F`) is not drawn.
- Colour key: the window lies *behind* the screen and shows where the screen has the key colour.
- **No scaling.** Rows on 64 bytes; a program that broke this saw stripes.

Unknown: which window lies on top, when new values are taken, what happens at the left edge, the YUV matrix, the layout of `$0E`, and whether a window shows over the chipset's own screen.

### Who uses it

| Program | Window | On our machine today |
|---|---|---|
| ApolloPiP, SAGAPiP (examples) | both, 8 bit, and 565 with key | no window; chipset registers hit |
| WBCandy | 1, 565 with key | same |
| DockAwesome | 2, 565, transparent; its only way to draw | passes the version check, would run without a visible dock |
| DOpus4Vamp, `piptest` and its PIP module | 2, 565 | same; I did not find the main program calling the module |
| `sagacard`, driver source of 2021 | 1, for P96 video windows | not used here |

- Apollo's shipped `vampiregfx.card` 1.56 has no video window, according to PrismRTG's analysis of it; nor has PrismRTG.
- MintVID and RiVA's 68k build ask P96 for a window. Our driver does not offer one, so they fall back by themselves. Nothing crashes.

What the lost writes hit (R, not simulated): window 1's format word at `$DFF3DC` is a mirror of BEAMCON0. Its usual values have the PAL bit clear, so **the chipset goes to 60 Hz NTSC lines until a reset or the next BEAMCON0 write**; `$0002` also turns the vertical sync round. Window 2 hits COLOR24-31, its palette sprite 7's data; window 1's palette COLOR06/07.

### The smallest right design

- **Place:** in the EAGA pixel path, after the palette and before the pointer.
- **Blocks for each window:** rows, unpack FIFO, translator, compare with the transparent value and the key, a 2:1 choice. The one fetch block gets one or two more readers.
- **Palette:** window 1's fits in the free half of the screen's palette block; window 2's needs half a block more.
- **Delay:** one pixel more in the whole path. With no mode on the chipset's path is untouched.
- **Registers:** taken at the top of the picture, as the screen's are. (G: Apollo's moment is unknown.)
- **Cache:** the picture lies in cached Fast RAM. It needs the push and the map of H01, as the screen does. Without it the window shows old lines, or the CPU writes everything through while a dock is open. This part is the risk.

| Cost | LUTs | FFs | BRAM | DSP | Basis |
|---|---|---|---|---|---|
| One window, all formats, sketch | 243 | 512 | 0.5 | 5 | M, yosys |
| same without YUV | 205 | | | | M |
| same, 565/555 only | 194 | | | | M |
| Two windows, sketch | 468 | 986 | 1.0 | 10 | M |
| Around it: fetch 10-15, decode 10-25, palette 10, pipeline stage, cache map 30-60 | 60-110 for one | about 40 | 0 to 0.5 | 0 | G |
| **One window, total** | **about 340 (280-450)** | 550 | 0.5-1.0 | 5 | |
| **Two windows, total** | **about 590 (480-800)** | 1,050 | 1.5 | 10 | |

The sketch was only counted, never simulated. To compare: the whole `eaga_pixel` counts 322 LUTs the same way.

### Memory

All from DDR3; the chipset's SDRAM is not touched. Usable: about 435 MB/s.

| Reader | Average at 50 Hz | While it draws |
|---|---|---|
| Screen 1280x720, 16 bit | 92 MB/s | 113 |
| Screen 1280x720, 32 bit | 184 | 227 |
| Window 640x360, 16 bit | 23 | 113 |
| 32-bit screen and two windows over each other | 230 | **454** |
| Window on a screen with one clock a pixel (1280x1024 and up) | | 227, beside 227 (16 bit) or 454 (32 bit) |

On average there is room. Two windows on top of each other over a 32-bit screen pass the limit, and the FIFO must carry it. On the largest screens a window beside 32 bit runs dry. Honig, the CPU and Natty get less for as long as a window is open: 23 MB/s for a video, 4 for a dock.

### Compatibility and tests, if it is ever built

- No mode on and FMODE bit 4 off: the chipset stays clock for clock as today. Switch off: the same netlist (the proof of S07).
- No limits of our own for the programmer. One choice would be ours: rows start on 16 bytes (Apollo wants 64, so every right program works).
- `sim/eaga`: each pixel against a model as `newptr.py` does; edges, transparency, key, moving while shown; screen, two windows, Honig, blitter and Natty together, counting empty FIFO reads.
- `sim/kick`: the whole machine with no mode on. The core's cache bench: draw into a window picture, DDR3 equals the drawing.
- Board: a part in `amiga_sw/EagaTest`, then ApolloPiP and DockAwesome unmodified.

## 4. RiVA and an overlay window

Board, i4a, 2026-12-31, 640x360 film, no sound, no pictures skipped:

| | A picture | Pictures a second |
|---|---|---|
| Full screen, YUV straight to EAGA | 68.0 ms | 14.7 |
| Window on a 16-bit Workbench | 87.1 ms | 11.5 |
| Window as an overlay, best case (G) | about 68 | about 14-14.7 |
| Aim | 50 ms | 20 |

- An overlay takes away the conversion to 565 and the copy, at most 19 ms, and only in a window. **Full screen gains nothing: it already has this.**
- It makes more screen traffic: 115 MB/s (720p desktop and window) against 23-31 for RiVA's own full-screen mode. Apollo's window does not enlarge; our full screen does, through the scaler.
- RiVA's Apollo build does not use an overlay. Its 68k way goes through P96 and would need our driver to offer a video window, or a change in RiVA itself.
- What does lead to 20: less memory time (H02, B pictures through a cached strip) and the later stores in the IDCT (up to 5.4 ms, simulated). i11a reads a 64-byte line in 474 ns instead of 1,294; **RiVA has not been measured on it yet.**

## 5. Two small things to decide

| | What | For | Against | Cost |
|---|---|---|---|---|
| A | Let `$DFF3EA` say 11899 instead of 12847 | Overlay programs ask for 11900 or more; DockAwesome and DOpus4Vamp's module would refuse with a clear message. Of the readers whose source I saw only the Maggie library (12857, 12901) and VCMI (12875) test a limit, and we are below those already | the number is a claim about the whole core; a program without source here may ask for something in between | 0 |
| B | A fence: while an EAGA or P96 screen is on, `honig_port` takes the overlay registers and throws the writes away | an overlay program no longer puts the chipset in NTSC or changes its colours | only helps ApolloPiP, SAGAPiP, WBCandy and DockAwesome | `$3D0-3DE` 13, `$3B0-3E6` 16, with `$220-23E` and the palettes about 26 LUTs (yosys on 192, noise about 10) |

My advice: **A no, B yes, but only together with the next change to `honig_port`.** A trades a clear message in two programs for a number that is no longer that of a real core. B touches nothing while no such screen is on. Test for B: one leg in the port bench and `sim/kick` unchanged; EagaTest writes `$DFF3DC` on an EAGA screen and measures the blank rate.

## 6. Order

1. Strike the pointer and the identity registers. 0 LUTs.
2. The fence (B), with the next change to `honig_port`. 15-25 LUTs.
3. **Stop here.** V01 next.
4. After V01, only if there is room and a wish for DockAwesome or video windows: **one** window, number 2, 565 and 8 bit with transparency, no YUV. About 310 LUTs. Ask for the cache part's count first; over 450 LUTs in all = drop it.
5. Window 1, YUV and the key: only after that, about 280 more.

Out for good: chip ID, SPI, `$DFE000-1BE`, collision detail, screen control, sprite colours. Wheel and pads: no, unless an Apollo program with a wheel or a USB pad on our board becomes a wish.

Space at this moment (i12t): 15,632 of 15,850 slices, 128 of 135 BRAM. F01 has saved 790 LUTs in yosys so far; S08 wants 80-160 and V01 800-3,000. One window would use up nearly half of what F01 saved.

## 7. Not checked

- Nothing was simulated; no Vivado run, so no slices and no timing.
- The chipset writes of section 3 and the disk registers of section 2: from our RTL by reading.
- The cache part of a window (30-60 LUTs) is a guess, and the largest risk in the figures.
- Whether DockAwesome, DOpus4Vamp, ApolloPiP and WBCandy otherwise run on our machine.
- Programs of which there is no source on this PC; binaries were not searched.
- Apollo's behaviour comes from documents and example programs, not from a card.
