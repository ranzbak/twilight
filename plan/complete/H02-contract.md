# H02 step 2: the contract for whole lines between the core and the DDR3

2026-12-31, design only: no RTL in the trees.  Core main 1c05e8e (with the map, H01), superproject a7f83091.  The gains of step 1 are in `in-progress/H02-long-bursts.md`.

**Recommendation.**  Build A, then B, then C (section 5): about 220 LUTs together, no block RAM.  Leave the gather register out for now, and the SDRAM for good.
A is new: the wrapper answers a store at once, and the front end collects stores into 16 bytes.  It costs about 15 LUTs, changes nothing in the core and gives about half of what the gather register was meant to give.

**How sure.**  A, B and C exist as a sketch outside the trees (`~/.cache/h02/vm2/h02p/sim/ap080_port`).  It ran behind the real `TG68K.vhd`, `ddr3_fastram.v` and `ddr3_sched.v`, on a model of the DDR3 chip.  Its core side is the experiment `H02_EXP`, not RTL to ship.  Its test program compares one long word in each of 1,024 lines, with one or four dirty blocks; other masks, refusals, resets and drops have not run.
| Simulated, clocks, with the loop's own instructions | today (board) | A | A+B+C | A+B+C, screen 1280x720x32 on (today) |
|---|---:|---:|---:|---:|
| a store to the card or written through, long word | 12.1 (12.4) | 8.1 | 8.1 | 8.1 (12.1) |
| a line read | 153 (139) | 153 | **47** | 57 (155) |
| a line read, one dirty block thrown out | 220 | 210 | 84 | 108 (242) |
| a line read, four dirty blocks thrown out | 371 | 315 | **115** | 127 (403) |

## 1. The port
All that is not named here stays as in the core's `doc/MEMORY.md` section 5.  One new output of the core, `mem_blk[3:0]`; 0 is a request as today.  The other signals keep their meaning.

**Line read** (data and cached code): `mem_line=1`, `mem_write=0`, `mem_blk=1111`, `mem_addr` = long word 0 of the wanted 16 bytes.
- Answer: 16 `mem_ack` with `mem_burst`, long words upwards, round the 64 bytes.  A block's four beats come in four clocks; between blocks there may be any gap.
- Clocks: first beat as today; the others follow four clocks a block when the DDR3 is free.

**Line write**: `mem_line=1`, `mem_write=1`, `mem_blk` = the dirty blocks (one bit for 16 bytes), `mem_addr` = the first of them.
- Four `mem_ack` with `mem_burst` for each block, lowest block first.  **The data of a beat is taken in the clock after its `mem_ack`**, so nothing goes from `mem_ack` through logic to `mem_wdata` in one clock.
- Byte enables: a block goes out whole, for the cache has one dirty bit for 16 bytes.  Bytes would be needed for the gather register only.

**Between `TG68K.vhd` and `ddr3_fastram.v`**: `line_req` with `line64`; `line_beat` marks each block on `line_rdat`, which holds it for four clocks (two answers are never closer: tCCD = 4), so no buffer is needed.  For writes `lw_req`, `lw_rdy` (room for a block), `lw_take`, `lw_stb`.
The beats are collected in the combine buffer that is already there for the card's memory.  **To `ddr3_sched.v`**: one input `p0_cont`, high for the second to fourth read of a line.

| Case | What happens |
|---|---|
| Refused (SDRAM, chip RAM, Akiko) | The first answer has `mem_burst=0`: only the long word at `mem_addr` is done.  The core goes on with long words, as today.  Refusing later is not allowed |
| Bus error | `mem_berr` in place of any beat ends the request; reported once for the line.  The design ties it to 0; with A a store to the DDR3 could not report one |
| Interrupt | Never inside a request.  A push is cut behind a request (up to 64 bytes) instead of behind 16; 64 bytes take about 68 clocks, as 16 do today |
| Overtaken (`ext_stb` hits the line) | The request runs to its end and the line is not kept, as today (`fl_kill`) |
| Reset in the middle | `mem_req` may fall at any beat.  Requests already sent are drained: `inflight` becomes a counter of up to four.  A half collected block is dropped; blocks already sent are written |

**Switches off** (`LONG_LINE=0` in the core, `post=0`, `line64=0`, `WCALL=0`): `mem_blk` is 0, `p0_cont` is 0, and the logic is today's.  A needs its own switch, B and C may share one.
**SDRAM**: the same port, always refused.  At best 85 instead of 155 clocks a line (calculated), and it touches the address path into the SDRAM, the worst path of image i5t.

## 2. The rules, and what keeps them
Places are in `ap68080_dcache.sv` (dc), `ap68080_biu.sv` (biu), `ddr3_fastram.v` (ff), `ddr3_sched.v` (sch) as they are now.
| Rule | Kept by | With H02 |
|---|---|---|
| Honig or the blitter writes into a line on its way: the line is not kept (T083, H01).  EAGA only reads | dc 1058-1066: `filling` from before the first request to the last beat | unchanged: it covers all four parts |
| ... and the drop waits at most a clock, writes 3 clocks apart (T088) | dc 267, assertion 1075 | unchanged: the tags are still written once a line |
| A marked block has no dirty line; a push leaves out unmarked ones | dc 649, 666: looked at before the first long word is sent | the look has to come before the *request*, not before each word |
| Victim before fill; stores before reads | dc 743 (`!dw_pend`), biu 112 | the fill waits until the bus unit has the write; the buffer holds the data |
| CPUSH, CINV: "done" means written | dc 668-673, `dw_busy` | `dw_busy` stays high until the buffer is empty; CINV drops lines without reading them, as today |
| T089: Natty is answered between two ways of a push, when `!dw_busy` | cc-t089, `K_ANS`, `K_PART` | unchanged; writing a full line for the answer takes about 70 instead of 252 clocks |
| Natty, Honig and the blitter start behind the CPU's stores | ff 430 `wr_idle` | **A adds the store that the wrapper has answered but not yet passed on** (built).  For the fence no test can miss it: a store in the sequencer has an older one in the front end, or is there itself a clock behind its answer.  What a job would really miss is the combine buffer, and `wr_idle` has that; Natty's wait does need it |
| No store lost at a reset | `ap68080_minimig.sv`, `ap68080_reset` | **A: `rst_ack` waits for the store in the sequencer** (built; `ddr3_fastram` is not reset with the CPU, so what it has is written anyway).  With today's core and memory it never strikes: the core goes through its whole cache before `rst_ack`, and its last four stores are one block |
| A read sees every write before it (retry included: a killed access is asked again from the start) | ff: buffer out before any read; sch 249 | unchanged; the combine buffer goes out before any line |
| Screen, Honig, Natty wait one burst more at most | sch 169, fixed order | **not fully kept**, see below.  New: a continued read goes in only if at most one read is queued, and not twice in a row while another port waits; after 32 clocks of waiting it no longer looks at the queue |

The last rule, simulated at `ddr3_sched` with line reads in a loop (`sim/ddr3_burst`, extended).  Clocks for the CPU's line / longest wait of the screen / of the engine; FIFO is the screen's lowest level, of 128 blocks:
| Load | today | line, no rule | with the rule, 32 clocks | with 16 clocks |
|---|---|---|---|---|
| screen only | 147 / 17 / - | 39 / 33 / - | 49 / 23 / - | 48 / 23 / - |
| screen, four blocks written before each line | 182 / 25 / - | 67 / 53 / - | 89 / 31 / - | 87 / 39 / - |
| the same, and an engine that writes without a pause | 271 / 64 / 198, FIFO 112 | 65 / 96 / 439, FIFO **75** | 156 / 78 / 243, FIFO 107 | 139 / 76 / 320, FIFO 104 |
| screen, no writes, the same engine | 265 / 69 / 215, FIFO 112 | 89 / 94 / 193, FIFO 75 | 162 / 90 / 190, FIFO 92 | 135 / 84 / 214, FIFO 95 |
| screen, four blocks, an engine that reads without a pause | 237 / 85 / 168 | 85 / 96 / 236 | 184 / 77 / 247 | 135 / 81 / 301 |

- **The longest wait grows by more than one burst (4 clocks):** the screen's by up to 21 clocks, the engine's by up to 79.  The screen's FIFO never came near empty in any run, and Natty reads through the screen's port, so its figure is the screen's.  I advise 32 clocks; 16 gives quicker lines and longer waits for the engine.
- Without the time limit the rule is strict and wrong: beside an engine that reads without a pause **the CPU's line never ended** (found in the simulation; it was my first version).

## 3. Masagin and Garden beside Honig, again
**What was wrong in step 1:** "with Honig nothing of this applies".  With the map the lists, edges and the CPU's bands stay copyback, so the write side counts.  And Masagin still copies its bands to the card: 10.5 ms a picture on the board.
All rows are **calculated**, from measured times (board: Masagin 11 on m3a, Garden 0.5 on i4a) and simulated gains (step 1; the copy routine `to_card` again today).  The benches have no Honig in them, and the demos' data may not leave this PC, where nothing may run now.
| | measured today | A | A+B+C | A+B+C and gather |
|---|---|---|---|---|
| Masagin, mean picture: CPU draws 20.6 ms, copies 10.5, engine 3.7, waits 2.1 | 27.1 fps | 29 to 30 | **32 to 34** | 35 to 36 |
| Garden, the city: lists 14.4 ms, engine 4.9 | 44.5 fps | 45 | 46 to 48 | the same: no copy |
| Garden, its slowest picture | 43 ms | 42 | about 38 ms | the same |
| Garden, whole film (50 is the limit) | 49.3 fps | the same | the same | the same |

- The spans come from the two pictures of Masagin that were simulated (drawing +9.9 and +16.2 %) and from whether the copied rows come from the cache or from memory.  H01's own gain is not in them.
- If the demos build the next picture's lists while Honig works (up to 3.7 ms in Masagin, 4.8 in Garden, their estimate), H01 allows it and B+C shorten those lists too.

Simulated, whole programs, speed gained; the model takes 8 clocks for a store, as the sketch does:
| | A | B+C | A+B+C | B+C and gather |
|---|---:|---:|---:|---:|
| Gravity, 13 s / 60 s | **+23 / +9 %** | +15 / +5 | +40 / +13 | +56 / +18 |
| Ink, first / second picture | +7 / +7 % | +21 / +20 | +25 / +24 | +28 / +28 |
| copy to the card, 640x360x16, M clocks, rows from the cache / from memory | 1.13 / 1.95 (today 1.59 / 2.41) | 1.47 / 1.76 | 1.01 / 1.30 | 0.61 / 0.93 |

## 4. Size and paths
yosys 0.52, xc7, sketch less today's file.  Block RAM: none.  yosys itself moves by more than these differences in the two big files (front end -123 to +141, scheduler -138), so there I give a **count by hand**.
| Part | A | B read | C write | gather |
|---|---|---|---|---|
| core, bus unit (161 LUTs today) | 0 | 5 | 28 | 10 (guess) |
| core, data cache: buffer of 16 long words in LUT RAM (24 of these) | 0 | 0 | 27 | 111 |
| wrapper, `ap040_ram_seq` (357) and router | 10 | 61 | 13 | 0 |
| front end and scheduler, by hand | 5 | 25 | 45 | 0 |
| **LUTs / flip-flops** | **15 / 3** | **91 / 47** | **113 / 42** | **121 / 181** |

The trial with H01 (i5t) has 472 free slices (97.0 % taken) and +0.047 ns.  220 LUTs fit by number; whether the timing holds only a build tells.  **No path below has been timed.**
- **B:** the DDR3 answer, `line_beat`, to the clock enables of the 32 data bits and the beat counter in the same clock; today a register lies between.  The data itself is taken half a clock after it appears, as today, with the same multiplexer.  This is the path I fear most.
- **B:** `p0_cont` one gate deeper in the scheduler's accept, which steers its input multiplexer.  The other ports' requests come through a register for that reason.
- **C:** `mem_ack` to the enable of 32 data bits in the bus unit; the buffer's output takes the place of `ld_q` in the same multiplexer.
- **A:** the address decode to the answer; the same decode already ends in the sequencer's first state.  As built: section 6.

## 5. Order, each step can be dropped
| Step | LUTs | Gain | For each 10 LUTs | Verdict |
|---|---:|---|---|---|
| A. Stores answered at once, combined for all of the DDR3 | 15 | Gravity +23 %, Ink +7, Masagin +7 to 11 | Gravity +15 % | **build first**, wrapper and front end only |
| B. Line reads, with the scheduler's rule | 91 | lines 153 -> 47 clocks; alone Gravity +5 %, Ink +8, Garden's city +7, RiVA 12.0 -> 13.2 to 13.6 fps | +0.6 to 0.9 % | **build**: the only part that helps RiVA |
| C. Line writes | 113 | alone Gravity +9 %, Ink +11, Garden's city +7.5; behind A some 40 % less | +0.4 to 0.6 % | **build if the slices allow it**; the first to drop |
| D. Gather register | 121 | behind A to C: Gravity 40 -> 56 %, Ink 25 -> 28, Masagin 2 to 3 fps | +1 % in Gravity, 0.6 in Masagin, 0.2 in Ink | **not now**: for its LUTs as good as C where a demo copies to the card, but 181 flip-flops, and the only part with a new ordering hole (`t_cpushirq` 102) |
| E. SDRAM | ? | few programs' data lie there | - | **no** |

An image after A alone is useful: it shows the gain on the board with next to no risk for timing.

**Tests, with a fault planted for each rule** (each must be found; the rules that stay as they are keep their mutants 01 to 44):
| Test | Planted fault |
|---|---|
| Off = as today: `syn/same_core.sh` for the core, the same comparison for the wrapper | `mem_blk` tied to 1 |
| `t_rate` (from the sketch): all block masks and first blocks, data compared, screen on | a block skipped; blocks in the wrong order; data a clock early |
| Refusal: the same program in SDRAM and chip RAM | `mem_burst` stuck at 1 in the refusal |
| `tb_extw`: a drop at every clock of a fill, all four parts | `filling` ends with the first part |
| `t_map`, `tb_h01crit`: pushes with line requests | the look at the mark after the request |
| `t_cpushirq` 100 to 300; snooping during a push; CINV | `dw_busy` falls before the buffer is empty |
| `sim/kick/honig.sh`: a store, then a job that reads it, no gap; Natty's `fill` with T089 | `wr_idle` without the answered store |
| Reset at every clock of a line, then a boot; the last store before a reset is there | `inflight` cleared by the reset; `rst_ack` without `wr_idle` |
| `sim/ddr3_burst`, `sim/rtg_ddr3`: longest waits as in section 2 | the scheduler's rule off (found already: FIFO 75); the time limit left out beside a reading engine (found already: the line never ends) |

## Questions for Paul
1. A, B and C, or A alone first with an image of its own?  I would build A at once, and B and C behind it on the same branch.
2. The gather register: may it wait until A to C have run on the board?  It would give Gravity another 11 % and Masagin 2 to 3 fps for 121 LUTs.

## 6. Step A as built
Switch `DDR3_POST=1` in `tools/vivado/build_ap040.tcl` (needs `AP080=1`, `DDR3_L2=0`); without it the netlist is today's.  The core is unchanged.  Results and tests: `in-progress/H02-long-bursts.md`.

- **Simpler than the sketch.**  The sequencer (`ap040_ram_seq`, `post`) raises its answer when it latches a store, one state earlier than any answer today; the way from there to the core is the one that was there.  The sketch's answer past `cpu_ph` is not needed: 8.1 clocks a store either way.
- **The front end** (`ddr3_fastram`, `POST`) puts every store into the combine buffer of the card's window (`wc_*`): out before any read, any store to another 16 bytes, or after 15 clocks without one.
- **`wpend`** is high from the answer until the front end has the store.  It goes into the fence (`ddr3_wr_idle`: Honig, Natty's registers) and holds `rst_ack`.
- **The RTG blitter has a fence of its own** (`blt_past` in `minimig_virtual_top.v`; repair after the critic's finding: 1,024 stores behind a start held the blit up for 8,214 clocks).  The CPU goes on beside a blit, and then `ddr3_wr_idle` may never come.  So the blitter waits until the sequencer, then the write buffer, then the combine buffer has been empty once each, and meanwhile the combine buffer does not wait for more stores (`wr_push`).

**Paths**, under `openaars_virtual_top/`:
| From | To |
|---|---|
| the core's `mem_req`, `mem_write`, `mem_addr`, and `clkena_r`, `x_fresh`, through the address decode | `tg68k/g_ddr_seq.ram_seq_ddr/done_r_reg`, `wpend_r_reg` (new ends; the same start and decode as `st`, `u_we_r` today) |
| `ram_seq_ddr/wpend_r_reg` with `g_ddr3_fastram.ddr3_fastram_i/{wc_v,bstate,g_front.wreq}` | through `ddr3_wr_idle`: Honig's port `g_mg.mg_port/*`, `minimig_virtual_top/blt_past`; the blitter's `g_blit2.myblit2/st` now starts from that register |
| `ram_seq_ddr/wpend_r_reg` | `g_rst080.rst080/{nreset,n}` |
| `ddr3_fastram_i/g_front.{wadr,wreq}`, compare with `wc_la` | `wc_d`, `wc_be`, `wc_la`, `wc_age`, `writebuffer_ack` (there today; the compare with the window's address goes away) |

**Who reads memory behind the CPU**
| Reader | With A |
|---|---|
| Honig, Natty's register writes | wait for `ddr3_wr_idle`, which now covers sequencer, write buffer, combine buffer and the write to the controller.  The CPU itself waits at that write, so no store comes behind it |
| the RTG blitter | waits for the stores before its start only: `blt_past`, above |
| Natty's wait for the CPU's stores on `cc-a03` (c4b252bf) | counts what the front end has taken and written: must see the store in the sequencer: `nt_gone`, see below |
| EAGA's and RTG's screen | no order rule today either: reads every picture again; a last store shows about 15 clocks later, as in the card's window today |
| the RTG card's window | already combined; unchanged but for the earlier answer |
| the RISC-V host | reads the SDRAM only (`host_bridge`); the DDR3 has no port for it |
| HRTmon's freeze | code on the CPU; it reads through the same port, behind its own stores |
| CPUSH, NOP | "done" now means answered.  The CPU's own next DDR3 access waits in the sequencer; for others the fence decides.  Stores to the SDRAM and chip RAM are not touched |
| the reset | waits for the sequencer; the front end keeps its stores over a CPU reset |

**Merged with A03** (core-complete eef92bb4). Natty's fence needs a line in `minimig_virtual_top.v`: `nt_gone`, "the store that the sequencer had at the cache's answer has gone once since then", in front of `wr_took`.  "The sequencer has none and `wr_took`" in one clock, which stood here first, can wait for ever under stores without a pause; found by the critic of A03, tested by `sim/natty/post.sh`.
`wr_sent` with `!wc_v` and the new `wr_push` are already right for A; `wr_push` also ends the first limit below for Natty.

**Limits.**  Stores to the same 16 bytes without a pause and without a read stay in the buffer until the next interrupt (`shortcut:` in the source).  A job's start waits up to 15 clocks and one write longer for a last store.

**B, the path I fear.**  In the state that waits for a line the 32 data bits need no enable at all: they may load every clock, and the DDR3's answer then only steers the beat counter and one flag, five or six flip-flops in place of 32 enables.  `x_rdata_r` takes the data a clock later, from registers.

## 7. Step B as built
Switch `DDR3_LINE64=1` in `tools/vivado/build_ap040.tcl` (needs `AP080=1`, `DDR3_L2=0` and a core with `LONG_LINE`), independent of `DDR3_POST`.  Without it the netlist and the core are today's.  Results and tests: `in-progress/H02-long-bursts.md`.

- **Core:** parameter `LONG_LINE`, port `mem_blk`, all of it in `ap68080_biu.sv`: a flag "whole line" and one "this beat is the last", both registers.  The data cache is not touched; it takes 16 beats as it took four times four.
- **Sequencer** (`ap040_ram_seq`, `line64`): the two states of a line are used again, so no state is new.  The DDR3's answer steers the address of the long word (2 bits), a beat counter, a block counter and one flag.
  The data goes through two registers that load at every clock.  The 128-bit multiplexer and the hand-shake a long word are gone, so **the sequencer is smaller than today's**.
- **Front end** (`ddr3_fastram`, `LINE64`): sends the second to fourth request itself, counts the answers that are under way, and gives a pulse for each 16 bytes.  A CPU reset in the middle: the requests that were sent are waited for, and their answers go nowhere.
- **Scheduler:** nothing in its accept changes.  It gives out two bits (`p0_go_o`), and the front end looks at them before it asks: simpler than `p0_cont` in section 1, and no gate deeper where all three ports meet.
- **The rule as built** (row "one burst more at most" in section 2): not twice in a row while another port waits; and at most one read in the queue, for which it waits 32 clocks at most.

**Paths**, under `openaars_virtual_top/` unless said otherwise:
| From | To |
|---|---|
| `ddr3_sched`: the read answer's owner (LUT RAM) and its valid flag, through `ddr3_top`'s `resp_valid` and `ln_rd` | `ram_seq_ddr/{u_wadr_r[3:2],bcnt,nblk,v1,st,l_req_r}`: **the one I would look at first**; LUT RAM and about three LUTs, where a register `line_ack` was before |
| the same, with `more`, `fly`, `cdc_req` | `ddr3_fastram_i/bstate` |
| `ram_seq_ddr/u_wadr_r[3:2]` and the controller's data register (half a clock) | `ddr3_fastram_i`'s `cpu_rdat`: the path of a single read today, now used by lines too |
| `ddr3_sched/{turn_q,oth_q,rq_n}` | `ddr3_fastram_i/{cdc_req,more}` and the enable of `cdc_addr[5:4]` |
| `ram_seq_ddr/{done_r,st}` | `tg68k/x_ack_r`, `x_burst_r`: not on `cpu_ph`'s grid during a line; `cpu_r1.xdc`, which an AP68080 build uses, has no exception on them |
| the core's `biu/{end_q,l64}` with `mem_ack` | `biu/mem_req` and the state: a register in place of a compare of the beat counter |

**Shared with C, laid out for both:** `mem_blk[3:0]` (C names the dirty blocks with it) and its way to the front end, `nblk` and `bcnt` in the sequencer, the counter of answers, the 4-bit beat counter in the port rules of `sim/ap080_port`.  C adds a state for the write, and `lw_req`, `lw_rdy`, `lw_take`, `lw_stb`.

**Merging**
- A03: merged.  A line is on its way longer in one piece, but Natty's question goes to the core, which knows of the line from before the first request, as today.
- `cc-t089` (core): `ap68080_dcache.sv` is not in B.  Both change `tb/unit/tb_extw.sv`: B only adds the parameter `LONG` there.
