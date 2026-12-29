# SagaRTG: README.md.  The Bartman/Abyss "Amiga C/C++" VSCode extension brings the compiler.
TOOLS  ?= $(lastword $(wildcard $(HOME)/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux))
CROSS   = $(TOOLS)/opt/bin/m68k-amiga-elf-
M68K    = -std=gnu11 -m68060 -msoft-float -O2 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
          -Wno-pointer-sign -Wno-volatile-register-var -Wno-array-bounds -Wno-sign-compare -Wno-old-style-declaration -Wno-cast-function-type
.DELETE_ON_ERROR:
SagaRTG: build/sagartg.elf
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
build/sagartg.elf: sagartg.c
	mkdir -p build
	$(CROSS)gcc $(M68K) -Wl,--emit-relocs,-Ttext=0 $< -o $@
clean:
	rm -rf build SagaRTG
.PHONY: clean
