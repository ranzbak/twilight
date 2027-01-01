# S09 design: the Copper to $DFF4FF, 16 and 32 bit

2026-12-31, on paper.  A sketch outside the repository (`~/.cache/s09`) was measured with yosys and simulated; nothing in `rtl/` is changed.
The sketch covers the Copper (simulated: every row of section 1 but "bit 4 goes off", reset and OCS/ECS), Honig's side (simulated in the whole unit), and the write sides of the ports, the pointers and Natty (size only).
Source for Apollo: ApolloKnowledgeBase, `core/saga-registers/colour-ports.md` ("KB").  What it says is done (Paul); **open** = it does not say, the safe answer was taken.
1 colour clock = 32 clocks of clk_114.  The Copper gets every second colour clock: its words are at least 64 clocks apart, its MOVEs at least 128.

**Four steps, each a commit:** 1 the Copper and the colour ports, 2 Natty, 3 Honig (Paul: the programmer may take that risk, as with the blitter), 4 the pointers. Together about **250 LUTs**; they go from the back if space runs out.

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
| Reset, COPJMP, frame start in the middle | state RESET, as today. The low word never comes: a port, Natty's PTR and LEN write only with the low word, so nothing happens; a classic pair keeps its new high half, as with two moves today. `$8088` jumps to list 1; its second word is still written, to `$08A` (COPJMP2), one slot more: list 1 is taken all the same |
| Limit | a 32-bit move to COPINS (`$08C`) overwrites its own address, so its low word goes anywhere; the same if the CPU writes COPINS in the middle of such a move. No use known |

## 2. The way to the units, and who waits

`agnus.v` and `minimig.v` pass the outputs on. `eaga_tap.v` keeps its path for `$1C0-$1FC` as it is and gets a second one: `hi` (16 bits, any high word) and, with the low word, `d` and a toggle each for the palette and Natty; both stand until the next move, 128 clocks at least.

**At all units but Honig nothing can be lost: each takes a word in less than 64 clocks, whatever the CPU does:**

| Unit | The Copper's word waits for | At most | |
|---|---|---:|---|
| EAGA `$1C0-$1FC` | the CPU's word, one clock (`eaga_prog`, as today) | 2 | proven |
| Planar port | nothing: it is written in the Copper's own bus slot, in which nobody else can write to Denise | 0 | proven |
| Chunky port | the CPU's low word on Akiko's bus. Between two of them the request is low for a clock | about 5 | proven |
| Natty | the engine at that channel (16), a line from memory (8 + 1), a CPU word (1); in the worst order twice | 36 | proven, with the change below |
| Pointers (step 4) | the CPU's word for a pointer, one clock each | 2 | simulated as built |

- **Natty.** The CPU's write waits behind a DMA start (until 2026-12-31 up to two passes behind any, now up to one behind its own channel's), in one register; that would lose Copper words, and a FIFO of any length can be filled by a list that starts channels. So the Copper gets a way of its own into the RAM (`natty.v`, port A: Copper, CPU, memory) that does not wait for DMA starts.
  **Limit:** PTR or LEN written by the Copper less than 16 colour clocks after the start of the same channel may already count for that start. The CPU's order stays. The CPU goes first in the one clock both could share (`$296-$29C`); the Copper's turn is one clock.
- Both writing the same colour or register: the later one stays. Each writer has its own high half, so two halves never mix.

### Honig (step 3)

The Copper's words to `$DFF250-$28F` go to `honig_regs` as single words (a 32-bit move is two; so `$8264` also clears bit 1 of `$264`), by a multiplexer in front of the register that holds one write. No FIFO.
- Taken in the first clock in which the CPU writes nothing, no write is held and no job waits: `x_we = x_due & ~x_new & ~reg_we & ~reg_busy`. While one job runs a second can be written completely.
- **While a job waits, the word stands. The Copper's next word to any unit replaces it: it is lost.** Never one of the CPU's words, never in a wrong register.
- In the same clock the CPU goes first. Both writers' register halves and jobs mix in the order they come; a waiting job's registers stay frozen, as today.

**No hang, whatever is written:**

| Who | Why |
|---|---|
| Copper, chipset | nothing comes back from Honig to Agnus; the slots are those of any other address |
| Honig | sees words that a CPU could send too. A job counts pixels (2,047 at most); every memory request is answered, also outside the DDR3 |
| CPU's write | sees `reg_busy` low in the same clock as the Copper and may write one clock later. So it gets a turn at every job that is taken and waits for one job at most, as today, even if the Copper fills every gap |
| CPU's read | `reg_q` keeps the CPU's own address |
| Memory arbiter | same requests and priority; it does not know who wrote |

Not hardware's to stop: a wrong target address **overwrites whatever program lies there**, as with the blitter; and a program that polls `$DFF264` without an end waits as long as lists keep Honig busy.

**Simulated** (whole unit, real DDR3 controller): CPU and Copper write rubbish without a rule, then random jobs with every register fresh, compared byte by byte. 13 runs, up to 37,000 Copper words each: no hang, no wrong pixel, every word taken reached the registers once; the CPU's longest wait was 46,500 clocks (0.4 ms), one long job.

## 3. The colour ports

| Port | After S05 | S09 |
|---|---|---|
| `$388` chunky | CPU, into the RTG palette (`akiko.vhd`) | the Copper too |
| `$380` planar | nothing; a CPU write arrives as COLOR00/01 | Denise's 256 entries, all 24 bits at once, whatever bank, LOCT and RDRAM say; by the Copper and by the CPU. The table exists twice (`denise_colortable`, `denise_hamgenerator`): one multiplexer for both |
| `$384` sprite | nothing | nothing. On AGA the sprites use the planar table through BPLCON4; whether Apollo's have one of their own is **open**. Half a block RAM and a new colour path in Denise: X01 |
| `$38C`, `$37C` PIP | nothing, no PIP | nothing (X01) |

**Decided (Paul: follow Apollo's card): the CPU's `$DFF380/382` works without FMODE bit 4**, as the KB describes it and as `$388` does today. It needs no way of its own: Agnus shows `$1FE` instead of the mirror and the word is taken off the bus, with the same timing. This is the one place where bit 4 off is not as before.
For the compatibility notes (`eaga.md` section 6): *on a real AGA machine `$DFF380/382` are mirrors of COLOR00/01; here a write there sets the planar table. All other mirrors stay. No program is known that uses them.*
**Step 4:** the KB lets the Copper write *every* register to `$4FF`, so also the pointers' at `$390-$396`, `$3A2-$3A6`, `$3A8-$3AC`. The pointer's place (`$1D0/$1D2`) works already. Built: `eaga.md` section 2a, "The Copper".

## 4. The CPU's cache (H01, A03, T089)

- `$1EC`, `$1E6`, `$1F4`: nothing new. A 32-bit move arrives as the two words of today, `eaga_all` rises, the core does the rest; H01's limit (the Copper's first flip after one by the CPU) stays.
- Colour ports: no memory is named, nothing to tell.
- **Natty: nothing to tell either.** With `NATTY_COH` it asks for the 64 bytes it is about to read, by address, whoever wrote PTR; T089 changes only how fast the core answers. Without `NATTY_COH`: flush first, as for the CPU.
- **Honig: a job of the Copper's names nothing for the core.** So Honig may read old textures, old lines may be written over its pixels later, and the CPU reads the old target: wrong pictures.
  **Worse, with H01's map as it is:** the core drops the lines that Honig writes, by address modulo 4 MB, and relies on marked targets to have no changed lines there. A Copper's target in fast RAM is not marked, so **changed data of another program could be thrown away** (not with a target in the card, not in today's core).
  **Cure, in `minimig_virtual_top.v` only, part of step 3:** one flip-flop, `cop <= x_we | (cop & mg_busy)`. It holds back `mg_ext_stb`: nothing is dropped. And it raises `eaga_all` and bit 0 of `eaga_n` ("somebody else has named it"): the core then writes through while the job runs.
  Simulated since (`cophonig.c`, the critic's `cophcrit.c`). What stays, and is in `doc/honig.md` as a rule:
  - *The core does not replace the program's flush.* It ends write-through 1.2 ms after the last job, so with jobs further apart each one starts anew; no time makes the flush unnecessary.
  - *With a picture in Fast RAM write-through does not end by itself* after one word of the Copper's (stores three times slower) until the CPU names the picture again. **Proposal, not built:** the core clears `flp` ("the picture is marked, copyback is
    right") for a word of Honig's as it does for a picture of the Copper's, because `eaga_all` says no more than "somebody else". With `eaga_all` = 1 bits 1-6 of `eaga_n` are free, so one of them could say "a job only"; the core then keeps `flp` and goes back
    after the job. A few LUTs in `ap68080_dcache.sv`, one wire here; but then every group of jobs costs the core a walk through its cache (up to 1.5 ms of push). So not free, and only for programs that mix the two.
  - *The Copper names the target, the CPU starts:* `cop` is 0, the lines at Honig's addresses are dropped, and the core had not written out changed ones there. Without an end, with `CORE_MAP=1`.
- cc-a03 changes `natty.v` and `natty_mem.v` (`hurry`): the Natty part comes after it.

The rules for programs: `doc/honig.md`, "The Copper".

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
| **Step 3: Honig**: `honig_regs` (30 to 65), tap 1, `cop` 2 | **38** | **5** |
| **Step 4: pointers**, `rtg_sprite` (225 to 269; built: 225 to 251) | **44** | **2** |
| All | **about 250** (190 to 325) | 49 |

No block RAM, no DSP. About 70 to 90 slices, 0.4 to 0.6 %, of the 3.0 % that the trial image with H01 has left. Timing: Agnus and Denise get up to two LUTs and a carry in clk_28 (35 ns). In clk_114 one multiplexer before the palette's and Natty's write ports. Honig's is in front of a register. If +0.047 ns goes there, `cc` and `x_go` become registers (2 flip-flops, a clock each, within the 64).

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
| **Honig without a rule**: random words by both, resets. A quarter of the Copper's words come in the very clock in which Honig gets free, and its **last one starts a job**. Then: idle in time, each word written once, a fresh job right byte for byte | `x_due` never falls (**hangs**); `x_new` left out (another unit's word lands in Honig); `reg_busy` left out (a CPU word lost). All three tried: found, the third **only by counting** words in and out, so that count must be a failure |
| The same in `sim/kick` with the real core: Copper jobs into fast RAM, the CPU's changed lines 4 MB away | `mg_ext_stb` not held back (a line lost); `cop` not in `eaga_all` (old texture after 25 lines) |
| The CPU reads `$DFF264`, `$DFF3FC` in each clock around a Copper word | one address for both |
| CPU, bit 4 off: `$DFF380/382` lands in the planar table; `$DFF180` and every mirror below `$DFF380` (`$DFF280` ...) as before | only with bit 4; `$DFF280` or `$DFF384` taken too |
| Planar port with LOCT, bank 7, RDRAM; HAM | only one of the two tables written |

**Who sets FMODE bit 4 without meaning it: nobody found.**
- 957 programs, nearly all of vAmigaTS, as they ran in UAE: every value written by the Copper or left by the CPU is 0 to 4, `$C`, `$4000`, `$8000`, `$8004` or `$800C`. 17 have MOVEs with junk above bit 8 (`copskip1`, `skipmask1` ...): good for "off".
- Our demos and `amiga_sw` (63 built programs) and 1,015 demo, game and Workbench files on the disk: 0 to 3, or copied from the system's list. **Packed programs hide their lists from such a search.**
- `$FFFF` comes from reading `$DFF1FC` (or a mirror) on our chipset; the rule in section 1 covers it.

Board: `EagaTest` gets colour bars out of the Copper, 24 bits, over a chunky and over a planar picture, one of them with skipped longs; a triangle drawn by a Copper list.

## Decided, and still open

- Paul, 2026-12-31: the Copper reaches Honig, at the programmer's risk; the CPU's `$DFF380` as on Apollo's card.
- For someone with a V4, a Copper list of ten lines: the skipped long, the danger bit above `$1FF`, the sprite port. Nothing waits for it.
