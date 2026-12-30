# N03 PC program

After `net-contract.md`, sections 3 and 5: `tools/net/openaars-net` with README (steps to copy and paste, including what to install).
`--selftest` plays the card in the same process through a pty: hello, speed change, 1,000 random frames both ways, damaged frames, lost bytes, silence for 3 seconds, STREAM with credit,
and says the speed it reaches.  At 2 Mbaud the USB chip holds only 320 bytes: read in a thread of its own that does nothing else.
Never opens a serial port that it was not given, never changes the PC`s network set-up itself.
