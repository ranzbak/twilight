# G02: 8 MB chip RAM (design, 2026-12-30)

**State: tasks 1 to 7 are built (branch cc-g02), behind the build parameter `CHIP8M`, default 0:** one parameter for the CPU's side, Agnus and the menu entry, so no image can offer the option without
Agnus reaching the memory. Not on the board yet. Open: task 8. Sections 1 to 6 are the design; what came out differently is in section 7.

**Decision: chip RAM goes on from $200000 to $7FFFFF, in the SDRAM where the Zorro II fast RAM lies today.** The low 2 MB, slow RAM and Kickstart stay where they are.
The CPU reaches the new part over the chip bus, as it does the low 2 MB. One OSD option, off by default, and only with AGA and 2 MB of chip RAM; the Zorro II RAM board is not
offered while it is on. Kickstart finds 2 MB as always; a small Amiga program adds the other 6 MB.

Marks: **P** proven with yosys, **S** simulated, **Y** synthesised with yosys (not Vivado), **R** read in the source, **G** a guess. P, S and Y in sections 3 and 4 come from a trial version outside the
repository; section 7 has the results of the real files.

## 1. Every place that knows the size of chip RAM (R)

| Where | What it knows | To change |
|---|---|---|
| **Agnus** `agnus.v:67`, `184-270` | the address leaves with bits 20-1 | 22-1, see task 6 |
| copper `agnus_copper.v:95,97,142-161,197-201` | COP1LC, COP2LC, program counter: 5 high bits | 7 high bits |
| blitter `agnus_blitter_adrgen.v:44-69,115,117` | four pointers; the modulo's sign goes to bit 20 | to bit 22. The line mode's error value uses bits 15-1 only (`:124`) |
| bitplanes `agnus_bitplanedma.v:80,81,197,207,479-483` | eight pointers, modulo | the same |
| sprites `agnus_spritedma.v:111,122,175-188` | eight pointers | the same |
| audio `agnus_audiodma.v:61-65,82,132-143` | four start addresses, four pointers | the same. Paula holds no address |
| disk `agnus_diskdma.v:19,28,57,63` | one pointer | the same |
| **gary** `gary.v:136` | DMA addresses get `000` in front | bits 22-21 through, if the option is on |
| `gary.v:154-157,167-170` | four 512 KB selects; DMA is always chip RAM | a fifth select, `sel_chiphi`: $200000-$7FFFFF |
| `gary.v:235` `dbs` | the CPU waits for DMA only below $200000, in slow RAM and at the registers | the new range too, **or the CPU and the DMA collide** |
| `gary.v:122,228` | $200000-$3FFFFF reads as $FFFF | not with the option on |
| **Bank mapper** `minimig_bankmapper.v:29-34` | 0.5 to 2 MB mirrors | nothing: the new select passes it by |
| **SRAM bridge** `minimig_sram_bridge.v:80,138-141` | no bank, no access; chip RAM's bits 22-21 are 0 | `sel_chiphi` enables; the address goes through as it is, and `sel_chiphi` is bit 23 |
| **SDRAM** `minimig_virtual_top.v:1453`, `sdram_ctrl.v:1093,1095` | bit 23 is tied to 0; the chipset's bank is always 0 | bank = bit 23 |
| `sdram_ctrl.v:228` | the snoop gives the SDRAM's address | bits 22-0 only: then it is the Amiga's address for all of chip RAM |
| `sdram_ctrl.v:558,563,571,581` | slot 2 leaves bank 0 to slot 1 | nothing: with the option on nobody may ask slot 2 for bank 1 (section 3) |
| **CPU wrapper** `TG68K.vhd:1336` `sel_chip` | $000000-$1FFFFF | the new range; `x_c32` (`:1389`, a longword in one cycle) follows |
| `TG68K.vhd:1334` `sel_z2ram` | $200000-$9FFFFF, if the board is configured | nothing, the board is not there |
| `minimig_virtual_top.v:1153-1157` | while the CPU writes its dirty lines at a reset, the boards are held | hold the option with them, or dirty Zorro II lines go to the chip bus when it is switched on |
| **AP68080** `ap68080.sv:86-95` `region()` (branch of S04) | code from the low 2 MB may be cached, data never; $200000-$9FFFFF is cached if the Zorro II board is there | an input for the option. **Without it the core still works**: the range counts as a device, uncached and in order, only slower |
| `ap68080_snoop.sv:63` | compares bits 31-6 of every chipset write with the tags | nothing, it needs the right address (above) |
| AP68040 `ap68040_minimig.sv:263` `chipwin` | the same 2 MB | leave: code above 2 MB is not cached there |
| **Autoconfig** `minimig_autoconfig.v:217-219` | the chain begins with the Zorro II board; without it there is **no Zorro III board and no card either** | begin at `ac_next(3'b000)`, the board behind it |
| **Overlay** `gary.v:167,174`, `minimig.v:614` | first 512 KB only | nothing |
| **Slow RAM** $C00000 `gary.v:180-182` | its own SDRAM range | nothing. The A500 special case (`gary.v:158`) needs 0.5 MB chip RAM, so it cannot meet the option |
| **HRTmon** `cart.v:111` $A00000 | outside | nothing; the size it is told (`config.c:242`) becomes 8 MB |
| **Firmware** `config.c`, `osd.c:133`, `menu_model.c:259`, `ui_tabs.c:293` | the memory byte is full (`userio_osd.v:104-116`) | section 4 |
| Host's loader `sdram_ctrl.v:360` | reaches the first 8 MB of the SDRAM only (Kickstart, boot picture at $80000, `boot.h:15`) | nothing, both stay |
| Floppy; IDE, CD; network card | floppy through Agnus; IDE and CD data are fetched by the CPU; the card has its own RAM | nothing. CD sound has its own place ($6F0000 in the SDRAM) |
| RTG, EAGA, Honig | DDR3 only today (`honig_mem.v`: anything else is dropped) | nothing; S08 see section 3 |
| **Natty** `natty_mem.v:81,87,109` (branch cc-a01) | $200000-$9FFFFF = Zorro II RAM, read through slot 2 | **must change**, section 3 |
| Savestates | there are none | - |

## 2. Real machines, UAE and programs

**The chip.** Alice (AGA) takes the address bits 20-1; the upper bits of a pointer do nothing, so addresses repeat every 2 MB. Our Agnus does the same.
**UAE** keeps all 32 bits of every pointer (`custom.cpp:5228`) and puts one mask on every DMA access, chip RAM size - 1 (`memory.cpp:643-663`, `:2020`). It allows 4 and 8 MB, but no
Zorro II RAM above 256 KB or Zorro II graphics card beside it (`main.cpp:383,485,490`). So with 8 MB, bits 22-1 count and 31-23 are ignored: the same as in section 4.

**The ID registers** say nothing about the size: VPOSR is $22/$23 for Alice in ours (`agnus_beamcounter.v:144`) and UAE's stays the same with 8 MB (`custom.cpp:4557`). Ours stays too.

**Kickstart 3.1** (40.68 of the A1200, disassembled from $F80240): writes a pattern every 16 KB from $0 and stops at a mirror or **at $200000** at the latest; the 3.0 (A1200) and the 3.1 of A4000 and
CD32 have the same limit. It makes one entry "chip memory" with the attributes $0303 (public, chip, local, 24-bit DMA) and priority -10. Two things follow:
- At the end it writes one longword to $200000. What lies there does not survive a reset.
- The top, $200000, goes to `ExecBase->MaxLocMem`, which is inside the block whose checksum decides about a warm start. **The program must not change it**, or every reset becomes a cold start.
**Kickstart 3.1.4 (46.143), 3.2.2 (47.111) and 3.2.3 (47.115) stop at $200000 too.** Read in the ROMs ($F802D0 in 3.2.2): the loop of 3.1 with the same end, plus a jump over exec's own code for an exec that
was loaded into RAM. The only other $200000 in the first 32 KB of the ROM is no memory test. 3.2 begins its entry at $4000 instead of $400, so `Avail` shows 16 KB less.
Run on our RTL (`sim/kick`, option on, 3.2.2): the CPU's only access above 2 MB up to the finished memory list is that one longword at $200000, and the list is $4020-$200000.
With the option off the list is the same.
`Chip8M` on 3.1.4, 3.2.2 and 3.2.3 in FS-UAE: refuses, adds, is shown by `Avail` and added again after a warm start, as on 3.1.
So no Kickstart gives out the memory above 2 MB by itself, whether Agnus reaches it or not: `Chip8M` is the only way into the list, and in a core with a 2 MB Agnus its blitter test refuses.

**The Amiga program** (`amiga_sw/Chip8M`, some 150 lines of assembler, in the Startup-Sequence after SetPatch):
1. Kickstart 2.0 or later; `TypeOfMem($210000)` is 0, else the memory is there already or belongs to a board (UAE's test, `filesys.asm:288`).
2. Memory test at a few places, with the old contents put back: no mirror of $0, and $200000, $400000 and $600000 differ.
3. **Blitter test**: the CPU writes a pattern to the last 16 bytes of the 8 MB, the blitter copies them to a buffer in the low 2 MB. With a 2 MB Agnus it reads elsewhere: message, exit, nothing added.
   This order matters: a blit *to* the high end would hit the low 2 MB if the bits were missing.
4. `AddMemList($600000, $0303, -10, $200000, name)`; the name in memory that is never freed.
It does not set the "kick" attribute ($0400): after a reset the memory is not in the list until the program runs again, so nothing resident may lie there.
UAE instead enlarges Kickstart's own entry (`expansion.cpp:261`), only so that its early boot menu goes on working. We do not need that, and a second entry is safer: exec takes the first entry of
equal priority first, so **programs get addresses below 2 MB until those are used up**.

**Programs that assume 2 MB:**
- Games and demos from floppy, or in the lowest 2 MB under WHDLoad: the program has not run or its memory is not asked for. Nothing changes but the pointers' bits 21 and 22.
- A program that writes rubbish into these two bits works on a real machine and fails with the option on. UAE has the same fault. That is why it is off by default.
- A program that makes a pointer's high word with `and #$1F`, or keeps flags in the upper bits, fails only when it is given memory above 2 MB (G: few, since that needs more than 2 MB in use).
- `AvailMem(MEMF_CHIP|MEMF_LARGEST)` says 6 MB.

## 3. The SDRAM map

32 MB; bank = address bits 24-23, row = 22-10, column = 9-1. The CPU's mapping is `TG68K.vhd:1774-1786`: bits 22-0 stay, bit 23 becomes A23 xor (A22 or A21).

| SDRAM | Bank | Off (today) | On |
|---|---:|---|---|
| $0000000-$01FFFFF | 0 | chip RAM $000000 | the same |
| $0200000-$027FFFF | 0 | HRTmon $A00000 | the same |
| $0280000-$03FFFFF | 0 | free | free |
| $0400000-$057FFFF | 0 | slow RAM $C00000 | the same |
| $0580000-$05FFFFF | 0 | free | free |
| $0600000-$067FFFF | 0 | Kickstart $E00000 | the same |
| $0680000-$06FFFFF | 0 | OSD processor, CD and drive sound | the same |
| $0700000-$07FFFFF | 0 | Kickstart $F00000, $F80000 | the same |
| $0800000-$09FFFFF | 1 | Zorro II RAM $800000 | **not used** (2 MB) |
| **$0A00000-$0FFFFFF** | 1 | Zorro II RAM $200000-$7FFFFF | **chip RAM $200000-$7FFFFF** |
| $1000000-$1FFFFFF | 2, 3 | SDRAM Zorro III board | the same |

Nothing overlaps: chip RAM above 2 MB always has bit 23 set, and everything else of the chipset, the host and the sound has it clear. The only other user of bank 1 is the Zorro II board, which is gone.
The new addresses are those the CPU has for this range today, so `ramaddr` does not change.

**The rule for bank 1.** A chipset access comes without warning in slot 1. A read in slot 2 keeps its bank busy until phase 7 of the next round (table at `sdram_ctrl.v:1112`). So slot 2 must never use a
bank the chipset uses. Today that is bank 0; with the option on it is bank 1 as well. The CPU keeps the rule by itself (nothing maps there); a check in the benches watches it. Two others do not:
- **Natty** takes $200000-$7FFFFF for Zorro II RAM and reads it through the `rtg` port, slot 2. With the option on it must go through the sound port (slot 1), which needs a bank bit: `audAddr` 24 bits wide,
  the bank at `sdram_ctrl.v:862-863`, and `aud_slot1req` (`:589`) comparing slot 2 with that bank. About 5 LUTs.
- **EAGA's S08** plans "the SDRAM port again", which is slot 2 as well: right for the Zorro III board, **wrong for any chip RAM, the low 2 MB included, already without G02**. Pictures in chip RAM must be fetched
  in slot 1, behind the chipset. A 640x360 picture with 16 bits at 60 Hz takes 1.7 of the 7.1 million rounds a second (calculated). To be put into S08.

**Considered and not taken:** all 8 MB in bank 1. The bank would then not depend on Agnus's address, but the host writes the boot picture into chip RAM in bank 0, and switching would lose the low 2 MB.
It stays in reserve if the timing fails.

## 4. The design

**The option.** `config.autofire` bit 7, the last free bit there (`config.h`): 0 in every old file. It goes out as bit 1 of the memory command's second byte (`osd.c:133`), which an older core ignores and an
older firmware sends as 0. In the core `userio_osd.v` takes it over under reset like the rest of the memory settings (`:98-107`). `minimig.v` makes the one signal that everybody uses:
`chip8m = CHIP8M && option && AGA && memory_config[1:0] == 3`, in a register. `CHIP8M` is a build parameter, default 0. In the menu: a fifth value "8.0 MB" of Chip RAM.
All capability bits are in use (`userio_osd.v:684`); a free bit of status byte 14 tells the firmware whether the core has it.

**Speed.** The CPU's access above 2 MB takes a chip slot: 7 MB/s, like the low 2 MB, not the speed of the Zorro II RAM that lay there. Going round the chip bus is what Turbo chip RAM did; that was removed because the
chipset could read before the CPU's write had landed (`minimig.v:607`). Programs find their fast RAM in the DDR3 and the SDRAM Zorro III board, 256 MB, as before.

**Off = today's logic, clock for clock.** All changes on the way from Agnus to the SDRAM are combinational: no access moves by a clock, on or off. The new bits of Agnus's registers are masked once, at the output. Proof:

| Part | How | Result |
|---|---|---|
| Agnus + gary + bank mapper + SRAM bridge, with `chip8m` = 0 | yosys, by induction: all common registers and every output equal to today's | P: 2744 of 2744 cells. Wrong on purpose (`chip8m` = 1): 30 not equal |
| `sdram_ctrl` with bit 23 = 0, the image's parameters | the same, as in `sim/sdram_ctrl_ab/formal.sh` | P: 1312 of 1312 cells, with the snoop address judged only while its strobe is high. Wrong on purpose: bank from bit 22, snoop without bit 22: both found |
| Agnus alone, seed 1 | G01's `sim/agnus_ab`, `G02=1` | S: no difference in 45.4 million clocks, all 2407 coverage points; with the option on as well (bits 22-21 free there) |
| autoconfig, userio, `region()` of the core, the decode in `TG68K.vhd` | the same way, in tasks 1 to 5; the VHDL through GHDL to Verilog | to do |

One output does differ: `snoop_addr_out` bits 25-23 in rounds that are not the chipset's (the CPU's, the sound's). The strobe is low then, and its three users (`ap68080_snoop.sv`, `ap68040_minimig.sv:328`,
`TG68K.vhd:1938`) look at the address only with the strobe. **Look at the number of cells, not only at "proven"**: a first run said so with 2 cells, because the file list was wrong and both sides were empty.
The proof covers the logic, not the FPGA's timing; for that the image must meet timing, as always. With `CHIP8M` = 0 the result of the synthesis must be the same netlist as before.

**Cost** (Y, for Agnus, gary, bank mapper and bridge; the rest G):

| | Today | With the option | More |
|---|---:|---:|---:|
| LUTs, logic | 1584 | 1648 | 64 |
| LUTs as memory (RAM32M x 4) | 100 | 112 | 12 |
| Flip-flops | 754 | 762 | 8 |
| Carry chains (CARRY4) | 86 | 97 | 11 |
| Block RAM, DSP | 0, 4 | 0, 4 | 0 |

Option, autoconfig, CPU decode, `region()` and Natty: 25 to 50 LUTs and some 10 flip-flops (G). **Together about 100 to 130 LUTs**, less than the plan's 150 to 350.

**Timing.** The path C01 repaired (Agnus's bus decision -> address -> `sdram_ctrl`) gets the new select in it: bits 22 and 21 of the address decide about `sel_chiphi`, which goes to the bank and the enable.
Longest path in cells from a register or input, by yosys (LUTs and MUXF counted alike, no routing): SRAM address 14 before and after; `oe`, `we`, `bhe` 13 -> 14; the new bank bit 13; `cpu_data_in` 13 -> 16
(it holds `sel_bank_1 & ~chip8m` and the wider select). So one level more in the enable, none in the address.
Images n1a/n1b have no chipset path into the SDRAM among the worst any more (+0.027 / +0.085 ns overall). If it returns: mask the two bits where the pointers are written instead of at the output, or
the bank 1 layout of section 3. **Vivado decides, not yosys.**

## 5. Tasks, in this order

Tasks 1 to 5 leave Agnus alone, and each can be merged on its own: with the option on, the CPU has the memory and the DMA does not reach it, and the Amiga program refuses it (its blitter test).

| # | What | Files | Test |
|---|---|---|---|
| 1 | Option, build parameter, menu, status bit | `userio_osd.v`, `userio.v`, `minimig.v`; firmware `config.h`, `osd.c`, `menu_model.c`, `ui_tabs.c`, `config.c:242` | the firmware's `ui_test`; old config file = off; one-byte command = off |
| 2 | Autoconfig without the Zorro II board | `minimig_autoconfig.v:219`, one line | `sim/autoconfig`: option x Fast RAM x "DDR3 only"; the other boards at the same addresses as today; off: same output as before |
| 3 | gary, bridge, SDRAM bank, snoop address | `gary.v`, `minimig_sram_bridge.v`, `sdram_ctrl.v:228,1093,1095` | proofs of section 4; `sim/chip32` with the CPU in $200000-$7FFFFF and DMA beside it; a check in it that slot 2 never has bank 1; wrong on purpose: `dbs` forgotten, bank always 0, snoop with bit 23 |
| 4 | CPU: `sel_chip`, the option held at reset; the core's `region()` | `TG68K.vhd:1336`, `minimig_virtual_top.v:1153`, `ap68080.sv` (core repository) | `sim/ap080_port`; dirty Zorro II lines over a reset that switches the option; code above 2 MB, overwritten by the CPU and by a snooped write |
| 5 | `Chip8M` for the Amiga | `amiga_sw/Chip8M` | in FS-UAE with 8 MB (its own entry must be taken out for this) and 2 MB; Kickstart 3.1 in `sim/kick`: on a 2 MB Agnus it must refuse |
| 6 | **Agnus** (Paul, 2026-12-31: "8mb first, after that repairs") | eight files, 70 lines | `sim/agnus_ab` with `G02=1`, off and on, and its mutants; `sim/agnus_uae` with a new program: Copper list, bitplanes, sprites, sound, disk and blits above 2 MB and across $200000, UAE set to 8 MB |
| 7 | Natty through slot 1 (if A01 is merged) | `natty_mem.v`, `sdram_ctrl.v:589,862,863,867` | `sim/natty/port.sh` with samples above 2 MB, chipset busy in bank 1 |
| 8 | Image; board: ChipCoh and AmigaTestKit with option off and on, a demo that fills chip RAM | - | the coordinator |

**What changes in Agnus (task 6).** Widths only, and one mask; no condition, no state and no slot changes. None of it touches G01's differences D1 to D6: keep their repairs in other commits.

| File | Lines | Change |
|---|---|---|
| `agnus.v` | 67; 95; 143, 146, 148, 150, 152, 154 | `address_out` a wire `[22:1]`; new input `chip8m`; six address wires `[22:1]` |
| | 183; 196, 206, 216, 226, 236, 246, 256, 266 | the priority choice writes `address_mux`; `assign address_out = {address_mux[22:21] & {2{chip8m}}, address_mux[20:1]};` |
| `agnus_audiodma.v` | 48, 61, 63-65, 82, 132, 138, 143 | `[20:..]` -> `[22:..]`, `data_in[4:0]` -> `[6:0]` |
| `agnus_diskdma.v` | 19, 28, 57, 63 | the same |
| `agnus_spritedma.v` | 101, 111, 122, 175, 178, 179, 188 | the same |
| `agnus_copper.v` | 74, 95, 97, 142, 144, 159, 161, 197, 199, 201 | the same |
| `agnus_bitplanedma.v` | 45, 80, 81, 107, 197, 207, 479, 481, 483 | the same; in 479 and 481 the modulo's sign `{5{..}}` -> `{7{..}}` |
| `agnus_blitter.v` | 96 | the same |
| `agnus_blitter_adrgen.v` | 19, 44-46, 49, 55, 56, 62, 69, 115, 117 | the same; in 115 and 117 the modulo's sign |

`gary.v:53` becomes `[22:1]` in the same commit; until then task 3 feeds it `{2'b00, ...}`.

## 6. Open questions

1. **ECS too?** UAE allows it. Recommendation: no, AGA only; one case less to test.
2. **The 2 MB at $800000-$9FFFFF, unused with the option on:** offer them as a Zorro II board? No: slot 2 would then use bank 1, against the rule of section 3.
3. **Code above 2 MB in the instruction cache** (the core's part of task 4)? Yes, but as the last step: it works without, and it is a change in the core repository.
4. **Add the memory by itself at boot**, without the Amiga program? No: that needs a boot ROM of ours; and what boots before the Startup-Sequence is just what wants 2 MB.
5. **Is there a program that needs it?** None was found (backlog, 2026-10-11). Uses: many or large AGA screens, long samples, EAGA pictures in chip RAM. Recommendation: do tasks 1 to 6 as planned, S08 only after a look
   at section 3.
6. **Does EAGA's S08 stay?** With slot 1 as the only way it competes with the blitter and the CPU. Recommendation: measure in `sim/rtg_vram` first; it was marked as "may be dropped" already.

Not looked at: how a Vampire puts its larger chip RAM into the memory list, the other board targets (`minimig_mist_top.v` keeps the 2 MB; its `ram_address` must not get wider).

## 7. What was built (tasks 1 to 7), and how it was checked

**Different from the design:**
- *Snoop address.* `sdram_ctrl.v:228` stays as it is. The chipset's round now stores `slot1_addr` without the bank bit, so the snoop has the Amiga's address by itself, and the exception of section 4
  ("one output does differ") is gone: `sdram_ctrl` is the same machine without any condition but bit 23 = 0.
- *Reset.* The option is **not** held with the boards. The held Zorro II board goes before it in `TG68K.vhd` (`sel_ram` before `x_c32`), so the dirty lines reach the SDRAM.
- *Natty* (task 7). With the option on everything below $01000000 goes through the sound port, not only $200000-$7FFFFF: $800000-$9FFFFF, where nothing is then, is the same bank 1, and slot 2 must
  not open it.
- *`sel_chipram`* (Turbo chip RAM, always off today) ends at 2 MB: the SDRAM port's own address for the range above is right too, but that way round the chip bus is the one that was removed.

**`CHIP8M` = 0 gives today's machine; so does 1 with the option off** (`sim/chip8m/proof.sh`, yosys, by induction, against ef5f6621 = core-complete without these tasks, with the parameters of the image):

| Leg | Compared points | Result |
|---|---|---|
| the whole `minimig.v` with Agnus, `CHIP8M` = 0 | 13,809 | the same |
| `minimig.v`, `CHIP8M` = 1, option off | 13,809 | the same |
| `sdram_ctrl`, bit 23 = 0 | 1,079 | the same |
| `TG68K.vhd` (GHDL to Verilog), `chip8m` = 0 | 2,890 | the same |

Blocks that stay black boxes, and the memories, are compared at their inputs too (`expose -evert`); an earlier version did not do that, and a planted fault in `TG68K.vhd` went unseen. So one input
of each box was tied to 0 in turn: 21 of 21, 6 of 6 and 2 of 2 were found. `proof.sh cover` goes through every input bit of every box and memory (2,196, 546 and 212 bits): compared, or the same constant or input on
both sides; the only undefined ones are the clocks of memory reads that have no clock. Nine faults in the changed lines (Agnus's address, a modulo's sign,
gary, autoconfig, userio, the SDRAM's bank for the chipset and for the sound port, snoop, CPU decode) were all found. With `CHIP8M` = 0 the flattened `minimig.v` has
the same flip-flops, carry chains and multipliers as before; of its 244,000 gates before LUT mapping 5 come out otherwise (4 AND less, 1 OR more), so it is the same machine, but not letter for letter the same netlist.
Agnus alone, with its input at 0, has the same number of gates of every kind. `minimig_virtual_top.v` itself is not proven: its changed lines are wires, read by eye and run in `sim/kick`.

**Simulated:**

| Bench | What | Result |
|---|---|---|
| `sim/chip32` (`SIM=vl`) | gary, bridge and SDRAM with CPU and DMA addresses over all 8 MB, the slot rules, the four blocks and the ROM apart, 1,885 snoops | `hi`, `hi_fast` pass; three planted faults found; T1-T7 with 2 MB as before |
| `sim/autoconfig`, `sim/osd_status` | no Zorro II board; the option's bit and an old configuration | pass; faults found |
| `sim/ap080_port` | the port of the CPU, with long cycles above 2 MB; code there, over every 2 MB border and written over by the CPU | pass; faults found |
| `sim/kick/chip8m.sh` | the program `Chip8M` itself on the real chipset: option on and off, with a Zorro II board, ECS, 1 MB of chip RAM, started by the Workbench | 14 legs pass; the option without its condition for AGA or for 2 MB is found |
| `fw/ctrl/test` | the menu; the two bytes that really go to the core | pass; the option's bit cut off is found |
| `sim/kick/memtest.sh` (`c8_*`) | the whole system with the AP68080: every memory, interrupts, 8 kinds of reset, and the option switched on at a reset with dirty Zorro II lines | 4 legs pass; found: dropping the Zorro II board too early (test 12), the top megabyte over the Kickstart, and the CPU without the option (right data, but 16-bit cycles) |
| `sim/agnus_ab` | Agnus against the one before, clock by clock, option off and on, seeds 1, 201-203; the new bits by a rule for each of the 26 pointers | no difference in 45.4 million clocks each, all 2,407 coverage points; 28 of 28 planted faults in the new bits found |
| `sim/agnus_uae/chip8m.sh` | the whole chipset against UAE with 8 MB: 16 kinds of blits, Copper lists, bitplanes, sprites, sound over every 2 MB border, FMODE 0 and 3 | bitplanes, sprites, Copper and all 17,950 blitter slots the same; two planted faults found. Sound: see below |
| `sim/natty/port.sh` | Natty and CD audio on the sound port, the chipset in both banks, samples over $400000 and $800000; the two slots never have the same bank. All samples below $01000000 share the one sound port then, so the 8 MB legs have the chipset in half of its slots (`doc/natty.md`) | 5 legs pass; the 6 new faults and the 13 old ones found |
| `sim/kick/natty.sh chip8m` | the whole system: the CPU writes a sample over $400000, Natty plays it | 360 samples, none wrong; without the option as before; `nt8`: `natty_mem.v` without the option is found, because two slots of the SDRAM open one bank |
| `amiga_sw/Chip8M/test.sh` | FS-UAE, 6 legs each on Kickstart 3.1, 3.1.4, 3.2.2 and 3.2.3 | pass |

**Sound against UAE.** Where the Copper switches a channel off and on in every frame, ours is one word further than UAE (332 slots a frame on both sides, 71 lines differ). The same program below 2 MB differs in the same
way, so it does not come from the 8 MB, and nothing was changed for it; Paula's repairs should look at it (it may be UAE's timing of DMACON, U8 in G01's list). Our own two records, above and below 2 MB, are alike in all
182,209 and 74,689 slots, sound included. The disk is not in that program: above 2 MB its pointer is checked in `sim/agnus_ab` only.

**Late writes of the SDRAM port** (`sim/sdram_coherency`): only Turbo chip RAM can show them, which no image has. AGA with 0.5 MB of chip and 0.5 MB of slow RAM does not reach them either: `gary.v` selects slow RAM
for DMA at $080000 there, but chip RAM as well, and in `minimig_sram_bridge.v` that wins, so the chipset reads the low 512 KB again (`slowcells.v`, every 4 KB of DMA addresses with every memory setting).
Another failure there is no Turbo matter: without write combining, as in the image, a CPU reset right behind a write to SDRAM drops it (F5, older than G02, known since C01). `memtest` with the image's
`L2=0 WC=0` did not lose a byte in 18 legs with resets; seed 77 with the
SDRAM's Zorro III board did, and C03 has repaired it.

**What the user must know** (in `amiga_sw/Chip8M/README.md` and the OSD help):
- Fast RAM must be on `maximum`. With less, today's list has only the Zorro II board, which the option takes away: no Fast RAM, no RTG, no network card. So the firmware sends `maximum` while 8.0 MB is on (`ConfigMemory`); the user's own value stays in the configuration and comes back with any other size.
- HRTmon has the chip RAM size from its upload; after a change it takes a Reboot, not a Reset.
- Programs that may fail: "the address is below $200000" as the test for chip RAM, rubbish in the upper pointer bits, `ExecBase->MaxLocMem` (stays 2 MB).
- An MMU library on the AP68040 maps what it finds when it starts; memory added after SetPatch may be missing there. Not tried.

**Cost** (yosys, each module alone, `CHIP8M` = 1):

| Module | LUT before | LUT now |
|---|---|---|
| `agnus` | 1412 + 25 RAM32M | 1471 + 28 RAM32M |
| `gary` | 120 | 141 |
| `minimig_sram_bridge` | 28 | 29 |
| `minimig_autoconfig` | 214 | 235 |
| `userio_osd` | 229 | 226 |
| `natty_mem` | 180 | 185 |
| `sdram_ctrl` | 602 | 595 |

Together some 105 LUTs, 3 RAM32M and 10 flip-flops; single figures move by up to 10 with the order yosys works in (the CPU's decode in `TG68K.vhd` not counted); with `CHIP8M` = 0 nothing. No Vivado run, so nothing is known about timing.

**The core's part of task 4** (AP68080 3d66bbf, branch cc-g02, on S04 = efe262e): a port `chip8m`; `region()` takes $000000-$7FFFFF for chip RAM with it. Code from there may be cached, data from chip RAM never. An older core has no
such port: the define `AP080_CHIP8M`, set by the build and the benches when the core has it, connects it; without it the range is a device, uncached and right.
- *`chip8m` = 0 is the core as before:* the change is inside `region()` alone; old and new `region()` are equal for all inputs (yosys, SAT; a planted fault and `chip8m` free are seen), and the whole core beside the old one, every
  output at every clock, over the directed programs in four memory modes: 652,413,376 clocks, no difference; `t_chip8m`, which switches it on, differs.
- *`chip8m` = 1:* the core's `t_chip8m` (a loop in each 2 MB is fetched once, the CPU's and the chipset's new code runs, data stays uncached, $800000 is no chip RAM; 4 of 4 faults in `region()` found); `sim/ap080_port`'s `code*` legs;
  `sim/kick/memtest.sh` with the blitter writing code above 2 MB while it runs; the fault `snoop8` (the snoop's upper address bits lost) must be found by test 06.
- `region()` is in the path from the miss address to the cache's decision; it has one more input now, so look at the timing.
