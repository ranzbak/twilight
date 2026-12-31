# A CPU reset right behind a write to SDRAM can lose that write

Found by sim/sdram_coherency (F5, 11 of its 57 known failures with the image's parameters SDRAM_WCOMB=0, SDRAM_L2=0); older than G02, noted in C01.
`rst_ack` comes when the core's last write is accepted, not when it is in the SDRAM; the reset follows a few clocks later.
In the whole machine it was not seen: sim/kick memtest with those settings, 18 legs with resets, no byte lost (G02, 2026-12-31).
It matters for programs that live through a reset (HRTmon, RAD:, resident modules) and only for a word written in the last clocks before it.  Repair: let `rst_ack` wait for the write buffer to be empty.
