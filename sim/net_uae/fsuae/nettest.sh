#!/bin/bash
# Builds the Amiga program nettest into build/.  Needs the "Amiga C/C++" extension of VSCode (compiler) and a directory with sana2.h.
set -e
cd "$(dirname "$0")"; mkdir -p build
TOOLS=${TOOLS:-$(ls -d ~/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux | tail -1)}
SANA2=${SANA2:-$HOME/work/amiga/hardware/pistorm/a314/software-amiga/ethernet_pistorm}
"$TOOLS"/opt/bin/m68k-amiga-elf-gcc -O2 -m68020 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wno-pointer-sign \
	-Wno-volatile-register-var -Wno-array-bounds -I"$SANA2" -Wl,--emit-relocs,-Ttext=0 nettest.c -o build/nettest.elf
# elf2hunk turns a far BRA.L into a wild jump: there must be none
! "$TOOLS"/opt/bin/m68k-amiga-elf-objdump -r build/nettest.elf | grep PC32
"$TOOLS"/elf2hunk build/nettest.elf build/nettest > /dev/null
