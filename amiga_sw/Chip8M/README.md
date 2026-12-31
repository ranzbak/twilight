# Chip8M

Gives AmigaOS the chip RAM from $200000 to $7FFFFF, 6 MB, of a core that is set to
8 MB of chip RAM. Kickstart looks for chip RAM below 2 MB only and does not find it.

## Use

1. In the OSD menu, System: Chipset AGA, Chip RAM `8.0 MB`, then a reset. (The menu offers
   `8.0 MB` only if the core was built with `CHIP8M=1`.) The 8 MB Zorro II Fast RAM is gone
   while this is on; the Zorro III boards stay, **if Fast RAM is on `maximum`**. The menu sets that
   together with `8.0 MB`. With `none`, `2.0 MB` or `4.0 MB` the Amiga would get no board at all: no Fast
   RAM, no RTG, no network card.
2. In `S:Startup-Sequence`, after `SetPatch`:

       C:Chip8M >NIL:

A reset forgets the memory; the Startup-Sequence adds it again. Programs get chip RAM below
2 MB first, and above it when that is used up. Memory there is as fast as the low 2 MB:
7 MB/s for the CPU, much slower than Fast RAM.

An icon (a Tool, made with any icon editor) can start it from the Workbench too. It then says nothing;
the title bar of the Workbench shows the memory.

| Message | Return code |
|---|---|
| 8 MB of chip RAM: 6 MB added | 0 |
| The chip RAM above 2 MB is there already, nothing changed | 0 |
| Fast RAM lies at $200000, not chip RAM. Nothing added | 5 |
| There is no chip RAM above 2 MB. ... | 5 |
| The blitter of this core does not reach the chip RAM above 2 MB. Nothing added | 5 |
| No free chip RAM for the test. Nothing added | 5 |
| (none) Kickstart older than 2.04 | 20 |

The blitter message comes from every core whose Agnus still ends at 2 MB: screens and sound
above that would show and play what lies in the low 2 MB. A core of ours that offers the menu entry
has an Agnus for 8 MB (`plan/complete/chip8m.md`).

## What can go wrong

If a program shows garbage or crashes with 8 MB, set Chip RAM back to 2.0 MB. Three kinds may fail:

- Programs that write rubbish into the upper bits of a chip address. An Amiga with 2 MB ignores those bits.
- Programs that take "the address is below $200000" as the test for chip RAM. With memory above it they
  copy without need, or refuse. (`TypeOfMem()` is the right test.)
- Programs that read `ExecBase->MaxLocMem` for the size of the chip RAM: it stays 2 MB, or every reset
  would be a cold start.

HRTmon keeps the chip RAM size it was loaded with. After a change take Reboot in the OSD, not Reset, or it
goes on with the old size.

With the AP68040 core and an MMU library: such a library maps the memory it finds when it starts, from
SetPatch. Memory that is added later may not be in its map. Not tried. The AP68080 has no MMU.

## Build

vasm with the Motorola syntax and the hunk output (http://sun.hasenbraten.de/vasm/):

    tar xzf vasm.tar.gz && cd vasm && make CPU=m68k SYNTAX=mot
    cp vasmm68k_mot ~/bin/          # any directory in $PATH

Then, in this directory:

    make

`make test` runs it in our FS-UAE (branch and set-up: `docs/openaars.md` there) with Kickstart 3.1:
2 and 8 MB of chip RAM, with Zorro II RAM, with memory that the blitter cannot reach, and after a warm
reset. No window appears. `RUN=<path>/openaars/run.py` names the program if it is not in `~/work/fsuae-openaars`.
`AMIGA_ROM=<rom>` takes another Kickstart: 3.1.4, 3.2.2 and 3.2.3 pass too. They have no icon.library, so
give a disk that has it, or one without `Devs/Monitors/uaegfx`, in `AMIGA_HD`.
`sim/kick/chip8m.sh` runs it on the real chipset and SDRAM controller in the simulator, with the
memory there and not there, and as the Workbench starts it.
`MemOut.asm` and `Warm.asm` are helpers of the test, not for use.
