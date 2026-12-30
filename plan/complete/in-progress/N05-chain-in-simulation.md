# N05 The whole chain

Real RISC-V, firmware, `a2065.v` and UART in one simulation (as `sim/l3`/`sim/host_bridge/verilator`), joined to `openaars-net` through a pty or a file.
Measure: RISC-V time per second at 200 KB/s in each direction and both, with and without a disk running; the worst time an event waits; packets lost.
Over 25 % of the RISC-V, or the disk more than 10 % slower: CRC and escapes move into the FPGA (about 150 LUTs), contract first.

## Result, 2026-12-30

`sim/net_chain/` (README there): the whole `minimig_virtual_top` with the real OSD CPU, boot ROM, firmware BIN, SD card path, `cfide`, `sdram_ctrl` and `a2065.v`; the Amiga is a bus
model with a driver, a disk driver and a screen of 4 bitplanes; the PC is the real `openaars-net` in the simulation's time, over a pty, with 1 ms of USB each way.
Every frame's bytes, order and number are checked at the other end. No fault found in RTL, firmware or PC program; nothing in them was changed.

### 1. From power-up
Works: ID and MAC address (the firmware's first act, 142 ms after the start, before the firmware lets the 68k go), 40 line feeds, 50 ms, the log as plain text at 115,200, HELLO also in the middle of the boot log (the rest of
the log then comes in frames, complete), 2,000,000 baud, frames both ways without a damaged or lost byte, the Amiga's reset in traffic (the link stays), 3 s silence and back to text,
the PC's return. 100 driver starts (STOP, INIT, IDON, STRT) at random moments: all answered.
- The card is at the new speed 7 to 12 us after HELLO-OK's last byte. A PC that sends within that time loses its first ALIVE and waits up to 1 s; USB never is that quick.
- The boot ROM lets the 68k go once at 67 ms, before the firmware runs, with its own small program (as without the card). The MAC address is not there then; nothing looks at it.

### 2. Without a PC, and NET_A2065 = 0
Without a PC frames leave the Amiga's ring at once and no byte goes to the line. NET_A2065 = 0: one read at FFEF0000 before any other access of the SD engine, no write, then the same boot log
without the line feeds, the same disk speed (1,091 against 1,085 KB/s).

### 3. The OSD CPU's time
The real delay of its SDRAM: a read 23 clocks on average (72 at most), a write 20 to 23; with chip RAM and the 68k's port as busy as they get 26 and 23. So N02's slow memory (20 + 16) is the right one, a little too kind.
Measured over 100 ms (60 ms in the CSR0 rows). "Traffic" is without the empty `net_poll()` of each pass of the main loop.

| | KB/s to / from the Amiga | main loop has | traffic costs | longest gap of the main loop | longest wait of a TDMD | frame's end to RINT |
|-|-|-|-|-|-|-|
| card idle (without a card 97.8 %) | - | 73.3 % | - | 0.2 ms | - | - |
| 1,514 bytes to the Amiga | 197 / 0 | 59.1 % | 20 % | 0.8 ms | - | 0.6 ms |
| 1,514 bytes from it | 0 / 197 | 58.2 % | 22 % | 1.0 ms | 4.7 ms | - |
| 1,514 bytes both ways | 197 / 197 | 47.1 % | 37 % | 1.1 ms | 5.0 ms | 1.0 ms |
| the same, memory busy | 197 / 197 | 46.4 % | 38 % | 1.1 ms | 4.9 ms | 1.0 ms |
| 60 bytes to / from | 178 / 0, 0 / 178 | 47.8, 43.6 % | 36, 40 % | 0.4, 2.7 ms | 3.9 ms | 0.3 ms |
| 60 bytes both ways | 178 / 80 | 38.0 % | 49 % | 1.7 ms | 4.7 ms | 0.4 ms |
| the same, memory busy | 178 / 79 | **36.7 %** | 50 % | 1.7 ms | 4.7 ms | 0.4 ms |
| every byte escaped, both ways | 91 / 91 | 48.4 % | 35 % | 2.2 ms | 4.4 ms | 0.6 ms |
| CSR0 without end: TDMD / STOP / STOP, INIT, STRT | - | 58.9 / 61.4 / 49.1 % | - | 1.7 / 1.5 / 2.5 ms | 4.5 ms | - |

- The goal of 50 % in the worst case is missed: 37 % with short frames, 46 % with full ones. No interrupt is longer than 2.4 ms, no frame is lost, the receive FIFO never holds more than 350 of 4,096 bytes.
- 200 KB/s in one direction stays under the limit of 25 %, both together do not (37 %).
- With an idle card every pass of the main loop is 40 us longer (6.5 instead of 10.5 passes a ms). A cheaper way out of `net_poll()` when nothing has happened would give most of that back.

### 4. With the hard disk (READ MULTIPLE, blocks of 16 sectors, 100 ms)
| | disk | KB/s to / from the Amiga | network's share of the OSD CPU | longest wait of a TDMD |
|-|-|-|-|-|
| no traffic | 1,085 KB/s | - | 0.2 % | - |
| 1,514 bytes to the Amiga | 916 (-16 %) | 197 / 0 | 17.2 % | - |
| 1,514 bytes from it | 1,009 (-7 %) | 0 / **91** | 7.3 % | **31.8 ms** |
| 1,514 bytes both ways | 799 (**-26 %**) | 197 / 151 | 28.0 % | 10.2 ms |
| 60 bytes both ways | 696 (**-36 %**) | 178 / 24 | 37.9 % | 11.5 ms |
| 1,514 both ways, the 68k copies them too | 809 (-25 %) | 197 / 151 | 28.6 % | 9.4 ms |

No frame is lost; the number in every disk block is right. Both limits (25 %, 10 %) are passed. Two causes, two different answers:
- **CRC and escapes in the FPGA are not enough.** Of the 28 % at `diskboth`, CRC and the test for escapes are 6.9; the rest is moving bytes (`link_rx` 10.8 with its CRC, `escape` 4.8 with its CRC,
  `link_tx` 4.2, `deliver` 3.1, `lance_transmit` 2.6). Each byte is handled three times on its way. By these figures the disk would still be about 20 % slower.
  To stay under 10 % the FPGA has to take the frame's bytes as well: line to card RAM and back, with the firmware only choosing descriptor and address.
- While a program reads the disk without a pause the main loop comes round once in 30 to 45 ms. If only the Amiga sends, nothing wakes the network after its 2 ms are used up: half the line's speed, a TDMD waits 32 ms.
  A `net_poll()` in the hard disk's block loop, or any timer interrupt, would cure this without FPGA work.

### 5. Restart and delays
| | |
|-|-|
| boot ROM's first character after a reset | 0.9 ms |
| firmware starts / has the serial pin / its first line of log is out | 142 / 157 to 160 / 222 to 224 ms, with a model of an SD card that answers at once |
| PC program is back at 115,200, line idle at the reset | 20 ms after the first text; about 100 characters of the boot ROM lost |
| the same, reset in the middle of a frame | 480 ms, 1,126 characters lost: the boot ROM's text and the firmware's first 740 characters. The contract's 1,300 (7.7) is right |
| frame from the PC, its last byte to RINT and the 68k's INT2 | 0.11 ms (60 bytes), 0.34 ms (1,514) |
| TDMD to the first bit on the line | 0.14 ms, 0.78 ms |
| echo from program to program and back | 3.0 ms, 19.3 ms; of this USB 2 ms and the line itself 0.7 and 15.3 ms |
| with the line full to the Amiga | 105 ms before a frame arrives: 16 KB wait inside `openaars-net` (`SO_SNDBUF`), the network interface's own queue comes on top |

Proposal for the middle of a frame, 2 lines in `openaars-net`: at 2,000,000 baud no frame lasts longer than 16 ms, so one that is still open after 50 ms is text. Not done, the contract accepts the loss.

### Planted faults
Found, in brackets the leg: interrupt line not connected (`diskrx`: receive FIFO full), RAM window's bytes swapped (`both`), baud step 5 % off (`both`), MAC address wrong at the 68k's start (`boot`), EVENT cleared a second
time 1 us later (`reinit`), receive level one too high (`both`: no connection), send level 64 too high (`both`), the card's INT2 not connected (`both`).
- NOT found: no event at the Amiga's reset (fault 9, `areset`). The reset also clears RXON and TXON in the logic, so the event only matters for a frame that is being copied at that moment, and no leg looks at that. An earlier run called it found; that was a fault of the bench (the Amiga's side went on during the reset).
- With the interrupt line missing and an idle disk everything still works, by `net_poll()` alone. On the board only traffic during disk use shows it.
- A send level that is one too high is no fault that can be seen: a byte leaves the FIFO before the last one is written.

### Not covered
A real 68k with a TCP/IP stack (what the Amiga can really take), a real SD card's waiting times, writing to the disk, the CP2105 itself, a second card program (`a2065.device`) on this RTL, STREAM (N06), more than 0.4 s of traffic without a pause.
Shortened: 8 sectors of each half of the Kickstart are copied, the splash screen waits 58 ms instead of 6.7 s.
