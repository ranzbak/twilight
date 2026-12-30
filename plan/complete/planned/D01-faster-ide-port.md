# D01 Faster IDE port

Paul, 2026-12-30: "Add the Faster IDE port to the back of the implementation plan, if we still have space, because a lot can break here, and the blast radius in big. Only after the other
features are all stable."  So: the very last task, after V01, and only when Paul says the rest is stable.  Not started.

## Why
The Amiga's CPU fetches every word of a disk read from Gayle's data port (no DMA, as on an A1200).  Paul read 695 KB/s from the SD card on 2026-12-30 and 1.1 to 1.2 MB/s in October
(xSysInfo; how the 695 was read is not known yet).  Apollo's cores have a faster port, by hearsay up to PIO mode 6 and about 10 MB/s with a CF card.

## First step, no RTL
Measure, in simulation and with a small program on the board: clocks of one word read from the port, clocks of a 512 byte block, the time waited for the card, the time of the file system.
If most of the time is waiting for the card, reading the next block ahead (firmware, backlog) helps more, and this task may be dropped.  Is something slower than in October?  Answer that first.

## Then, if it is worth it and there is space
Shorter accesses for the data port only, behind a switch, default off, in the OSD if that is cheap.  What the Amiga sees of Gayle and the IDE registers stays the same; no driver of our own.

## Danger
A mistake here damages hard disk files.
- Never on Paul's real disk or card first: a copy of a hard disk file, on the backup card.
- Pattern files written and read back with a checksum, at least 1 GB, with the display, RTG, sound and network running; a reset and a pulled card during writes.
- Kickstart 3.1 and 3.2 `scsi.device`, IDE-fix style drivers, PFS3 and FFS, hard disk files and the card's own partitions, the CD path.
- The old speed stays as a choice until Paul has used the new one for a while.
