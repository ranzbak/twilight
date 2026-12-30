# 68040 -> 68060: is it worth it to free FPGA space?

2026-12-17. Evaluation only: no plan, no code change. Nothing was synthesised for it.
Each number is marked **M** (measured here, from existing reports), **P** (published by
someone else) or **E** (my estimate, with a range).

> **Correction, 2026-12-17 (later the same day).** Yosys 0.33 runs of single blocks (synth_xilinx, xc7, FPU PIPE=0;
> Yosys gives 8,872 LUTs for our FPU where Vivado gives 9,785) show the case (a) estimate below was too low.
>
> | block | ours (040) | AP68060 eacdb8d | difference |
> |---|---:|---:|---:|
> | FPU (ap040_fpu) | 8,872 | 7,616 | -1,256 |
> | multiply/divide | 657 | 484 | -173 |
>
> That is about 1,550 LUTs in Vivado terms for these two blocks. With the estimates below for the rest, case (a)
> becomes **about 1.3k to 2.8k LUTs**, not 0.8k to 2.0k. Still under the 4,000 that would flip the verdict, but with
> less margin than stated; the whole cores have not been compared. Yosys cannot read the other modules.
>
> Same method, our FPU with a 53-bit mantissa (area-only model, not functional): 7,561 LUTs, -1,311. Without the
> 040 exception-frame operand data as well: 6,838, -2,034. Our FPU with PIPE=1: 10,007, +1,135.

## Verdict

**No. For space alone, a 68060 is not worth it.**

- The 060 programmer's model on our existing pipeline would free about **0.8k to 2.0k
  LUTs (E)**: 2.5 to 6 % of the core, 1.3 to 3.2 % of the device. No BRAM, at most one DSP.
- A real 060 microarchitecture would make the core **larger**, by 1k to 3.5k LUTs (E).
- The price is a new software contract (68060.library, a Kickstart that knows the 060,
  NDOS titles that trap with nobody to catch it), a full re-verification, and a
  re-port of 62 commits of our own core work.
- One parameter-level change in the 040 core frees more than the whole 060 conversion:
  dual issue off is about 2.0k LUTs (M), and the FPU is 10.2k LUTs (M).

Confidence: high (about 85 %) that the net saving stays under 2.5k LUTs; low on where
inside the 0.8k to 2.0k range it lands. The evidence that would change the answer is in
the last section.

## The nearest thing to a controlled experiment

apolkosnik's AP68060 and AP68040 `faster` (our fork's parent) are the same pipeline,
converted in both directions by the same author with the same fitter (Quartus 17.0,
Cyclone V 5CSEBA6, out of context, 60 MHz).

| state | ALMs | kind | configuration |
|---|---:|---|---|
| AP68060 after its area round (b3bc1ea, 10-12) | about 20,000 to 20,300 | P | 060 model and bus, 8 KB caches, 2-entry store buffer, 32/32 divider 2 bits/clock, single issue, FPU, options off |
| AP68040 `faster` straight after conversion from that tree (631f440, 10-16) | 21,436 (one seed) | P | 040 model and bus, 4 KB caches, no store buffer, 64/32 divider 4 bits/clock |
| AP68040 `faster` after its own area round | 19,582 to 19,589 | P | as above, divider 2 bits/clock, predecoder moved to block RAM (-963 ALUTs, +32 M10K) |
| AP68060 main, README (b4cf202, 10-18) | 19,972 (+-300 fit to fit) | P | as the first row; predecoders still in logic |
| AP68060 `060-70mhz` | 20,622 at 70 MHz | P | FPU state machine re-pipelined, predecoder ROMs |

What it shows:

1. Going 060 -> 040 on the same pipeline cost **+1,100 to +1,450 ALMs** at the moment of
   conversion, about 100 of it the faster divider. So the 040 model costs roughly
   **5 to 7 % of the core** before tuning. This is the upper bound for case (a).
2. After each tree was tuned to the same "under 20,000 ALMs" goal, the 040 is the
   **smaller** one by about 400 ALMs. The two are not configured alike (cache size, store
   buffer, bus, predecoder), and both were tuned to a target, so the tuned figures say
   only that the difference is inside the noise of ordinary area work.
3. The author's own Minimig integration of the AP68060 (branch `minimig-70mhz`,
   `integration/minimig/README.md`) is instantiated with **`NO_FPU = 1` "to fit beside the
   Minimig chipset"**. The 060 did not solve his space problem; dropping the FPU did.

Scale: 19,869 ALMs = 28,088 ALUTs = 27,833 LUT-as-logic on our part (M, doc/XILINX.md),
so 1 ALM is about 1.4 LUTs. 1,000 to 1,350 ALMs is 1,400 to 1,900 LUTs.

Sources: `README.md` and `doc/STATUS.md` of github.com/apolkosnik/AP68060 (main eacdb8d,
branches 060-70mhz, minimig-70mhz) and of github.com/apolkosnik/AP68040 (`faster`), plus
their commit messages (b3bc1ea, 8ca556f, 5402328, 8e447de, 631f440).

## Where our core's area is

Shipping image build/main_22fea25 (M): 49,124 LUTs (77.5 %), 14,280 slices (90.1 %),
103.5 of 135 BRAM tiles, 47 of 240 DSP. Core `ap68040` in context: 32,733 LUTs, 12,375 FFs,
19 RAMB36 + 26 RAMB18, 20 DSP. The shipping generics are DUAL=1, BTIC=1, DC1_ATC=1,
ICHIP=1, FPU_PIPE/LOOP_PRED/EARLY_RES/SKID=0, DIV_STEPS=2, PSTAT=1 (rtl/soc/TG68K.vhd
63-71 and 1533-1537, rtl/soc/ap68040_minimig.sv 64-77).

Out of context, AP68040/syn/ooc_c8 (M, commit 3b853ce, slightly older than shipped):

| module | LUTs | share | does an 060 change it? |
|---|---:|---:|---|
| fpif + fpu | 10,238 | 32 % | a little (frames, underflow); the arithmetic stays |
| backend proper | 3,867 | 12 % | yes: frame capture, CAS2/CHK2 operations, MSP |
| register files (rff, rfb) | 3,171 | 10 % | no |
| dmu (D-cache, D-ATC, walker) | 5,575 | 18 % | a little (walk through the cache, PTEST, nonresident entries) |
| fetch (I-cache, BTB, BTIC) | 3,664 | 12 % | no |
| useq + dec | 3,557 | 11 % | no: the microcode is a 1024-word block RAM either way |
| muldiv | 952 | 3 % | yes: 64-bit divide and multiply go |
| biu + snoop | 759 | 2 % | grows with the real 060 bus; unchanged if we keep ours |
| total | 31,747 | | |

About two thirds of the core (FPU arithmetic, register files, caches, fetch, decode) is
the same in both architectures. Small per-module differences between variants move by
100 to 500 LUTs from run to run, so they are not attributable.

## The differences, and what each is worth here

Case **(a)** = 060 programmer's model on our pipeline. Case **(b)** = the real 060's
microarchitecture as well. Case **(c)** = something an 060 allows but that needs no
architecture change. Manual references: 060UM = doc/MC68060UM.pdf, 040UM =
doc/MC68040RC25A.PDF.

| difference (reference) | where it lives in our core | (a) LUTs | kind |
|---|---|---:|---|
| 64-bit MULx.L and DIVx.L trap, vector 61 (060UM C.2, p. C-5) | ap68040_muldiv.sv (64/32 divider); backend.sv 714, 786, 1123, 2127 (OP_MDHI); MULL and DIVL microcode | -150 to -300, perhaps -1 DSP | E; upstream: accumulator 97 -> 65 bits, 16 -> 8 rounds (8ca556f) |
| CHK2/CMP2 trap (C.2) | alu.sv 155-160, backend.sv 1172 | -160 | P: 117 ALMs if removed (AP68040 STATUS) |
| CAS2 and misaligned CAS trap (C.2, 7.7.6) | backend.sv 1136-1142, 1313-1339, 2042 | -50 to -150 | E |
| MOVEP trap (C.2) | 27 microwords, no datapath of its own | 0 to -50 | E |
| Access error: format $4 with FSLW, pure restart, no write-back slots (060UM 8.4.4 to 8.4.5, 11.1.2.2.3) against format $7 with SSW, WB1 to WB3 and MOVEM continuation (040UM 8.4.6) | backend.sv frame capture and RTE; microcode EXC_FMT7, RTE 10 -> 6 words | -300 to -600, -300 FFs | E |
| One supervisor stack; no throwaway frame; no T0 trace (060UM 11.1.2, 11.1.2.4) | back register file, EXC_IRQM (11 microwords) | -50 to -100 | E |
| No PTEST or MMUSR; a failed search makes no ATC entry; searches bypass the data cache (060UM 4.2.5, 11.1.2.2.2 to .4) against 040UM 3.2.5 | dmu.sv walker and ATC | -150 to -350 | E |
| FPU, removed: FScc/FDBcc/FTRAPcc, dynamic FMOVEM, #imm.X trap (060UM Table 6-11, p. 6-20); OVFL/UNFL results left to software; one 3-long-word state frame (6.7) against the 040's 4/26/50-word NULL/IDLE/UNIMP/BUSY frames (040UM 9.8) | fpif.sv (frame capture, shadow registers), fpu.v (underflow denormalisation) | -500 to -1,200 | E; anchors: gradual underflow 64 ALMs (P), frame capture already cut by 531 ALUTs in the 040 (P), fpu.v is 12 % shorter in the 060 tree |
| FPU, added: FINT/FINTRZ in hardware (unimplemented on the 040, 040UM Table 9-10); PCR.DFP disabled-FPU frames | fpif.sv, fpu.v | +150 to +300 | E |
| New registers and instructions: PCR, BUSCR, new CACR and TCR bits, PLPA, LPSTOP, HALT, PULSE (060UM 11.1.2.1, 4.7.3, 7.8.2.1) | backend.sv, dmu.sv | +150 to +250 | E |
| Store buffer, 4 entries (060UM 5.9) | dmu.sv; upstream's is 2 entries | 0 (bit accepted, no buffer) to +400 | E |
| 060 bus: BS3-BS0, SAS, TRA, CLA, reset modes (060UM section 7) | biu.sv: upstream's is 721 lines against our 461 | 0 if our adapter keeps the present bus, else +150 to +300 | E |
| **Net, case (a)** | | **-800 to -2,000** | E; top-down bound 1,400 to 1,900 (P, scaled) |

Not differences for us, because our core already has them although a 68040 does not:
dual issue (our DUAL=1 is the 060's sOEP in restricted form), a 256-entry branch
target cache with target words (060UM 5.11; BTIC), 8 KB four-way caches (060UM 1.3),
and no-snoop operation with a side-band invalidate. Upstream's AP68060 has none of the
first two: it is single issue and PCR.ESS does nothing.

**Case (b)**, on top of (a): both pipes memory-capable costs +2,700 to +4,100 LUTs,
+4 RAMB36, +16 RAMB18 (E, lib/AP68040-faster/doc/XILINX.md section 7); the 4-entry store
buffer and the 96-byte instruction buffer add a few hundred more. Net against today:
**+1,000 to +3,500 LUTs**. The real chip agrees in kind: 2.5 million transistors against
1.2 million for the 68040 (P, Circello et al., IEEE Micro 15(2) 1995; Edenfield et al.,
IEEE Micro 1990).

**Case (c)**, available in the 040 core today:

| change | LUTs | kind | cost |
|---|---:|---|---|
| FPU out (an LC040; upstream's 060 has `NO_FPU`, our `faster` core has no such parameter yet) | -10,200, -16 DSP, -2,360 FFs | M | no FPU; needs the owner's decision |
| DUAL=0 | about -2,000 (syn/base 29,543 against syn/dual4 31,560; configurations inferred from the directory names) | M | the dual-issue speed gain |
| DC1_ATC=0 | about -280 | P (200 ALMs) | timing margin at 56 MHz |
| BTIC=0, PSTAT=0 | -100 to -400 | E | speed; debug counters |

None of the removals in case (a) can be made in a 68040 without breaking the 040
contract: 68040.library does not emulate MOVEP, CAS2, CHK2 or 64-bit MULx/DIVx, and
exec's 040 access-error and FPU frame handling expect format $7 and the 040 state frames.

## Cost and risk

- **Software contract.** Every trap in the table needs the M68060SP, which on the Amiga
  is 68060.library. The M68040FPSP "does not work properly with the MC68060" (060UM
  11.1.2.1.3). Kickstart 3.1 treats an 060 as an 040 and builds 040-format empty FPU
  frames into new tasks; with the FPU enabled the 060 reads them at another size and the
  machine shows a black screen. Real 060 boards switch the FPU off in their boot ROM
  and the library switches it on (reported: Copperline 1.0.1 release notes; MiSTer forum
  posts name 3.1.4 and 3.2 as the versions that cope, which I could not open). The chip
  itself resets with the FPU **enabled** (060UM 11.1.2.1.1), so we would have to deviate
  or require a newer Kickstart.
- **Before SetPatch, and NDOS.** Until the library is loaded, every MOVEP, CAS2, CHK2 and
  64-bit MULx/DIVx is a fatal vector 61. Games and demos that boot from floppy never load
  it; Speedball 2 is a named casualty, and WHDLoad carries its own emulation of MOVEP,
  64-bit multiply/divide and CMP2 for that reason (reported: EAB thread 1372381, WHDLoad
  history). ADF titles outside WHDLoad would simply crash. No list of affected titles
  exists that I could find.
- **Speed.** A trapped instruction costs an exception, a software decode and an RTE:
  hundreds of cycles against tens (E). Compilers for 68020 to 68040 targets emit
  64-bit MULU.L/DIVU.L for 64-bit arithmetic, so 020-era code does contain them. FScc/FDBcc and the 040's hardware underflow results also go
  to software. Upstream's Whetstone figures (9.55 against 12.77 MWIPS, P) are not a
  measure of this: the two builds use different maths code.
- **Frames.** Anything that reads a format $7 frame breaks: debuggers, Enforcer-type
  tools, and our own HRTmon freeze, which was made to work on the 68040 on 12-17.
  Whether HRTmon 2.39 handles 060 frames I did not verify.
- **Verification.** The cputest 68040 corpus results (upstream: 3,778 of 3,801 slices) are void;
  the 060 corpus has its own oracle deviations, and upstream's was generated with the
  unimplemented instructions executed, so the traps are not covered by it. Our
  regression programs (455 runs in two configurations) encode 040 frames and MOVEC
  sets. Upstream's conversion was three commits with about 10,700 inserted lines (rtl and
  tests), on a core without our additions.
- **Our own work.** 62 commits since the fork (3,114 lines added in rtl, 10,892 in tb):
  dual issue, BTIC, the Vivado cache-RAM merge fix, chip-RAM instruction caching, the
  interrupt and fetch fixes. Dual issue touches exactly the files a conversion rewrites
  (backend, decode, useq), and upstream's 060 has no dual issue to merge with.
- **Timing.** Neutral. The removed logic is not on the critical paths that doc/STATUS.md
  lists. Upstream's 70 MHz comes from re-pipelining the FPU state machine, which is
  independent of the instruction set.

## Is it LUTs that bind?

Yes, LUTs, but with more room than the slice figure suggests. 90 % of slices are
touched while 77.5 % of LUTs are used: the placer spreads until it has to pack (4,379
registers sit behind an unused LUT; 1,106 control sets is low). The working ceiling for
closing 56/114 MHz is somewhere around 85 to 90 % of LUTs, so there are about 5k to 8k
LUTs of headroom today (E). BRAM is the tighter resource for some features (31.5 tiles
free) and an 060 returns none. Against that, case (a) returns about 1.3k LUTs for months
of work, while DUAL=0 returns 2k by a generic, the FPU 10k by a decision, and the
non-CPU side (minimig 7,257, pal_to_ddr 1,776, hostcpu 1,692, sdram 1,199, DDR3 fast RAM
1,046, the TG68K wrapper about 1,600; all M) offers savings of the same order as the
060 without touching the instruction set.

## What would change the answer

One out-of-context run, when Vivado is free: AP68060 main (eacdb8d) through
AP68040/syn/vivado_ooc.sh on xc7a100t-2 at the 56 MHz period, against a run of our core
with DUAL=0 and BTIC=0 and both at 8 KB caches with the FPU in. Expected: 28k to 30k
against 29.5k. **If the 060 came out 4,000 LUTs or more below ours (25.5k or less), the
space argument would be real** and the software cost would deserve a second look. A
difference under 2,000 confirms this verdict. The predecoder must be compared like for
like (block RAM on both sides), or the 060 will look about 1,000 LUTs worse than it is.

## Not verified

- The per-item estimates of case (a) are read from the RTL and from upstream's notes;
  none was synthesised. Only the total has a published anchor.
- Upstream's 060 figure before conversion ("about 20,000 to 20,300") and the 040 figure
  after it (21,436, one seed) are from commit messages, with different divider settings.
- Kickstart 3.1.4/3.2 behaviour on an 060 with the FPU enabled at reset, HRTmon on 060
  frames, and how many NDOS titles use the trapped instructions: reported by others or
  unknown, not tested.
- syn/base and syn/dual4 are taken to be DUAL=0 and DUAL=1 from their names.

## Sources

- doc/MC68060UM.pdf: 1.2 to 1.3 (p. 1-4, 1-5), 4.2.5, 4.7.3, 5.9, 5.11, 6.5.1 with Table 6-11, 6.7, 7.7.6, 8.4, 11.1 (p. 11-1 to 11-6), appendix C.2.
- doc/MC68040RC25A.PDF: 3.2.5, 8.4.2, 8.4.6, 9.6.1 with Table 9-10, 9.8.
- https://github.com/apolkosnik/AP68060 and https://github.com/apolkosnik/AP68040 (branch `faster`).
- lib/AP68040-faster/doc/STATUS.md and doc/XILINX.md; AP68040/syn/*/hier_util.rpt; build/main_22fea25/utilization.rpt and util_hier.rpt.
- Circello et al., "The superscalar architecture of the MC68060", IEEE Micro 15(2), 1995, https://www.semanticscholar.org/paper/The-superscalar-architecture-of-the-MC68060-Circello-Edgington/673ed0eb6984ccfd1ec3b2fb39f144d58b3958f9 ; Edenfield et al., "The 68040 processor, part 1", IEEE Micro 1990, https://dl.acm.org/doi/10.1109/40.46770 (abstracts only).
- https://github.com/CopperlineHQ/Copperline/releases/tag/v1.0.1 (Kickstart 3.1, FPU frames, FPU off at reset on 060 boards).
- https://eab.abime.net/showthread.php?p=1372381 and the WHDLoad history file (MOVEP, 64-bit multiply/divide and CMP2 emulation), read as search summaries.
