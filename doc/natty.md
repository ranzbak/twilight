# Natty audio: the design

Natty is this core's own unit for 16 channels of 8 and 16 bit sound, written from scratch. It tries to be compatible with Arne, the sound unit of the Apollo team's Vampire V4: the same
registers at the same addresses, so that their `arne.audio` driver and programs for it run unmodified. It is a reimplementation from public documents and from programs that run on
a V4, not their hardware, and this is not a project of the Apollo team. It has no registers or bits of its own. What we had to guess is marked **guess**.

State: design, nothing built. Switch `NATTY`, default 0. Sources: `rtl/natty`, bench: `sim/natty`.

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
| +C W | PER | colour clocks per sample, as Paula (3,546,895 Hz PAL; 80 = 44.1 kHz). Documented minimum 65, about 60 kHz; vcmi uses 59. Below 32 counts as 32 | official; 32: guess |
| +E W | - | ignored | official: not used |

| Address | Name | Bits | From |
|---|---|---|---|
| `$DFF202` R, `$DFF296` W | DMACON2 | 11-0: DMA of channels 15-4. Write with bit 15 = set or clear, as DMACON | official |
| `$DFF21C` R, `$DFF29A` W | INTENA2 | 11-0: interrupt enable of channels 15-4 | official |
| `$DFF21E` R, `$DFF29C` W | INTREQ2 | 11-0: interrupt request of channels 15-4 | official |
| | | 13 in all three: Ethernet. Ours belongs to the network card, so here it reads 0. 14 and 12: read 0 | official; that we leave 13 out: ours |
| `$DFF016` R | POTGOR | 7-1: chip ID, 0 = Paula, 1 = Arne | official. Question 3 |
| `$DFF096`, `09A`, `09C` | DMACON, INTENA, INTREQ | channels 0-3, the same bits as Paula's voices | official, driver |

**CTRL, a contradiction.** The register page and every program we read that names the bits use the table above. The coding guidelines write `$04` for "16 bit stereo". There is no 8 bit stereo
format, so **bit 2 alone means 16 bit stereo** here (guess), and both work. The guidelines' `$01` for "8 bit once" cannot be saved: `$01` is 16 bit mono, looping. Apollo has the same question open.

## What a channel does

1. **Start**: DMA off to on. The channel takes PTR and LEN, sets its request bit when the first sample goes out, and plays. Setting a bit that is already set does nothing (`arne.audio` does that at every buffer).
2. **Next block**: PTR and LEN may be written at any time; they are taken when the **last sample** of the block starts, so that the next block's first samples are here in time. The request bit is set when the
   new block's first sample goes out. The request at the start of every block, with INTENA2 off too, is **V4** (ApolloRadio, rtsigh, ArneSonda); the moment within the last sample is a guess, and Paula's way.
3. **Once** (CTRL bit 1): at the end the channel clears its own DMA bit (official, V4), sets the request bit (guess) and gives 0.
4. **Stop**: DMA off silences at once (guess). A new start begins with the new block. (vcmi found that a V4 goes on with the old block when it is restarted within about 4 samples; not copied.)
5. VOL applies at once (V4); PER and CTRL from the next sample and the next block (guess).
6. Channels 4-15 do not look at DMAEN, bit 9 of DMACON (guess; programs set it, so it makes no difference to them). Channels 0-3 do.
7. A sample that comes too late from memory: the last one is held, and the stream goes on where it was. Nothing is skipped (guess).

Sound of one channel, 8 bit samples times 256: `out = (sample * volume) >> 8` for each side; mono goes to both.

## The unit

One clock domain (`clk_114`), one unit that does the channels one after another.

- **A pass is 256 clocks = 8 colour clocks**, 16 clocks per channel: read the state, step to the next sample if it is due, multiply and add for left and right. At the end the two sums go out.
  The moment of a sample is thus rounded to 2.2 us. The DAC takes one every 20.8 us.
- **Period without 16 counters**: each channel holds the time of its next sample, `next = next + PER`, compared with one running colour clock counter. No drift.
- **State in one block RAM**, 16 words of 32 bits per channel: 4 for the registers as written, 4 for the running state, 8 for two lines of 16 bytes of samples.
- **Memory**: one read of 16 bytes at a time. 16 stereo channels at 60 kHz need 3.8 MB/s, one line per 4.2 us; a line lasts a channel 66 us or more.
- A CPU write to PTR or LEN waits (2.2 us at most) while a start of that channel has not taken them yet: a program may set DMA and write the next block at once (mpega_Rudi does).

## Memory

The Agnus and its DMA slots are not used.

| Samples in | Read through | CPU cache |
|---|---|---|
| Chip RAM, slow RAM (SDRAM, first 8 MB) | the SDRAM's sound port that CD audio uses today, shared; no change in the SDRAM controller | not cached: right as it is |
| Fast RAM in DDR3, and the graphics card's memory | the second reader that `rtl/eaga/eaga_fetch.v` already has (`aux_*`, today tied off). Needs `EAGA=1`: question 4 | card: written through, right. Fast RAM: see below |
| Fast RAM in SDRAM | the SDRAM's `rtg` port, free since the card moved to DDR3 | as DDR3 |
| ROM, nothing there | not read, sounds as 0 | |

`arne.audio` asks for its buffers in Chip RAM, so AHI needs only the first row.

### Fast RAM and the copyback cache

On a V4 the data cache writes through, so its programs do not flush: ApolloLib, rtsigh, vcmi and ScummVM fill buffers and play them. vcmi even refills a buffer that plays, without a register write.
On our core such data can stay in the cache. Three ways:

| Way | Right for | Cost |
|---|---|---|
| **A. Natty asks the data cache first** (proposal): before the first read in each 64 bytes, "is this line changed? then write it out", then read | every case | the core, +40 to 80 LUTs. The CPU loses about 0.15 % for one stereo channel, at most about 3 % for 16 (estimate) |
| B. As Honig (T083) and EAGA (S04): a store to a register pushes all changed lines, and all stores write through while a channel plays | most cases; not a channel 0-3 that is started again through DMACON alone, long after its data | almost none, but **every store of the CPU is slow while any sound plays** (Honig measured 7.4 instead of 0.8 clocks per pixel) |
| C. A push at register writes only | not for vcmi, nor for a looping buffer | almost none |

B fits a drawing engine that runs for a moment. Music plays all the time, so for sound it would switch copyback off for good. A uses what the cache has already: instruction fetch asks it the same question
(`if_v`, `if_ln`, `if_ok` in `ap68080_dcache.sv`). The wait must have an end when the CPU stores without a pause; the core's bench has to show it.
Limit of A: data written less than 64 bytes ahead of the play position can be too late.

## Channels 0-3 and Paula

They are Paula's voices with a second set of registers. Paula's and Agnus's sources do not change. Per channel, Natty remembers which set was written last: `$DFF4nx` or `$DFF0A0-0DF`.

- **Classic registers last**: Natty does nothing; Paula plays with the Agnus's DMA, as before. This is the state after reset.
- **`$DFF4nx` last, when DMACON starts the channel**: Natty plays it. A filter in front of Paula's register inputs hides that DMACON set bit from Paula, which would else play from `AUDxLC` and
  raise its own requests. The Agnus sees the write, so DMACONR reads right.
- **Interrupt**: the one Paula has for that voice, INTREQ bits 7-10, level 4 (driver, official). Natty sets it with a write to INTREQ on Paula's inputs in a clock when the chip bus is idle.
- **Once**: at the end DMACONR shows the bit as 0 through a mask on the read; the Agnus's own bit stays until the next DMACON write. Without a request from Paula it moves nothing.
- Not done: a voice that plays through the classic registers and is taken over without a stop. The official page says not to use both sets at once.

## Interrupts of channels 4-15

The official page says only "IRQ $50". What we found:

| Source | Says |
|---|---|
| The Arniex 0.7 (**V4**, core 12556, tested) | puts its handler in **vector 20, `VBR + $50`**; the handler reads INTREQ2, clears its bit, ends with RTE |
| Knowledge base, note of a driver author (core 12841; pull request 195 there removes the page as unconfirmed) | "the vector offset is `$50`" |
| RiVA, for a V4 core before May 2022 and another register layout | handler at `VBR + $50` |
| flype's table of 2020 | level 4, the autovector `$70`, shared with Paula. Older than all of these |
| The other V4 programs | poll INTREQ2 or DMACON2; ApolloKnowledgeBase asks its developer the same question |

So: **vector 20** (V4), at **level 4** (guess, as Paula's sound; nobody says a level). The line is on while `INTREQ2 & INTENA2` is not 0 and Paula's master enable (INTENA bit 14) is on (guess: then `Disable()`
of the system holds it off, which is the safe side). If Paula asks at level 4 or above, Paula's comes first.

Our core knows only autovectors. It needs one more input beside `ipl_n`, "this level 4 is vector 20", and a choice where the vector is made (`ap68080_commit.sv` line 387): about 5 LUTs, a task for the core.
**The plain level 4 autovector must not be the stand-in**: the system's level 4 code looks only at Paula's INTREQ, finds nothing, returns, and is called again for ever. Until the core has the input,
the line stays unconnected; the registers work, and all programs that poll run.

## Mixing

- Natty's sums are 20 bits wide, so 16 loud channels do not overflow inside.
- The last adder in `minimig_virtual_top.v` (Paula + Toccata, then CD audio) gets a third input: the sum is made wide and clipped once, at 16 bits. Louder than 16 bits clips, as Paula + Toccata does today.
- With Natty silent this gives the same output in the same clock as today. That will be proven, not only simulated; so will `NATTY=0`.
- Natty does not pass Paula's audio filter (guess).
- Known limit, not part of this task: the output takes the mix at 48 kHz without a filter. 44.1 kHz material has the small errors that Paula's has today.

## Size

Estimates on paper, nothing synthesised. Budget: 500 to 1,000 LUTs, 1 to 2 block RAMs. Image of 2026-12-30: 96.4 % of the slices, 120 of 135 block RAMs, 126 of 240 DSPs.

| Part | LUTs |
|---|---|
| CPU port: decode, wait, read back (in `honig_port`) | 35 |
| DMACON2, INTENA2, INTREQ2 | 60 |
| Channels 0-3: which set, DMA copy | 40 |
| State RAM: write side | 50 |
| One adder for address, length and time; compare | 70 |
| Sample line, choice of the sample | 65 |
| Multiply and add, left and right | 0 (2 DSP) |
| Sequencer | 50 |
| Amiga address to DDR3 and SDRAM address | 65 |
| Three memory clients | 45 |
| In front of Paula: filter, INTREQ, DMACONR mask | 40 |
| Interrupt line | 10 |
| Third input of the mixer | 60 |
| **Natty** | **590; expect 550 to 800** |
| Flip-flops, block RAM, DSP | 350 to 450, 1, 2 |
| In the core: way A of the cache, vector 20 | +45 to 85 |

## Tests

`sim/natty`: a model in C, written from this page and not from the RTL, gives the expected stream sample for sample. Each check gets a planted fault that it must catch.

1. **First**: one looping stereo channel whose PTR and LEN are written anew at every request (the way of ApolloRadio, rtsigh and The Arniex), with memory that answers after 0, 30 and 2,000 clocks. It tests in one go the
   three things that everything else stands on: when a block is taken, when the request comes, that late memory loses nothing.
2. Channel 0 in the order `arne.audio` writes, with the real Paula and Agnus: INTREQ bit 7 once per buffer, Paula silent; then the voice back to a classic player.
3. All 16 channels, random formats, periods, volumes, lengths, starts and stops.
4. Once, length 1, short loops, DMA on followed by a new PTR at once.
5. Samples in each kind of memory; data still in the cache (with the core).
6. `NATTY=0` and "Natty silent": the output equals today's.
7. Later: `arne.audio` itself with a small caller.

## Questions

| | Question | Proposal |
|---|---|---|
| 1 | Cache: way A needs a task in the core | A. Build and test Natty in Chip RAM first; it does not wait for the core |
| 2 | Interrupt of channels 4-15 | vector 20 at level 4 as above, with the small input in the core; unconnected until then |
| 3 | POTGOR chip ID 1? SandCastle's player refuses to use Arne without it. Risk: an old program that compares the whole word sees another value, as it would on a V4 | yes, only with `NATTY=1`, in the read path outside Paula |
| 4 | DDR3 samples need `EAGA=1` for the second reader | accept; `NATTY=1` with `EAGA=0` plays from SDRAM only |
| 5 | Loudness: is `$80` a Paula voice at 64, or twice that? | as Paula at 64; one line to change. An owner of a V4 could tell by ear |
| 6 | CTRL `$04` | as 16 bit stereo |
