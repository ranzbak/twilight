#!/usr/bin/env python3
"""big.py <mask 1..15> <step in lines> <out>: the whole data cache dirty, then CPUSHA, four times: one line write behind the other, as long as it goes"""
import sys
m, st, name = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
o = ["\torg\t0", "\tdc.l\t$3400,start", "\trept\t254", "\tdc.l\tbad", "\tendr", "\torg\t$10000", "bad:\tmove.w\t#$BAD0,$F102", "\tbra.s\t*", "start:\tmove.l\t#$80008000,d0", "\tcinva\tbc", "\tmovec\td0,cacr",
	"\tmove.l\t#$500FC020,d0", "\tmovec\td0,dtt0", "\tmoveq\t#3,d5", "\tmove.l\t#$1234567,d1", f"r:\tlea\t$50100000,a0", f"\tmove.w\t#{1024 // st - 1},d2", "l:"]
for b in range(4):
	if m >> b & 1:
		for w in range(4): o.append(f"\tmove.l\td1,({16 * b + 4 * w},a0)")
o += ["\tadd.l\t#$01020305,d1", f"\tlea\t({64 * st},a0),a0", "\tdbf\td2,l", "\tcpusha\tdc", "\tdbf\td5,r"]
mem = {}; d1 = 0x1234567
for r in range(4):
	for l in range(0, 1024 // st * st, st):
		for b in range(4):
			if m >> b & 1: mem[0x100000 + 64 * l + 16 * b >> 4] = f"{d1:08x}" * 4
		d1 = (d1 + 0x01020305) & 0xFFFFFFFF
o += ["\tmove.w\t#$600D,$F102", "\tbra.s\t*"]
open(name + ".s", "w").write("\n".join(o) + "\n")
open(name + ".exp", "w").write("".join(f"{l:x} ffff {d}\n" for l, d in sorted(mem.items())))
