# oaserial.device: README.md.  The Bartman/Abyss "Amiga C/C++" VSCode extension brings the compiler.
TOOLS ?= $(lastword $(wildcard $(HOME)/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux))
CROSS  = $(TOOLS)/opt/bin/m68k-amiga-elf-
M68K   = -std=gnu11 -m68020 -O2 -nostdlib -ffreestanding -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
         -Wno-pointer-sign -Wno-volatile-register-var -Wno-array-bounds

all: oaserial.device
.DELETE_ON_ERROR:

oaserial.device: build/device.elf
build/device.elf: device.c proto.c proto.h sana.h Makefile | build
	$(CROSS)gcc $(M68K) $(EXTRA) -Wl,--emit-relocs,-Ttext=0 device.c proto.c -o $@
oaserial.device:
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
# the test program for the Amiga (test/fsuae/run.py)
build/oatest: build/oatest.elf
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
build/oatest.elf: test/oatest.c Makefile | build
	$(CROSS)gcc $(M68K) -Wl,--emit-relocs,-Ttext=0 $< -o $@
build:
	mkdir -p $@

test:
	python3 test/proto_test.py
clean:
	rm -rf build oaserial.device
.PHONY: all test clean
