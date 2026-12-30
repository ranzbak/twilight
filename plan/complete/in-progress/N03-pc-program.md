# N03 PC program

After `net-contract.md`, sections 3 and 5: `tools/net/openaars-net` with README (steps to copy and paste, including what to install).
`--selftest` plays the card in the same process through a pty: hello, speed change, 1,000 random frames both ways, damaged frames, lost bytes, silence for 3 seconds, STREAM with credit,
and says the speed it reaches.  At 2 Mbaud the USB chip holds only 320 bytes: read in a thread of its own that does nothing else.
Never opens a serial port that it was not given, never changes the PC`s network set-up itself.

## Contract questions
All settled in `net-contract.md`, section 7.  One wish is left: point 7 gives the PC 50 ms after the 40 line feeds.  That is enough when the line was quiet (0 characters of the log lost in the test),
not when the card is reset in the middle of a frame and speaks again within 0.3 s (point 12): the PC then waits for the rest of the frame and about 1,300 characters are lost.  With 0.35 s of silence before
the line feeds nothing is lost.  A new FPGA image probably takes longer than that by itself; N02 or N05 should measure it.

## Progress
2026-12-30, branch `cc-n03`: written and tested without the board.  `tools/net/openaars-net` (Python, 580 lines), `selftest.py` beside it, `README.md`.
- Reader thread: serial port to a 1 MB pipe and nothing else.  Writer thread: blocking writes (poll calls a serial port writable only when it is almost empty).  Main thread: the rest.
- The program asks the driver which speed the port can do and puts that in HELLO.  From memory of the `cp210x` driver: only the CP2105's first port (`if00`, where the log is) does 2 Mbaud, the other stops at 921,600.
- Text and frames: a piece that cannot be a frame is shown at once, what could be one after 0.3 s; without a connection every byte is shown, `7E` included.

Result of `./openaars-net --selftest` (23 s, all passed): 199 KB/s in both directions at once for 5 s, nothing lost, 6 % of one core in the last run (3.6 to 6 %), longest read 768 of the 4,095 bytes the kernel holds
(worst of all runs 2,816; 1,284 with another program busy on the same core).  Without a limit on the line about 10 MB/s.  200 damaged frames among 400 good ones, lost bytes, 3 s of silence, reset with 115,200 baud text
(11 characters lost, once 33), unplugging, STREAM with credit both ways.  Ten planted errors: nine found; the tenth only costs CPU time.
Second round, same day, after section 7: offsets in STREAM, features bit 0.  New legs: a whole window of STREAM lost in each direction, from the card single frames too (68,608 and 2,048 bytes), the rest right and
both windows whole afterwards; an old offset; counters past 32 bits; a card without the serial port gets no STREAM or CREDIT.  Five planted errors in the new code: all found.
ZModem: `sz` to `rz`, 1.5 MB through the virtual port and the played card, identical.

Third round, same day, after the critic's list and points 12 to 15:
- A damaged byte in frames full of 00 no longer looks like slow text (16 such bytes start a clock of 20 ms, a `7E` stops it).  A log or screen that cannot be written is reported once.  `--serial-link` is made
  after the port is open, removed at the end, and never replaces an ordinary file.  SIGTERM and SIGHUP stop like Ctrl-C; the port gets its old settings back.  STREAM starts empty at each HELLO-OK, in the virtual port too.
  Control characters from the board become dots.  Broken frames and unknown types are counted, not shown.  No more than 64 KB kept for the virtual port.  Lower speeds after three connections that break within 5 s.
- While connected, text is shown when it comes right behind a good frame without a `7E`.  Printable text behind a `7E` is kept until the link turns out to be gone, and then shown (only when the link runs at 115,200 baud).
- README: forwarding only for `oanet0` and the way to the internet.
- Self-test 31 s, 34 checks, all passed; two at once also.  The new test against the program of the second round: 13 checks fail.  Ten planted errors, six of them the critic's: all found, two only after the test was sharpened.
- Still open: `--as-root` and the TAP code were not run on a real interface.  The critic's program also shows 0.8 s delay for packets from the PC when the line is full; that is the queue in front of the program, on a
  real TAP the kernel's.  To be looked at in N05.

Not checked: the real port and chip (2 Mbaud, the speed the driver reports, how long a speed change takes, what the chip makes of text at the wrong speed: taken from `findings/serial/README.md`),
a real TAP, the README's `ip`, `iptables` and `ufw` commands.
