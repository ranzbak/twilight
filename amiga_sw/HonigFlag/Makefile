# HonigFlag: README.md.  The Bartman/Abyss "Amiga C/C++" VSCode extension brings the compiler.
TOOLS  ?= $(lastword $(wildcard $(HOME)/.vscode/extensions/bartmanabyss.amiga-debug-*/bin/linux))
CROSS   = $(TOOLS)/opt/bin/m68k-amiga-elf-
HONIG  = ../../tools/honig
MODEL  ?= $(HONIG)/model.c
M68K    = -std=gnu11 -m68060 -msoft-float -O2 -nostdlib -fomit-frame-pointer -fno-tree-loop-distribute-patterns -Wall -Wextra \
          -Wno-pointer-sign -Wno-volatile-register-var -Wno-array-bounds -Wno-sign-compare -Wno-old-style-declaration
all: HonigFlag
.DELETE_ON_ERROR:

HonigFlag: build/honigflag.elf
	@! $(CROSS)objdump -r $< | grep R_68K_PC32 || { echo "$<: a jump that elf2hunk breaks"; false; }
	$(TOOLS)/elf2hunk $< $@ > /dev/null
build/honigflag.elf: amiga.c flag.c flag.h expect.h build/flag.dds
	$(CROSS)gcc $(M68K) -Wl,--emit-relocs,-Ttext=0,-Map=build/honigflag.map amiga.c flag.c -o $@
build/flag.dds: $(HONIG)/flag.png $(HONIG)/png2dds.py | build
	python3 $(HONIG)/png2dds.py $< $@
build:
	mkdir -p $@

# the PC side; the right answers come from the model
build/host: host.c flag.c flag.h $(MODEL) $(HONIG)/model.h | build
	gcc -std=gnu11 -O2 -Wall -Wno-unused-result -DHOST host.c flag.c $(MODEL) -o $@
build/host.so: host.c flag.c flag.h $(MODEL) $(HONIG)/model.h | build
	gcc -std=gnu11 -O2 -Wall -Wno-unused-result -DHOST -shared -fPIC -Dmain=host_main host.c $(MODEL) flag.c -o $@
expect: build/host build/flag.dds
	build/host expect build/flag.dds > expect.h
# expect.h is up to date; and the 68k code of flag.c, in an emulator, gives the same sums and pictures.  PYTHON: one with the package unicorn
PYTHON ?= python3
build/flag68k.elf: flag.c flag.h | build
	$(CROSS)gcc $(M68K) -Wl,-Ttext=0x10000,-e,flag_picture flag.c -o $@
test: HonigFlag build/host build/host.so build/flag.dds build/flag68k.elf
	build/host expect build/flag.dds | cmp - expect.h
	$(PYTHON) test.py $(CROSS)objdump
	$(PYTHON) test_os.py
mutants: build/host build/flag.dds
	./mutants.sh $(MODEL)
clean:
	rm -rf build HonigFlag
.PHONY: all expect test mutants clean
