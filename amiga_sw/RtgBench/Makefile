AS=vasmm68k_mot
INC_ASM ?= ~/NDK_3.9/Include/include_i/
VASM_FLAGS	:= -quiet -m68040 -Fhunkexe -kick1hunks -nosym

TARGET		:= RtgBench
SOURCE		:= RtgBench.asm

all: $(TARGET)

$(TARGET): $(SOURCE) Makefile
	$(AS) $< -o $@ $(VASM_FLAGS) -I $(INC_ASM)

test: $(TARGET)
	INC_ASM=$(INC_ASM) ./test_rtgbench.sh

clean:
	rm -f $(TARGET)

.PHONY: all test clean
