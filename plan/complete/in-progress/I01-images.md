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

## Board test of the first real image (i1x, commit e2fd2cb8, core e79716e)
Order: 1 to 4 without the network program, so that a fault of the network card is not mistaken for something else.

| | What | Right when |
|-|-|-|
| 1 | Cold start, then `Reboot` three times; old core's firmware must also start (card swapped first or last) | Workbench each time; the boot log names the network card with the new firmware |
| 2 | HRTmon: Ctrl+Break (2.39 AMMX) | opens, leaves, Ctrl does not hang |
| 3 | 256 colours: 1280x800, 1344x768 or 1152x864; then 1440x900 and 1280x1024; the mouse pointer | thin lines and small text without lost columns, both edges of the picture there, the pointer's tip where it clicks |
| 4 | HiColor modes, AGA screens, a game, a demo, Garden or Ink, 3 mode changes | as before |
| 5 | Files: copy 50 MB on the hard disk and compare, with and without network traffic | equal |
| 6 | Network: steps below | ping without loss, a file up and down with the same checksum |
| 7 | ZModem over the card (N06): `oaserial.device` in `DEVS:`, NComm with that device name, unit 0; on the PC `sz` / `rz` on the port that `openaars-net` names (`amiga_sw/OaSerial/README.md`) | a 1 MB file each way with the same checksum, at about 180 KB/s |

Network, PC (once per start of the PC; `tools/net/README.md`): `oanet0` with 192.168.70.1, then `./openaars-net --port /dev/serial/by-id/usb-Silicon_Labs_CP2105_*_if00-port0`.
Network, Amiga: Roadshow 1.15 installed, `a2065.device` 2.16 in `DEVS:Networks/`, and `DEVS:NetInterfaces/A2065` from Roadshow's `Storage/NetInterfaces/A2065` with `configure=dhcp` replaced by
`address=192.168.70.2` and `netmask=255.255.255.0`; then `AddNetInterface DEVS:NetInterfaces/A2065`, `ping -c 10 192.168.70.1`, `ShowNetStatus INTERFACE=A2065`.
Note the figures: file down, file up (about 190 KB/s is the line's limit), the same while a file is copied on the disk, "Longest read" and the checksum counter.
Then: reset with the network running, Offline and Online, the PC program stopped and started.  `NetShutdown` does not come back with this driver, on UAE's own card either.

## Built 2026-12-30: i1a to i1d (e2fd2cb8, core e79716e; HONIG_COH=1 FPU_BANK=2 NET_A2065=1 MAX_BRAM=300)
| | Placement | CTRL_SET | WNS | LUTs | Slices | Control sets | Block RAM |
|-|-|-|-|-|-|-|-|
| i1a | ExtraNetDelay_high | auto | +0.017 | 48,320 | 15,269 | 1,585 | 128 |
| i1b | AltSpreadLogic_high | auto | +0.039 | 48,441 | 15,285 | 1,597 | 128 |
| i1c | ExtraNetDelay_high | 8 | +0.132 | 48,924 | 15,103 | 1,207 | 128 |
| i1d | AltSpreadLogic_high | 8 | +0.048 | 49,129 | 15,278 | 1,223 | 128 |

CTRL_SET=8 stays.  Block RAM (read from the reports by the space session): 5.5 more than n1b through MAX_BRAM=300: crt_post's tables 3 (saves 756 LUTs, keep), `rtg_sprite` m0 to m3 2 (73 LUTs: back
into LUTs, S05 does it), VexOsd's cache tags 0.5 (82 LUTs: `ram_style` in a generated file, only if block RAM runs out).

**a1b, a trial for the space** (2026-12-31, cc-a01 020573d1, core e79716e, as i1c with EAGA=1 NATTY=1; not for the board: Natty before its repairs, EAGA's registers not wired): 49,475 LUTs (78.0 %, i1c + 551), 14,748 slices (93.1 %),
1,216 control sets, 129 block RAMs, 128 DSP, WNS +0.007, no failing path.  Natty about 500 LUTs in the image (688 by yosys), EAGA's pixel path 213.
Still to come, estimated: S03 160, S05 180, H01 100-250, G02 100-130, A02 5, H02 310-500 if Paul wants it: 850 to 1,200 LUTs.

**e1a, a trial for the space** (2026-12-31, cc-s05 d93a6900, core 4909797, as a1b with EAGA_COH=1: the whole of EAGA with its registers, and Natty repaired; not for the board before the critic of S05 is done): 49,849 LUTs (78.6 %, a1b + 374), 14,987 slices (94.6 %), 1,207 control sets, 127 block RAMs, 133 DSPs, WNS +0.041 ns, WHS +0.036 ns, no path fails. Not in it: 8 MB of chip RAM, H01, the new pointer.

**e2a, a trial for the space with everything written so far** (2026-12-31, a trial merge of cc-s05 and G02's 8 MB option, core efe262e, as e1a with CHIP8M=1; not for the board): 50,022 LUTs (78.9 %, e1a + 173), 15,331 slices (96.7 %), 1,240 control sets, 127 block RAMs, 133 DSPs, WNS +0.037 ns, WHS +0.031 ns, no path fails.
Still to come: H01 (100 to 250 LUTs), S07 (80 to 150), A02 (3), and H02 if Paul wants it (guessed 310 to 500). LUTs are not the limit, slices are: 519 are free.

**i2a, for the board: Natty** (2026-12-31, core-complete 68149938, core e79716e as in i1c, NATTY=1, EAGA=1 without its registers): 49,449 LUTs (78.0 %), 15,112 slices (95.3 %), 129 block RAMs, WNS +0.074 ns, WHS +0.036 ns. Its core's netlist: 100 random programs beside the RTL, 17.7 million clocks, no difference.

**i1c on the board since 2026-12-31 01:48** (JTAG; md5 9db465453fd0fe06272c95e06b3972f2).  Before: its CPU netlist in lock step with the source, 100 random programs and 712 runs of the fixed set, no difference (`t_extw` fails in both, as
designed without its bench).  Boots with the firmware of 2026-12-22 that is on the card: SD card, Kickstart, hard disk; the HDMI chip answers on I2C.  Steps 1 to 5 of the table wait for Paul; 6 and 7 for the new firmware on the card.

**i2a on the board since 2026-12-31 06:36** (JTAG; md5 9404926b5ddd05e80c27d5262e51a270), in place of i1c.  Before: 100 random programs and the 712 runs of the fixed set on its CPU netlist, no difference (`t_extw` as with i1c).
Boots as i1c did: SD card, Kickstart, hard disk.  The first load found the HDMI chip silent, the second one, a few minutes later, had it answering: the fan's noise, as known.  Steps 1 to 5 of the first table and the table below wait for Paul.

**i3a and i3b, for the board: EAGA with its registers, Natty, the 8 MB option** (2026-12-31, core-complete 975d87dd, core d0c9f17; CTRL_SET=8 HONIG_COH=1 FPU_BANK=2 NET_A2065=1 MAX_BRAM=300 EAGA=1 EAGA_COH=1 NATTY=1 CHIP8M=1):
| | Placement | WNS | WHS | LUTs | Slices | Control sets | Block RAM |
|-|-|-|-|-|-|-|-|
| i3a | ExtraNetDelay_high | +0.150 | +0.036 | 50,011 (78.9 %) | 15,117 (95.4 %) | 1,242 | 127 |
| i3b | AltSpreadLogic_high | +0.095 | +0.036 | 50,081 (79.0 %) | 15,549 (98.1 %) | 1,234 | 127 |

i3a is the one to load, md5 06ae5caf19a87a9d22ec2c393b1bf1d7 (`~/.cache/ap080-images/`).  No undriven net and no critical warning that i2a does not have.  Not in them: A02 (vector 20), G03, H01, S07.
How many slices are taken depends more on the placement than on the design: 432 between these two, so count LUTs and control sets when judging what still fits.

**i3a on the board since 2026-12-31 08:56** (JTAG), in place of i2a.  Before: 100 random programs and 724 runs of the fixed set on its CPU netlist, no difference.  `t_extw`, `t_screen` and `t_scroff` fail in both, by design: they wait
4096 clocks for the cache to become copyback again (EXT_IDLE=12), the image has 17.  Boots as i1c did, the HDMI chip answers.  The card's firmware (2026-12-22) has no menu line for the 8 MB yet.  Paul's test: `../eaga-board-test.md`, then the two tables of this file.

**i4t, a trial for S07's timing** (2026-12-31, core-complete 60382252 with cc-s07 6f3ad584 before its repairs, core 6519121 with vector 20; as i3a, ExtraNetDelay_high; not for the board): 50,088 LUTs (i3a + 77), 15,336 slices (96.8 %), 1,220 control sets,
127.5 block RAMs, WNS +0.138 ns, WHS +0.036 ns.  The longer path to the colour registers (half transparent pointer) is not among the worst.

**i4a and i4b, for the board: as i3a, with the repairs in Agnus (G03), Natty's interrupt (A02) and the new pointer (S07)** (2026-12-31, core-complete 70e96e21, core 6519121):
| | Placement | WNS | WHS | LUTs | Slices | Control sets | Block RAM |
|-|-|-|-|-|-|-|-|
| i4a | ExtraNetDelay_high | +0.120 | +0.036 | 50,141 (79.1 %) | 15,170 (95.7 %) | 1,260 | 127.5 |
| i4b | AltSpreadLogic_high | +0.027 | +0.036 | 50,083 (79.0 %) | 15,480 (97.7 %) | - | 127.5 |

i4a is the one to load, md5 a4910c938efd19bcf145bbe187ebb75f, after its processor check.  No undriven net and no critical warning that i3a does not have.

**i4a on the board since 2026-12-31 10:31** (JTAG), in place of i3a.  Before: 100 random programs and 728 runs of the fixed set on its CPU netlist, no difference; the 12 runs of `t_extw`, `t_screen` and `t_scroff` fail as in i3a, by design.
Boots as i3a did: SD card, Kickstart, hard disk, the HDMI chip answers.  T088 (can two writes of the 3D engine come so close together that the CPU's cache misses one?): no.  They are 3 clocks apart at least, by the RTL and in 261,133 measured ones, and a drop waits 1 clock at most; the test that failed gave them in consecutive clocks.

Paul's runs on i4a: Ink 20 fps as before, no crash, no glitch, sound right.  Masagin 27.6 fps (27.1 on the earlier image it was measured on), no glitch, sound right.  Starstruck (TBL, AGA) with a ZModem transfer coming in at first: everything right, some scenes faster than on the older image it was last seen on.  FPGA 44 degrees with the fan.

**EagaTest on the board, i4a, 2026-12-31 11:10** (Paul's photo): `All right`.  Registers right; all 30 pictures right at 49.92 Hz, 100 of 100 pictures, lines as wanted, from 304x224 to 1920x1080 and in all formats; back to the RTG screen (mode $0002, $40000000) right.
By eye all correct but one thing: under the two flips in the driver's raster (RIVA FAST RAM, RIVA CARD) the picture comes a second time, greenish and distorted.  By a photo the raster is 640x480 (360 of 480 lines are right): Picasso96 gave that mode for the 640x360 asked for, and EagaTest did not look. So the 120 lines beneath show the other buffer and the memory behind it. Shown in simulation, both ways; at a true 640x360 every pixel is right. Repaired in EagaTest 0.2 (md5 d2227895), not on the card yet.
| Flip, 250 pictures, 0 late | The bar | Whole picture written before | While it is on |
|-|-|-|-|
| FAST RAM, $0B02 | 0.7 ms | 21.3 ms | 12.1 ms |
| CARD MEMORY, $0B02 | 0.7 ms | 12.2 ms | 12.1 ms |
| RIVA FAST RAM, $0006 | 1.3 ms | 22.6 ms | 12.2 ms |
| RIVA CARD, $0006 | 1.1 ms | 12.2 ms | 12.2 ms |

The SD card has the new firmware and HRTmon 2.39 since 10:55, EagaTest and Natty's AHI driver since 10:58; what was there before is kept as RV32OSDB.D22 and HRTMON.235.  i4a loaded again at 11:52: the firmware says 2026-12-31-6-22 and starts.
- **EagaTest 0.2 on the board, i4a, 2026-12-31 12:35:** `FLIP` and `OVER` both `All right`. Four times 250 pictures, 0 late; Picasso96 gave a 640x480 mode (517 lines), the 120 rows beneath are made black; an RTG screen reads back as mode `$0002`, right before and after. Whole picture 640x360x16 in 12.2 ms (card), 22.7 to 25.0 ms (Fast RAM, not shown), 12.1 ms (Fast RAM, shown). Paul's word on the black rows is still open.
- **RiVA through EAGA, i4a, 2026-12-31** (Paul's photo): `RiVA-0.55-apollo ram:singularity-30s.mpg FPS=1000 NOSKIP VERBOSE NOAUDIO` = 751 pictures, 0 skipped, 51.08 s, **14.70 fps = 68.0 ms a picture**, screen mode 640x480. Picture perfect (Paul). The same options with `DISPLAY=WINDOW` on a 16-bit 720p Workbench: 751 pictures, 0 skipped, 65.38 s, **11.49 fps = 87.1 ms**. So EAGA's YUV screen saves 19 ms a picture (28 % more pictures). RiVA opens a window only on 16-bit and deeper screens; on 8 bit it goes full screen.

**Natty on the board, i4a, 2026-12-31** (Paul): `arne.audio` of SAGADriver 3.4 through AHI, 16 bit, in Eagle Player: sounds good.  Not reported yet: Paula and AHI together, channels 4 to 15 from a program, an hour of playing.

**Bad Apple on the board, i4a, 2026-12-31** (from its session; Paul: "Sound and images perfect"): Natty's channel 4 from Fast RAM, one block of 38.7 MB, 16 bit stereo, once, period 80, `CacheClearU` once before the start. 219.4 s of film in 218.320 s, as 44,336 Hz gives.
640x480 with Honig: 49.6 fps, slowest picture 35.2 ms; engine 2.6 ms and lists 9.3 ms a picture; the sound takes 0.1 % of the CPU.  Not tried: INTREQ2/INTENA2, a second block, AGA with the OS off.

**i5t, a trial with H01** (2026-12-31, i4a's state with cc-h01 in the worktree -i3, a8523a0d, core 59c18d3, CORE_MAP=1; ExtraNetDelay_high; not for the board): 50,332 LUTs (i4a + 191), 15,378 slices (97.0 %), 1,213 control sets,
128 block RAMs (+ 0.5), WNS +0.047 ns, WHS +0.055 ns.  The worst path is Natty's read address into the SDRAM's address register; none of the 14 worst is in H01.  No undriven net and no critical warning that i4a does not have.

## Board test of the first image with Natty (NATTY=1)
| What | Right when |
|-|-|
| Paula as before: a MOD player, a game, a demo, CD audio, Toccata | no difference |
| `arne.audio` of SAGADriver 3.4 with AHI, a file in 16 bit stereo | clean sound, right pitch, no stop after minutes |
| A MOD and an AHI player one after the other, and both together on other voices | each voice starts, none is lost |
| A program on channels 4 to 15 (polling), two sounds at once | both heard |

**i4c, for the board: i4a with the repair of Natty's INTREQ fault** (2026-12-31, core-complete 861f765b, core 6519121, ExtraNetDelay_high, i4a's switches): WNS +0.152, WHS +0.036, 50,103 LUTs, 14,945 slices (94.3 %), 1,239 control sets, 127.5 block RAM; md5 d056e047b9ec4d0a674307274402ab8b. Loaded 14:53 at Paul's word, before its processor check was through (52 of 728 runs right); boots: SD card, Kickstart, disk.

**i5a, the first with H01: i4c with `CORE_MAP=1`** (2026-12-31, core-complete 3e41a5d8, core 1c05e8e, ExtraNetDelay_high): WNS +0.104, WHS +0.026, 15,370 slices (97.0 %), 1,243 control sets, 128 block RAM; no warning that i4c does not have; md5 d0c55fe9e0b9238d7ab3360e36244ee0. Its processor check is queued behind i4c's.

**i4c's processor check is through** (2026-12-31 15:31): all 728 runs of 182 programs and 100 random programs on the image's netlist.  716 right; 12 wrong, all of `t_screen`, `t_scroff` and `t_extw`, 4 each: these expect the core's waiting time of 12 and the image has 17 (confirmed on the RTL at 15:47: all 12 runs right with 12, all 12 wrong with 17).  Paul on the board: the zoom effects of Roots 2.0 are right.

**Ocean Machine (TBL, AGA) on i4c, 2026-12-31** (Paul): runs to the end; minor glitches in the sound during heavy effects.  Cause unknown, not looked into.  Listen again on the first image with G07 (Paula): if they are gone, it was the sample's last word (P1); glitches that come only with heavy effects point more to the player's interrupt coming late.
Paul's description: the note hangs until the buffer is filled again.  That fits Paula repeating the demo's last buffer because the demo refilled it too late (CPU too busy, or the interrupt late); not Natty, which a demo of that age does not use and whose wait for the cache (`NATTY_COH`) is off in every image.  Compare on the image with H02 (faster memory).

**i6a, i5a with part A of H02 (`DDR3_POST=1`)** (2026-12-31 17:21, core-complete 874c47a1, core 1c05e8e, ExtraNetDelay_high): WNS +0.007, WHS +0.035, 50,266 LUTs, 15,460 slices (97.5 %), 1,202 control sets, 128 block RAM; the critical warnings and undriven nets are those of i5a; md5 8db61c79e325f340286ce5afca7e9888.  Its core netlist differs from i5a's (same RTL, other optimisation), so it needs its own processor check: started 17:26 over three VMs (`netset3.sh`).  i5a's check was stopped after about 170 of 732 runs (only `t_map` and `t_screen` wrong, by design), because i5a is not loaded.  Goes on the board (Paul's yes) when this check and the critic of H02 A are through.

**i6a is on the board since 2026-12-31 17:47**, on Paul's word ("push i6a to the board"), before its processor check and the critic of H02 A were through.  SD card, disk and Kickstart upload fine (log over `openaars-net`).  Before the load the network card had carried traffic on i4c (Paul's own test: `oanet0`, 192.168.70.2, 427 KB from the Amiga, 861 KB to it).

**i6a does not boot** (Paul, 17:48: black screen).  Kickstart was uploaded, but the log has no IDE access of the Amiga after it; that was already visible in the log and was missed when the load was called good.  i4c loaded again at 17:48: IDE commands in the log, answers on the network.  Do not load i6a.  Cause open: `CORE_MAP=1` (H01, never on the board before), `DDR3_POST=1`, or the build (compare p9a, p9b); i5a on the board separates the first from the second.  H02's author and critic know.

**i5a boots and is on the board since 2026-12-31 17:53** (disk accesses 18 s after the load, the network answers; `~/.cache/i01/loadnet.sh` judges a boot by the Amiga's IDE commands and goes back by itself).  So H01 is not what stops i6a.  Left: `DDR3_POST=1`, of which no real Kickstart had ever run in simulation (its author, 17:53), or that one build.  To separate them: Kickstart 3.1 with POST=1 in `sim/kick`, and i6b, i6a's source with AltSpreadLogic_high.  i6a's processor check was stopped after 45 or so runs (only `t_map` and `t_screen` wrong); i5a's goes on, without the 174 runs that had passed.

**i5a's processor check is through** (2026-12-31 18:19): 732 runs of 183 programs and 100 random programs on its netlist; 724 right, 8 wrong (`t_map`, `t_screen`, 4 each) because the programs expect a waiting time of 12 and the image has 17: on the RTL both fail with 17 and pass with 12.  i5a is the new fallback image.

**i7a, being built since 2026-12-31 18:25**: core-complete cccda840, core 1c05e8e, i5a's switches (`CORE_MAP=1`, no `DDR3_POST`), ExtraNetDelay_high; new against i5a: G06 (Denise), G07 (Paula, CIAs), A03 switched off.

**i6a: what is excluded** (critic of H02 A, 2026-12-31 18:26): its core netlist is the same machine as i5a's, which boots (compared pin by pin, cc-h02crit a1f4af5a, `sim/ap080_port/crit/net/run.sh`, 4 minutes).  So the cause is outside the core: the logic around it as built, DDR3_POST on the real board, or physical.  Least slack in the DDR3 controller: 0.007 ns in i6a, 0.164 in i4c, 0.179 in i5a.  AP68080 `doc/TRAPS.md` B13 has the same picture for p2b and p2d (all checks fine, dead at every load, cause never found).  i6b decides between the build and the source.  Kickstart 3.2.2 with POST=1 runs in simulation up to scsi.device at 826 ms without a fault; its first disk access is due at 2.8 s.

**i6b boots** (18:32, disk accesses 18 s after the load, network answers): i6a's source with AltSpreadLogic_high, WNS +0.137, WHS +0.034, md5 d28683d5342c278acfa885a7515a4abe.  So `DDR3_POST` and `CORE_MAP` are not what stopped i6a; its build was.  The slack in clk_ddr (0.007 ns in i6a) does not explain it: m3a had 0.002 and boots.  The same picture as p2b, p2d, p9a and p9b (all checks fine, dead at every load); i6a and i6b are the first pair of one source, one dead and one alive (p9b and p9c too, their files are gone).  The critic of H02 A compares the logic outside the core and the paths under timing exceptions of the two; bounded to about an hour.

i6b in figures: 15,558 slices (98.2 %), 1,189 control sets, 128 block RAM; critical warnings as i6a.  Its processor check runs since 18:37 over three machines.

**i6a does boot, sometimes** (18:50-18:56): i6a unchanged 2 of 2, i6a with `BITSTREAM.STARTUP.LCK_CYCLE 3` 3 of 3, loaded in turns.  So its failure at 17:46 was one of three loads, and neither "the source" nor "this build is dead" is right; the fault changes from load to load.  Suspect (critic of H02 A, not proven): the main MMCM has `STARTUP_WAIT("TRUE")`, but `LCK_CYCLE` is not set (COR0 lock wait = NoWait), so registers and block RAM start on an unsettled clock; UG473 warns that a table read then can lose its contents.  A rate over many loads must decide.  A boot counts as good only when the Amiga uses the disk; a failed one is loaded again before anything is concluded.

**i7b is on the board since 2026-12-31 19:20** and boots: core-complete 371c8c53 (G06, G07, S09 step 1, A03 off), core 1c05e8e, `CORE_MAP=1`, no `DDR3_POST`, ExtraNetDelay_high; WNS +0.011, WHS +0.039, 15,455 slices (97.5 %), 1,203 control sets, 128 block RAM; one undriven net more than i5a (`snd_ln` in natty_mem, unused with NATTY_COH=0); bit file written again with LCK_CYCLE 3, md5 85e9f3fb649cb5a52a39458b826db20c.  The whole machine passes in simulation on this source.  Its processor check runs since 19:19; i6b's was stopped (73 right, only `t_map` and `t_screen` wrong).  i7a (without S09) is built for comparison only.

**i8a and i8b, being built since 2026-12-31 19:21**: core-complete a75c8fe7, core 1c05e8e, i7b's switches and `DDR3_POST=1`; ExtraNetDelay_high and AltSpreadLogic_high.

i7a (19:29): WNS 0.002; not loaded, i7b has all of it.

**i8b is on the board since 2026-12-31 20:06**, boots at the first load, network answers: core-complete a75c8fe7, core 1c05e8e, i7b with `DDR3_POST=1`, AltSpreadLogic_high; WNS +0.040, WHS +0.046, 50,400 LUTs, 15,567 slices (98.2 %), 1,201 control sets, 128 block RAM; warnings and undriven nets as i7b; LCK_CYCLE 3 from the constraints (COR0 02003ee5); md5 440e844b38fecbfec8c7f990d527c86d.  Its processor check runs since 20:08; i7b's was stopped at 310 right of 732, only `t_map` and `t_screen` wrong.

i8a (20:10, spare, not loaded): WNS +0.072, WHS +0.024, 15,387 slices (97.1 %); md5 a463b8c616d8a653c9a9b7bb10331499.

**i8b's processor check is complete (2026-12-31 20:59)**: 724 of 732 right, `t_map` and `t_screen` (4 each) wrong as expected with `EXT_IDLE=17`, the 100 random programs right.  i8b is the fallback from here, i5a the one before.

**i9a, being built since 20:56 on Paul's PC**: core-complete 70d3f57c (i8b's source, Natty's wait, B03, the mixers' clipping, one false alarm of the CIAs' clock), core 1c05e8e, i8b's switches, AltSpreadLogic_high.  **i9t** (VM 2, since 20:30): 850e58ee with core 12e3642 and `DDR3_LINE64=1`, for the timing of H02 part B only, not for the board.

**i9a is on the board since 2026-12-31 21:46**, boots at the first load (disk 18 s after the load), network answers: WNS +0.050, WHS +0.036, 50,334 LUTs, 15,603 slices (98.4 %), 1,222 control sets, 128 block RAM; undriven nets as i8b; the whole machine passes in simulation on e33bf6c3 (everything but the mixers' clipping); COR0 02003ee5; md5 70c3a65e17f6ef2aabce4f0b2244fd8a.  Its processor check runs since 21:48.  i9b (second placement) was stopped, not needed.

**i9t** (trial, not loaded): H02 part B meets timing, WNS +0.038, WHS +0.024, 50,259 LUTs, 15,507 slices (97.8 %).

**i10a is on the board since 2026-12-31 22:52**, boots at the first load (disk 18 s after the load), network answers: superproject 488c11b1 (rtl/ and fw/ the same as c7c41691), core 12e3642, i9a's switches and `DDR3_LINE64=1`, AltSpreadLogic_high.  New: H02 part B (64-byte lines), S09 steps 2 to 4 (Natty, Honig and the pointers by the Copper).  WNS +0.092, WHS +0.036, 50,421 LUTs, 15,605 slices (98.5 %), 1,232 control sets, 128 block RAM; undriven nets as i8b; COR0 02003ee5; md5 81f2e19c33b526ad9be71ff10a37c7e0.  Whole machine in simulation on this source, POST=1 LINE64=1: Kickstart to the first disk access, honig plain, coh, eaga, map, mapc, earegs, copper, copper_chip8/0, cophonig, cophonigm, natty, natty cop pass.  Its processor check (with `LONG_LINE=1`) runs since 22:26; i9a's was stopped at 36 of 732, nothing unexpected.  Fallback: i8b.

**i11t** (trial, 2026-12-31 23:10, not loaded): i10a's source with core cc-t089m eea977d (T089 and LONG_LINE) and `NATTY_COH=1`: WNS +0.087, WHS +0.015, 50,637 LUTs, 15,568 slices (98.2 %).  T089 fits; its critic's second look runs.

**i10a's processor check is complete (2026-12-31 23:57)**: 724 of 732 right, `t_map` and `t_screen` (4 each) wrong as expected with `EXT_IDLE=17`, the 100 random programs right.  i10a is the fallback from here, i8b the one before.

**i11a, being built since 23:57 on Paul's PC**: core-complete 3ea4b67c ($DFF3A0) with core cc-t089m 27b32bb (T089, LONG_LINE), i10a's switches and `NATTY_COH=1`; to be loaded only after T089's critic, the whole machine and Natty's fill and wait legs.

**i11a is on the board since 2027-01-01 00:32**, boots at the first load (disk 18 s after the load), network answers: T089 (the sound unit's questions are answered while the CPU's cache is pushed), `NATTY_COH=1` (Natty plays from Fast RAM without a flush), `$DFF3A0`.  WNS +0.059 (after post-route physical optimization, -0.082 before), WHS +0.041, 50,588 LUTs, 15,596 slices (98.4 %), 128 block RAM; undriven nets as i10a less `snd_ln`, which is used now; COR0 02003ee5; md5 3e0bf0f3b5c7fee7d05b90a1bfd762b4.  The whole machine passed in simulation with this source and core.  Its processor check runs.

**Known fault in i11a (2027-01-01 01:10)**: H01b in the task table, old lines in a part of one frame when the Copper makes a picture longer just while the CPU flips it and Natty asks for samples; no data lost, no hang.  i11a stays on the board.

**i11a's processor check is complete (2027-01-01 01:38)**: 724 of 732 right, `t_map` and `t_screen` (4 each) wrong as expected with `EXT_IDLE=17`, the 100 random programs right.  i11a (with H01b known) is the fallback from here, i10a the one before.

**i12t** (trial, 2027-01-01 02:05, built on Paul's PC, not for the board): core-complete edb80879 merged with cc-h02c f56564eb, core cc-h02c ace689c, i11a's switches and `STORE_B2B=1 DDR3_LINEW=1` (H02 8a and C; without H01b's repair): WNS +0.120, WHS +0.036, 50,676 LUTs (88 more than i11a), 15,632 slices (98.6 %), 1,234 control sets, 128 block RAM; undriven nets as i11a.

**Masagin on i11a (Paul, 2027-01-01 02:55, `Masagin stats`, masagin11's program line by line comparable with its run on m3a, 2026-12-30)**: 30.8 pictures a second (27.1 on m3a, 27.6 on i4a); drawing 18.6 ms (20.6), to the card 8.6 (10.5), 3D engine 3.2 (3.7), flip 2.0 (2.1); sound to the end (474.4 s), no shape left out.  **64 bytes not in the cache: 474 and 410 ns to read (1294 and 1234 before H02), 1014 to write (1871); plain writes to the card 54.2 MB/s (37.6).**  That is 135 to 156 MB/s for reading, 145 was calculated.  The picture is there (HDMI), i11a runs.

**Garden on i11a (Paul, 2027-01-01, `Garden stats`, 640x360, 3D engine, Natty)**: 49.5 pictures a second (49.3 on i4a; 50.1 is the screen's rate), 3896 pictures (3878), none over 1/20 s, the slowest 42.0 ms (43.1), city 46.0 a second (44.5); lists 4.7 ms (4.9), engine 3.9 (4.2), textures 7.3 s (8.1); sound to the end by Natty.

**Ink on i11a (Paul, 2027-01-01)**: 23.5 pictures a second, 20.0 before (i4a), +17.5 %.

**Mesh on i11a (Paul, 2027-01-01, `mesh hires stats`, 1280x720)**: 4,748 frames in 9,600 ticks = 24.7 a second; 21.2 on p7a (2026-12-28, 4,077 frames; other core changes lie between); pattern 11, the slowest, 13.4 (11.4), the best 44.9 (38.2); scene 27 ms, to the screen 8, show and clear 4.

**Mesh at 640x480 on i11a (Paul, 2027-01-01, `mesh stats`)**: 6,791 frames in 9,599 ticks = 35.4 a second; 30.1 on p6a (2026-12-27); pattern 11 19.9 (16.7), patterns 0 and 1 at the cap of 50; scene 20 ms (25), to the screen 3 (4), show and clear 1 (2).

**Intrinsic Gravity on i11a (Paul, 2027-01-01, `Intrinsic stats`, 640x360)**: 25.6 pictures a second; squares 45.0 (this program stops at 50 a second, the one of 2026-12-29 did not: 62.2), dots 22.7, lace 14.5, cubes 25.1, eye 21.1, triangles 41.9, rings 23.9, torus 30.9, sunflower 16.7, ribbons 15.3, wheel 38.3, stripes 15.4, posters 12.1, end card 17.7; drawing 28.2 ms, to the screen 8.8 (10.7), flip 1.9.

**i12a, queued 2027-01-01 04:10 on Paul's PC**: built from the Twilight tree (cc-r01 00467f26 = core-complete + cc-h02c in the cleaned-up tree), core cc-h02m 366d0aa (T089, H01b's repair, stores back to back, line write), i11a's switches and `STORE_B2B=1 DDR3_LINEW=1`.  Loaded only when: timing met, the critic of the line write says merge, the whole machine passes (running on VM 1).  If the line write is not ready: the same with `DDR3_LINEW=0`.

**i11r, 2027-01-01 04:16**: i11a built again on Paul's PC from the cleaned-up Twilight tree (cc-r01 fae05167, core 27b32bb): the bitstream is the
same as i11a's in every byte after the header (3,825,740 bytes, `bitcmp.py`).  So the tree of the `twilight` repository makes the image on the board.

**i12a is a timing trial only (04:20), not for the board**: the critic of H02 step C found no wrong data, but the fence of Natty and the blitter
starves beside long pushes (up to 1694 clocks, 182 without step C).  Repair: no room for a next line while the fence asks (`wr_push`), branch cc-h02c.
Also found: an older fault in the core, in i11a too by its code: a CPUSHP/CINVP of one page can go on in another page when the blitter or Honig writes into
a clean cached line at that moment; clean lines then stay valid, no data is lost (by reading, test under way).  Repair: branch cc-h02m.  Both go into i12b.

**i12a, finished 04:59**: WNS +0.009, WHS +0.036, 15,586 slices.  Not for the board (see above).

**i12b, ON THE BOARD since 2027-01-01 06:05** (built on Paul's PC in 57 minutes from the Twilight tree): superproject tree 9fd1b5a2 (cc-r01 00467f26 and the fence
repair of H02 step C, fixed copy 9c1a861e), core cc-h02m fee67d4 (H01b and the push of a page that went on in another one), i11a's switches and `DDR3_LINEW=1 STORE_B2B=1`.
WNS +0.075, WHS +0.038, 50,803 LUTs (i11a 50,588), 15,606 slices (98.5 %), 42,631 flip-flops, 128 block RAMs.  Boots 18 s after the load, 260 pings of 260.
File `~/.cache/ap080-images/i12b_9fd1b5a2+fee67d4_LINEW_B2B.bit`, md5 6d6f150a2ff6b1d4d527da288f806481.  Whole machine before the load: all legs pass (Kickstart to the first
disk access, 12 legs of Honig, Natty with 397,705 samples, 0 wrong).  Processor check on its netlist running since 06:06.  The image to go back to: i11a.
New in the build log, no fault: two undriven nets `sl_iport0` in Xilinx's own debug blocks (ila_fastram, vio_ddr3); they show when Vivado makes these blocks new.

**i13t** (trial, 2027-01-01 06:45, not for the board): i12b's sources and F01's four changes (b3fa3cfe).  WNS +0.091, WHS +0.015, 50,280 LUTs, 15,311 slices (96.6 %),
38,221 flip-flops, 1,137 control sets (i12b 1,243), 128 block RAMs.  The next image gets F01 with `CHIPSET_LUTRAM=1`.

**i12b's processor check, complete 07:07**: 732 programs on its netlist, 724 pass, 8 expected (`t_map`, `t_screen`, four modes each: they need EXT_IDLE=0); 100 of 100 random programs in lock step.
cophcrit with the map (CMAP=1) was stopped by a new check of the core ("a line with dirty blocks is dropped"): the mix that `doc/honig.md` calls not safe (the Copper gives the target,
the CPU starts the job), the same in the cores 1c05e8e, 27b32bb and ace689c; in the legs of correct programs the check never fires.
