# N06 ZModem over the card

An Amiga device that behaves like `serial.device` (NComm: name and unit are free to choose) and takes its bytes over the card to the PC's virtual serial port.
Status: plan written 2026-12-30, **waits for the coordinator's decision on the contract** (section 1).  No code yet.

## 1. To be decided: the way between the Amiga and the line

The contract describes STREAM and CREDIT between card and PC.  It does not say how the bytes get from the Amiga to the firmware: there is no register, no part of the card RAM and no
interrupt for it.  Two more holes come with that:
- Offsets and credits count from HELLO-OK.  The Amiga does not see a HELLO-OK, and the PC does not see an Amiga reset ("does not touch the line"): after either of them the two ends disagree.
- STREAM may lose bytes (7.2: a gap counts as received).  The task asks for no lost byte.

Facts found for the decision:
- `a2065.device` 2.16 uses `$8000`-`$F8B7` of the card RAM (24 bytes init block, 20 descriptors, 20 buffers of 1,536; `sim/net_uae/scripts/driver.txt`).  1,864 bytes are free with this driver, by its layout only.
- CSR0 is the card's only interrupt source, and the driver acknowledges it.  A second program cannot be told that something has come, except by asking all the time.
- Two programs can use `a2065.device` at once.  Tried in FS-UAE with N04's card (probe, not kept), Roadshow 1.15 on the same unit, in both orders:

| | Probe first, then Roadshow | Roadshow first, then the probe |
|-|-|-|
| S2_CONFIGINTERFACE of the probe | 0 | error 4, wire error 15 (is configured): harmless, go on |
| the probe's frame out and the answer in | right | right |
| Roadshow's pings afterwards | 3 of 3 | 3 of 3 |
| S2_ONEVENT "online", unit is online | comes back at once | comes back at once |
| AbortIO of a waiting CMD_READ | **does nothing** | **does nothing** |

  So a driver on top of it must keep its reads for as long as the Amiga runs, and never leave memory.  It needs no TCP/IP program.

| Way | FPGA | Firmware | Contract | Against it |
|-|-|-|-|-|
| **A. Ethernet frames of a type of their own, end to end between the Amiga's driver and `openaars-net` (proposed)** | 0 | 0 | new section 8; STREAM and CREDIT not used | needs `a2065.device` in DEVS:Networks |
| B. The same frames, turned into STREAM by the firmware | 0 | conversion, buffers, credit on both sides | how the frames look, plus rules for both holes | more RISC-V time, which is short already (N05), and still not free of loss |
| C. Mailbox in the free 1,864 bytes | 0 | the same as B | layout, who writes what | no interrupt to the Amiga; breaks with another network driver |
| D. Registers of our own at `$4004` and an interrupt | new logic, not estimated | the same as B | registers, interrupt | RTL, a new image; no emulator has it |

A TCP connection would also do it, but then ZModem needs Roadshow configured and running, and with that a file transfer by TCP is simpler.

**Proposal: way A.**  For the firmware these are frames like all others: nothing to build, and N05's figures hold (20 % of the RISC-V to the Amiga, 22 % from it, at 200 KB/s).

### Text for the contract, if the answer is yes

> ## 8. The serial port (N06); goes before what is said about STREAM and CREDIT above
> 1. STREAM (20) and CREDIT (21) are not used.  Features bit 0 stays 0.
> 2. The serial port is Ethernet frames of type `$88B6` between the Amiga's driver and `openaars-net`.  The firmware does not look at them.  The program never gives them to the TAP interface,
>    and works without one (`--no-tap`).
> 3. Behind the 14 bytes of the Ethernet header, all big endian:
>
> | Byte | |
> |-|-|
> | 0 | `$4F41` ("OA") |
> | 2 | version, 1 |
> | 3 | unit, 0 |
> | 4 | from: number of the sender's session, 32 bit, not 0 |
> | 8 | to: the session of the other side as last heard, 0 = none yet |
> | 12 | offset of the first data byte in this session |
> | 16 | ack: the next byte expected from the other side |
> | 20 | limit: the other side may send up to this offset, not including it |
> | 24 | number of data bytes, 16 bit, 0 to 1,408 |
> | 26 | data |
>
> 4. A side takes a new session number when it starts: the driver at its first OpenDevice after a reset, the program at its start.  A HELLO-OK changes nothing (not as 7.13): a line that was
>    away for a while costs no byte.
> 5. A `from` that is new: the other side has started afresh.  Offsets, ack and limit begin at 0 again, what waited for the old session is thrown away.
>    Data, ack and limit count only when `to` is the own session; otherwise the frame is only answered.
> 6. Data is taken only at the offset expected.  Everything else is dropped and answered with the ack.  The sender keeps its bytes until they are acknowledged and
>    sends again from the ack when that has not moved for 0.5 s.  So a lost frame costs time and no byte.
> 7. `limit` is what the receiver has room for.  Without room there is no sending, however long it takes.
> 8. The driver sends a frame without data once a second while it is open, to the address FF:FF:FF:FF:FF:FF until it has heard the program, afterwards to that one's address.
>    The program says nothing before it has heard a driver, then the same.  Its address is 02:4F:41:00:00:01; the Amiga's is the source address of its frames.

Type `$88B6` is the second of IEEE's two types for local experiments; `sim/net_chain` uses the first one, `$88B5`, for its test frames.

Also to be decided: the code for STREAM and CREDIT in `openaars-net` and `selftest.py` goes out when the new one goes in (proposed), or both stay.

## 2. The Amiga driver

`oaserial.device`, unit 0, in `DEVS:`, beside `serial.device`.  Source in `amiga_sw/OaSerial/`, compiler and style as the other programs there (Bartman's gcc; `elf2hunk` check for PC32).
- A process of its own opens `networks/a2065.device`, keeps CMD_READs posted and does the protocol of section 8.  When the card goes offline (Roadshow) it waits for S2EVENT_ONLINE and posts again.
  It stays in memory until a reset, because its reads cannot be taken back.
- Open: exclusive, or shared with SERF_SHARED; SerErr_DevBusy otherwise.  Fails when `a2065.device` cannot be opened.
- CMD_READ: a length, terminator mode (SERF_EOFMODE, io_TermArray), length -1 up to a zero byte.  CMD_WRITE: a length, -1 up to a zero byte; done when all bytes are in the send buffer, waits when it is full.
  IOF_QUICK: done at once when that is possible.
- CMD_CLEAR, CMD_FLUSH, CMD_RESET, CMD_START, CMD_STOP, SDCMD_QUERY (bytes waiting, status lines "ready"), SDCMD_SETPARAMS (checked and kept, no effect on the line; io_RBufLen counts),
  SDCMD_BREAK (accepted, nothing goes out), AbortIO of a waiting or running request with the right io_Actual.
- The rest (parity, 7 bits, XON/XOFF): accepted, no effect.
- The protocol is one C file without Amiga calls, so that it also runs on the PC in tests.

## 3. The PC side

`openaars-net`: section 8 in place of STREAM.  The virtual port, `--serial-link`, `sz` and `rz` stay as they are.  `--selftest` plays the driver.

## 4. Tests

1. On the PC, seconds: the driver's protocol file against the Python one, random sizes, lost, doubled and reordered frames, restart of either side at random moments, a slow reader, wrap past 32 bits.
2. In FS-UAE, a copy of its own (`~/work/fsuae-n06`, from N04's `~/work/fsuae-net`; the shared ones stay as they are): Amiga program -> `oaserial.device` -> `a2065.device` 2.16 -> `lance.c` and `link.c`
   compiled on the PC -> pty -> the real `openaars-net` -> pty -> Python, `sz`, `rz`.  Legs of about a minute: every command and error of the driver; blocks both ways compared byte for byte; a slow reader on each side;
   AbortIO and CMD_FLUSH in the middle; Amiga reset in the middle; PC program restarted in the middle; Roadshow with a download at the same time, and offline and online; 1 % of the frames lost.
3. ZModem on the Amiga in the emulator, if a program that may be used for it is on this PC (NComm and Term are not); otherwise that is for the board.
4. `sim/net_chain`: frames of this type at full speed with the real firmware and RTL, to see that they cost what other frames cost.
5. Planted faults in the driver, the protocol and the PC program, each with the check that must find it.

Speed to expect at 2,000,000 baud, calculated: 1,408 bytes of data take 1,455 bytes on the line and about 0.8 % for escapes, so about 192,000 bytes/s before ZModem's own overhead.
From the Amiga while it reads the disk without a pause N05 measured 91 KB/s for frames; its cure (`net_poll()` in the disk's block loop) is not part of this task.

## 5. README

`amiga_sw/OaSerial/README.md`: tool chain from a fresh system, build, copy to the Amiga, NComm's settings, `sz` and `rz` on the PC.
