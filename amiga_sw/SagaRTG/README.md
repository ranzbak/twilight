# SagaRTG

Runs a program that shows its picture through the SAGA screen registers of the Apollo cards (`$DFF1F4` mode, `$DFF1EC`
picture address) on an ordinary Picasso96 screen. Our core does not have these registers; no change to the core is needed.
Made for the full-screen samples of [MaggieLibrary](https://github.com/RMortenB/MaggieLibrary).

    Stack 65536
    CD MaggieSamples/bin
    Execute Setup
    SagaRTG Lighting

What comes after the program's name goes to the program. The program ends as it always does (the samples: left mouse button).

## How it works

1. It loads the program and looks in its code for the addresses `$DFF1EC`, `$DFF1F4`, `$DFF1E6` and their read-back at `$DFE1xx`.
2. It opens a Picasso96 screen of the program's mode (`$DFF1F4`: modes `$01` to `$0F`, 16 and 32 bit), five pictures high.
3. `AllocMem()` and `AllocVec()` give the program that memory on the card when it asks for 1 to 4 whole pictures. The Honig 3D
   engine can draw there.
4. In the loaded copy, `$DFF1EC` becomes `$B80100`, the start address of our card's scan-out. The file on disk is not changed.

On another card, or in an emulator, a vertical blank interrupt copies the picture to the screen instead.

## What does not work

- Programs that reach the registers in another way (`$1EC(a5)`), or work the address out. SagaRTG says so and does not start them.
- 8, 15 and 24 bit, a modulo, and AGA screens or sprites together with a SAGA picture.
- `ZBuffer_v2` opens a screen of its own, 320x200 in 16 bit; without such a Picasso96 mode it asks for one. Only on our card.

## State, 29 December 2026

In FS-UAE with the AP68080 and Honig (docs/openaars.md there), by the copy of the picture: Lighting, QuadCube, StaticCube, UserDraw,
ImmediateDraw, ZBuffer, AsmSample and ESample (Kickstart 3.0) show their pictures; Lighting and StaticCube also ended without an
error. The way through `$B80100`, and ZBuffer_v2, need the board and have not been tried.

## Building

1. Install Visual Studio Code and in it the extension "Amiga C/C++" of BartmanAbyss (`code --install-extension BartmanAbyss.amiga-debug`).
   It brings the compiler and `elf2hunk`; the Makefile finds them in `~/.vscode/extensions`.
2. `make` in this directory writes `SagaRTG`.
