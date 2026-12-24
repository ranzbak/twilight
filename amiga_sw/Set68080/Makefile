AS=vasmm68k_mot
VASM_FLAGS	:= -quiet -m68040 -no-opt -Fhunkexe -kick1hunks -nosym

TARGET		:= Set68080
SOURCE		:= Set68080.asm

all: $(TARGET)

$(TARGET): $(SOURCE) Makefile
	$(AS) $< -o $@ $(VASM_FLAGS)

clean:
	rm -f $(TARGET)
