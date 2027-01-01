# EAGA on the board: the test, step by step

EAGA is the new screen part of the core. It has taken over the RTG picture, and it can show pictures as Apollo's cards do. So first: is everything old still right (part A); then the new pictures (part B); then RiVA (part C).
**Only ten minutes? Step 0, A1 to A6 and B1.**

**Do not switch the Amiga off, short reset only.** The image is loaded over JTAG: switching off, or holding reset for 3 seconds, brings the old image back.

**The screen stays black or a test picture stays on it:** press Esc, then Ctrl-C, and wait five seconds. Then a short reset. HRTmon (Ctrl+Break) may open without being seen: a test picture lies over it. Press `x` and Return to leave it.

Something else is wrong: finish the step, write down what the last column asks for, take a photo, go on with the next step.

## Before you begin

On the card, in `transfer/` (left: the file on this PC, `~` is `/home/paul`):

| File | On the card |
|-|-|
| `amiga_sw/EagaTest/EagaTest` of the image's source folder | `transfer/EagaTest` |
| `~/.cache/riva/r/RiVA-0.55-apollo` | `transfer/riva/` |
| `~/work/amiga/samplempeg/singularity-30s.mpg` | `transfer/riva/` |
| `amiga_sw/DDR3First/DDR3First` of the same folder | `transfer/DDR3First` |

On the Amiga: `mpega.library` of 30 December in `LIBS:` (`Version LIBS:mpega.library FULL` says `30.12.26`; without it RiVA's sound runs at half speed), and a Picasso96 mode **640 wide in 16 bit**:
640x360, or a taller one. EagaTest names the one it got (`RTG mode 640x480`). With 640x480 a quarter of the screen beneath four of its pictures is black, and that is right (B2, B4); without any it leaves four parts out.
640x360 comes with `Picasso96Settings` from `amiga_sw/rtg` of the same folder (to `DEVS:`, then reboot; it replaces your own list of modes, so keep a copy of the old file). The test does not need it.
Hard disk: use the copy, not the real disk, until A1 to A7 are right.
Write down once: the name of the image, the chipset setting (AGA/ECS, PAL/NTSC), Fast RAM and Chip slots setting of the OSD, the screen mode of Workbench.

## 0. Is it the right image?

Copy `EagaTest` to `RAM:`. In a Shell: `RAM:EagaTest 112`. **Right when** a test picture with `640X360` and `NR 112` appears; the left button ends it. "No SAGA screen" is the wrong image: stop here.
Only the text "the chipset's picture", and `WRONG MEMORY` in the Shell afterwards: copy `DDR3First` to `RAM:`, run it, try again.

## A. The old things (8 minutes)

| | Do | Right when | Wrong: write down |
|-|-|-|-|
| A1 | `Reboot`, twice; then one short press of reset | Workbench in its RTG mode, each time | how far it came; grey, black or no signal |
| A2 | Workbench: move the pointer to all four corners, move a window, open a drawer | thin lines and small text complete; no lost columns left or right; the pointer clicks with its tip and leaves no trail | screen mode; which edge |
| A3 | Change Workbench's mode: 16 bit, 256 colours, a native mode (PAL High Res), and back to yours | each one appears within two seconds, right colours | from which mode to which |
| A4 | Desert Dream (OCS, PAL), the first two minutes | no flicker, no torn picture, the text scrolls without jerks, music in time | the scene, and seconds since the start |
| A5 | Nexus 7 or The Cure (AGA), two minutes | as you know it | the scene |
| A6 | From RTG Workbench start a game with its own screen, quit, and do it once more (Banshee or Super Stardust) | the game's picture, sprites on the right place; afterwards Workbench is back | which change went wrong: to the game or back |
| A7 | `Masagin STATS`, to the end (it uses the 3D engine, whose registers now share their way with EAGA's) | picture and sound as before; it was 27.1 pictures a second | the scene; the figure |

## B. The new pictures (EagaTest, 6 minutes)

In a Shell: `RAM:EagaTest`. It runs by itself for about three and a half minutes. **Every picture has its number in it: if one is wrong, write down the number and go on watching.**
Left button = next picture, right button or Esc = stop. The text at the end has a table; `RAM:EagaTest >RAM:e.txt` keeps it in a file (then no text appears; `Type RAM:e.txt`).

| | You see | Right when | Wrong: write down |
|-|-|-|-|
| B1 | about 30 pictures, 2 seconds each (alone: `EagaTest AUTO`) | a white frame of one pixel on all four sides; fine lines evenly spaced; red, green, blue and grey run smoothly; the picture stands still. Small sizes are enlarged, so their lines are softer; sizes above 1280x720 may lose fine lines, the HDMI picture is smaller. Number 116 (YUV): thin coloured lines have wrong colours, that is right | the number, and: which edge is missing, wrong colour, shift, stripes, shaking, or "the chipset's picture" (a screen that says so) |
| B2 | a bar that moves over a picture, four times (`EagaTest FLIP`) | the bar is whole and moves smoothly. The third and fourth are RiVA's way: there one jerk in ten seconds is no fault, and with an RTG mode of 640x480 the picture stands at the top with **black** beneath | the name in the picture, and: torn bar, two bars, jerks, a second picture or green beneath the first (EagaTest 0.1 did that by itself: `Version RAM:EagaTest` must say 0.2 or later), or only a grey screen |
| B3 | an old pointer that jumps through five boxes, then moves (`EagaTest POINTER`) | it stands exactly inside each box, no trail, and is gone at the end | which box, how many pixels beside it |
| B4 | `STEP 1` to `9`: a test picture over an AGA screen, then over RTG screens (`EagaTest OVER`) | after each test picture the screen beneath is back, complete. Steps 4, 6, 7 and 8: black beneath the picture, as in B2 | the step |
| B8 | seven steps of four seconds, each says what is right (`EagaTest COPPER`; **it needs image i10a or later**; stop music players first) | 1. a rainbow behind the chipset's picture, colours change softly from line to line. 2. the same, and one steady tone. 3. the tone has stopped. 4. a rainbow in a test picture. 5. two equal squares. 6. a yellow frame with a cyan cross, exactly in its box. 7. a green frame in its box, inside it dark red above and purple below (half transparent), in the middle a hole, black above and blue below | the step; hard steps or stripes in the rainbow; the tone crackles, does not start or does not stop; colours and place of the pointer |
| B5 | the text when it is over | `All right` | every line with `WRONG` and every line with `NOT TESTED`; keep the file |
| B6 | start it again and press Esc in the middle; then again, and Ctrl-C | Workbench is back within a second | what stays on the screen |
| B7 | Workbench once more | its colours and its pointer are as in A2 | what has changed; whether another mode and back mends it |

- `WRONG MEMORY`: as in step 0.
- Wrong colours in a 256-colour Workbench after B: known, the test cannot give the palette back. Change the mode once.
- A number was wrong: look again with `RAM:EagaTest 112` (that number); it stays until you click.
- `The Copper: NOT TESTED`: the image is older than i10a. `A tone by Natty: NOT TESTED, another program has AHI open`: end that program and run `RAM:EagaTest COPPER` again.
- Do not use `ANYWAY` on the board, it is for the emulator.

## C. RiVA (4 minutes)

Workbench in 1280x720, 16 bit. In a Shell, in the drawer `transfer/riva` of the card:

| | Do | Right when | Wrong: write down |
|-|-|-|-|
| C1 | `RiVA-0.55-apollo singularity-30s.mpg` (it takes the full screen by itself: this is the way through EAGA) | 30 seconds of film with sound over the whole screen, colours natural, no tears; then Workbench is back. Esc ends it earlier | black, wrong colours, tears, or Workbench's picture stays |
| C2 | the same with ` FPS=1000 NOSKIP VERBOSE NOAUDIO` behind it: as fast as it can through EAGA | it prints the average frame rate at the end | **the average fps** |
| C4 | the same as C2 with ` DISPLAY=WINDOW` too: the old way, a window through Picasso96 | the film in a window | **the average fps** |

In a window this board made 11.96 pictures a second without sound and 9.2 with sound (640x360 film, 1280x720 in 16 bit). So C4 should give about 12, and C2 can be compared with it directly.

## What to send back

- `RAM:e.txt`, the numbers of the wrong pictures, every line with `WRONG` or `NOT TESTED`
- the two RiVA figures, C2 and C4, and Masagin's
- for every step that was wrong one line and a photo

All right? Then `eaga-board-test-long.md`: the other old programs, all screen modes, Apollo's own samples.
