#!/usr/bin/env python3
"""rnd_store.py <seed> [<ops> [far]]: a random program for sim/ap080_port, on stdout: stores of every size at every offset, misaligned ones too,
beside reads of the same 16 bytes, in 256 bytes at the same place of four areas: twice in the 128 MB board, in the 64 MB one and in the 16 MB one.  Every read is compared with what a model here says.  The board is once
not cached (every access goes to the DDR3), once write-through, once copyback, once half of each (a lone store between dirty lines that leave).  Each block runs three times: then its code is in the cache
and stores come back to back.  $DFF25E: a store that starts a job of the 3D unit, which waits for the stores before it.
far: nearly all stores, each to other 16 bytes: they queue up as far as ap040_ram_seq."""
import random, sys
seed, ops = int(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 6000
r, far = random.Random(seed), "far" in sys.argv
out = ["DDR\tequ\t$50000000", "\torg\t0", "\tdc.l\t$3400,start", "\trept\t254", "\tdc.l\tbad", "\tendr", "\torg\t$10000",
	"bad:\tmove.w\t#1,$F100", "\tmove.w\t#$BAD0,$F102", "\tbra.s\t*", "start:"]
e = lambda s: out.append("\t" + s)
N, S = 256, "bwl"
AREAS = (0, 0x1000000, 0x8000000, 0xE000000)               # a0, a2, a3, a4
mems, area = [bytearray(N) for _ in AREAS], 0
def reg():                                             # the last area, mostly
	global area
	if r.random() < 0.3: area = r.randrange(4)
	return "a0 a2 a3 a4".split()[area]
def val(n): return r.choice([0, (1 << 8 * n) - 1, r.getrandbits(8 * n), r.getrandbits(8 * n), r.getrandbits(8 * n)])
def off(n):                                            # near the last one, mostly: the same 16 bytes
	global last
	o = last + r.randint(-6, 9) if r.random() < 0.8 and not far else r.randrange(N)
	last = max(0, min(N - n, o)); return last
def store():
	k = r.random(); s = r.choice([0, 1, 2, 2, 2]); n = 1 << s; a = reg(); mem = mems[area]
	if k < 0.1:                                         # a run of long words, as MOVEM
		m = r.randint(2, 6); o = off(4 * m)
		for i in range(m):
			v = r.getrandbits(32); e(f"move.l\t#${v:x},d{i}"); mem[o + 4 * i:o + 4 * i + 4] = v.to_bytes(4, "big")
		e(f"movem.l\td0-d{m - 1},({o},{a})")
	else:
		o = off(n); v = val(n); mem[o:o + n] = v.to_bytes(n, "big")
		if r.random() < 0.5: e(f"move.{S[s]}\t#${v:x},({o},{a})")
		else: e(f"move.l\t#${v:x},d7"); e(f"move.{S[s]}\td7,({o},{a})")
def load():
	s = r.choice([0, 1, 2, 2]); n = 1 << s; o = off(n); a = reg(); mem = mems[area]
	e(f"cmp.{S[s]}\t#${int.from_bytes(mem[o:o + n], 'big'):x},({o},{a})"); e("bne.l\tbad")
MODES = ((0x500FC040, "not cached"), (0x500FC000, "write-through"), (0x500FC020, "copyback"), (0x5807C020, "a0, a2 not cached, a3, a4 copyback"))
done = nb = 0
while done < ops:
	mode, name = MODES[nb % 4]; mixed = nb % 4 == 3
	e("cpusha\tdc")
	e(f"move.l\t#${mode:x},d0"); e("movec\td0,dtt0"); e(f"move.l\t#${0x5007C040 if mixed else 0:x},d0"); e("movec\td0,dtt1"); e("move.l\t#$80008000,d0"); e("movec\td0,cacr")
	e(f"lea\tDDR+${0x1000 * r.randrange(16) + 0xF00 * r.randrange(2):x},a0"); e("moveq\t#2,d6")
	for k in (1, 2, 3): e(f"move.l\ta0,a{k + 1}"); e(f"add.l\t#${AREAS[k]:x},a{k + 1}")
	out.append(f"b{nb}:\t; {name}")
	last = r.randrange(N)
	for i in range(0, 4 * N, 4):
		v = r.getrandbits(32); mems[i // N][i % N:i % N + 4] = v.to_bytes(4, "big"); e(f"move.l\t#${v:x},({i % N},{'a0 a2 a3 a4'.split()[i // N]})")
	mix = 0.97 if far else r.choice([0.5, 0.75, 0.9])                    # stores among all
	for _ in range(150):
		k = r.random()
		if k < 0.03: e(r.choice(["nop", "mulu\td5,d5", "tst.w\t$F120", "move.w\td5,$F120", "divu\t#7,d5"]))
		elif k < 0.05 and mode != 0x500FC020: o = r.randrange(0, N, 64); e(f"lea\t({o},a0),a1"); e("cinvl\tdc,(a1)")     # nothing dirty: the next read is a line
		elif k < 0.05: o = r.randrange(0, N, 64); e(f"lea\t({o},a0),a1"); e("cpushl\tdc,(a1)")
		elif mixed and k < 0.12:                                # line, store, line
			o = r.randrange(0, N, 64); e(f"lea\t({o},a3),a1"); o = r.randrange(0, N, 64); e(f"lea\t({o},a4),a5"); e("cpushl\tdc,(a1)")
			o = off(4); v = val(4); mems[0][o:o + 4] = v.to_bytes(4, "big"); e(f"move.l\t#${v:x},({o},a0)"); e("cpushl\tdc,(a5)")
		elif k < 0.055: e("move.w\td5,$DFF25E")
		elif r.random() < mix: store()
		else: load()
		done += 1
	for i in range(0, 4 * N, 4): e(f"cmp.l\t#${int.from_bytes(mems[i // N][i % N:i % N + 4], 'big'):x},({i % N},{'a0 a2 a3 a4'.split()[i // N]})"); e("bne.l\tbad")
	e(f"dbf\td6,b{nb}")
	nb += 1
e("cpusha\tdc"); e("move.w\t#$600D,$F102"); e("bra.s\t*")
print("\n".join(out))
