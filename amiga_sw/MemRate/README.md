# MemRate

How fast the CPU reads, writes and copies 512 KB in each kind of memory: every board with fast RAM (`DDR3`, `SDRAM`), chip RAM, and the graphics card. It prints one table.
Written for the question whether longer memory bursts are worth building (`plan/complete`, H02).

    MemRate [NORTG] [CHECK]

| | |
|---|---|
| `NORTG` | no Picasso96 screen: fast RAM and chip RAM only |
| `CHECK` | runs every loop once more on known data and looks at the result, and tries at the end whether all memory is free again |

Ctrl-C ends it after the loop that runs. Run it from a Shell, with nothing else busy. It is one file: copy `MemRate` anywhere.

## What the columns mean

- `a line, 64 bytes`: one long word of every 64 bytes, so each access misses the CPU's cache. Nanoseconds for each. `write` is a read of the line (the cache takes it in), plus the
  one dirty block of 16 bytes of an older line that goes out; so `write` less `read` is what one dirty block costs.
- `MOVE.L`: all 512 KB with long words. `LOAD, STORE`: the same with the 64-bit AMMX instructions; `-` on a CPU without them.
- `copy` counts the bytes copied once. In fast RAM it goes from one half of a block of 1 MB to the other. Into chip RAM and into the card it comes from the first fast RAM of the table.
- `written with MOVEM.L`, `with MOVE16`: two more ways to write the card, in MB/s; both out of the registers or 64 bytes that the cache has. MOVE16 needs a 68040 or better (0.0: not run).
- MB = 1,000,000 bytes. Each figure is the best of three rounds, after one that is not timed, so the cache starts full of (after writes: dirty) lines of the same block.
- The last rows are fast RAM again with the 640x480 screen of the card in front: the difference is what the display takes.

The name of a board comes from the list of expansion boards: `DDR3` is our product 17 with serial number 3, `SDRAM` any other of our boards, `a board` anybody else's, `other` memory
without a board. A memory without 1 MB in one piece (chip RAM: 512 KB) has a line that says so.

The program stops other tasks for one loop at a time (at most some tenths of a second, in slow memory), interrupts never. The memory is allocated with `AllocAbs` from the system's list of free
memory, the card's is a screen locked with `p96LockBitMap`. The screen shows the test's data for a second or two.

## Build

Linux with make and the compiler of the VSCode extension "Amiga C/C++" by Bartman/Abyss:

    sudo apt install make
    code --install-extension BartmanAbyss.amiga-debug
    cd amiga_sw/MemRate
    make

Without VSCode: `make TOOLS=<directory>`, the extension's `bin/linux`.

`make test` runs `MemRate CHECK` in FS-UAE with our 68080 (`EMU=<its run.py>`), without a window. That proves the loops and the memory handling; the emulator's speeds are not the board's.
