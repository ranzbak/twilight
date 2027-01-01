#!/usr/bin/env python3
"""held.py <out.s>: the block that the DDR3's front end still holds from a line read is old when the line has gone out again with a line write (ddr3_fastram's rl_*, the term lw_on):
a line is read from each of its blocks, changed in each, pushed, and then read past the cache, before anything else touches the DDR3."""
import sys
o = ["\torg\t0", "\tdc.l\t$3400,start", "\trept\t254", "\tdc.l\tbad", "\tendr", "\torg\t$10000", "bad:\tmove.w\t#1,$F100", "\tmove.w\t#$BAD0,$F102", "\tbra.s\t*", "start:",
	"\tmove.l\t#$80008000,d0", "\tcinva\tbc", "\tmovec\td0,cacr", "\tmove.l\t#$500FC020,d4", "\tmove.l\t#$500FC040,d5", "\tmove.l\t#$1234567,d3", "\tlea\t$50001000,a0", "\tmoveq\t#3,d6", "again:"]
for a in range(4):
	for b in range(4):
		for c in range(4):
			o += ["\tmovec\td4,dtt0", f"\tmove.l\t({16 * a},a0),d0", "\taddq.l\t#7,d3", f"\tmove.l\td3,({16 * b},a0)", "\tnop", "\tcpushl\tdc,(a0)", "\tmovec\td5,dtt0", f"\tmove.l\t({16 * c},a0),d1", f"\tmove.l\t({16 * b},a0),d2", "\tcmp.l\td2,d3", "\tbne.w\tbad"]
			if b == c: o += ["\tcmp.l\td1,d3", "\tbne.w\tbad"]
			o += ["\tlea\t(64,a0),a0"]
o += ["\tdbf\td6,again", "\tmove.w\t#$600D,$F102", "\tbra.s\t*"]
open(sys.argv[1], "w").write("\n".join(o) + "\n")
