# MemRate: README.md.  The Bartman/Abyss "Amiga C/C++" VSCode extension brings the compiler.
TOOLS  ?= $(lastword $(wildcard $(HOME)/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux))
CROSS   = $(TOOLS)/opt/bin/m68k-amiga-elf-
M68K    = -std=gnu11 -m68020-60 -msoft-float -O2 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
          -Wno-pointer-sign -Wno-volatile-register-var -Wno-array-bounds -Wno-sign-compare -Wno-old-style-declaration
all: MemRate
.DELETE_ON_ERROR:

MemRate: build/memrate.elf
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
build/memrate.elf: memrate.c
	mkdir -p build
	$(CROSS)gcc $(M68K) -Wl,--emit-relocs,-Ttext=0 $< -o $@
# in the emulator (hidden; it says nothing about speed): every loop did its work, all memory is given back
EMU    ?= $(HOME)/work/fsuae-openaars/openaars/run.py
test: MemRate
	nice -n 19 python3 $(EMU) -s 120 "./MemRate CHECK" | tee build/test.txt
	grep -q "all loops right, no memory lost" build/test.txt
clean:
	rm -rf build MemRate
.PHONY: all test clean
