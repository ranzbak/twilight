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
| 20, 21 | - | not used (were STREAM and CREDIT; the serial port is section 8) |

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

## 6. Decisions after reading UAE (2026-12-30, found by N04); they go before the text above
Logic (N01):
1. While EVENT.STOP or EVENT 4 (card reset) is pending, firmware writes to CSR0 and CSR0C have no effect.  A new STOP in the clock in which the firmware clears that event: the event stays set.
2. STOP going 0 -> 1 also sets CSR3 to 0.  INIT does not.
3. Masks: CSR1 `$FFFE`, CSR2 `$00FF`, CSR3 `$0007`.  STOP leaves RAP.  Card reset: CSR0 `$0004`, CSR1-3 and RAP 0, card RAM as it was.
4. Autoconfig serial number: MAC bytes 2 to 5, so `$10xxxxxx`.  `$0000-$003F`: the ROM answers byte reads only, word reads give 0.  `$4000-$4003`: byte reads 0, byte writes nothing.
   Until the firmware has set the MAC address the low part is `$000001`.
5. STOP and INIT or STRT in one write, also when already stopped: only STOP counts (not as UAE).
6. INTR = BABL, MISS, MERR, RINT, TINT or IDON; not CERR.
7. Every STOP written raises EVENT.STOP and takes back INIT, STRT and TDMD, also when CSR0.STOP is already 1.
8. While EVENT.STOP or EVENT 4 is pending, a firmware clear of INIT, STRT or TDMD has no effect; only bits 2 and 4 can be cleared.  Otherwise a STOP and a new INIT between
   the firmware's read and its clear would lose that INIT.
9. Before the card is there: a core without it answers any value at the card's ID register (the access lands on the SD engine and takes two bytes from its FIFO).  The firmware reads it
   **once, before the first SD access**, compares with exactly `$A265`, and leaves all other card registers alone if it differs.
10. UCFG bit 0 = 0: the receiver runs already (step 33), the send FIFO is held empty.  The firmware waits 100 us after the last character of the old serial port before it sets the bit.
11. IRQPEND is not masked by IRQEN.  RXMARK is 0 after reset; its interrupt needs at least one byte.  UDATA2 read with fewer than two bytes takes nothing.  A byte sent without room is lost, not counted.
12. EVENT 4 comes once per Amiga reset, at its start, and at power-up.
13. The card comes after the Toccata in the autoconfig chain: only with the 8 MB Zorro II setting and a 68020 or higher.
14. The firmware uses 32-bit accesses to the card's registers and RAM only: the byte enables do not reach the card.

Firmware (N02):
1. Order of events: card reset, STOP, INIT, STRT, TDMD.  After a STOP nothing of an older transmit or receive may reach CSR0 or a descriptor, also not from `net_poll()` when the
   interrupt handler has taken the STOP in between: a generation count, checked with interrupts off right before the write.
2. A received frame gets 4 bytes FCS behind it, in the order of the line (low byte first), and the length in RMD3 counts them.
3. MODE_LOOP: the frame goes back into the receiver through the address filter and not to the line, internal and external alike (not as UAE).
4. MODE_DTCR set and TMD1 bit 13 clear: the driver has put the FCS itself, cut the last 4 bytes.  Otherwise send as it is.
5. A frame under 60 bytes is sent without an error (the far side pads); not as UAE.
6. Without TDMD the transmit ring is looked at too, in `net_poll()`.  The pointer waits at a descriptor it does not own (not as UAE).
7. INIT and STRT in one write: DTX and DRX from the new mode word.
8. LADRF: the real hash (CRC-32, 6 top bits).  Promiscuous takes everything.
9. PADR and LADRF are words with the low byte first; frame data is not swapped; CSR3.BSWP is ignored.
10. No free descriptor in the middle of a frame: the last own one gets BUFF and ERR and goes back to the host, RINT, the receiver stays on (not as UAE).
    No free descriptor at the start: MISS.
11. Taking events: clear STOP and card reset **alone**, read EVENT again, and repeat until neither is set.  Only then clear INIT, STRT and TDMD, and act on them.  One clear for all
    of them loses a second STOP that came after the read (found by N04, test `race-init`).
12. OWN set without STP at the start of a transmit frame: clear OWN, no error, go to the next descriptor (UAE goes on too, but leaves OWN set).
13. A ring that comes to its end inside a frame (one descriptor per ring entry is used once per frame).  Transmit, no ENP found: ERR, BUFF and UFLO, transmitter off, TINT, nothing sent.
    Receive, ring shorter than the frame: BUFF and ERR in the last descriptor, also when the driver has given earlier ones back meanwhile.  a2065.device reaches neither.
14. One call of the handler or of `net_poll()` ends whatever the Amiga writes meanwhile (N04, test `one-call-ends`).

Tests (N04): where it says "not as UAE" the text here is the reference.

## 7. Decisions about the line (2026-12-30, questions of N03); they go before the text above
Section 8 replaces 1, 2, 8 to 10 and 13 (STREAM, CREDIT, features bit 0).
1. CREDIT is a running total since HELLO-OK: "you may have sent this many bytes in all", 32 bit big endian, starts at 0, wraps.
2. STREAM: unit (1 byte), **offset of the first byte since HELLO-OK (32 bit big endian)**, bytes.  A receiver that finds a gap counts the lost bytes as received, so a frame lost on the
   line costs its bytes and not the window.  A frame whose offset lies behind what was received is dropped.
3. After HELLO-OK the card sends nothing until the first good frame from the PC at the new speed.  If none comes in 3 seconds it goes back to 115,200 and text.
4. "Length over 1,600" = type + data + CRC without the escapes.
5. One `7E` may end a frame and start the next; send both.
6. The PC says HELLO once a second until it is answered.
7. When the card goes back to text by itself or after a reset, it sends 40 line feeds first and waits 50 ms before the log, so the PC can change its speed.
   A card that is reset in the middle of a frame and speaks again within 0.3 s loses about 1,300 characters of log on the PC: accepted; N05 measures how long a restart takes.
8. Unit 0 only.  Features in HELLO-OK: bit 0 = STREAM is there; the PC sends no STREAM or CREDIT without it.
9. A sender of STREAM that is out of credit sends a STREAM frame without data once a second, with the offset it has reached; the receiver counts the gap as in 2.  Both sides do this.
10. The receiver repeats its CREDIT once a second while the link is up and features bit 0 is set.  Both sides.
11. Features in HELLO-OK: one byte behind the MAC address; a longer field is one big endian number.  No byte there = 0.
12. A frame that stands still for 0.3 s is given up, on both sides; the next `7E` starts a new one.
13. HELLO-OK starts STREAM afresh: both sides throw away the STREAM bytes that still wait, sent or received, and all offsets and credits are 0.
14. The PC takes three connections that fail or break within 5 s at a speed as "this speed does not work" and says HELLO with the next lower one: 2,000,000, 1,000,000, 460,800, 115,200.
    It stays there until it is started again and says so once.  The card needs nothing for this.
15. While frames flow, only `7E`-free bytes at the start of a line may be shown as text; a broken frame is counted, never shown.

## 8. The serial port (N06, 2026-12-30); goes before what is said about STREAM and CREDIT above
1. STREAM (20) and CREDIT (21) are not used.  Features bit 0 stays 0.
2. The serial port is Ethernet frames of type `$88B6` between the Amiga's driver (`oaserial.device`) and `openaars-net`.  The firmware does not look at them.  The program never gives them to
   the TAP interface, and works without one (`--no-tap`).
3. Behind the 14 bytes of the Ethernet header, all big endian:

| Byte | |
|-|-|
| 0 | `$4F41` ("OA") |
| 2 | version, 1 |
| 3 | unit, 0 |
| 4 | from: number of the sender's session, 32 bit, not 0 |
| 8 | to: the session of the other side as last heard, 0 = none yet |
| 12 | offset of the first data byte in this session |
| 16 | ack: the next byte expected from the other side |
| 20 | limit: the other side may send up to this offset, not including it |
| 24 | number of data bytes, 16 bit, 0 to 1,408 |
| 26 | data |

4. A side takes a new session number when it starts: the driver at its first OpenDevice after a reset, the program at its start.  A HELLO-OK changes nothing (not as 7.13): a line that was
   away for a while costs no byte.
5. A `from` that is new: the other side has started afresh.  Offsets, ack and limit begin at 0 again, what waited for the old session is thrown away; bytes written before the first `from`
   was heard are kept.  The driver also keeps what the program has written since it opened the device, if nothing of it has been acknowledged yet: these bytes move to offset 0 (the program was
   started again while the device was closed and silent).  As soon as one byte since the opening is acknowledged, a new `from` throws all away: some of it may have arrived.
   (The first frames after the opening may come twice if the program ends between taking them and answering.)
   A frame whose `from` is the session just left (one number back) is dropped, not taken as a new start.
   Data, ack and limit count only when `to` is the own session; otherwise the frame is only answered.
   Condition: the line keeps the order of the frames.  If it did not, a late frame of a session two back could be taken for a new start, and the two would not meet again.
6. Data is taken only at the offset expected.  Everything else is dropped and answered with the ack.  The sender keeps its bytes until they are acknowledged.  When the ack has not moved for 0.5 s
   it sends **one** frame again from there: an ack beyond that frame means that only the answer was late, an ack at its end that what came behind it is lost too and is sent again.
   So a lost frame costs time and no byte.
7. An answer goes out after 4 data frames, at once after one with fewer than 1,408 bytes and after one that was dropped, otherwise within 0.1 s; any frame is an answer.
   (1, 2, 4 and 8 give the same speed, `amiga_sw/OaSerial/test/speed.py`; 4 is half as many frames for the firmware as 2.)
8. A sender has at most one frame with fewer than 1,408 bytes on its way, so that single characters go together while an answer is awaited.
9. `limit` is what the receiver has room for.  Without room there is no sending, however long it takes.  When fewer than 1,408 bytes were left to send and room for 1,408 more has come,
   the receiver says so at once.
10. The driver sends a frame without data when it has said nothing for a second, to the address FF:FF:FF:FF:FF:FF until it has heard the program, afterwards to that one's address.
    While no program has the device open the driver is silent, but for what the last one has written; it answers nothing, and `openaars-net` tries once a second.
    The program says nothing before it has heard a driver, then the same.  Its address is 02:4F:41:00:00:01; the Amiga's is the source address of its frames.
11. Nothing heard for 3 s: the sender keeps the bytes and tries once a second, without end.  The Amiga's program sees a CMD_WRITE that waits once the driver's buffer is full and a CMD_READ that waits,
    never an error; AbortIO and CMD_FLUSH work as always.
