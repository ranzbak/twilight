AS=vasmm68k_mot
VASM_FLAGS	:= -quiet -m68020 -no-opt -Fhunkexe -kick1hunks -nosym

all: Chip8M

%: %.asm Makefile
	$(AS) $< -o $@ $(VASM_FLAGS)

test: Chip8M MemOut Warm
	./test.sh

clean:
	rm -f Chip8M MemOut Warm

.PHONY: all test clean
