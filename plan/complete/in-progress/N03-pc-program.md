# N03 PC program

After `net-contract.md`, sections 3 and 5: `tools/net/openaars-net` with README (steps to copy and paste, including what to install).
`--selftest` plays the card in the same process through a pty: hello, speed change, 1,000 random frames both ways, damaged frames, lost bytes, silence for 3 seconds, STREAM with credit,
and says the speed it reaches.  At 2 Mbaud the USB chip holds only 320 bytes: read in a thread of its own that does nothing else.
Never opens a serial port that it was not given, never changes the PC`s network set-up itself.

## Contract questions (2026-12-30; the program does what is written here)
1. **CREDIT, "count of bytes it may still get in all"**: read as a total since HELLO-OK, 32 bit big endian, wrapping, 0 before the first CREDIT.  So the sender may send while
   (bytes sent since HELLO-OK) < (last CREDIT), and repeating a CREDIT is harmless; the PC repeats its own every second.  The other reading ("from now on N more") does not work together
   with this one: the stream stalls or runs over after the first window.  N02 must use the same.
   Weak point of the total: a STREAM frame lost on the line takes its bytes out of the window until the next HELLO.  The PC gives the card credit back for damaged bytes; the card, with a small
   buffer, cannot do that safely.  N05 should measure whether frames are ever lost; if so the contract needs a rule.
2. **After HELLO-OK the card must send nothing until the first good frame (ALIVE) of the PC at the new speed.**  The contract does not say it; what the card sends before that is lost.
3. "Length over 1,600": the whole content without escapes, so type + data + CRC.  At most 1,595 bytes of data.
4. One `7E` may end a frame and begin the next.  The program accepts that and always sends both.
5. HELLO: once a second as long as there is no answer, also to an image without the card (12 bytes at 115,200).
6. STREAM and CREDIT: only unit 0; other units are dropped and counted.  HELLO-OK: baud 32 bit big endian, then 6 bytes of MAC address; "features" is not looked at.
7. A card that is reset while the PC is at 2 Mbaud: the PC sees 16 bytes that only 115,200 baud text can give and goes back at once, not after 3 seconds.
   The first characters of the boot log are still lost.  Wish for N02: begin the boot log with about 40 characters of no value and a pause of 50 ms.

## Progress
2026-12-30, branch `cc-n03`: written and tested without the board.  `tools/net/openaars-net` (Python, 460 lines), `selftest.py` beside it, `README.md`.
- Reader thread: serial port to a 1 MB pipe and nothing else.  Writer thread: blocking writes (poll calls a serial port writable only when it is almost empty).  Main thread: the rest.
- The program asks the driver which speed the port can do and puts that in HELLO.  From memory of the `cp210x` driver: only the CP2105's first port (`if00`, where the log is) does 2 Mbaud, the other stops at 921,600.
- Text and frames: a piece that cannot be a frame is shown at once, what could be one after 0.3 s; without a connection every byte is shown, `7E` included.

Result of `./openaars-net --selftest` (23 s, all passed): 199 KB/s in both directions at once for 5 s, nothing lost, 6 % of one core in the last run (3.6 to 6 %), longest read 768 of the 4,095 bytes the kernel holds
(worst of all runs 2,816; 1,284 with another program busy on the same core).  Without a limit on the line about 10 MB/s.  200 damaged frames among 400 good ones, lost bytes, 3 s of silence, reset with 115,200 baud text
(11 characters lost, once 33), unplugging, STREAM with credit both ways.  Ten planted errors: nine found; the tenth only costs CPU time.
ZModem: `sz` to `rz`, 1.5 MB through the virtual port and the played card, identical.

Not checked: the real port and chip (2 Mbaud, the speed the driver reports, how long a speed change takes, what the chip makes of text at the wrong speed: taken from `findings/serial/README.md`),
a real TAP, the README's `ip`, `iptables` and `ufw` commands.
