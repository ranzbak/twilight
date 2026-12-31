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

## The unit

One clock domain (`clk_114`), one unit that does the channels one after another.

- **A pass is 256 clocks = 8 colour clocks**, 16 clocks per channel: read the state, step to the next sample if it is due, multiply and add for left and right. At the end the two sums go out.
  The moment of a sample is thus rounded to 2.2 us. The DAC takes one every 20.8 us.
- **Period without 16 counters**: each channel holds the time of its next sample, `next = next + PER`, compared with one running colour clock counter. No drift.
- **State in one block RAM**, 32 words of 32 bits per channel: 4 for the registers as written, 4 for the running state, 8 for two lines of 16 bytes of samples, one that says which reading each line holds.
- **Memory**: one read of 16 bytes at a time. 16 stereo channels at 60 kHz need 3.8 MB/s, one line per 4.2 us; a line lasts a channel 66 us or more. A channel without the line it plays from goes before
  one that only reads ahead. Limit: when all 16 loop in the same moment at 60 kHz, and memory needs more than about 100 clocks a line, a sample may be one pass (2.2 us) late.
- A CPU write to PTR or LEN waits (4.5 us at most) while a start of that channel has not taken them yet: a program may set DMA and write the next block at once (mpega_Rudi does).

## Memory

The Agnus and its DMA slots are not used.

| Samples in | Read through | CPU cache |
|---|---|---|
| Chip RAM, slow RAM, Kickstart (SDRAM, first 8 MB) | the SDRAM's sound port that CD audio uses, shared, turn by turn. With 8 MB of Chip RAM (`plan/complete/chip8m.md`) everything below `$01000000` | not kept back: right as it is |
| Fast RAM in SDRAM: Zorro II (not there with 8 MB of Chip RAM), the 16 MB Zorro III board | the SDRAM controller's `rtg` port, free since the graphics card moved to the DDR3 | flush first, see below |
| Fast RAM in DDR3 | the second reader of `rtl/eaga/eaga_fetch.v` (`aux_*`). Needs `EAGA=1`; with `EAGA=0` it sounds as 0 | flush first, see below |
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
On our core such data can stay in the cache, and Natty then plays what was there before. **Until Natty asks the core (below): samples in Fast RAM must be flushed first (`CacheClearU`, `CachePreDMA`); Chip RAM is right.**

**H01 has built the core's side, nothing is marked** (`NATTY_COH`, the core's `EXT_SOUND`; ports `snd_req`, `snd_ln`, `snd_ok` of `TG68K.vhd`, tied off in `minimig_virtual_top.v`): the unit holds `snd_req` with the address of the 64 bytes until `snd_ok`; the core has then
written that line back if it was changed, 2 clocks, or about 15 and the writes. Still to do in `natty_mem`: ask before every read of Fast RAM, and send the read to the DDR3 behind the posted writes (`ddr3_wr_idle`, as Honig's jobs). Other stores pay nothing. What was asked for:

**What Natty needs from H01** (AP68080 T086, "write through only the blocks a unit uses"), as its second user beside Honig and the screen:

- `nt_blk_valid`, `nt_blk[31:6]` in `minimig_virtual_top.v` say "Natty reads this 64-byte block" while a line of it is being read. Nothing is connected to them yet.
- The block has to be marked, and pushed if it is already changed in the cache, **before** the read: Natty must then wait for a "ready" that does not exist yet. A mark that comes with the read is too late for the first round.
- There is time for it: the first line of a block is read a pass (256 clocks) after its start at the earliest. And the CPU names the block itself, with PTR and LEN through `honig_port`, before it starts it: these
  could mark, as Honig's `tex` and `dst` do in H01's plan. (Copper writes do not reach Natty.) Which of the two is better is H01's choice; a block may be long (LEN has 32 bits), Natty reads it line by line.
- From then on stores to marked blocks write through. All other stores stay as fast as they are: music plays all the time, so a rule for every store while a sound plays (as with Honig today, 7.4 instead of 0.8
  clocks per pixel) is not good enough.
- A mark may be dropped when Natty has not read the block for a while, not before the channel has stopped: a looping buffer is refilled behind the play position.
- Limit that stays: data written less than 64 bytes ahead of the play position can be too late.

## Channels 0-3 and Paula

They are Paula's voices with a second set of registers. Paula's and Agnus's sources do not change. Per channel, Natty remembers which set was written last: `$DFF4nx` or `$DFF0A0-0DF`.

- **Classic registers last**: Natty does nothing; Paula plays with the Agnus's DMA, as before. This is the state after reset.
- **`$DFF4nx` last, when DMACON starts the channel**: Natty plays it. A filter in front of Paula's register inputs hides that DMACON set bit from Paula, which would else play from `AUDxLC` and
  raise its own requests. The Agnus sees the write, so DMACONR reads right.
- **Interrupt**: the one Paula has for that voice, INTREQ bits 7-10, level 4 (driver, official). Natty sets it with a write to INTREQ on Paula's inputs in a clock when the chip bus is idle.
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
- **Found on the way, not changed**: that old adder (`rtl/audio/AudioMix.vhd`, there twice) does not clip. When its sum does not fit in 16 bits it gives 0 or -1, so loud Paula with loud Toccata or CD audio crackles.
  `natty_mix.v` copies this to stay equal; when the old one is mended, mend both (`same.sh` fails until then).
- Natty does not pass Paula's audio filter (guess).
- Known limit, not part of this task: the output takes the mix at 48 kHz without a filter. 44.1 kHz material has the small errors that Paula's has today.

## Size

yosys (`./size.sh`), the way `sim/eaga/size.sh` counts; Vivado will say something else:

| Block | LUTs | Flip-flops | Other |
|---|---|---|---|
| `natty` | 422 | 311 | 1 block RAM (2 halves), 2 DSP |
| `natty_mem` | 117 | 146 | |
| `natty_mix`, which replaces `AudioMix` | 97 | 33 | |
| `natty_paula` | 52 | 54 | |
| **together** | **688** | **544** | |

The interrupt by vector 20 adds 3 LUTs and 5 flip-flops: 2 and 4 in the core, 1 and 1 in its wrapper.
Not in this sum: Natty's registers on `honig_port`'s side, and the SDRAM controller's `rtg` port with its address multiplexer, which is optimised away without Natty.

## Tests

In `sim/natty`; Verilator 5, Icarus Verilog, yosys and GHDL. Each takes about a minute; `mutants` plants faults one by one, each of which must be found.

| Run | Checks |
|---|---|
| `./run.sh`, `./run.sh mutants` | the unit alone, sample for sample against a model in C++ written from this page: a ring of buffers renewed at every request with memory that answers after 0, 30 and 2,000 clocks; late memory; once, length 1, restarts, short stops; 16 channels at 60 kHz; the registers; then random formats, periods, volumes, starts and stops on all 16; a block of 65,537 pairs, periods up to 65,535 |
| `./paula.sh`, `./paula.sh mutants` | channels 0-3 beside the real Paula and Agnus, wired as in `minimig.v`: the order in which `arne.audio` writes, one interrupt a buffer, Paula silent; once; all four with the CPU on the bus without a pause; the table above; a voice that Paula was playing goes over to Natty, the registers written before or after the stop; DMAEN, INTENA, chip ID, reset |
| `./port.sh`, `./port.sh mutants` | the memory: the real SDRAM controller and the vendor's SDRAM with chipset, CPU and OSD CPU busy, CD audio on the same port, the DDR3 through the real `eaga_fetch` beside a picture. Every word is right, no sample and no word of the CD is late; also with 8 MB of Chip RAM, the chipset in both banks and in half of its slots (see "Memory"). The two slots of the SDRAM controller never have the same bank |
| `./same.sh` | `NATTY=0` leaves the netlists of `minimig.v` and `minimig_virtual_top.v` as they were, with the board's parameters too; every new input and switch is 0, every new output goes nowhere; `honig_port` and the mixer proven equal, the core's wrapper without the interrupt and `TG68K.vhd` as before |
| `./size.sh` | the size with yosys |
| `sim/kick/natty.sh`, `chip8m`, `teeth` | the whole machine: the CPU writes a sample into every memory it has and Natty plays it, down to the mixer; the same with 8 MB of Chip RAM; the interrupts of channels 4-15 by vector 20, beside Paula's and level 6, under masks and enables, in STOP, one entry a request |
| `sim/honig/port/run.sh` | the CPU's side: `honig_port` with and without Natty's registers |

## Missing beside a V4

- **The Copper** writes every SAGA register up to `$DFF4FF` there when FMODE bit 4 is set, also as longs (official). Here only the CPU reaches Natty.
- **`AUDxLC`** and the other old pointer registers have 32 bits on SAGA and reach all memory (official). Here Paula's voices stay in Chip RAM; `$DFF4nx` reaches everything.

Not tested: `arne.audio` itself with a small caller; data still in the cache, with the core; an image; a board.

## Answered questions

| Question | Answer (2026-12-30) |
|---|---|
| Fast RAM and the cache | not a reader of its own in the cache, but H01's marks; until then "flush first" |
| Interrupt of channels 4-15 | vector 20 (V4) at level 4 (a marked guess) |
| Chip ID 1 in POTGOR | yes, with `NATTY=1`, outside Paula. Risk: an old program that compares the whole word sees another value, as it would on a V4 |
| DDR3 samples need `EAGA=1` | accepted |
| `$80` = a Paula voice at 64 | accepted as a guess; one constant (the shift by 8). An owner of a V4 could tell by ear |
| CTRL `$04` = 16 bit stereo | accepted |
