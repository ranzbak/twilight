# EagaTest: README.md.  The Bartman/Abyss "Amiga C/C++" VSCode extension brings the compiler.
TOOLS  ?= $(lastword $(wildcard $(HOME)/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux))
CROSS   = $(TOOLS)/opt/bin/m68k-amiga-elf-
M68K    = -std=gnu11 -m68020-60 -msoft-float -O2 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
          -Wno-pointer-sign -Wno-volatile-register-var -Wno-array-bounds -Wno-sign-compare -Wno-old-style-declaration -Wno-missing-field-initializers -Wno-cast-function-type
all: EagaTest
.DELETE_ON_ERROR:

EagaTest: build/eagatest.elf
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
build/eagatest.elf: amiga.c pic.c saga.c pic.h
	mkdir -p build
	$(CROSS)gcc $(M68K) -Wl,--emit-relocs,-Ttext=0 amiga.c pic.c saga.c -o $@
clean:
	rm -rf build EagaTest
.PHONY: all clean
