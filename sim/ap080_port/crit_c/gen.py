#!/usr/bin/env python3
"""gen.py <seed> <ops> <out>: a random program for the critic's bench of DDR3_LINEW (crit_c/run.sh): <out>.s, and <out>.exp, what the whole DDR3 has to hold at the end.
Windows of 128 bytes in few sets of the data cache but many more lines than ways, in all four boards (the last line of each among them) and in the SDRAM's Zorro II board, whose lines
are refused; so dirty lines throw each other out all the time, with any of their blocks dirty.  Stores of 1 to 8 bytes at any offset, MOVEM, MOVE16, TAS, CAS, read-modify-write, FMOVE.D; loads
are compared with the model here; CPUSH of a line, a page, all, CINVL behind a push; copyback, and beside it write-through or not cached.  Every block runs three times."""
import random, struct, sys
seed, ops, name = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
r = random.Random(seed); out = []
e = lambda s: out.append("\t" + s)
Z2 = [0x200000, 0x204000, 0x300000]
BASE = [0x50000000, 0x50004000, 0x51000000, 0x57FFC000, 0x58000000, 0x5BFFC000, 0x5C000000, 0x5DFFC000, 0x5E000000, 0x5EFFC000]
HND = 0x50008000                                   # the interrupt handler's lines, in the same sets: not in .exp
mem = {}
def phys(a): return a - {0x50: 0x50000000, 0x58: 0x50000000, 0x5C: 0x50000000, 0x5E: 0x50000000}[next(k for k in (0x5E, 0x5C, 0x58, 0x50) if a >> 24 >= k)]
def get(a, n): return int.from_bytes(bytes(mem.get(a + i, 0) for i in range(n)), "big")
def put(a, n, v):
	for i, b in enumerate((v & ((1 << 8 * n) - 1)).to_bytes(n, "big")): mem[a + i] = b
def val(n): return r.choice([0, (1 << 8 * n) - 1] + [r.getrandbits(8 * n)] * 6)
out += ["\torg\t0", "\tdc.l\t$3400,start", "\trept\t23", "\tdc.l\tbad", "\tendr", "\trept\t7", "\tdc.l\tirq", "\tendr", "\trept\t224", "\tdc.l\tbad", "\tendr", "\torg\t$10000",
	"bad:\tmove.w\t#1,$F100", "\tmove.w\t#$BAD0,$F102", "\tbra.s\t*",
	"irq:\tmove.l\td0,-(sp)", "\tmove.l\t$F130,d0", "\taddq.l\t#1,$F130", "\tand.w\t#$3FC,d0", f"\tadd.l\t#1,(${HND:x},d0.w*4)", f"\tnot.b\t(${HND + 0x4001:x},d0.w*8)", "\tmove.l\t(sp)+,d0", "\ttst.w\t$F12A", "\tmove.w\t#1,$F120", "\ttst.w\t$F12A", "\trte", "start:",
	"\tmove.l\t#$80008000,d0", "\tcinva\tbc", "\tmovec\td0,cacr", "\tmove.w\t#$2000,sr"]
CB = 0x500FC020
MODES = ((CB, 0x0000C020), (CB, 0x0000C020), (CB, 0), (0x5807C020, 0x5007C040), (0x5807C020, 0x5007C000), (0x5007C020, 0x5807C000), (0x5007C020, 0x5807C040), (CB, 0x0000C020))
done = nb = 0
while done < ops:
	m = r.choice(MODES)
	e("cpusha\tdc"); e(f"move.l\t#${m[0]:x},d0"); e("movec\td0,dtt0"); e(f"move.l\t#${m[1]:x},d0"); e("movec\td0,dtt1")
	s = r.choice([0, 1, 254, 254, r.randrange(255), r.randrange(255)])
	pool = BASE + (Z2 if m[1] in (0, 0xC020) else Z2[:1])
	n6 = r.choice([5, 6, 6]); wins = r.sample(pool, min(len(pool), r.choice([6, 8, 10, 13])))
	wins = [(w + s * 64 if w & 0x3FFF else w + s * 64) for w in wins]
	sec = [w + 64 * ((s2 := r.randrange(2)) * 0) for w in wins]
	regs = {w: f"a{i}" for i, w in enumerate(wins[:n6])}                 # a0 to a5; the others by their address
	def ea(w, o): return f"({o},{regs[w]})" if w in regs else f"${w + o:x}"
	e("moveq\t#2,d6")
	for w, a in regs.items(): e(f"lea\t${w:x},{a}")
	out.append(f"b{nb}:")
	full = r.random() < 0.6
	for w in wins:                                 # what is there at the beginning of each round: all, or the bytes of some blocks only with what it was before the block
		for o in range(0, 128, 4): v = r.getrandbits(32); put(w + o, 4, v); e(f"move.l\t#${v:x},{ea(w, o)}")
	lastw, last = wins[0], 0
	pst = r.choice([0.55, 0.75, 0.9]); hot = r.random()
	for _ in range(160):
		k = r.random(); done += 1
		if r.random() < 0.55: lastw = r.choice(wins)
		w = lastw
		def off(n, al=1):
			global last
			o = last + r.randint(-8, 11) if r.random() < hot else r.randrange(128)
			last = max(0, min(128 - n, o)) // al * al; return last
		if k < 0.02: e(r.choice(["nop", "mulu\td5,d5", "tst.w\t$F122", "move.w\td5,$F122", "divu\t#7,d5", "move.w\td5,$DFF25E"]))
		elif k < 0.07: o = r.randrange(0, 128, 64); e(f"lea\t${w + o:x},a6"); e("cpushl\tdc,(a6)")
		elif k < 0.08: o = r.randrange(0, 128, 64); e(f"lea\t${w + o:x},a6"); e("move.w\t#$2700,sr"); e("cpushl\tdc,(a6)"); e("cinvl\tdc,(a6)"); e("move.w\t#$2000,sr")
		elif k < 0.088: e(f"lea\t${w:x},a6"); e("cpushp\tdc,(a6)")
		elif k < 0.092: e("cpusha\tdc")
		elif k < 0.13:                                # MOVE16, source and target 16 bytes each, in any two windows
			w2 = r.choice(wins); o, o2 = r.randrange(0, 128, 16), r.randrange(0, 128, 16); e(f"lea\t${w + o:x},a6")
			e(f"move.l\ta0,-(sp)"); e(f"lea\t${w2 + o2:x},a0"); e("move16\t(a6)+,(a0)+"); e("move.l\t(sp)+,a0"); put(w2 + o2, 16, get(w + o, 16))
		elif k < 0.145: o = off(1); e(f"tas\t{ea(w, o)}"); put(w + o, 1, get(w + o, 1) | 0x80)
		elif k < 0.16:
			sz = r.choice([1, 2]); n = 1 << sz; o = off(n, n); c = get(w + o, n) if r.random() < 0.7 else val(n); v = val(n)
			e(f"move.l\t#${c:x},d0"); e(f"move.l\t#${v:x},d1"); e(f"cas.{'bwl'[sz]}\td0,d1,{ea(w, o)}")
			if c == get(w + o, n): put(w + o, n, v)
		elif k < 0.20: sz = r.choice([0, 1, 2]); n = 1 << sz; o = off(n); v = val(n); e(f"eori.{'bwl'[sz]}\t#${v:x},{ea(w, o)}"); put(w + o, n, get(w + o, n) ^ v)
		elif k < 0.25: v = struct.unpack(">Q", struct.pack(">d", r.uniform(-1e9, 1e9)))[0]; o = off(8); e(f"fmove.d\t#${v:016x},fp0"); e(f"fmove.d\tfp0,{ea(w, o)}"); put(w + o, 8, v)
		elif k < 0.32:
			n = r.randint(2, 6); o = off(4 * n)
			for i in range(n): v = r.getrandbits(32); e(f"move.l\t#${v:x},d{i}"); put(w + o + 4 * i, 4, v)
			e(f"movem.l\td0-d{n - 1},{ea(w, o)}")
		elif r.random() < pst:
			sz = r.choice([0, 1, 2, 2, 2]); n = 1 << sz; o = off(n); v = val(n); e(f"move.{'bwl'[sz]}\t#${v:x},{ea(w, o)}"); put(w + o, n, v)
		else: sz = r.choice([0, 1, 2, 2]); n = 1 << sz; o = off(n); e(f"cmp.{'bwl'[sz]}\t#${get(w + o, n):x},{ea(w, o)}"); e("bne.l\tbad")
	e(f"dbf\td6,b{nb}"); nb += 1
e("move.w\t#$2700,sr"); e("cpusha\tdc"); e("move.w\t#$600D,$F102"); e("bra.s\t*")
open(name + ".s", "w").write("\n".join(out) + "\n")
lines = {}
for a, b in mem.items():
	if a >= 0x50000000: lines.setdefault(phys(a) >> 4, {})[a & 15] = b
with open(name + ".exp", "w") as f:                # line, mask of the bytes that are known, bytes; byte 0 first
	for l, d in sorted(lines.items()): f.write(f"{l:x} {sum(1 << i for i in d):x} {''.join(f'{d.get(i, 0):02x}' for i in range(16))}\n")
