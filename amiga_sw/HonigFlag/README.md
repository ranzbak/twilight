# HonigFlag

Tests the Honig 3D engine of the core (compatible with Apollo's Maggie 3D: `doc/honig.md`), measures it, and lets it draw a waving flag. The first program to run on a core with Honig
(`plan/honig`, M08); on another core it says that there is none.

    HonigFlag [HIRES] [STATS] [NOSHOW] [BITS <16|32>]

| | |
|---|---|
| `HIRES` | 1280x720 in 16 bit; without it 640x360 in 32 bit |
| `STATS` | prints the speed of the flag at the end |
| `NOSHOW` | the tests and the speeds only |
| `BITS` | the other pixel depth, if Picasso96 has such a mode |

F1 shows the pictures a second. F10, Esc, a mouse button or Ctrl-C ends the program. Everything is printed when the screen is closed.

It needs a 68080 (a 68040 flag is enough), Picasso96 with a mode of that size, and 200 KB of Zorro III fast RAM. It is one file: copy `HonigFlag` anywhere.

## What the lines mean

- `The busy bit in $DFF002`: Honig's busy shows where programs look for it, at the blitter's bit.
- `Drawing against the right answer`: a hundred random jobs of each kind, in fast RAM and on the card; the sum over the pixels and depth values must be that of our
  software model. The CPU's cache is flushed before and after, so WRONG here is the unit or its registers.
- `without a flush of the CPU's cache`: the same jobs with a cache full of the old bytes. Only this one WRONG: the unit draws well, but the CPU's cache does not notice.
- `a register write`, `a job of 1 pixel`, `a run of 16 pixels`: one long write; two writes; three writes.
- `... and 4 stores`: the same run with four stores into fast RAM before it starts. With the cache kept in step (`HONIG_COH`) stores go to memory while
  Honig is in use, and a job waits for them: the difference is what that costs.
  Compare with the simulated unit: 2 clocks a write, 15 to 18 for the first after a job starts.
- `the CPU's jobs`, `waiting for the engine`: the unit has no queue, so the CPU's next register write waits until the job before is done, and that time counts as `the CPU's jobs`.
  `waiting for the engine` is only the last job of a picture. The figures are those of the last 50 minutes at most.

A real Vampire V4 has Maggie, too. Where we had to guess its rules (`doc/honig.md`) it may answer WRONG with a right unit.

## Build

Linux with gcc, make, Python 3 with Pillow and numpy, and the compiler of the VSCode extension "Amiga C/C++" by Bartman/Abyss:

    sudo apt install gcc make python3-pil python3-numpy
    code --install-extension BartmanAbyss.amiga-debug
    cd amiga_sw/HonigFlag
    make

Without VSCode: `make TOOLS=<directory>`, the extension's `bin/linux`.

## Test on the PC

    python3 -m venv build/venv && build/venv/bin/pip install unicorn
    make test PYTHON=build/venv/bin/python3

`expect.h` holds the right sums. They come from `tools/honig/model.c`; after a change there or in the tests: `make expect`. `make test` checks that they are up to date,
runs the 68k code of `flag.c` in the Unicorn emulator with the model behind the registers (`test.py`), and then the finished program with a pretended AmigaOS (`test_os.py`).
`build/host stream ..` writes the same register writes for the bench of the RTL (`sim/honig`).

## The flag

Resistor colour code pride flag. Original design by perceptophore@bsky.social, remix by Andrey Yanev (https://github.com/LZ1AKX/PrideResistor), CC BY-SA 4.0
(https://creativecommons.org/licenses/by-sa/4.0/). Our changes: `tools/honig/flag.md`. The picture is inside the program, so give this paragraph along with it.
