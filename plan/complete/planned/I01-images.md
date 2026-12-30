# I01 Images

1: C01 + B01 + N01-N03.  2: S01`s tasks.  3: A01.  4: G02.  The coordinator builds on the VM (2 or 3 placements), checks the CPU netlist in the four memory modes, and asks Paul before loading.

Trial images 2026-12-30 (C01 + B01 + N01, no new firmware, not for the board): n1a ExtraNetDelay_high WNS +0.027, 49,359 LUTs, 93.3 % slices; n1b AltSpreadLogic_high +0.085, 49,588, 97.2 %; 122.5 block RAMs.
Build with MAX_BRAM=300 (half block RAMs): synthesis estimates 292 of 270 and puts most of crt_post's 18 decode tables into LUTs (m6a 5, n1b 12).  crt_post alone: 1,416 -> 1,014 LUTs for +1.5 block RAMs
with a limit of 40 and 49.  Not yet tried on the whole design: 160 was a mistake, it made things worse.

## From N04 (Roadshow in the emulator), for the board test of the network card
- Roadshow 1.15 with a2065.device 2.16 works on the emulated card: DHCP, ping, 5 to 15 MB each way, Offline/Online, 1 % loss.
- `NetShutdown` does not return with this driver, on UAE's own card either: expect it on the board, it is no fault of ours. To stop the network: Offline, or a reset.
- Not tested there, so to do here: a reset with the network running, name lookup, ftp, transfers of minutes, NetShutdown.
- TCP hides damaged frames: after every transfer look at Roadshow's checksum error counter, not only at the file.
- Without a speed limit our card lost 14 of 22,917 frames (MISS, bursts of 17 to 21 frames against 16 descriptors), UAE's 2 of 21,841; cause of the difference open. The serial line is slower than that.

## Try: small control sets into the logic (space list, item 18)
`CTRL_SET=8` (build_ap040.tcl, default auto): in m4a 578 control sets hold fewer than 8 flip-flops, 2,409 flip-flops in 991 slices.  A separate synthesis: same commit, same two placements, with and without;
compare slices, control sets, LUTs and WNS.  8 is a first guess; it can add a logic level to a tight path.  Not run yet, so the option itself is untested too.
