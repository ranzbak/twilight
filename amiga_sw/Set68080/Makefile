AS=vasmm68k_mot
VASM_FLAGS	:= -quiet -m68040 -no-opt -Fhunkexe -kick1hunks -nosym

TARGET		:= Set68080
SOURCE		:= Set68080.asm

all: $(TARGET)

$(TARGET): $(SOURCE) Makefile
	$(AS) $< -o $@ $(VASM_FLAGS)

# on the reference model of the AP68080: PCR with the key, never and always there; and a 68040 without AMMX
CORE		:= ../../lib/AP68080
test: test.s $(SOURCE)
	sed '/^	section/d' $(SOURCE) > test_set68080.i
	$(AS) test.s -o test.bin -quiet -m68040 -no-opt -Fbin
	python3 $(CORE)/tb/bin2hex.py test.bin test.hex
	$(MAKE) -s -C $(CORE)/ref
	for m in "x080" "x080 pcr_mode=0" "x080 pcr_mode=2" ""; do $(CORE)/build/ref/ref_main test.hex $$m || exit 1; done
	rm -f test.bin test.hex test_set68080.i

clean:
	rm -f $(TARGET)

.PHONY: all test clean
