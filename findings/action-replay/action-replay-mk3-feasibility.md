# Action Replay Mk III on this core: feasibility

2026-12-16. Read-only study on branch `osd-button` (d494b395). No RTL,
firmware, build or simulation was run. Every `file:line` was read today.
"Unverified" marks what was not checked. Nothing here was tried on the board.

Earlier work: `findings/actionreplay/2026-09-19-action-replay-iii-plan.md`
(written against the old AP68040 and the 832 firmware). Its conclusion still
holds; this document re-checks it against the faster core and the RISC-V
firmware and corrects two of its from-memory AR3 facts (ROM size, reset entry).

## Verdict

**AR Mk III: not worth it. HRTmon: feasible, and it is one missing signal away.**

- The AR3 ROM is 68000 code for an A500 with Kickstart 1.3/2.04. The tree has
  no 68000 core any more; the only CPU is the 68040. WinUAE's own source says
  "AR has problems with 68020+ processors".
- AR3 lives at `$400000-$44FFFF`, which this core gives to Zorro-II fast RAM.
- HRTmon is already in the tree (RTL, loader, menu, key). It gives the same
  benefit (freeze, inspect, disassemble, edit, resume), was written for the
  A1200/A3000/A4000 and is GPL with source (Aminet [5], maintained at
  [9]). Its source has explicit 68040 code: it saves the MMU registers and
  flushes both caches on entry and exit. Paul's reading is right. The core
  needs the cartridge build of it, which neither Aminet nor the repository
  release contains (section 3 and 6).
- **HRTmon does not work today**, by code reading: the freeze key raises
  level 7 and nothing ever takes it away again. See section 2 and 6.

Smallest first step: fix the level-7 acknowledge in `rtl/minimig/cart.v`
(about ten lines, section 5), then press Ctrl+Break on the board.

## 1. How the AR Mk III works

Source: WinUAE `ar.cpp` header comment and code [1], and Jakub Bednarski's
Minimig `ActionReplay3.v` [2], which was in this repository until commit
7cff3aa1 ("removed ActionReplay module (unused)").

| Item | AR3 hardware |
|---|---|
| ROM | 256 KB at `$400000-$43FFFF` [1] |
| RAM | 64 KB at `$440000-$44FFFF` [1] |
| State register | The first 8 ROM bytes are not ROM. `$400001` read: why it froze (0 button, 1 `$BFE001` read, 2 `$BFD100` write, 3 reset). `$400001` write: bit 1 arms the `$BFE001` trigger, bit 0 the `$BFD100` trigger; the write also hides the cartridge again. `$400006` write: overlay off [1] |
| Freeze | Button -> the ROM is overlaid on chip RAM at `$0` -> level 7 interrupt. The CPU reads the level-7 vector from the ROM's offset `$7C`. WinUAE fakes the overlay by copying ROM `$7C` to `VBR+$7C` and restoring it on the `$400006` write [1] |
| Entry at reset | The first chip-RAM write after a reset also fires level 7, so the ROM runs before Kickstart [1]. The ROM checks that the PC is `$FC0144` or `$F80160` (KS 1.3 / 2.04); other Kickstarts need the ROM patched [2]. WinUAE does that patch at load time (`action_replay_patch`) [1] |
| Breakpoints, trace, memwatch | The ROM plants `TST.B $BFE001` stubs in low memory (`$040`, `$130`, `$150`); the hardware fires level 7 when `$BFE001` is accessed by code running below `$400` [2] |
| Custom-register shadow | Every CPU write to `$DFF000-$DFF1FE` is copied to `$44F000-$44F1FF`, so the ROM can read back write-only registers. The emulators also record copper writes [1][2] |
| Checksum | AR3: sum from ROM offset `$7C`, stored in the last longword [1] |

An emulation must reproduce: the two address windows with hide/show, the
state register, the overlay (or a vector override), level 7 with a proper
acknowledge, the reset trigger, the `$BFE001`/`$BFD100` triggers, and the
shadow RAM. `ActionReplay3.v` (269 lines) does all of it except the
`$BFD100` trigger and hiding.

## 2. What the core has today, and the gap

What is there is an **HRTmon** cartridge, not an AR3.

| Piece | Where | State |
|---|---|---|
| Cartridge RTL | `rtl/minimig/cart.v` (207 lines). Window `$A00000-$A7FFFF` (`:109`), level-7 vector override to `$00A1000C` following VBR (`:114`, `:120-123`), custom-register shadow at `$A9F000` (`:192-200`), level-7 request/acknowledge (`:132-152`) | Instantiated at `rtl/minimig/minimig.v:1075`; data into the CPU bus mux at `minimig.v:1371`; `sel_cart` into the bank mapper `minimig.v:1042`, `minimig_bankmapper.v:26`. Not ifdef'd out |
| Level 7 to the CPU | `minimig.v:1102`: `_cpu_ipl = int7 ? 3'b000 : _iplx` | Wired. Level 7 hides all other levels while `int7` is high |
| Vector fetch routing | `rtl/soc/TG68K.vhd:802-822` `sel_nmi_vector`; `:938-940` keeps that read off the RAM routes so `cart.v` can answer it. The faster core reads this vector past its data cache (`lib/AP68040-faster/rtl/ap68040_backend.sv:671-678`, `ap68040_dmu.sv:1516-1524`) | In place, and written with HRTmon/AR in mind |
| VBR | `TG68K.vhd:1566` -> `minimig_virtual_top.v:1299` -> `cart.v:114` | Wired for the faster core |
| ROM load | `fw/ctrl/config.c:206-256` `UploadActionReplay()`: file `HRTMON  ROM`, to `$A10000`, plus the HRTmon config block | Called on every Kickstart load, `config.c:655`, whatever the menu says |
| Menu | `fw/ctrl/ui_tabs.c:320-321` "HRTmon"; `menu_model.c:261` = bit 6 of `config.memory`; `userio_osd.v:105` latches it at once | Works as a setting. Its only use is gating the key: `amiga_keyboard.v:106`, `minimig.v:918` |
| Freeze key | PS/2 `E0 7E` (Ctrl+Break): `ciaa_ps2keyboard_map.v:789` -> `:106-113` -> `amiga_keyboard.v:106`. PS/2 path is the one built: `rtl/soc/openaars_defines.vh:9` | Wired |

### Why HRTmon is dead today (code reading, not tried on the board)

`cart.v` drops `int7` and arms the vector override only on a 68000-style
interrupt-acknowledge bus cycle: all address lines high with `_as` low
(`cart.v:139`, `:149`, `:181-185`).

The 68040 path never makes that cycle. The bridge answers the acknowledge
itself and passes nothing on: `rtl/soc/ap68040_minimig.sv:49-51` and
`:332-335`. (The pipelined core is the same: `TG68K.vhd:1413`, `:1428`
leaves `nmi_ack_toggle` open.)

So after the first Ctrl+Break, with HRTmon enabled:

- `int7` stays high for ever. Levels 1-6 are gone (`minimig.v:1102`).
- `active` is never set, so the CPU gets Kickstart's own level-7 vector,
  not HRTmon's.
- The core takes level 7 again each time the mask drops below 7 while the
  pins still say 7 (`ap68040_backend.sv:1462-1467`).

Expected result: the Amiga hangs. Only a reset clears it (`cart.v:145`).

### Gap to AR3

Missing for AR3: the `$400000`/`$440000` decode, the state register, the
overlay at `$0`, the reset trigger, the `$BFE001`/`$BFD100` triggers, and a
loader for a second ROM. All of it existed in `ActionReplay3.v` and could be
brought back from git history. The same acknowledge fix is needed too.
The RTL is the small part; the ROM is the problem (section 3).

## 3. The 68040 question

No 68000 exists in the tree. `TG68K.vhd:1240` is `g_ap040 : IF true
GENERATE`; the only choices are the pipelined and the faster 68040
(`:1372`, `:1523`). `rtl/tg68k` is gone. The CPU menu shows 68000/010/020
only for cores that have them (`ui_tabs.c:505-518`). So "offer AR3 only in
68000 mode" is not available.

What the AR3 ROM meets on this CPU:

| Assumption in the ROM | On this 68040 | Result |
|---|---|---|
| 68000 3-word exception frame | 4-word frame for interrupts; the trace exception has a 6-word frame | Exit from freeze and every trace/breakpoint return are suspect. I did not disassemble the ROM, so the exact failure is **unverified** |
| Vectors at `$0` | VBR may be moved. The override in `cart.v:114` follows VBR, but the ROM's own planted stubs and vector pokes use absolute low memory | Breakpoints fail when VBR is not 0 |
| Kickstart 1.3 or 2.04 | The machine runs AGA Kickstart 3.x | Reset entry needs the WinUAE-style ROM patch in the firmware, plus a checksum fix [1] |
| OCS/ECS chipset | AGA registers (FMODE, BPLCON3/4) are not handled by a 1991 ROM | Wrong monitor screen out of AGA modes (general knowledge, **unverified** here) |
| No caches, no MMU | Code patched in fast RAM stays stale in the instruction cache. With an MMU library loaded, `$400000` is not mapped | Crashes after poke/trainer; fault on freeze under a 68040 MMU setup |
| `$400000` is free | Zorro-II fast RAM decodes `$200000-$9FFFFF` (`TG68K.vhd:900`) | Fast RAM must be reduced or holed |

Outside evidence: WinUAE: "AR has problems with 68020+ processors. For
maximum compatibility select 68000/68010 and A500 speed" [1]. The ACA500plus
firmware notes say that on 68020+ only the freeze button of AR2/AR3 works;
trace and most other functions do not [3]. FS-UAE's page [4] only lists the
ROMs (Mk II 2.14, Mk III 3.17) and their SHA-1 sums; it says nothing on CPUs.

Mitigations, none attractive:

- Patch the Datel ROM for the 68040. This is reverse engineering a
  closed 256 KB binary, and the ROM cannot be shipped.
- Bring back a 68000 core for an "A500 mode". That is a new CPU option in a
  core that just removed it; far more than a cartridge.

### HRTmon instead (the Aminet package Paul found)

Aminet `dev/debug/HRTmon` [5] is HRTmon 2.22 (8 Oct 1998) by Alain Malek,
GPL since 2.16, sources included. The readme opens with "Have you ever
wanted to get an Action Replay on your A1200, A3000 or A4000?" It was
written on 68020+ machines: 68000/68010 support was added late (2.20), and
2.18 lists an "mmu related problem fixed". The readme does not name the
68040 or AGA in so many words; the A4000 and A1200 are those machines.

It is the same program as the one `cart.v` was built for, but **not the same
file**:

- The Aminet archive holds the AmigaOS version: a `HRTmon` command that
  loads the monitor into RAM from Workbench and hooks level 7. It expects a
  real level-7 button. It is not a ROM image.
- The core wants the **ROM build** that WinUAE carries inside it: the same
  source, continued by Toni Wilen to 2.3x, assembled to run at `$A10000`,
  with the config block the firmware fills in (`config.c:218-246`; the same
  fields as WinUAE's `hrtmon_configure` [1]) and the register shadow at
  `+$8F000` (`cart.v:192`; WinUAE `hrtmon_load` [1]). WinUAE recognises the
  file by an `HRT!` header [1].

### HRTmon source: Wepl's repository [9]

Primary reference from here on. Read at commit 3af8d51 (2021-02-19), source
version 2.39 (`src/HRTmonV2.s:48-49`); the latest release is v2.38
(`hrtmon238.lha`).

**Build.** GNU `Makefile`; on Linux it uses vasm (`vasmm68k_mot`) and needs
the AmigaOS NDK include files in `$INCLUDEOS3` (`Makefile:9-11`, `:46`,
`:78`). Targets: `HRTmon.data` (default), `HRTmon`, `HRTmonPrefs`, `all`
(`Makefile:102-118`). All three are the Workbench version. **There is no ROM
target and no ROM file in the release.**

**The cartridge image** is the same source with three switches set by hand
(`HRTmonV2.s:51-56`):

| Switch | Effect | Line |
|---|---|---|
| `UAE = 1` | `ORG $A10000` | `:59-61` |
| `CARTRIDGE = 1` | output `HRTmon.rom`; first longword is an NMI-RTE address instead of code; no install/remove; no reboot command | `:104-108`, `:194-211`, `:1420-1422` |
| `SAVE_CUSTOM = 1` | read the custom registers from the hardware shadow at `$A9F000` | `:156-162`, `:1387-1396` |

Then assemble as a flat binary (`-Fbin`). The layout matches `cart.v` and
the firmware exactly:

- `HRT!` at offset 4, `bra.w monitor` at offset 12: entry `$A1000C`
  (`HRTmonV2.s:200-208`; `cart.v:123`).
- Config block from offset 20 (`mon_size`) to 41 (`hexmode`), `max_chip` at
  68 (`HRTmonV2.s:214-241`): the bytes `fw/ctrl/config.c:218-246` writes.
- Shadow at `$A9F000` (`HRTmonV2.s:160`; `cart.v:192`).
- All its variables and its stack are inside the image (`:13001-13040`), so
  the window must be writable RAM. It is: SDRAM behind `sel_cart`.

`SAVE_CUSTOM` is 0 in the repository. Whether the MiST and WinUAE builds set
it is **unverified**; with 0 the monitor reads what it can from the chips
and `cart.v`'s shadow is simply unused.

**68040 and AGA.** Explicit in the source:

- CPU type 0-4 and 6 is detected (`:1338`); 68040 and 68060 have their own
  paths.
- On entry on a 68040 it saves ITT0/1, DTT0/1 and TC, then `CPUSHA BC`,
  `CINVA BC`, `PFLUSHA` (`:920-935`). On exit it restores them and flushes
  again (`:1136-1149`). CACR is saved and restored (`:978-981`,
  `:1132-1133`). `ClearCache` does the same flush on demand (`:1309-1329`).
  So code patched from the monitor is not left stale in the caches.
- VBR: read with `MOVEC` (`:972-976`); while the monitor runs VBR points at
  its own table (`:810-812`, `:1242-1257`) and is put back on exit
  (`:1283-1285`). `config_novbr` (`:228`) stops it moving the VBR of the
  running system; the firmware sets it (`config.c:239`).
- AGA: `config_AGA` (`:222`); BPLCON3 and FMODE have defaults in its
  register table (`:769-770`) and are restored on exit (`:1454-1456`). The firmware sets the flag from the
  chipset setting (`config.c:234`).
- 68060 FPU frames are handled (`:3780-3801`).

This needs `MOVEC` to ITT/DTT/TC, `CPUSHA`, `CINVA` and `PFLUSHA` to work in
the core. The faster core is a 68040 with MMU, so they should; I did not
check each one.

**Where to get the image**, in order of least work:

1. Ready-made: `hrtmon_2.37_mist.zip` in `retrofun/minimig-hrtmon` [7]
   (2.37 built as cartridge, with a reboot-command fix), or MiST's
   `HRTMON.ROM` (194 KB, v2.35) [6]. Not downloaded or checked here.
2. Built from [9]. Untested here (no builds were run); `vasmm68k_mot` is
   installed at `/home/paul/bin`, `$INCLUDEOS3` is not set on this machine.
   The MiST build notes [7] use the same recipe with `-m68010`:

   ```
   git clone https://github.com/wepl/hrtmon && cd hrtmon
   sed -i 's/^UAE = 0/UAE = 1/; s/^CARTRIDGE = 0/CARTRIDGE = 1/' src/HRTmonV2.s
   date "+(%d.%m.%Y)" | xargs printf > .date
   vasmm68k_mot -I<NDK>/include_i -I. -Fbin -o HRTMON.ROM src/HRTmonV2.s
   ```

   Add `s/^SAVE_CUSTOM = 0/SAVE_CUSTOM = 1/` to use the register shadow.
   The MiST notes also patch `blk.l` to `dcb.l` for vasm and rename
   `SPRfont.raw`; whether 2.39 still needs that is **unverified**.

The image must end below `$A80000` (448 KB from `$A10000`, `cart.v:109`);
the 194 KB MiST file does.

I did not run HRTmon on a 68040; WinUAE set to 68040 + AGA with its built-in
HRTmon is the quick check. A MiST forum post says fast RAM had to be off for
HRTmon there [8]; **unverified** for this core.

Still open for HRTmon on this CPU: behaviour with a 68040 MMU library loaded
(is `$A00000` mapped?). That is a board test.

## 4. Resources and integration

| | HRTmon (finish) | AR Mk III (add) |
|---|---|---|
| Memory | None new. The 512 KB SDRAM bank at `$A00000` and the 256-word shadow already exist | The same 512 KB bank can hold ROM 256 KB + RAM 64 KB. No block RAM |
| RTL | `cart.v`: acknowledge fix, ~10 lines | ~250 lines back from history, new decode at `$400000`, fast-RAM hole in `TG68K.vhd:900` and autoconfig, `$BFD100` trigger, same acknowledge fix |
| Firmware | Optional: load only when enabled; quieter "not found" | Second loader, Kickstart-dependent ROM patch + checksum, menu entry, config bit |
| ROM | Free, source available | Datel copyright; user supplies it |
| Risk | MMU library case; ROM untested on this core | ROM does not run correctly on a 68040, whatever the RTL does |
| Effort | Hours for the fix, a board session to prove it | Days of RTL, then open-ended ROM work |

Timing is not a concern for either: the cartridge window runs over the
7 MHz chipset bus (`TG68K.vhd:908`, `sel_cart` commented out of the RAM
router), so the monitor code runs at about A500 speed and is never cached.

## 5. Smallest first step

In `rtl/minimig/cart.v` only, no new ports:

- Set `active` on `freeze_req` (today it waits for the acknowledge, `:181`).
- Clear `int7` when the override answers the vector read (`ovr`, `:120`),
  instead of on `int7_ack` (`:149`).
- Drop `int7` and `active` after a timeout, so a missed freeze cannot hang
  the machine.

Then: HRTmon enabled, `HRTMON.ROM` on the card, Ctrl+Break. Check with a
second freeze that level 7 re-arms. A cleaner alternative is a real
acknowledge pulse from `ap68040_minimig.sv:332` (acknowledge at level 7),
at the cost of one signal through four files.

## 6. How to open HRTmon on this board

As the current code has it. **Step 4 does not work today** (section 2).

1. **ROM on the card.** The core needs HRTmon built as a cartridge for
   `$A10000`. Neither the Aminet archive [5] nor the release in Wepl's
   repository [9] contains that file; both hold the Workbench version. Take
   the ready-made `hrtmon_2.37_mist.zip` [7] or build it from [9] with the
   four commands in section 3. Copy it to the SD card with a PC as `HRTMON.ROM` (8.3 name
   `HRTMON  ROM`, `fw/ctrl/config.c:210`). No directory is selected before
   the open, so it is looked up in the firmware's current directory;
   `doc/getting-started.md:49-51` says: the folder of the last opened hard
   disk image, so keep it in the root next to the HDF. The file is not in
   the repository. It must run at `$A10000` (`config.c:214`, `cart.v:123`);
   the firmware copies it there and fills in its config block
   (`config.c:214-246`).
2. **It is loaded at every Kickstart load**, enabled or not
   (`config.c:655`). If the file is missing the firmware prints
   "hrtmon.rom not found!" and carries on (`config.c:251`).
3. **Enable it in the OSD:** the "HRTmon" line, set to "enabled"
   (`fw/ctrl/ui_tabs.c:297`, `:320-321`; bit 6 of `config.memory`,
   `menu_model.c:261`). The help text says it needs a reset; the bit itself
   takes effect at once (`rtl/minimig/userio_osd.v:105`). It only gates the
   key (`rtl/minimig/amiga_keyboard.v:106`).
4. **Freeze: Ctrl+Break (Pause) on the PS/2 keyboard**
   (`rtl/minimig/ciaa_ps2keyboard_map.v:789` and `:106-113`). There is no OSD
   action and no board button for it. **Broken:** the key raises level 7
   (`cart.v:132-148`, `minimig.v:1102`) but the cartridge never sees the
   acknowledge it waits for (`cart.v:139` against
   `rtl/soc/ap68040_minimig.sv:332-335`). HRTmon is not entered and the
   Amiga is expected to hang until reset. Do not try it with a hard disk
   image you care about mounted.

`doc/getting-started.md:36`, `:142` and `doc/workbench-setup.md:255`
describe step 4 as working. They are ahead of the hardware.

## Sources

1. WinUAE `ar.cpp`, header comment and `action_replay_go`, `ar3a`,
   `action_replay_patch`, `action_replay_calculate_checksum`:
   https://github.com/tonioni/WinUAE/blob/master/ar.cpp
2. Minimig `ActionReplay3.v`, Jakub Bednarski 2008-2010:
   https://github.com/mist-devel/mist-board/blob/master/cores/minimig/rtl/minimig/ActionReplay3.v
3. ACA500plus thread, English Amiga Board (search-result summary only, the
   thread itself was not read): https://eab.abime.net/showthread.php?p=1255424
4. FS-UAE Action Replay page: https://fs-uae.net/docs/3/action-replay/
5. Aminet HRTmon 2.22, readme: https://aminet.net/package/dev/debug/HRTmon
6. MiST `HRTMON.ROM` (search-result summary, file not downloaded):
   https://github.com/mist-devel/mist-binaries/tree/master/cores/minimig-aga
7. HRTmon ROM builds 2.32-2.37 and build notes (README read, files not
   downloaded): https://github.com/retrofun/minimig-hrtmon
8. Atari-Forum Minimig thread (search-result summary):
   https://www.atari-forum.com/viewtopic.php?t=32761&start=425
9. HRTmon source, Wepl's repository, commit 3af8d51 (read from a scratch
   clone outside this repository): https://github.com/wepl/hrtmon
