# Honig 3D engine: the rules

The Honig 3D engine is this core's own unit for drawing textured spans, written from scratch. It tries to be fully compatible with Maggie 3D, the engine of the
Apollo team's Vampire cards: the same registers at the same addresses and the same ID numbers, so that their `maggie.library` and programs for it run unmodified.
It has its own name because it is a reimplementation, not their hardware, and this is not a project of the Apollo team. What we had to guess, and what is not built, is marked below.

The name: Maggie sounds like Maggi, the soup brand; in a Dutch supermarket it shares the shelf with Honig, another soup brand; and Honig is the author's surname.

What one job does, bit by bit. `tools/honig/model.c` is this page as a program; the RTL is checked against it.
Why, sources and sizes: `plan/honig/STUDY.md`.

Where a rule comes from:

- **official**: Apollo's register list (sagadoc).
- **library**: the source of `maggie.library` 0.5.3 (= 5.0), what it writes or its own software model of a span (`SoftPixels()`). Ours gives the
  same pixels: `tools/honig/ref_test.sh`.
- **guess**: ours. Nobody here has seen a real unit do it. A V4 may give another picture.

## Registers

Big endian, writable as words or longs. A register keeps its value until it is written again. Writing the word `$DFF25E` starts a job with all
registers as they are then; a long write to `$DFF25C` does the same.
They are 0 after power up; a reset leaves them alone (guess), stops the job and forgets the waiting one.

Reading: only these three. The others are write-only, as on a V4.

| Address | Value | From |
|---|---|---|
| `$DFF264` W | **ours**, not Apollo's: bit 0 a job runs or waits, or its pixels are not yet in memory; bit 1 a job used an address outside DDR3. Writing the word (any value) clears bit 1; a long write there only sets `dstep` | a hole in Apollo's window (`unused1` in the library, not in the sagadoc). A later Apollo core may use it |
| `$DFF3EA` W | 12847 (`$322F`): core number, decimal; below 12857, so that the library uses neither a divide core nor the new FPU encoding | library |
| `$DFF3FC` W | `$0510`: high byte board 5 = V4 Standalone, low byte 16 = CPU clock / 7.09 MHz | the coding: sagadoc and knowledge base; that we say 5 and not 3, 4, 7 or 8 (the other V4 boards): guess. The library only looks whether it is 1, 2 or 6 (V2) |

| Address | Field of the model | Meaning | From |
|---|---|---|---|
| `$DFF250` L | `tex` | address of the largest level of the texture; bits 3-0 are taken as 0 | official; the ignored bits: guess (the library aligns to 32 or 256) |
| `$DFF254` L | `dst` | address of the first pixel of the target | official |
| `$DFF258` L | `zdst` | address of the first depth value | official |
| `$DFF25E` W | `len` | bits 10-0 pixels (0: nothing happens), bit 15 continue; 14-11 ignored | official; 0 and ignored: guess |
| `$DFF260` W | `size` | bits 3-0 log2 of the texture's side, 5 to 10; bit 4 choose the mip level. Another size: undefined | official |
| `$DFF262` W | `mode` | bit 0 bilinear, 1 depth test, 2 16-bit target, 3 no depth write, 6 add, 7 multiply | official |
| | | bit 8 clamp U and V | library |
| | | bits 4 (24-bit), 5 (quadratic), 10 (divide per pixel) and the rest: ignored | not built |
| `$DFF266` W | `dstep` | signed bytes from pixel to pixel. Only 2 (16 bit) and 4 (32 bit) are supported with a blend | official; library writes 2 or 4 |
| `$DFF268`, `$DFF26C` L | `ddu`, `ddv` | added to dU and dV after every pixel | official name; the order: guess (the library writes 0) |
| `$DFF270`, `$DFF274` L | `u`, `v` | 8.24, one repeat of the texture = 2^24 | library (sagadoc says 24 bit) |
| `$DFF278`, `$DFF27C` L | `du`, `dv` | their steps, signed | library |
| `$DFF280` W | `light` | 8.8, unsigned | official |
| `$DFF282` W | `dlight` | its step, signed | official |
| `$DFF284` L | `col` | light colour, `$xxRRGGBB` | official |
| `$DFF288`, `$DFF28C` L | `z`, `dz` | depth 16.16 and its step | official |

## A job

    first job, or bit 15 = 0:  U V light Z dst zdst from the registers; level chosen (below)
    bit 15 = 1 (continue):     U V light Z dst zdst level go on from where the last job stopped; the registers for them are not looked at
    both:                      dU dV dlight dZ dstep from the registers
    for each pixel:
        texel(U, V) -> light -> colour, opaque?
        if opaque and (no depth test, or Z[31:16] <= depth value, unsigned):
            depth test on and bit 3 = 0:  depth value = Z[31:16]
            draw the pixel
        U += dU, dU += ddU;  V += dV, dV += ddV;  Z += dZ;  light += dlight     (modulo 2^32, light modulo 2^16)
        dst += dstep;  zdst += 2

- Order of the tests, what is stepped for a pixel that is not drawn: library.
- `<=`: concluded from a program that drives the registers itself (640x360x32, a zooming picture; from the Apollo side, seen 2026-12-29): depth test on, Z = 0
  over a depth buffer of zeros, and its author expects a picture. Not proven on a V4. The library's software span skips at `z >= depth`, so it draws only `<`.
- That the level is kept in a continued job: library (its model chooses it in the first run of a row and keeps it).
- That a continued job ignores a U, V, light, Z or address register written since: guess (the library never writes one).
- dU of a continued job is the register, not the value that ddU changed: guess (the same as long as ddU is 0).
- The registers do not change when a job runs, and a running job does not see them being written: that same program. It writes U, Z, light and the depth address
  once a picture, and the target address and V of the next row while the row before is still drawn.
- The unit keeps 4 KB of the texture. It reads the texture again after `$DFF250` was written (the same address counts too) or bits 3-0 of `size` have changed;
  a program that changes a texture in place must write `$DFF250` before the next job. Guess; the library writes it for every batch.
- What the jobs before have drawn is seen by a job as texture or as depth values if `$DFF250`, or with the depth test on any of `$DFF260`, `$DFF262`, `$DFF284`, was written
  between them; else the order is not certain. As target it always is. Guess.
- With the depth test off nothing is read from or written to the depth buffer, whatever bit 3 says: library.
- Addresses: bit 0 of `dst` and `zdst` is taken as 0, for 32-bit pixels also bit 1: guess.
- An address outside DDR3 reads as 0 and is not written: ours.

## The Copper

The Copper can write `$DFF250-$DFF28F` (FMODE bit 4, by moves of 16 and of 32 bits; Apollo: the Copper reaches every register up to `$DFF4FF`). As with the blitter, nothing stops it when Honig is busy.

- Safe: only one of CPU and Copper uses Honig at a time, addresses and start both, and a list writes a job only when none waits. The Copper **cannot WAIT for Honig** (only for the blitter): leave time by the beam.
- A write while a job waits may be lost: it stands until the Copper's next word above `$DFF1BF`, for whatever unit. **The lost word can be half of an address**: the next job then draws at a wrong place, anywhere in the
  DDR3, Fast RAM of other programs included.
- **Leave gaps between the jobs of a list.** Honig's busy is bit 14 of `$DFF002`, the blitter's: `WaitBlit()` and `OwnBlitter()` of every program and of the system wait for it, and so does a poll of `$DFF264`. A list
  that keeps Honig at work without a pause, picture after picture, keeps them all waiting without an end.
- `CacheClearU()` after the CPU's last write to textures and targets and before the list runs; again before the CPU reads what was drawn. The CPU's cache hears of no address that the Copper writes, so nothing does this
  for the program.
- **A single word for Honig from the Copper, even one that starts no job, makes the CPU's stores slow while a picture in Fast RAM is shown** (measured: three times the clocks for the same stores): the cache writes everything
  through from then on. That ends when the CPU writes the picture's address (`$DFF1EC`) again. A program that shows a new picture by the CPU each time pays only from the list's word to its next picture; one that shows the same
  picture, or changes it by the Copper, should write the address again after the list's last job.
- Not safe: the Copper writes the target's address and the CPU starts the job, with a target in Fast RAM. The cache drops its lines at the addresses that Honig writes, to the place within 4 MB, and before a job of the CPU's it
  first writes out the changed ones of the blocks that **the CPU** has named. The Copper's target is not among them, so a changed line there, or one of another program at the same place within another 4 MB, is lost. In the images
  up to i12b it can be worse: a later flush of the whole cache then writes such a line to another address, so it can damage memory of any program (found 2027-01-01 in simulation; repaired from `i13a` on).
  There is no time after which this becomes safe. Write the target's address by the one that writes the start.
- A 32-bit move is two words: one to `$8264` also clears bit 1 of `$DFF264`.

## Mip level (bit 4 of `size`)

`s = max(|dU|, |dV|)`, `level size = 24 - floor(log2 s)`, limited to 5 .. `size`; with s = 0 it is `size`. From: library, for the 16-pixel runs of
its model; chosen when a job without bit 15 starts. All levels down to 32x32 are taken as present. A V4 core with the divide unit
chooses per pixel; its rule is not known.

The levels lie one after the other, the largest first (library). In bytes, for a texture of 2^top:

    offset(level) = sum of 2^(2j-1) for j = level+1 .. top          (one bit for each larger level, all above the bits of the level itself)

## Texel

    x = U[23:0] >> (24 - level)      y the same from V; that is wrap
    clamp:  U < 0 (signed): x = 0;   U >= 1.0: x = last
    block = 8 * ((y >> 2) * 2^(level-2) + (x >> 2))

From: library, clamp included. DXT1 block, little endian: `c0` (2 bytes, 565), `c1` (2 bytes), 4 bytes with 2 bits a texel, row 0 in the first
byte, column 0 in its low bits. Red and blue `c << 3 | c >> 2`, green `c << 2 | c >> 4`, so 8 bits a channel. In eighths:

| Index | c0 > c1 | c0 <= c1 |
|---|---|---|
| 0 | 8 c0 | 8 c0 |
| 1 | 8 c1 | 8 c1 |
| 2 | 5 c0 + 3 c1 | 4 c0 + 4 c1 |
| 3 | 3 c0 + 5 c1 | see-through: the pixel is left alone |

Point sampled the colour is that sum `>> 3`. From: library (`DeCompressDXT1()`; it uses 5:3 and not the 2:1 of the DXT1 standard).

## Bilinear (mode bit 0): all of it a guess

    fu = the next 8 bits of U below x (the same for V);  0 where clamp holds x at 0 below the texture, or x is the last texel with clamp
    texels (x, y), (x+1, y), (x, y+1), (x+1, y+1), wrapped
    colour = (sum of weight * eighths) >> 19,   weights (256 - fu or fu) * (256 - fv or fv)

- A texel's colour is met at its top left corner, so there is **no half-texel shift**; against a unit that has one the picture lies half a texel
  to the top left. With fu = fv = 0 it is the point sampled colour exactly.
- The pixel is see-through if texel (x, y) is, as without the filter.
- A see-through neighbour counts with the colour `4 c0 + 4 c1`, not black: no dark seams.

## Light

    c = (c * (light[15:8] + 1)) >> 8
    c = (c * (colour channel + 1)) >> 8

From: library. Its short cut for polygons of one intensity multiplies light and colour first and can differ by one step; no job can ask for that.

## Target

| | |
|---|---|
| 16 bit | `rrrrrggggggbbbbb`, the low bits cut off (library) |
| 32 bit | `$00RRGGBB` (library) |
| copy (bits 7-6 = 00) | the colour (library) |
| add (01) | `min(255, target + colour)` a channel (guess) |
| multiply (10; 11 is taken as 10) | `(target * (colour + 1)) >> 8` a channel (guess) |

For a blend a 16-bit target is widened as the texel colours are, blended in 8 bits and cut off again (guess). The top byte of a 32-bit pixel becomes 0.

## Vectors

    gcc -O2 -DMODEL_MAIN tools/honig/model.c -o /tmp/model && /tmp/model 40 1 > vectors.txt       # batches, seed

makes a text file (format: top of `main()` in `model.c`): memory before, every register write, every pixel as it leaves the span stepping, memory
after each batch. A bench can also link `model.c` and make its own work (`model.h`), as `sim/honig/pix` does.

    tools/honig/ref_test.sh <MaggieLibrary-0.5.3> [spans]

compares the model with the library's function, point sampled, copy: depth off, on and without write, 16 and 32 bit, wrap and clamp, all mip levels,
continued jobs, see-through texels. Then it plants an error in each of these rules and must find it.
