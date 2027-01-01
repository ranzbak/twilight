# Natty audio: the design

Natty is this core's own unit for 16 channels of 8 and 16 bit sound, written from scratch. It tries to be compatible with Arne, the sound unit of the Apollo team's Vampire V4: the same
registers at the same addresses, so that their `arne.audio` driver and programs for it run unmodified. It is a reimplementation from public documents and from programs that run on
a V4, not their hardware, and this is not a project of the Apollo team. It has no registers or bits of its own. What we had to guess is marked **guess**.

State (2026-12-31): built and tested in simulation; on the board since image i2a. There, with image i4a, `arne.audio` 4.18 plays 16 bit through AHI and sounds good (channel 0, buffers in Chip RAM); and Bad Apple plays 38.7 MB of 16 bit stereo on channel 4 out of Fast RAM, right to the end. Not heard yet: several channels at once, a second block after the first, the interrupts of channels 4 to 15. Switch `NATTY`, default 0; it needs `HONIG`, whose register port for the CPU it shares. Sources: `rtl/natty`, bench: `sim/natty`.

Where a rule comes from:

- **official**: Apollo's register pages and coding guidelines, in the ApolloKnowledgeBase (`core/saga-registers/arne-*.md`, `core/cpu-68080/coding-guidelines.md`).
- **driver**: what Apollo's `arne.audio` 4.18 or ApolloLib writes.
- **V4**: a program whose author ran it on a V4: ApolloRadio, vcmi-v4, rtsigh, DOpus4Vamp (with `ArneSonda`), The Arniex 0.7 (core 12556). We have read them, not run them.
- **guess**: ours. A V4 may do something else.

## Registers

Channel n (0-15) at `$DFF400 + n * $10`. Write only. All values big endian.

| Offset | Name | Bits | From |
|---|---|---|---|
| +0 L | PTR | address of the block, any memory. The low bits below one sample pair (1 for 8 bit, 3 for 16 bit) count as 0 | official; the ignored bits: guess (official says aligned to 2, 4 and 8 bytes; 8 not enforced) |
| +4 L | LEN | length in **pairs** of samples: 2 bytes (8 bit), 4 (16 bit mono), 8 (16 bit stereo). 0 counts as 1 | official; 0: guess |
| +8 W | VOL | 15-8 left, 7-0 right. `$80` = as loud as a Paula voice at volume 64, `$FF` nearly twice that | official; the scale: guess. `arne.audio`, The Arniex and ScummVM use `$80` as "full, no change" |
| +A W | CTRL | bit 0: 16 bit; bit 1: play once; bit 2: stereo, left first. The rest ignored | official |
| +C W | PER | colour clocks per sample, as Paula (3,546,895 Hz PAL; 80 = 44.1 kHz). Documented minimum 65; about 60 kHz (59) is the highest rate a V4 has, more gains nothing there; vcmi uses 59. Ours goes on to 32, 111 kHz. Below 32 counts as 32 | official; 32: guess |
| +E W | - | ignored | official: not used |

| Address | Name | Bits | From |
|---|---|---|---|
| `$DFF202` R, `$DFF296` W | DMACON2 | 11-0: DMA of channels 15-4. Write with bit 15 = set or clear, as DMACON | official |
| `$DFF21C` R, `$DFF29A` W | INTENA2 | 11-0: interrupt enable of channels 15-4 | official |
| `$DFF21E` R, `$DFF29C` W | INTREQ2 | 11-0: interrupt request of channels 15-4 | official |
| | | 13 in all three: Ethernet. Ours belongs to the network card, so here it reads 0. 14 and 12: read 0 | official; that we leave 13 out: ours |
| `$DFF016` R | POTGOR | 7-1: chip ID, 0 = Paula, 1 = Arne | official. Only with `NATTY=1` |
| `$DFF096`, `09A`, `09C` | DMACON, INTENA, INTREQ | channels 0-3, the same bits as Paula's voices | official, driver |

**CTRL, a contradiction.** The register page and every program we read that names the bits use the table above. The coding guidelines write `$04` for "16 bit stereo". There is no 8 bit stereo
format, so **bit 2 alone means 16 bit stereo** here (guess), and both work. The guidelines' `$01` for "8 bit once" cannot be saved: `$01` is 16 bit mono, looping. Apollo has the same question open.

## What a channel does

1. **Start**: DMA off to on. The channel takes PTR and LEN, sets its request bit when the first sample goes out, and plays. Setting a bit that is already set does nothing (`arne.audio` does that at every buffer).
2. **Next block**: PTR and LEN may be written at any time; they are taken when the **last sample** of the block starts, so that the next block's first samples are here in time. The request bit is set when the
   new block's first sample goes out. The request at the start of every block, with INTENA2 off too, is **V4** (ApolloRadio, rtsigh, ArneSonda); the moment within the last sample is a guess, and Paula's way.
3. **Once** (CTRL bit 1): at the end the channel clears its own DMA bit (official, V4), sets the request bit (guess; the INTREQ2 page calls the bits "block finished", which fits) and gives 0.
4. **Stop**: DMA off silences at once (guess). A new start begins with the new block. (vcmi found that a V4 goes on with the old block when it is restarted within about 4 samples; not copied.)
5. VOL applies at once (V4); PER and CTRL from the next sample and the next block (guess).
6. Channels 4-15 do not look at DMAEN, bit 9 of DMACON (guess; programs set it, so it makes no difference to them). Channels 0-3 do.
7. A sample that comes too late from memory: the last one is held, and the stream goes on where it was. Nothing is skipped (guess).
8. The chipset's reset stops everything and clears the three registers of channels 4-15; so does the CPU's RESET instruction.

The sound, 8 bit samples times 256: `out = (sum over the channels of sample * volume) >> 8` for each side; mono goes to both. The sum is exact, it is rounded once.

## The Copper

With FMODE bit 4 set the Copper writes all of these registers (official), by moves of 16 or 32 bits (`plan/complete/S09-design.md`; needs `EAGA=1`). It cannot wait, so its words have a way of their own into the unit, at most 36
clocks long, while its next word is 64 clocks away at the earliest: none is lost, whatever the CPU and DMA do. Rules for a program, all of them ours where Apollo's pages say nothing:

- **PTR and LEN are written with their low word**, both halves at once: high word first, low word next, as a 32-bit move does it. A high word alone does nothing.
  A **low word alone** is a mistake: it takes as its upper half the last high word that the Copper wrote above `$DFF1FF`, to any unit (a colour, a register of Honig's), so PTR can point anywhere in memory and LEN be up to 4 G.
  (A word by the CPU changes its own half only.)
- **After a start, wait 16 colour clocks before PTR or LEN of the next block for the same channel.** The CPU's write is held back until the start has taken the old ones, the Copper's is not. Other channels and registers need no wait,
  and a start may follow the last register of its channel directly. A start is DMACON2, or DMACON for channels 0-3.
- CPU and Copper may write at the same time. Both writing the same register of a channel: the later one stays if it comes more than 24 clocks (0.2 us) after the other; closer together the Copper's word may go in first and the CPU's stay. Behind a start of that channel the CPU's word may wait longer: it lands last, up to 2.4 us after it was written.
  In the same clock (`$DFF296`, `29A`, `29C`) the CPU's goes first, and both count.
- **Samples in Fast RAM.** The CPU's own start waits until its stores are with the DDR3 controller; a Copper's start waits for nothing. With `NATTY_COH=1` that makes no difference: Natty asks the cache and waits for the
  stores under way before every line she reads, whoever started the channel (see below). With `NATTY_COH=0` it is the program's part: `CacheClearU()` after the last store, before the list can reach the start.

## The unit

One clock domain (`clk_114`), one unit that does the channels one after another.

- **A pass is 256 clocks = 8 colour clocks**, 16 clocks per channel: read the state, step to the next sample if it is due, multiply and add for left and right. At the end the two sums go out.
  The moment of a sample is thus rounded to 2.2 us. The DAC takes one every 20.8 us.
- **Period without 16 counters**: each channel holds the time of its next sample, `next = next + PER`, compared with one running colour clock counter. No drift.
- **State in one block RAM**, 32 words of 32 bits per channel: 4 for the registers as written, 4 for the running state, 8 for two lines of 16 bytes of samples, one that says which reading each line holds.
- **Memory**: one read of 16 bytes at a time. 16 stereo channels at 60 kHz need 3.8 MB/s, one line per 4.2 us; a line lasts a channel 66 us or more. A channel without the line it plays from goes before
  one that only reads ahead. Limit: when all 16 loop in the same moment at 60 kHz, and memory needs more than about 100 clocks a line, a sample may be one pass (2.2 us) late.
- A CPU write to a channel waits (2.4 us at most) while a start of that channel has not taken PTR and LEN yet: a program may set DMA and write the next block at once (mpega_Rudi does). Starts of other channels keep nothing back, and no Copper list can hold a write longer.
  (Images up to i8b: every start kept every channel's writes back for up to 4.5 us and began that wait anew, so a write stood, and the CPU with it, for as long as a list switched a voice off and on every 256 clocks.)

## Memory

The Agnus and its DMA slots are not used.

| Samples in | Read through | CPU cache |
|---|---|---|
| Chip RAM, slow RAM, Kickstart (SDRAM, first 8 MB) | the SDRAM's sound port that CD audio uses, shared, turn by turn; with `EAGA_CHIP=1` also by a picture of the screen unit's in chip RAM, which lets a sound go first after each 16 bytes. With 8 MB of Chip RAM (`plan/complete/chip8m.md`) everything below `$01000000` | not kept back: right as it is |
| Fast RAM in SDRAM: Zorro II (not there with 8 MB of Chip RAM), the 16 MB Zorro III board | the SDRAM controller's `rtg` port, free since the graphics card moved to the DDR3 | with `NATTY_COH` Natty asks it, see below; without: flush first |
| Fast RAM in DDR3 | the second reader of `rtl/eaga/eaga_fetch.v` (`aux_*`). Needs `EAGA=1`; with `EAGA=0` it sounds as 0 | the same |
| The graphics card's memory | as DDR3 | written through: right as it is |
| Nothing there, from `$01000000` on | not read, sounds as 0 | |
| Nothing there, below `$01000000` (`$A00000`, the custom registers, ..) | the SDRAM, which has a word for every such address: Kickstart, the CD buffer or old data sound | |

The choice is made for every 16 bytes anew, so a block may cross from one kind into another. The `rtg` port must never open an SDRAM bank that the chipset uses, bank 0: Chip RAM always goes through the sound
port. With 8 MB of Chip RAM the chipset uses bank 1 as well, so `$200000`-`$7FFFFF` goes there too, and the sound port has a bank bit (`audAddr[23]`). The choice stands in one place, "where it is" in `natty_mem.v`.

`arne.audio` asks for its buffers in Chip RAM, so AHI needs only the first row.

What the sound port gives, measured in `port.sh` with the real SDRAM controller, CD audio on the port at the same time:

| Chipset | CPU and OSD CPU | Clocks a line, average (longest) | That is |
|---|---|---|---|
| half of its slots | half of the time | 159 (1,023) | 11 MB/s: 12 channels at 60 kHz, none late |
| three quarters | without a pause | 542 (3,967) | 3.3 MB/s: 12 channels at 44 kHz, of which 6 on this port, none late; at 60 kHz some are |

**With 8 MB of Chip RAM** all samples below `$01000000` share this one port, so all in Chip RAM, wherever they lie; without it the port beside it (`rtg`) takes what lies at `$200000`-`$9FFFFF`. The legs of
`port.sh` for 8 MB therefore run with the chipset in half of its slots (`+chip=50`), 12 channels at 44 kHz with the CPU and the OSD CPU without a pause, and none is late. Half is fair: the heaviest programs
measured in the whole machine (bitplanes, blitter and the CPU copying in Chip RAM at once, with Natty and Paula playing) took 49 % of the slots. Beyond that a line can come too late: the channel then holds
its sample until the line is there and goes on with the next one; nothing is skipped and nothing wrong is read, it only sounds longer.

A stereo sound of AHI needs 0.18 MB/s. If the chipset takes every slot, the port gets nothing, Natty no more than CD audio today.

### Fast RAM and the copyback cache

On a V4 the data cache writes through, so its programs do not flush: ApolloLib, rtsigh, vcmi and ScummVM fill buffers and play them. vcmi even refills a buffer that plays, without a register write.
On our core such data can stay in the cache. The switch **`NATTY_COH`** (`build_ap040.tcl`, default 0; needs a core with `EXT_SOUND`) makes Natty ask for them. **Without it samples in Fast RAM must be flushed first
(`CacheClearU`, `CachePreDMA`)**, as in all images so far. Chip RAM is right either way.

With `NATTY_COH`, before every reading of 16 bytes of Fast RAM or of the graphics card:

1. `natty_mem` holds `snd_req` with the address of the 64 bytes until the core answers (`snd_ok`). The core has then written the line back if it was changed; it stays in the cache.
2. It waits until the stores that were on their way at that moment are with the memory controller: a clock with `wr_took`, then one with `wr_sent`, from `ddr3_fastram` or `sdram_ctrl`. Not for an idle port: while the CPU
   stores without a pause that never comes (measured: 196,603 clocks). Meanwhile `wr_push` closes the 16 bytes in which each of them collects stores (`sdram_ctrl` for all its Fast RAM, `ddr3_fastram` for the graphics
   card's memory): the CPU can store into the same 16 bytes for ever, and they would never leave. Measured: 2 to 6 clocks for the DDR3, up to 73 for the SDRAM; `fence.sh`: up to 79 for the card's memory.
3. It reads.

**When the core does not answer in time.** Natty reads a line ahead, so a question normally has 66 us (7,500 clocks) at 60 kHz in 16 bit stereo, and about 1,400 clocks for the first line of a block, whose address counts only from
the last sample of the block before. Two limits let the line be read without an answer:

- A sample is due within a pass (256 clocks; one more while the line of another channel is read, up to eight with many such channels) and its line is not there: `natty.v` raises `hurry`.
- One reading has waited 4,095 clocks (36 us), in `natty_mem`. This is for a channel that starts: nothing of it is due yet, so there is no `hurry`. It is late by that much at most, plus as much for each that is read before it.

So a sound that plays does not stop for the cache, but a line read this way may hold what was in memory **before** the CPU's last change: up to 16 bytes, 4 frames in 16 bit stereo, a click, and one more for each line that follows
until the core answers. What was flushed, or has left the cache by itself, is right even then. The benches count these lines (`LIMIT`).

`hurry` is one wire for all channels, and the lines are read one after another. So a channel that is short of a line from **Chip RAM**, which asks the cache nothing, also makes the lines of the others go without an answer.
And at PER 32 with 16 channels in 16 bit stereo there is no time to ask for all: 1,656 of 4,249 lines were read without an answer while the CPU copied. Such a program must flush, as without the switch.

Measured in the whole machine, 16 channels at 60 kHz in the DDR3 (`sim/kick/natty.sh wait`), clocks from question to answer, with the core's task T089 (27b32bb, `LONG_LINE` on), which lets it answer between two sets of a long push and while the
CPU waits for a slow read, and before (1c05e8e, no `LONG_LINE`):

| The CPU | Average | Longest | Longest before T089 | Lines without an answer before T089 |
|---|---|---|---|---|
| polls a chip register | 6 | 7 | 668 | 0 |
| copies in Fast RAM | 42 | 140 | 516 | 0 |
| only stores | 55 | 140 | 622 | 0 |
| `CacheClearU` with 64 KB changed, four times | 47 | 140 | **197,054** (1.7 ms) | 1,605 of 4,324 |
| pushes 32 KB line by line | 41 | 157 | 858 | 7 (behind the step above) |
| reads chip RAM, 6 bitplanes | 6 | 43 | 397 | 0 |
| ... behind a blit with BLTPRI | 6 | 11 | **531,821** (4.7 ms) | 1,120 of 1,552 |
| stores into the card | 19 | 26 | 71 | 0 |
| empties the instruction cache | 2 | 278 | 545 | 0 |
| flips pictures of 64 KB (EAGA) | 9 | 92 | 1,708 | 0 |
| gives jobs to the 3D engine, 64 KB changed | 18 | 493 | 8,702 | 20 of 8,336 |
| STOP and an interrupt | 10 | 356 | 1,146 | 0 |
| `CPUSHP` | 13 | 112 | 8,854 | 15 of 595 |
| stores into one longword of the SDRAM without a pause (one channel, from the SDRAM) | 15 | 26 | 268 | 0 |

With T089 no line was read without an answer in any of these (26,844 questions, 1 January 2027). In `fill`, below, the longest answer took 766 clocks. **With a core that lacks it, a `CacheClearU` while sound plays can still give old samples**, if they were not flushed.

Limits that stay with it:

- A line that is **changed** in the cache cannot come out while the CPU waits for such a read: the core has one way to memory. Behind a long blit with BLTPRI samples that nobody flushed can be old.
- **Sample loops of only 64 bytes**: Natty reads some of their lines without waiting for the answer, also while the CPU does nothing. Measured with 16 channels in 16 bit stereo at 60 kHz, each in a loop of 64 bytes: 53 of 976 lines
  with an idle CPU, 182 of 1,596 while it stores into them. So a program should push such short loops in Fast RAM itself (`CacheClearU`, `CachePreDMA`) after it has changed them.
- Data written less than about two lines (32 bytes) ahead of the play position can be too late, as on any machine that reads ahead.
- When several channels begin a new block at 60 kHz within the same sample, there is little time for a question each. `fill` (15 rings and one long stream, 400,000 samples that the CPU changes while they play,
  with `CacheClearU` in five of its twelve steps) reads no line without an answer and no old sample with T089. At PER 32 there is no such promise, see above.

**What it costs the CPU**, 16 channels at 60 kHz, with and without `NATTY_COH`, measured before T089: stores 3.3 % slower, copies 3.4 %, the 3D engine's jobs 3.3 %, `CacheClearU` 1.6 %, the other steps 0 to 2.2 %. One stereo channel asks a sixteenth as often.

## Channels 0-3 and Paula

They are Paula's voices with a second set of registers. Paula's and Agnus's sources do not change. Per channel, Natty remembers which set was written last: `$DFF4nx` or `$DFF0A0-0DF`.

- **Classic registers last**: Natty does nothing; Paula plays with the Agnus's DMA, as before. This is the state after reset.
- **`$DFF4nx` last, when DMACON starts the channel**: Natty plays it. A filter in front of Paula's register inputs hides that DMACON set bit from Paula, which would else play from `AUDxLC` and
  raise its own requests. The Agnus sees the write, so DMACONR reads right.
- **Interrupt**: the one Paula has for that voice, INTREQ bits 7-10, level 4 (driver, official). Natty sets it with a write to INTREQ on Paula's inputs in a cycle that holds no register of hers. Paula answers such a write with `$FFFF`; `minimig.v` keeps that off the bus, where the CPU may be reading chip RAM, a CIA or the IDE port.
- **Once**: at the end DMACONR shows the bit as 0 through a mask on the read; the Agnus's own bit stays until the next DMACON write. Without a request from Paula it moves nothing.
- Not done: a voice that plays through the classic registers and is taken over without a stop. Then both play until the bit goes off. The official page says not to use both sets at once.

`AUDxDAT` does not count as a write of either: the Agnus writes it all the time while Paula plays. A program that writes it itself plays without DMA, so nothing is started, and Paula gets the write in any case.

What happens when an old player or `audio.device` comes to a voice that Natty plays (tested):

| It writes | Then |
|---|---|
| `AUDxVOL`, `AUDxPER`, `AUDxLC`, `AUDxLEN` only | Natty plays on. **A program that silences a voice only with `AUDxVOL = 0` does not silence Natty** |
| DMACON, bit off | both stop, at once |
| its registers, then DMACON, bit on (also without "off" before) | Natty lets go of the voice in that moment, Paula plays |

## Interrupts of channels 4-15

The official page says only "IRQ $50". What we found:

| Source | Says |
|---|---|
| The Arniex 0.7 (**V4**, core 12556, tested) | puts its handler in **vector 20, `VBR + $50`**; the handler reads INTREQ2, clears its bit, ends with RTE |
| Knowledge base, note of a driver author (core 12841; pull request 195 there removes the page as unconfirmed) | "the vector offset is `$50`" |
| RiVA, for a V4 core before May 2022 and another register layout | handler at `VBR + $50` |
| flype's table of 2020 | level 4, the autovector `$70`, shared with Paula. Older than all of these |
| The other V4 programs | poll INTREQ2 or DMACON2; ApolloKnowledgeBase asks its developer the same question |

So: **vector 20** (V4), at **level 4** (guess, as Paula's sound; nobody says a level).

**The level**: Natty's output `irq` is a register, high while `INTREQ2 & INTENA2` is not 0 and Paula's master enable (INTENA bit 14) is on (guess: then `Disable()` of the system holds it off, which is the safe side).
Nothing in Paula's INTREQ or INTENA shows it. **The vector**: `ap68080_minimig.sv` puts it on the core's pins as level 4 with `ipl_v20`, and the core takes vector 20 in place of autovector 28.

| Case | What happens |
|---|---|
| Paula asks for level 4, 5 or 6 (or 7) at the same time | hers first, by its autovector; Natty's when hers is answered |
| SR mask 4 or above | it waits |
| The request goes away before it is taken (INTREQ2, INTENA2 or INTENA written) | no interrupt, and never another vector |
| A handler that writes INTREQ2 and returns at once | one interrupt a request |

**Who can see it**: only a machine in which a program has set a bit in INTENA2 since the last reset. A reset clears INTENA2, and neither Paula nor Agnus nor a program that leaves Natty alone can set it. With `NATTY=0` the pin is a constant 0.

**INTENA2 set, but nothing in vector 20**: Kickstart 3.1 (40.68) has its general exception entry there (`$F80AF2`), as for any vector that nobody uses. It takes the interrupt for an exception of the running program:
if that was in supervisor mode, an Alert with number `$14` (20) at once; if it was in user mode, the task's `tc_TrapCode` with trap number 20, by default a "Software Failure" of that task. INTREQ2 is not cleared.
So a program sets the vector first and INTENA2 last, and clears INTENA2 before it gives the vector back. Exec has no interrupt server for it.

**A program or driver must clear INTENA2 at its end** (`$DFF29A = $0FFF`), then INTREQ2 (`$DFF29C = $0FFF`). Nothing else does it: not the end of the program, not the system, only a reset.
If it leaves a bit on, a request that waits or comes later (a channel that still plays) goes to whatever runs next in the same boot, also to software that knows nothing of Natty, as soon as that has INTENA's master enable on and the mask below 4.

The core needs the input `ipl_v20` (lib/AP68080 from task A02 on). `build_ap040.tcl` and the benches connect it if the core has it (`AP080_V20`). With an older core channels 4-15 can only be polled.
**The plain level 4 autovector must not be the stand-in**: the system's level 4 code looks only at Paula's INTREQ, finds nothing, returns, and is called again for ever.

## Mixing

- Natty's sums are 20 bits wide, so 16 loud channels do not overflow inside.
- With `NATTY=1` `natty_mix.v` takes the place of the last mixer in `minimig_virtual_top.v` (Paula + Toccata, then CD audio): the same adder, then Natty's sum added and clipped at 16 bits.
- With Natty silent it gives the same output in the same clock (proven, `same.sh`).
- A sum that does not fit in 16 bits becomes the largest value, in `natty_mix.v` and in the old adder (`rtl/audio/AudioMix.vhd`, there twice).  Until 2026-12-31 the old adder gave 0 or -1, and loud Paula with
  Toccata or CD audio crackled.  Change both together (`same.sh`).
- Natty does not pass Paula's audio filter (guess).
- Known limit, not part of this task: the output takes the mix at 48 kHz without a filter. 44.1 kHz material has the small errors that Paula's has today.

## Size

yosys (`./size.sh`), the way `sim/eaga/size.sh` counts; Vivado will say something else:

| Block | LUTs | Flip-flops | Other |
|---|---|---|---|
| `natty` | 453 | 323 | 1 block RAM (2 halves), 2 DSP |
| `natty_mem` | 114 | 146 | |
| `natty_mix`, which replaces `AudioMix` | 97 | 33 | |
| `natty_paula` | 53 | 54 | |
| **together** | **717** | **556** | |

`NATTY_COH` adds 5 to 25 LUTs and 44 flip-flops here (`COH=1 ./size.sh`; yosys 0.52, which gives a few LUTs more or less for the same logic), one input each in `cpu_cache_new` and `ddr3_fastram`, and what `EXT_SOUND` adds in the core.
The interrupt by vector 20 adds 3 LUTs and 5 flip-flops: 2 and 4 in the core, 1 and 1 in its wrapper.
Not in this sum: Natty's registers on `honig_port`'s side, and the SDRAM controller's `rtg` port with its address multiplexer, which is optimised away without Natty.

## Tests

In `sim/natty`; Verilator 5, Icarus Verilog, yosys and GHDL. Each takes about a minute; `mutants` plants faults one by one, each of which must be found.

| Run | Checks |
|---|---|
| `./run.sh`, `./run.sh mutants` | (8 to 12: with the Copper's words, 64 clocks apart, while the CPU writes and starts channels) the unit alone, sample for sample against a model in C++ written from this page: a ring of buffers renewed at every request with memory that answers after 0, 30 and 2,000 clocks; late memory; once, length 1, restarts, short stops; 16 channels at 60 kHz; the registers; then random formats, periods, volumes, starts and stops on all 16; a block of 65,537 pairs, periods up to 65,535 |
| `./paula.sh`, `./paula.sh mutants` | channels 0-3 beside the real Paula and Agnus, wired as in `minimig.v`: the order in which `arne.audio` writes, one interrupt a buffer, Paula silent; once; all four with the CPU on the bus without a pause; the table above; a voice that Paula was playing goes over to Natty, the registers written before or after the stop; DMAEN, INTENA, chip ID, reset |
| `./port.sh`, `./port.sh mutants` | the memory: the real SDRAM controller and the vendor's SDRAM with chipset, CPU and OSD CPU busy, CD audio on the same port, the DDR3 through the real `eaga_fetch` beside a picture. Every word is right, no sample and no word of the CD is late; also with 8 MB of Chip RAM, the chipset in both banks and in half of its slots (see "Memory"). The two slots of the SDRAM controller never have the same bank |
| `./twin.sh`, `./twin.sh mutants` | the chipset's whole bus with Natty beside the same chipset without her, clock for clock |
| `./coh.sh`, `./coh.sh mutants` | `NATTY_COH` beside a model of the cache: no line read after an answer is old; a core that does not answer holds a reading for 4,095 clocks at most; a line that the CPU stores into without a pause |
| `./fence.sh`, `./fence.sh mutants` | the stores under way, with the real `ddr3_fastram`: all of them are with the controller before Natty reads, the card's memory included |
| `./post.sh` | the same with `DDR3_POST=1`: `minimig_virtual_top.v`'s `nt_gone`, beside stores without a pause, with the real `ap040_ram_seq` and `ddr3_fastram`: at most 91 clocks, none too early; two wrong ways must be found |
| `./same.sh` | `NATTY=0` leaves the netlists of `minimig.v` and `minimig_virtual_top.v` as they were, with the board's parameters too; every new input and switch is 0, every new output goes nowhere; `honig_port` and the mixer proven equal, the core's wrapper without the interrupt and `TG68K.vhd` as before |
| `./size.sh` | the size with yosys |
| `sim/kick/natty.sh`, `chip8m`, `teeth` | the whole machine: the CPU writes a sample into every memory it has and Natty plays it, down to the mixer; the same with 8 MB of Chip RAM; the interrupts of channels 4-15 by vector 20, beside Paula's and level 6, under masks and enables, in STOP, one entry a request |
| `sim/kick/natty.sh cop [fault]`, also with `COH=1` | the Copper writes the registers and starts the channels, in the whole machine; the CPU busy with the same registers; with `COH=1` samples written a moment before, no flush |
| `sim/kick/natty.sh wait`, `fill` | with `NATTY_COH`: how long the core's answers take; and the CPU refills 15 looping channels at 60 kHz, and one that goes from block to block over 29 MB, while they play and without a flush: each sample must be the new one |
| `sim/honig/port/run.sh` | the CPU's side: `honig_port` with and without Natty's registers |

## Missing beside a V4

- **`AUDxLC`** and the other old pointer registers have 32 bits on SAGA and reach all memory (official). Here Paula's voices stay in Chip RAM; `$DFF4nx` reaches everything.

Not tested: `NATTY_COH` in an image.

## Answered questions

| Question | Answer (2026-12-30) |
|---|---|
| Fast RAM and the cache | Natty asks the cache for each line that it reads (`NATTY_COH`); no marks, no rule for the CPU's stores |
| Interrupt of channels 4-15 | vector 20 (V4) at level 4 (a marked guess) |
| Chip ID 1 in POTGOR | yes, with `NATTY=1`, outside Paula. Risk: an old program that compares the whole word sees another value, as it would on a V4 |
| DDR3 samples need `EAGA=1` | accepted |
| `$80` = a Paula voice at 64 | accepted as a guess; one constant (the shift by 8). An owner of a V4 could tell by ear |
| CTRL `$04` = 16 bit stereo | accepted |
