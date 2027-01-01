# A CPU reset right behind a write to SDRAM can lose that write

**Solved by C03** (2027-01-01). Found by sim/sdram_coherency (F5, 11 of its 57 known failures with the image's parameters SDRAM_WCOMB=0, SDRAM_L2=0); older than G02, noted in C01.
`rst_ack` comes when the core's last write is accepted, not when it is in the SDRAM; the reset follows a few clocks later.
In the whole machine it was first seen with the image's switches and `+param=4 +turbo=0 +chip8m=2 +seed=77 +fast=3 +slow=3` (memtest, test 16); 18 legs before that had lost no byte (G02, 2026-12-31).
It matters for programs that live through a reset (HRTmon, RAD:, resident modules) and only for the last word written before it.
Repair: not `rst_ack` waits, but the write does. `cpu_cache_new.v` holds its address, data and byte enables itself, so it goes out during or after the CPU's reset, and the first access of the CPU is ordered behind it
as behind any other write. Only a hard reset still clears it.
