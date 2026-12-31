# EAGA on the board: the test, step by step

EAGA is the new screen part of the core. It has taken over the RTG picture, and it can show pictures as Apollo's cards do. So first: is everything old still right (part A); then the new pictures (part B); then RiVA (part C).
**Only ten minutes? A1 to A6 and B1.**

If something is wrong: finish the step, write down the line asked for, take a photo, go on with the next step. If the screen stays black: press Esc, then Ctrl-C, wait five seconds; then HRTmon (Ctrl+Break) and see if it opens;
then reset. After a power cycle the old image is back.

Write down once: the name of the image, the chipset setting (AGA/ECS, PAL/NTSC), Fast RAM and Chip slots setting of the OSD, the screen mode of Workbench.

Hard disk: use the copy, not the real disk, until A1 to A6 are right.

## A. The old things (the short version, 7 minutes)

| | Do | Right when | Wrong: write down |
|-|-|-|-|
| A1 | Cold start, then `Reboot` twice | Workbench in its RTG mode, each time | how far it came; grey, black or no signal |
| A2 | Workbench: move the pointer to all four corners, move a window, open a drawer | thin lines and small text complete; no lost columns left or right; the pointer clicks with its tip and leaves no trail | screen mode; which edge |
| A3 | Change Workbench's mode: 16 bit, 256 colours, a native mode (PAL High Res), and back to yours | each one appears within two seconds, right colours | from which mode to which |
| A4 | Desert Dream (OCS, PAL), the first two minutes | no flicker, no torn picture, the text scrolls without jerks, music in time | the scene, and seconds since the start |
| A5 | Nexus 7 or The Cure (AGA), two minutes | as you know it | the scene |
| A6 | From RTG Workbench start a game with its own screen, quit, and do it once more (Banshee or Super Stardust) | the game's picture, sprites on the right place; afterwards Workbench is back, no flash of an old picture that stays | which change went wrong: to the game or back |

## B. The new pictures (EagaTest, 5 minutes)

Copy `EagaTest` from the card's `transfer/` to `RAM:`. In a Shell: `RAM:EagaTest`. It runs by itself for about three minutes. **Every picture has its number in it: if one is wrong, write down the number and go on watching.**
Left button = next picture, right button or Esc = stop. The text at the end has a table; `RAM:EagaTest >RAM:e.txt` keeps it in a file (then no text appears).

| | You see | Right when | Wrong: write down |
|-|-|-|-|
| B1 | about 30 pictures, 2 seconds each (alone: `EagaTest AUTO`) | a white frame of one pixel on all four sides; fine lines evenly spaced; red, green, blue and grey run smoothly; the picture stands still. Small sizes are enlarged, so their lines are softer; sizes above 1280x720 may lose fine lines, the HDMI picture is smaller. Number 116 (YUV): thin coloured lines have wrong colours, that is right | the number, and: which edge is missing, wrong colour, shift, stripes, shaking, or "the chipset's picture" (a screen that says so) |
| B2 | a bar that moves over a picture, four times (`EagaTest FLIP`) | the bar is whole and moves smoothly. The third and fourth are RiVA's way: there one jerk in ten seconds is no fault | the name in the picture, and: torn bar, two bars, jerks, or only a grey screen |
| B3 | an old pointer that jumps through five boxes, then moves (`EagaTest POINTER`) | it stands exactly inside each box, no trail, and is gone at the end | which box, how many pixels beside it |
| B4 | `STEP 1` to `9`: a test picture over an AGA screen, then over RTG screens (`EagaTest OVER`) | after each test picture the screen beneath is back, complete | the step |
| B5 | the text when it is over | `All right` | the lines with `WRONG`; keep the file |
| B6 | start it again and press Esc in the middle; then again, and Ctrl-C | Workbench is back within a second | what stays on the screen |

- "No SAGA screen": this image has no EAGA, or its registers do not answer. Stop part B; write down the line. Do not use `ANYWAY` on the board, it is for the emulator.
- "WRONG MEMORY": run `DDR3First`, then `EagaTest` again.
- Wrong colours in 256-colour Workbench after B: known, the test cannot give the palette back. Change the mode once.
- A number was wrong: look again with `EagaTest 112` (that number); it stays until you click.

## C. RiVA (5 minutes)

In a Shell, in the drawer `transfer/riva` of the card, Workbench in a 16-bit mode:

    RiVA-0.55-apollo singularity-30s.mpg

| | Do | Right when | Wrong: write down |
|-|-|-|-|
| C1 | the line above (it takes the full screen by itself: this is the way through EAGA) | 30 seconds of film with sound over the whole screen, colours natural, no tears; then Workbench is back. Esc ends it earlier | black, wrong colours, tears, or Workbench's picture stays |
| C2 | measure: `RiVA-0.55-apollo singularity-30s.mpg FPS=1000 NOSKIP VERBOSE NOAUDIO` | runs as fast as it can, then prints the average frame rate | **the average fps** |
| C3 | the same with `NORENDER` behind it | no picture; the average is the decoder alone | the average fps |
| C4 | the same as C2 with `WINDOW` behind it: the old way through Picasso96 | a window with the film | the average fps |

What to expect: **C2 will probably not be faster than you hope.** While a picture in fast RAM is on the screen, the CPU writes everything straight to memory, the film's decoder too. The next core step (H01) takes that away.
Before EAGA the board made 12 pictures a second from the 720p film in a window without sound; this sample is a quarter of that size, so compare C2 only with C3 and C4. C1 may skip pictures; that is no fault of the screen.

## D. The old things, complete (when A was right; 20 minutes, may be another day)

| | Do | Right when |
|-|-|-|
| D1 | The other half of the list: Turrican II, Lemmings, Pinball Dreams (OCS); Roots 2, Ocean Machine, Super Stardust or Banshee (AGA); Frontier (WHDLoad) | as before; look at the split between panel and game field (Copper), at sprites that cross it, and at the last lines of the picture |
| D2 | HAM: a HAM6 and a HAM8 picture in a viewer | smooth colours, no coloured fringe at the left edge |
| D3 | Interlace: Workbench in PAL High Res Laced; Pinball Dreams' menu | the usual flicker, the two halves in the right order (text not jagged) |
| D4 | Sprites: a game with sprites in the border or a wide screen | complete at the edges |
| D5 | NTSC: a NTSC screen mode for a minute, then PAL | picture there each time, no shift |
| D6 | RTG in 256 colours: 1280x800, 1344x768, 1152x864, 1440x900, 1280x1024 | both edges there, pointer right, no snow while a drawer is copied |
| D7 | RTG in 16, 24 and 32 bit | right colours; a picture opened in a viewer looks the same in all three |
| D8 | Our own demos: Mesh, Garden, Ink | same speed as before (`STATS`; Mesh about 21 fps, Garden about 49) |
| D9 | Drag an RTG screen or change between an RTG and an AGA screen ten times (left Amiga + M) | always the right one, never black |
| D10 | HRTmon (Ctrl+Break) from Workbench, from a game, and while EagaTest shows a picture | it opens (over an EagaTest picture it may be invisible; Ctrl+Break or `x` leaves it) |

## E. Apollo's own programs (when B was right)

`MaggieSamples` (built from the author's source without changes): `CD MaggieSamples/bin`, `Execute Setup`, then one by one `Lighting`, `QuadCube`, `StaticCube`, `UserDraw`, `ImmediateDraw`, `ZBuffer`, `ZBuffer_v2`,
`AsmSample`, `ESample`. **Right when** the 3D picture is there and the left button brings Workbench back. Its README still says that these show no picture: that was before EAGA.

Not tonight's list: Apollo's Picasso96 driver `vampiregfx.card` 1.56. It asks for a kind of memory that our board does not offer by that name, so it may find none, and it would replace the driver that Workbench runs on.
Only after everything else, on a copy of the disk.

## What to send back

`e.txt`, the wrong numbers, the three RiVA figures (C2, C3, C4), and for every step of A and D that was wrong one line and a photo.
