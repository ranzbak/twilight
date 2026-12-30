# N02 Network card: Am7990, link and log in the firmware

After `net-contract.md`, sections 2 to 4: `fw/ctrl/net/`.  A core without the card (ID reads 0) runs the firmware as before.
Host build with tests (`fw/ctrl/test/` style): `lance.c` against a model of the card RAM, `link.c` with damaged frames, bytes lost, speed fall-back.
Boot messages and `printf` keep working before, during and after a connection, also from an error page; output must not block the disk work.
Give in the hand-over: code size, RAM, worst time an event waits, instructions per packet and per byte (counted, not guessed).
Speed of the inner loops: a register access costs tens of clocks, so take two bytes at once (UDATA2) and a table for the CRC.

## Progress and result (2026-12-30, branch cc-n02)
Done: `net_hw.h`, `lance.c`, `link.c`, `net.c` in `fw/ctrl/net/`, hooks in `main.c`, `uart.c`, `arch/irq.h`, `Makefile`; host test `fw/ctrl/test/net_test.c`; bench `sim/net_fw`
(the firmware's own code on the simulated RISC-V with cache and SDRAM model, against a card model written after the contract).

Contract questions (the reading taken; none of them is in sections 6 and 7):
1. A transmit chain whose next descriptor is not the card's: as UAE (ERR, BUFF and UFLO in that descriptor, TXON off, TINT).
2. A transmit frame over 1,514 bytes is not sent: BABL and TINT, OWN cleared.  Under 14 bytes: dropped, TINT, counted.
3. A frame looped back is not padded; RMD3 = length + 4.
4. The card's own frames coming back from the line are dropped as in UAE, but not with PROM or LOOP.
5. Status bits in TMD1 and RMD1 are written fresh; UAE keeps old ones.
6. No PC, or the line not yet confirmed at the new speed: Amiga frames are thrown away and reported as sent, like a cable pulled out.
7. A HELLO speed outside 115,200 to 2,000,000 is clamped; HELLO-OK says the speed taken.
8. MODE_COLL is not done.
9. Every board has the MAC address 00:80:10:4F:41:01 (`shortcut:` in `net.c`): two boards on one network need another one.

Section 6, points 9 to 12:
- 9: `net_init()` is the first call in `main()`; one read of the ID, compared as a 32-bit value with $A265, then nothing else.  On an old core the read pops the SD engine's empty FIFO,
  which sets its error bit; `sdc_init()` flushes the FIFOs and clears all its interrupt bits before the first use.  net_test `t_boot`: 5 wrong values, 1 access each, also after
  `net_poll`, `net_putc` and the crash output.
- 10: `WaitTimer(1)` (5.8 to 11.6 ms) before UCFG bit 0; nothing is written to the send FIFO before.  Checked in the test's card model.
- 11: IRQPEND is not used.  RXMARK is set to 256 before IRQEN; UDATA2 is read only with 4 bytes or more there, and never written beyond TXFREE.  Checked in the model.
- 12: event 4 is taken at power-up and at each Amiga reset; the MAC address stays, only `hrst` clears it.
- 8 and 11 (firmware): `t_stop_init` puts STOP, and STOP plus INIT, at each of the first 79 accesses; it fails with the old `lance_events()` and passes now.

Numbers before the critic's list (2,000,000 baud, SDRAM latency 8 plus up to 8 clocks; counted in the simulation):
| | clocks per byte | instructions per byte | CPU | longest run of the handler |
|-|-|-|-|-|
| receive, 1514 bytes | 61 | 25 | 10.7 % | 589 us |
| send, 1514 bytes (escape, queue, card RAM) | about 63 | about 29 | 19.6 % while the queue fills | 934 us |
| both ways | - | - | 28.6 % | 948 us |

Measured before the last change of `lance.c` and `link.c`: a 64-byte frame costs about 9,000 clocks (2,000 instructions); a flood of them both ways 65 % of the CPU; slow memory
(20 plus 16 clocks) 1,361 us at most, with every byte 7E 2,343 us.
Longest wait: TDMD 742 us, RINT 1,463 us after the frame's last byte (idle time of the line included).
Size: BIN 112,320 -> 119,404 bytes, bss 70,120 -> 82,924; `_end` 0x33654, so about 36 KB stay free below `drivesnd.bin`.

Not checked: the firmware on N01's RTL; the board; Amiga drivers (N04, N05).

## After the critic's list (2026-12-30, 6013ba5e)
1. and 4. A budget (`service()` in `net.c`): after about 2 ms of work in a step of TIMER (5.8 ms) the card's events have no interrupt until `net_poll()` comes in the next step.
   The line is still served.  When the main loop stays away for a whole step, an interrupt of the line goes on.  The work is estimated (`net_work`): the CPU has no fine clock, `mcycle`
   reads 0.  One STOP a call.
2. `lance_transmit()` and the receiver look at each descriptor at most once a call.
3. `mutants.sh` copies `net/`; `net_test` and `coldboot_test` are among its controls; 25 mutants for `net/`.
5. `make check` (m): 35,398 bytes free between `_end` and `drivesnd.bin`.
6. Plain terminal, interrupts on: `putchar` waits for room.  Connected, or interrupts off: text is dropped, `[... n]` says how much.
7. The change of speed needs no poll: with 32 bytes or fewer left to send the send interrupt stays on until the line is empty (HELLO-OK: about 2.2 ms, once).  When more is waiting (log text at
   115,200) the next poll or the next byte from the PC does it.
8. README put right.

`sim/net_fw/run.py`, main loop passes of 100 us work with a `net_poll()` each (that call alone costs 14 % of the time without any traffic):
| | main loop's share | longest gap |
|-|-|-|
| TDMD every us | 58.5 % | 1.7 ms |
| STOP every us | 60.2 % | 1.6 ms |
| STOP, INIT, STRT in turn every us | 51.4 % | 2.1 ms |
| OWN set again in each descriptor, without / with STP | 73.1 / 86.7 % | 0.9 / 0.02 ms |
| 60-byte frames both ways, also with TDMD every us | 53.9 % | 1.1 ms |
| 1,514-byte frames both ways (line full in both directions) | 60.9 % | 1.7 ms |
| slow memory (20 + 16 clocks): STOP, INIT, STRT / 1,514 bytes / every byte 7E | 41.7 / 46.5 / 47.8 % | 2.6 / 2.4 / 3.8 ms |

The price: a TDMD can wait 5.7 ms, and 12.9 ms and more while the main loop does not poll; there the Amiga's sending falls to about half of the line, receiving does not.
