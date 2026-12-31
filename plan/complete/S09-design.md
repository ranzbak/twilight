# S09 design: the Copper to $DFF4FF, 16 and 32 bit

2026-12-31, on paper.  A sketch outside the repository (`~/.cache/s09`) was measured with yosys and simulated; nothing in `rtl/` is changed.
The sketch covers the Copper (simulated: every row of section 1 but "bit 4 goes off", reset and OCS/ECS), and the write sides of the ports and of Natty (size only).
Source for Apollo: ApolloKnowledgeBase, `core/saga-registers/colour-ports.md` ("KB").  **open** = the KB does not say, the safe answer was taken.
1 colour clock = 32 clocks of clk_114.  The Copper gets every second colour clock: its words are at least 64 clocks apart, its MOVEs at least 128.

**I would build:** the Copper, the chunky and planar colour ports, and Natty behind them, together about **170 LUTs**. Not Honig: a write there cannot be made safe.

## 1. `agnus_copper.v`

New: input `aga`, parameter `EAGA`; outputs `far_we`, `far_a[10:1]`, `far_half` (the first word of a long). One flip-flop (`saga`); the third word's state takes the free code `3'b001`.

```verilog
saga  <= data_in[13:4] == 10'h001;                        // at a write of FMODE, AGA only; 0 at reset
third  = copper_state == FETCH3;    long = saga & ir2[15];
tgt    = {1'b0, ir2[14:1]} + third;                       // 15 bits: the carry out of $7FE counts
far    = (saga | third) & |tgt[15:9];
reg_address_out = enable & selreg & ~far ? tgt[8:1] : ... 8'hFF;      illegalreg = ~far & (as before);
far_we = dma_ack & selreg & far & ~|tgt[15:11];
FETCH3: selins = skip_flag; selreg = ~skip_flag; dma_req = 1; skip = skip_flag & ~dma_ack; next = dma_ack ? FETCH1 : FETCH3;
```

| Point | Answer |
|---|---|
| Bit 4 | counts only with **bits 13 to 5 zero**. On our chipset a *read* of `$DFF1FC` writes `$FFFF` into FMODE, and old software may fill it; neither means the Copper. A program that sets bit 4 and rubbish beside it gets the old Copper (as EAGA: a mode that is not listed is none) |
| 32-bit move | FETCH1, FETCH2 (high word), FETCH3 (low word, address + 2). Three Copper slots, 6 colour clocks; two 16-bit moves take 8. Apollo's slots: **open**; memory gives one word a slot, so not fewer |
| To `$000-$1FE` | a long is two words at two registers, `$80E0,hi,lo` sets a bitplane pointer. `$81FE`: the second word is at `$200`, off the chipset's bus |
| WAIT, SKIP | unchanged: bit 0 is looked at first, bit 15 of a WAIT stays the line |
| Skipped 32-bit move | all three words are fetched and dropped. **open**; the other way the third word would run as an instruction |
| Danger bit | as before for `$000-$07E`, by the first word. Above `$1FF` no check: **open**; bit 4 is the permission |
| Above `$4FF` | its words are taken, nothing is written, the Copper goes on. **open**. The same for every address no unit takes |
| Chipset's bus | shows `$1FE`, its rest value, for every address above `$1FF`. The adder's carry belongs in `far`, else `$87FE` writes `$DFF000` |
| Bit 4 goes off in the middle (CPU) | the move ends as it began: `far` asks for `third` too, else the low word for `$382` lands in COLOR01 |
| Reset, COPJMP, frame start in the middle | state RESET, as today. The low word never comes: a port, Natty's PTR and LEN write only with the low word, so nothing happens; a classic pair keeps its new high half, as with two moves today. `$8088` jumps to list 1; its second word is not written |
| Limit | a 32-bit move to COPINS (`$08C`) overwrites its own address, so its low word goes anywhere. No use known |

## 2. The way to the units, and who waits

`agnus.v` and `minimig.v` pass the outputs on. `eaga_tap.v` keeps its path for `$1C0-$1FC` as it is and gets a second one: `hi` (16 bits, any high word) and, with the low word, `d` and a toggle each for the palette and Natty; both stand until the next move, 128 clocks at least.

**Nothing can be lost if each unit takes a word in less than 64 clocks, whatever the CPU does:**

| Unit | The Copper's word waits for | At most | |
|---|---|---:|---|
| EAGA `$1C0-$1FC` | the CPU's word, one clock (`eaga_prog`, as today) | 2 | proven |
| Planar port | nothing: it is written in the Copper's own bus slot, in which nobody else can write to Denise | 0 | proven |
| Chunky port | the CPU's low word on Akiko's bus. Between two of them the request is low for a clock | about 5 | proven |
| Natty | the engine at that channel (16), a line from memory (8 + 1), a CPU word (1); in the worst order twice | 36 | proven, with the change below |
| **Honig** | the job that runs, then the CPU's waiting one: one row of 2,047 pixels is 2,047 clocks, 16 MOVEs | **no limit** | **not provable** |

- **Natty.** Today a write waits up to two passes (512 clocks) behind any DMA start, in one register; that would lose Copper words, and a FIFO of any length can be filled by a list that starts channels. So the Copper gets a way of its own into the RAM (`natty.v`, port A: Copper, CPU, memory) that does not wait for DMA starts.
  **Limit:** PTR or LEN written by the Copper less than 16 colour clocks after the start of the same channel may already count for that start. The CPU's order stays. The CPU goes first in the one clock both could share (`$296-$29C`); the Copper's turn is one clock.
- **Honig is left out.** A job is many writes into one set of registers. Even with a FIFO the Copper would write into the middle of the CPU's job. The Copper's words to `$DFF250-$28F` are dropped, and `doc/honig.md` says so. No program is known that does it.
- Both writing the same colour or register: the later one stays. Each writer has its own high half, so two halves never mix.

## 3. The colour ports

| Port | After S05 | S09 |
|---|---|---|
| `$388` chunky | CPU, into the RTG palette (`akiko.vhd`) | the Copper too |
| `$380` planar | nothing; a CPU write arrives as COLOR00/01 | Denise's 256 entries, all 24 bits at once, whatever bank, LOCT and RDRAM say; by the Copper and by the CPU. The table exists twice (`denise_colortable`, `denise_hamgenerator`): one multiplexer in `denise.v` for both |
| `$384` sprite | nothing | nothing. On AGA the sprites use the planar table through BPLCON4; whether Apollo's have one of their own is **open**. Half a block RAM and a new colour path in Denise: X01 |
| `$38C`, `$37C` PIP | nothing, no PIP | nothing (X01) |

The CPU's `$DFF380/382` needs no way of its own: Agnus shows `$1FE` instead of the mirror and the word is taken off the bus, with the same timing. As `$388` today it works **without bit 4** (the KB asks for the bit only for Copper lists). That is the one place where bit 4 off is not as before: a program that writes COLOR00 through this mirror. None is known; question 2.
Not for the Copper: the pointers' addresses (`$390-$3AC`, `$3A2-$3A6`, `$800-$83F`), dropped.

## 4. The CPU's cache (H01, A03, T089)

- `$1EC`, `$1E6`, `$1F4`: nothing new. A 32-bit move arrives as the two words of today, `eaga_all` rises, the core does the rest; H01's limit (the Copper's first flip after one by the CPU) stays.
- Colour ports: no memory is named, nothing to tell.
- **Natty: nothing to tell either.** With `NATTY_COH` Natty asks for the 64 bytes it is about to read, by address, whoever wrote PTR. T089 changes only how fast the core answers. Without `NATTY_COH`: flush first, as for the CPU. The CPU's Natty writes wait until its stores are in memory, the Copper's do not; with `NATTY_COH` the question covers that.
- cc-a03 changes `natty.v` and `natty_mem.v` (`hurry`): the Natty part comes after it.

## 5. Size

yosys, sketch against today's file, LCs without wide multiplexers; S05's figures came the same way. Vivado: 0.75 to 1.3 times.

| Part | LUTs | Flip-flops |
|---|---:|---:|
| Copper (whole Agnus 1,073 to 1,103; the module alone comes out smaller, that is noise) | 30 | 1-2 |
| Tap (2 to 9) | 7 | 17 |
| Chunky port, `akiko` (77 to 99) | 22 | 1 |
| Planar port, Copper only | 32 | 0 |
| Planar port, CPU too | 22 | 16 |
| **Step 1** | **113** | **35** |
| **Step 2: Natty** (355 to 401) and its address in the tap | **about 55** | **7** |
| Both | **about 170** (130 to 220) | 42 |

No block RAM, no DSP. About 45 to 60 slices, 0.3 to 0.4 %, of the 3.0 % that the trial image with H01 has left. Timing: Agnus and Denise get up to two LUTs and a carry in clk_28 (35 ns). In clk_114 one multiplexer before the palette's and Natty's write ports; if +0.047 ns goes there, `cc` and `x_go` become registers (2 flip-flops, a clock each, within the 64).

| Smaller | LUTs | Loses |
|---|---:|---|
| Step 1 alone | 113 | sound out of a Copper list |
| Step 1 without the CPU's `$380` | 91 | Apollo programs that set bitplane colours by the port from the CPU |
| Copper and chunky port | 59 | colour bars behind bitplanes in 24 bits; the classic registers still do them, in more moves |

**Choice: both steps, as two commits**, 2 dropped first if the image does not fit.

## 6. Tests

**Unchanged, `EAGA=1`:**
- `sim/agnus_ab` usual run: **passes with the sketch of the Copper** (47.2 million clocks, 2,413 of 2,413 points). It never sets bit 4. All 17 planted faults in the Copper still find their place in the new file; run all three lists.
- `sim/agnus_uae`, all programs of G01 and G03; `sim/denise_uae` (the colour tables); `sim/eaga/regs.sh all`, `same`, `mutants`; `sim/natty` `run.sh`, `paula.sh`, `same.sh`; `sim/kick` with EAGA 0 and 1.
- With `EAGA=0` every changed module proven equal to the old one, as `regs.sh same` does.

**`agnus_ab` needs two lines:** today its MOVEs have no junk in bits 15 to 9 and its FMODE never bit 4. Add junk to every MOVE, and FMODE values with bit 4 *and* one of bits 13 to 5; the reference stays right for both.

**New: a Copper bench with bit 4 on** (random lists against a model of section 1, on the whole Agnus beside bitplanes, sprites and blitter), and `sim/kick` with one register in each of `$0xx` to `$4xx`, 16 and 32 bits. One planted fault for each rule:

| Case | Planted fault |
|---|---|
| FMODE `$FFFF`, then a list with junk | bit 4 alone switches on |
| OCS and ECS: FMODE `$0010` does nothing | `aga` left out |
| `$8380` by both words; the bus shows `$1FE` | `far` left out of `reg_address_out`; high and low swapped; + 2 missing |
| `$81FE`, `$87FE`, `$83AA` | the carry left out |
| Skipped long, with an odd and an even second word, then a WAIT | third word not skipped; `skip_flag` lost, so the low word is written |
| Low registers with the danger bit off, `$0400` beside them | `far` left out of `illegalreg` |
| `$0500`, `$1180` | bits 14 to 11 ignored |
| CPU clears bit 4 between the two words | `third` left out of `far` |
| Frame start, COPJMP, reset in each clock of a long | state kept; a port writes with the high word |
| Longs beside 8 bitplanes and a BLTPRI blit | FETCH3 does not wait for its slot |
| CPU and Copper write `$388`, `$380`, Natty without a pause, each word counted | the Copper's wait left out; one high half for both |
| Natty: a Copper word in each clock of a pass, behind DMA starts | the wait for DMA starts put back (must lose words) |
| `$DFF250` by the Copper while a job is built | passed to Honig |
| Planar port with LOCT, bank 7, RDRAM; HAM | only one of the two tables written |

**Who sets FMODE bit 4 without meaning it: nobody found.**
- 957 programs, nearly all of vAmigaTS, as they ran in UAE (the DMA records of G01, G03, G04), every write of the Copper and the value left by the CPU: 0 to 4, `$C`, `$4000`, `$8000`, `$8004`, `$800C`. 17 of them have MOVEs with junk above bit 8 (`copskip1`, `skipmask1` ...): good for "off".
- Our demos and `amiga_sw`, sources and 63 built programs: `$1FC` with 0 to 3, or copied from the system's list. A search of 1,015 demo, game and Workbench files as they lie on the disk: 0 and 2; the 23 other hits are font tables. **Packed programs hide their lists from such a search.**
- `$FFFF` comes from reading `$DFF1FC` (or a mirror) on our chipset; the rule in section 1 covers it.

Board: `EagaTest` gets colour bars out of the Copper, 24 bits, over a chunky and over a planar picture, one of them with skipped longs.

## Questions for Paul

1. Honig not reachable by the Copper: agreed? (My advice: yes. The alternative is a limit "only while the CPU leaves Honig alone and no job runs", for perhaps 60 LUTs (a guess), with lost writes when it is broken.)
2. The CPU's `$DFF380` without FMODE bit 4, as `$DFF388` today? (My advice: yes; the other way costs one LUT and Apollo programs that do not set the bit show wrong colours.)
3. Does he know someone with a V4 for the **open** points? A Copper list of ten lines answers the skipped long, the danger bit and the sprite port. None of them holds the work up.
