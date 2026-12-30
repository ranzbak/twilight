# Network card: the contract between FPGA, firmware and PC

A Commodore A2065 for the Amiga.  The register file, the card's 32 KB RAM and the serial port are logic; the Am7990 (LANCE) is firmware on the OSD's RISC-V.
Reference for the behaviour: the Am7990 data sheet; UAE (`~/work/fsuae-openaars/src/a2065.cpp`, GPL) for what the Amiga driver relies on.
Where they differ, do what UAE does and note it.

## 1. Amiga side
- Autoconfig: Zorro II, 64 KB, I/O board, type `$C1`, product `$70`, manufacturer `$0202` (514), serial number = low 3 bytes of the MAC address as UAE does it.
  Chain place: after the Toccata, `ac_next` 101 -> the network card -> 111.  `board_configured`/`board_shutup` get one more bit.  Switch `NET_A2065`, default 0.
- 64 KB space, as in UAE: `$0000` autoconfig ROM copy (only what UAE answers there), `$4000` RDP, `$4002` RAP (16 bit), `$8000-$FFFF` card RAM (8 and 16 bit).
- Interrupt INT2, high while CSR0.INTR and CSR0.INEA.  MAC address 00:80:10:xx:xx:xx, the low part set by the firmware.

CSR0 is logic, so that a read right after a write is right:
- RAP: 2 bits, logic.  CSR1-CSR3: plain registers, writable only while STOP, masks as UAE.
- CSR0 write: INEA takes the value; bits 14:8 written 1 clear; INIT, STRT, STOP, TDMD are **events** for the firmware.
  STOP written 1 (and STOP was 0): CSR0 becomes `$0004` in the same clock.  While STOP is written, INIT and STRT in the same write are ignored.
- CSR0 read: ERR (15) = BABL|CERR|MISS|MERR, INTR (7) = any of bits 14:8 but CERR as the data sheet says; check UAE for CERR.
- An event is held until the firmware takes it.  Events are sticky bits, not a queue: INIT, STRT, STOP, TDMD, and STOP clears the other three.
- The Amiga is never held up for the firmware.

## 2. RISC-V side
Host bus window: address bit 23 = 1 and bit 20 = 0 (every register so far has bit 20 = 1).  16-bit data in bits 15:0, one word per 4 bytes, as cfide.
Base `0xFFEE0000`: card RAM, word n (n = 0..16383) at base + 4n; big endian word as the Amiga sees it.
Base `0xFFEF0000`: registers.

| Offset | Read | Write |
|---|---|---|
| 00 ID | `$A265` (a core without the card reads 0) | - |
| 04 EVENT | 0 INIT, 1 STRT, 2 STOP, 3 TDMD, 4 card reset by the Amiga | 1 clears the bit |
| 08 CSR0 | the CSR0 value | bits 14:8, 5 RXON, 4 TXON, 1 STRT, 0 INIT written 1: **set** |
| 0C CSR0C | - | the same bits written 1: **clear**; bit 2 clears STOP |
| 10/14/18 CSR1/2/3 | value | - |
| 1C MACLO, 20 MACHI | | low 24 bits of the MAC address, before the Amiga leaves reset |
| 24 UDATA | next received byte (7:0); bit 8 = 1 if it was valid | byte to send |
| 28 UDATA2 | two bytes (15:8 first); only if RXLVL >= 2 | two bytes, 15:8 goes first |
| 2C RXLVL | bytes waiting, 12:0 | 1: empty the receive FIFO |
| 30 TXFREE | free bytes in the send FIFO; 0x8000 set while the line is still sending | |
| 34 UCFG | | 0 enable (else the old debug UART has the pin), 11:1 baud step |
| 38 UERR | counters: 15:8 framing errors, 7:0 bytes lost to a full FIFO, saturating | any write clears |
| 3C IRQEN / 40 IRQPEND | 0 any EVENT bit, 1 RXLVL >= RXMARK or line idle for 2 characters with bytes waiting, 2 send FIFO below half | IRQEN: enable |
| 44 RXMARK | | receive interrupt level in bytes |

Interrupt: cfide `irq_src(5)`, level.  Baud = clk_28 x step / 2^11 / 4 with a fractional divider: step n gives 28,359,380 x n / 8192; 578 -> 2.0009 Mbaud, 33 -> 114.2 k
(the writer may change the formula if 115,200 comes out more than 1 % off; tell the coordinator).  Receive FIFO 4 KB, send FIFO 2 KB.
A write the firmware does races with the Amiga: SET and CLEAR of different bits in one clock both take effect; the same bit: a set by the firmware wins over a clear by the Amiga.

## 3. The line
8N1.  After reset: 115,200 baud, plain text, the boot log as today; any terminal can read it.
Frames, both directions: `7E`, content, `7E`.  In the content `7E` -> `7D 5E`, `7D` -> `7D 5D`.  Content = type (1 byte), data, CRC-32 (IEEE 802.3, little endian) over type and data.
A wrong CRC, a length over 1,600 or an unknown type: dropped and counted.  Plain text may stand between frames before the switch of the speed.

| Type | From | Data |
|---|---|---|
| 00 HELLO | PC | version 1, baud as 32 bit big endian |
| 01 HELLO-OK | card | version, baud it takes, MAC address, features |
| 02 ALIVE | both | 1 a second; statistics as text from the card, empty from the PC |
| 03 LOG | card | text of the debug log |
| 10 ETHER | both | Ethernet frame without FCS, 14 to 1,514 bytes; the receiver pads to 60 |
| 20 STREAM | both | unit (1 byte), bytes; the serial port for ZModem |
| 21 CREDIT | both | unit, 32 bit count of bytes it may still get in all (flow control of STREAM) |

Speed: the card answers HELLO at the old speed, waits until the last bit is out, switches; the PC switches when it has HELLO-OK and sends ALIVE.  No good frame for 3 seconds:
the card goes back to 115,200 and plain text; the PC says HELLO again.  HELLO with a lower baud is allowed at any time.  An Amiga reset does not touch the line.

## 4. Firmware
`fw/ctrl/net/`: `lance.c` (Am7990, no hardware access but through `net_hw.h`), `link.c` (frames, speed, log), `net.c` (interrupt handler and `net_poll()`).
`lance.c` and `link.c` also compile on the PC, for the tester and for FS-UAE.  The handler does events and moves received bytes; what is long goes in `net_poll()`, but
a TDMD or a received frame must not wait for a disk block (the main loop can be busy for tens of ms): give the worst time in the hand-over.
Receive: no free descriptor -> MISS, as the data sheet.  Address filter: own address, broadcast, LADRF, promiscuous.  Transmit: chained buffers, ADD_FCS ignored, loopback mode as UAE.

## 5. PC program
`tools/net/openaars-net` (Python 3, standard library only; C if it does not reach 200 KB/s): `--port`, `--baud 2000000`, TAP interface `oanet0`, a pty for the STREAM, the log to a file
or the screen.  It needs no root itself: the README gives the one `ip tuntap add ... user` line and optional NAT.  Self-test without board or root: `--selftest`.
