# Set68080

Tells AmigaOS programs that this CPU is an Apollo 68080 with AMMX, by setting
bit 10 of `ExecBase->AttnFlags`. AmigaOS fills in that word at boot, so the core
cannot do it by itself.

## Use

In `S:Startup-Sequence`, after `SetPatch`:

    C:Set68080 >NIL:

`Set68080 OFF` clears the flag; so does a reboot.

The command first runs one AMMX instruction (PACKUSWB). On a core built without
`FAST_AMMX=1` it leaves the flag alone, says so and returns 10. Return code 20:
wrong arguments.

With the flag set, programs choose their 68080 code. The core has the AMMX subset
in `lib/AP68040-faster/doc/AMMX.md`, not the whole 68080: a program that uses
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
