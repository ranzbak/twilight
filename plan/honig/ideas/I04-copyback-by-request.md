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
