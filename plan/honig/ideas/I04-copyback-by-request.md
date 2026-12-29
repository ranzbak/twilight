# I04 A program that keeps the memory order itself

From the Ink/Metamorphosis session, 2026-12-29. Paul decides.

With HONIG_COH=1 all CPU stores are write-through while the unit is in use and 1.2 ms after (T083 in AP68080). Code that rewrites the same few KB
gets slower: 5.6 times for a read-add-write loop over 4 KB, in simulation. Metamorphosis draws bands of 16 rows in the cache while the unit works.

Idea: a bit in our own register `$DFF264`, 0 after a reset, that leaves fast RAM copyback: no push at the first use, no write-through, no tail. The
fence for older stores and the dropping of lines that the unit writes stay.

- Safe if the unit writes only card memory (write-through anyway) and its textures in fast RAM are pushed with `CacheClearU()` once they are made.
- Unsafe for a target or a depth buffer in fast RAM: so only by request. The bit is global: a second program that uses the unit loses its protection.
- Worth about 3 % for Metamorphosis (7.4 -> 7.6 pictures a second, their estimate), only with M09. Other programs: not asked.
- An Apollo machine does not have the bit; a program that sets it must run there without it (a write to an unused register). To check first: what a
  write to `$DFF264` does on their unit.

2026-12-29: Paul does not want modes that Maggie 3D lacks (I05), for the sake of later compatibility. This bit would be one of ours too, in our own `$DFF264`: ask Paul with that said.

2026-12-29, later: Paul stopped the port of Metamorphosis, the only program that asked for this bit. Its session's last figure: at most 3 % at 127 s (24,016 jobs, about
1.6 M clocks of waiting in a picture of 40 M or more). Worked out from board figures and a simulated CPU part, not measured and not reviewed. Nobody needs the bit now.

2026-12-29, later still: the Masagin session measured the write-through cost on the board: up to 9 times for CPU drawing in fast RAM while a job runs, up to 8 just after one (figures in I06). So the cost is real for
programs that mix CPU and engine; they now order their pictures around it. I06 is the way without a bit of our own.
