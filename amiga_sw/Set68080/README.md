# Set68080

Tells AmigaOS programs that this CPU is an Apollo 68080 with AMMX, by setting
bit 10 of `ExecBase->AttnFlags`. AmigaOS fills in that word at boot, so the core
cannot do it by itself. On the AP68080 it also makes the PCR register (MOVEC $808)
readable, by which programs tell a 68080 from a 68060.

## Use

In `S:Startup-Sequence`, after `SetPatch`:

    C:Set68080 >NIL:

The line must come after `SetPatch`, which loads 68040.library. Before it, the command does
nothing, says so and returns 5 (since version 1.3). Version 1.2 did not check, and the boot
then ends in **guru 8000000E**: MMULib's 680x0.library takes a CPU with a readable PCR for a
68060 and loads 68060.library; that finds no 68060 FPU and clears the FPU mark in AttnFlags,
so exec starts new tasks without an FPU frame, and the next task switch fails.
A reset or a reboot hides PCR again.

`Set68080 OFF` clears the flag; so does a reboot. PCR stays readable until the reboot.
If the flag is set already, as on a real 68080, the command changes nothing.

**The same line works on an MMU core.** The flag is set only if the CPU says that it is a
68080: it runs an AMMX instruction (PACKUSWB) and has a PCR register with the 68080's
number. On any other CPU the command says so, leaves the flag alone and returns 5, which
does not stop the Startup-Sequence:

| CPU | `Set68080` | `Set68080 AMMX` |
|---|---|---|
| AP68080 | sets the flag | sets the flag |
| 68040 core built with `FAST_AMMX=1` | leaves it | sets the flag, for AMMX programs |
| 68040 core without AMMX, a real 68040 | leaves it | leaves it |

Do not use `AMMX` in the Startup-Sequence: a program that sees the flag may look for more
than AMMX. `maggie.library`, for one, then reads `$DFF3FC`, which without the Honig 3D
engine is a mirror of FMODE, and takes the answer for a board with Maggie.
Version 1.1 and older set the flag on every core with AMMX, and returned 10 on one without.
Return code 20: wrong arguments.

With the flag set, programs choose their 68080 code. The core has the AMMX subset
in `lib/AP68040-faster/doc/AMMX.md` (AP68080: `lib/AP68080/doc/ISA.md`), not the whole 68080: a program that uses
anything else (other AMMX instructions, the extra register banks, the SAGA
chipset) can crash or show nothing where it used to run its 68040 code. Run
`Set68080 OFF` for such a program.

Run one AMMX program at a time. A 68080 system has an AmigaOS patched to save the
AMMX registers at a task switch; a normal Kickstart does not, so two programs that
use them together can spoil each other's data.

## Build

vasm with the Motorola syntax and the hunk output (http://sun.hasenbraten.de/vasm/):

    tar xzf vasm.tar.gz && cd vasm && make CPU=m68k SYNTAX=mot
    cp vasmm68k_mot ~/bin/          # any directory in $PATH

Then, in this directory:

    make

`make test` runs the command with a stand-in for exec and dos on the reference model of
the AP68080, also as a CPU without PCR and as one without AMMX. It needs g++, make, python3 and the submodule `lib/AP68080`:

    sudo apt install g++ make python3
    git submodule update --init ../../lib/AP68080
    make test
