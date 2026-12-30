# N04 Tests against UAE and the data sheet

By someone who did not write N01-N03 and does not read their code: only `net-contract.md`, the Am7990 data sheet's rules and UAE.
1. `sim/net_uae/`: UAE's `a2065.cpp` compiled on the PC as the reference (outside the repository's sources: read it from `~/work/fsuae-openaars`, do not copy it in), driven by a script
   of Amiga accesses and network packets; the same script on (a) `lance.c` with a model of the logic, (b) later the real RTL.  Compared: every register read, descriptor, buffer, interrupt.
   Random scripts with a seed, and the sequence real drivers use: STOP, CSR1-3, INIT, wait for IDON, STRT with INEA, ring of 8 to 16 descriptors, wrap, no free descriptor, chained buffers, loopback.
2. A list of the places where UAE and the data sheet differ, and which one the driver needs.
3. FS-UAE with our `lance.c` in place of its own, as a build of its own in `~/work/fsuae-net` (a copy; leave `~/work/fsuae-openaars` alone), ready for `a2065.device` when Paul has one.
Start with 1 against a small stand-in for `lance.c`, so that the bench is proven (planted errors) before N02 is ready.
