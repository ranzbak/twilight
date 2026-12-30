# RTG review: improvement points (2026-12-19)

Read-and-report review of the Picasso96 RTG of this core (driver `amiga_sw/rtg/minimig.card.asm`, RTL in `rtl/akiko/akiko.vhd`, `rtl/rtg/VideoStream.vhd`, `rtl/soc/minimig_virtual_top.v`, `rtl/sdram/sdram_ctrl.v`, `rtl/minimig/agnus_beamcounter.v`). No code was changed. Nothing here was run on the board; the bandwidth numbers come from the RTL and from two small slot models next to this file (`slot_model.py`, `stripe_model.py`). Where a claim needs the board, the benchmark is named.

Written by a review agent (Fable); saved by the main session, which spot-checked three claims against the code: `WaitVerticalSync` is empty (it is at `minimig.card.asm:943`, not :852-863 as cited below; other driver line numbers may be off by a similar amount), the CPU/RTG bank reservation (`sdram_ctrl.v:455`) and the VTOTAL lock (`agnus_beamcounter.v:250`).

## Queue (Paul, 2026-12-19)

After the HDMI native-scaler plan (S3, S4+S5, S6) is complete, in table order:

1. R1 and R14: board measurements by Paul; their results come first.
2. R2, R3, R4 (RTL bench before a build), R5, R6, R7.
3. R8 only if R1-R4 show the need; R9 after the scaler merge; R10-R12 low priority or optional; R13 not recommended. Each of these is confirmed with Paul before it starts.

## Summary table

Ranked by gain per effort. "Model" = from the slot models, not measured.

| #   | What                                                             | Gain                                                                  | Cost                                                  | Risk     | Recommendation                       |
| --- | ---------------------------------------------------------------- | --------------------------------------------------------------------- | ----------------------------------------------------- | -------- | ------------------------------------ |
| R1  | Measure first: P96Speed at 720p HiColor vs 720p 256-colour       | Confirms the main finding (scan-out starves framebuffer writes)       | None, 15 minutes on the board                         | None     | Do first                             |
| R2  | Use lower-bandwidth modes (720p 8-bit, scaled 16-bit modes)      | Framebuffer write ceiling 4.8 -> 14-20 MB/s (model)                   | Settings file only; needs scaler S3 for scaled modes  | None     | Do, after S3                         |
| R3  | 16 MB SDRAM Zorro III board becomes RTG video memory             | Robust memory, 16 MB for offscreen bitmaps, Z2 RAM no longer starved  | Autoconfig option + driver, ~20 LUT                   | Low-med  | Do; base for R4, R8, R10             |
| R4  | Stripe the video memory over two SDRAM banks                     | 720p16 write ceiling 4.8 -> ~16 MB/s (model, 3.3x)                    | Address wiring only, ~0 LUT; needs R3                 | Medium   | Do with R3, after an RTL bench       |
| R5  | Driver fixes: WaitVerticalSync, SetPanning offsets, memory check | Correctness; no silent garbage screen                                 | Driver only, ~60 lines asm                            | Low      | Do                                   |
| R6  | VBlank interrupt (BIF_VBLANKINTERRUPT)                           | P96 synchronised flips, double buffering                              | Driver only, ~25 lines                                | Low      | Do with R5                           |
| R7  | Hardware mouse sprite                                            | No pointer flicker, no save/restore through the slow path             | ~150-250 LUT, 0-1 BRAM, driver 4 hooks                | Low-med  | Worth it                             |
| R8  | Hardware fill and copy (FillRect, BlitRect)                      | Fill ~4x, scroll ~2.5x at 720p16; more with R4                        | ~500-800 LUT, 1 BRAM, sdram_ctrl change, driver       | High     | Only after R1-R4 show it is needed   |
| R9  | RTG gets its own CRTC (off BEAMCON0)                             | System timing stays PAL; removes the VTOTAL lock and per-frame fight  | ~150-250 LUT, driver, scaler input mux                | Medium   | Later, after the scaler merges       |
| R10 | Stride, start offset and split (panning, screen dragging)        | Autoscroll screens, dragging between RTG screens                      | ~100-200 LUT, driver; needs R3 for dragging           | Medium   | Low priority                         |
| R11 | 16-byte write bursts for the CPU (write combining)               | Sequential fills up to 4x; all SDRAM fast RAM benefits                | sdram_ctrl + cpu_cache_new rework                     | High     | Not now                              |
| R12 | 32-bit true colour modes                                         | True colour up to about 960x540 / 800x600 (scaled to 720 lines)       | ~60-100 LUT, driver; needs R3                         | Medium   | Optional                             |
| R13 | Framebuffer in DDR3                                              | Frees the SDRAM; 32-bit 720p possible                                 | New DDR3 port/controller work, weeks                  | High     | Not recommended now                  |
| R14 | Verify the VTOTAL lock on RTG-to-RTG mode changes                | Finds a probable bug                                                  | Board check, 10 minutes                               | None     | Do with R1                           |

## Key findings

1. **The scan-out starves CPU access to the framebuffer.** The framebuffer is in Zorro II fast RAM, which is all in SDRAM bank 1. The scan-out reads it in slot 2 with first priority, and the CPU is kept out of slot 1 for the same bank while a fetch is pending. At 1280x720 16-bit the scan-out needs every round of the active line. The CPU gets the framebuffer bank only in blanking: about 17% of the rounds, a ceiling of about 4.8 MB/s for writes (27.8 MB/s with RTG off). This also slows everything else in the 8 MB Zorro II board.
2. **The driver is the 2020/2021 bare-bones one.** No blitter, no sprite, no vblank interrupt, an empty `WaitVerticalSync`, `SetPanning` ignores the offsets, three pixel formats. Its source says so: "0.1 - Cut down to the bare bones" (`minimig.card.asm:13`).
3. **RTG timing rides on the AGA beam counter.** BEAMCON0's DUAL bit is the RTG enable. This works but is fragile: the driver rewrites the beam registers every frame, VTOTAL is locked while RTG is on, and a mode that is not 50 Hz changes the system's VBlank rate.
4. **Paul's option (the 16 MB SDRAM Zorro III board for RTG) is the best structural step.** It costs almost no logic, removes the fragile memory allocation, and opens bank striping (R4), which the model puts at 3.3x the write ceiling at 720p16.

---

## Part 1: comparison with standard RTG implementations

### What this core has

Driver hooks set in `InitCard` (`minimig.card.asm:455-486`): SetSwitch, SetDAC, SetGC, SetPanning, CalculateBytesPerRow, CalculateMemory, GetCompatibleFormats, SetColorArray, SetDPMSLevel, SetDisplay, SetMemoryMode, SetWriteMask, SetReadPlane, SetClearMask, WaitVerticalSync, SetClock, ResolvePixelClock, GetPixelClock. Flags: BIF_INDISPLAYCHAIN and BIF_CACHEMODECHANGE (`:451`, `:548`). Formats: CLUT, R5G5B5, R5G6B5 (`:438-440`). The blitter and sprite hooks are behind `HasBlitter` / `HasSprite`, both commented out (`:39-41`), and the routines they name do not exist in the file.

Hardware registers (`akiko.vhd:165-190`): framebuffer address (bits 25:4, so 16-byte aligned), a control word (CLUT, extend, vblank end, pixel clock divider), a 15/16-bit select, and a 256-entry CLUT at `$B80400`. That is all. There is no width, height or stride register, no sprite, no interrupt.

### What the others offer

| Feature                            | This core                         | MiSTer Minimig                                                  | WinUAE uaegfx (from memory) | MNT ZZ9000 (from memory)  |
| ---------------------------------- | --------------------------------- | --------------------------------------------------------------- | --------------------------- | ------------------------- |
| Depths                             | 8, 15, 16                         | 8, 15, 16, 24, 32                                               | 8, 15, 16, 24, 32           | 8, 16, 32                 |
| Video memory                       | 4 MB AllocMem'ed from Zorro II    | 8 MB window in DDR3, own Zorro III board since November 2026    | Own Zorro II/III board      | Own Zorro board           |
| Width/height/stride registers      | No (fetch is contiguous)          | Yes (HSIZE, VSIZE, STRIDE)                                      | Yes                         | Yes                       |
| Own display timing                 | No, AGA beam counter              | Scaler reads the framebuffer directly                           | Host                        | Yes                       |
| Fill / copy acceleration           | No                                | Yes on recent cores (`rtg_blit.v`: fill, copy, line, template, planar) | Yes                  | Yes (ARM)                 |
| Hardware sprite                    | No                                | No                                                              | Yes                         | Yes                       |
| VBlank interrupt                   | No (chipset VERTB server only)    | No                                                              | Yes                         | Yes                       |
| Panning (XOffset/YOffset)          | Ignored                           | Display start supported                                         | Yes                         | Yes                       |
| Screen dragging (split)            | No                                | Not found                                                       | Yes                         | Yes                       |

Sources: MiSTer README and RTL (<https://github.com/MiSTer-devel/Minimig-AGA_MiSTer>, `rtl/rtg.v`, `rtl/rtg_blit.v`, `docs/rtg_blitter.md` in that repository); a third-party driver's description of the MiSTer hardware (<https://github.com/lainejones/PrismRTG/pull/32>: "The hardware has no blitter, sprite or vertical blank", written before the blitter); ZZMiSTerRTG (<https://github.com/georgemog/ZZMiSTerRTG>); the P96 driver documentation (<https://wiki.icomp.de/wiki/P96_Driver_Development>). The uaegfx and ZZ9000 columns are from memory and were not re-checked against source in this review.

A sibling of this driver exists in <https://github.com/m1nl/icepi-zero-minimig> (`amiga_sw/rtg`). Its README describes a `VIDEOMEMORY` tooltype, an explicit stride, programmable viewports, 1x/2x/3x pixel repetition, screen dragging by split, and a test bench that runs the driver callbacks against a simulated core. It still has no blitter and no sprite. It is the closest thing to reuse for R5 and R10; its source was not read.

One reference point for what acceleration buys: ZZMiSTerRTG publishes 640x480 numbers against the unaccelerated MiSTer driver. RectFill 320x200: 4.3x (8-bit) and 6.5x (32-bit). ScrollRaster 320x200: 3.4x and 4.2x. Text: 1.45x and 1.8x. Lines: 0.84-0.9x (slower).

### Deviations and fragile points in this core

- **`WaitVerticalSync` is empty** (`minimig.card.asm:943-953`). The P96 documentation says it must wait for the blank. Programs that pace themselves on it run unpaced.
- **`SetPanning` ignores XOffset and YOffset** (`:716-733`) and does not store them in `bi->XOffset` / `bi->YOffset`, which the documentation requires. Screens larger than the display cannot scroll.
- **No stride.** `VideoStream.vhd` reads the framebuffer as one contiguous stream from the base address. A bitmap wider than the displayed line cannot be shown. The base is 16-byte aligned (`akiko.vhd:169-171`, `minimig_virtual_top.v:551`).
- **`SetSwitch` and `SetDisplay` do not touch the hardware** (`:571-602`, `:818-821`). RTG is switched on by the VBlank server writing BEAMCON0 with DUAL set, every frame, while `MoniSwitch` is on (`:1227-1243`, `SetHardware` at `:1305-1333`). It goes off only when the OS next writes BEAMCON0 itself. This is a per-frame race with graphics.library, not a switch.
- **VTOTAL is locked while RTG is on** (`agnus_beamcounter.v:250`), and `SetHardware` writes VTOTAL before BEAMCON0. So a change from one RTG mode to another with a different line count keeps the old VTOTAL unless the OS happened to clear DUAL in between. Whether it always does could not be determined from the code. See R14.
- **System timing follows the RTG mode.** The chipset's vertical blank is the RTG frame. The older modes in `doc/workbench-setup.md:112-121` run at 55 and 57 Hz, so VBlank-based timing (timer.device's VBlank unit, CIA-A TOD) runs 10-14% fast in those modes. CIA-B TOD counts lines, at 37.7 kHz instead of 15.6 kHz. The tuned 720p50 mode keeps 50 Hz.
- **Line length in 16-pixel steps.** The driver converts the timing to colour clocks (`:627-668`), so a line is a multiple of 16 pixels at 56.72 MHz (`doc/workbench-setup.md:140-142`).
- **Framebuffer memory is a plain `AllocMem`** of 4 MB (`:338-365`), first with MEMF_24BITDMA, then any fast RAM. If the fallback lands in DDR3 the display reads something else, without an error (`doc/workbench-setup.md:160-163`, `:247-251`).
- **Two manual MMU-Configuration lines** are needed: the register window, and write-through for the Zorro II board (`doc/workbench-setup.md:75-98`). The MiSTer third-party driver maps its windows itself.
- **`ScreenToFront` is patched** with SetFunction (`:423-430`) and never restored in `Expunge` (`:268-298`). Harmless while P96 keeps the card open.
- **CLUT modes sit one pixel right** of HiColor ones (`pal_to_hd_upsample.sv:57-60`). This belongs to the scaler work.

---

## Part 2: performance

### Where the pixels come from

- The SDRAM controller runs one 16-phase round per 7.09 MHz chipset cycle at 113.44 MHz. Each round has two slots on different banks; a read slot moves 8 words (16 bytes), a CPU write slot 2 words (4 bytes) (`sdram_ctrl.v:800-818`, write at `:683-699`). So 113 MB/s per slot for reads, 28 MB/s for writes.
- Slot 1 priority: chipset, refresh, CPU write, CPU read, audio, host (`:558-648`). Slot 2: RTG, CPU write, CPU read (`:705-737`).
- The scan-out is `VideoStream` (`rtl/rtg/VideoStream.vhd`): a 512-word FIFO in one block RAM, filled 8 words per slot-2 burst, requesting whenever a 16-word block is free (`:50`, `:57`).
- **The reservation:** while the scan-out has a request pending, the CPU may not use slot 1 for the same bank (`sdram_ctrl.v:455`, `:460`, used at `:587` and `:603`). Without it a CPU access in slot 1 would block the RTG fetch in slot 2 (`:465`).
- The framebuffer is in Zorro II RAM, SDRAM bank 1; chip RAM and Kickstart are bank 0, the Zorro III SDRAM board is banks 2 and 3 (`doc/MemoryMap.txt`).

### Scan-out demand per mode

One read burst per round is 113.4 MB/s. The model runs a CPU that always has a write pending; "write ceiling" is 4 bytes times the rounds it gets. The chipset's use of slot 1 is not modelled (it only affects other banks).

| Mode (total raster, pixel clock)          | Scan-out, share of rounds | CPU share, framebuffer bank | Write ceiling | Line-fill ceiling |
| ----------------------------------------- | ------------------------- | --------------------------- | ------------- | ----------------- |
| RTG off                                   | 0%                        | 98%                         | 27.8 MB/s     | 111 MB/s          |
| 1280x720 16-bit (1504x754, 56.72 MHz)     | 81% (92 MB/s)             | 17%                         | 4.8 MB/s      | 19 MB/s           |
| 1024x768 16-bit (1279x802, 56.72 MHz)     | 77%                       | 21%                         | 6.1 MB/s      | 24 MB/s           |
| 800x600 16-bit (1280x768, 56.72 MHz)      | 49%                       | 49%                         | 14.0 MB/s     | 56 MB/s           |
| 1280x720 8-bit (2496x757, 113.44 MHz)     | 49%                       | 49%                         | 14.0 MB/s     | 56 MB/s           |
| 1280x720 8-bit (1504x754, 56.72 MHz)      | 41% (46 MB/s)             | 57%                         | 16.3 MB/s     | 65 MB/s           |
| 960x540 16-bit (about 1328x569, 37.8 MHz) | 46%                       | 52%                         | 14.8 MB/s     | 59 MB/s           |
| 800x600 16-bit (about 1008x625, 28.4 MHz) | 38%                       | 60%                         | 17.0 MB/s     | 68 MB/s           |
| 640x480 16-bit (about 1088x517, 28.4 MHz) | 27%                       | 71%                         | 20.1 MB/s     | 80 MB/s           |

CPU accesses to any other fast-RAM bank keep one slot per round in every mode (98%, 27.8 MB/s write ceiling): the scan-out only costs them slot 2. The FIFO never ran below 464 of 512 words in the model, so the scan-out itself is safe.

These are ceilings of the memory system. The CPU side has its own limit, not derived here: an older xSysInfo run on this core measured 16 MB/s for fast RAM (`findings/chip32/results.md:111`, at 38 MHz). So at 720p16 the memory limits (4.8 MB/s), and in the low-bandwidth modes the CPU probably does.

### What this means for common operations at 1280x720 16-bit

Everything is done by the CPU through Picasso96's software routines. A full screen is 1.84 MB.

- **Fill the screen:** 1.84 MB at 4.8 MB/s is about 0.38 s at best.
- **Scroll the screen:** each 16 bytes cost one read slot and four write slots, so about 3.8 MB/s: about 0.5 s, 2 frames per second.
- **Move a 640x400 window:** 512 KB, about 0.13 s.
- **Text:** many small writes; the same 17% duty applies to each.
- **Mouse pointer:** a soft sprite. Each move saves and restores the background through the same path, and the pointer is removed and redrawn around drawing under it.
- **Programs with data in Zorro II RAM** get the same 17% of rounds for cache fills. `DDR3First` moves most programs to DDR3, which avoids this.

With RTG off the same operations have 5.8x the memory ceiling. A blitter in the FPGA does not escape this either: it needs the same bank in the same rounds (see R8).

---

## Improvement points

### R1. Measure first

- **What:** on the board, run P96Speed (or any fill/scroll benchmark) on three screens: 1280x720 HiColor at 56.72 MHz, 1280x720 256 colours at 56.72 MHz (1504x754), and 640x480 HiColor at 28.36 MHz. Also xSysInfo's memory speed with its screen on each.
- **Expected:** fills and scrolls several times faster per byte on the 8-bit and 640x480 screens than on 720p HiColor. If the three are within about 1.5x of each other per byte, the CPU side is the limit and R4, R8 and R11 lose most of their value.
- **Cost:** none. **Recommendation:** do it before deciding on R4 and R8.

### R2. Lower-bandwidth modes

- **What:** offer modes that need fewer fetch rounds: 1280x720 in 256 colours at 56.72 MHz (41% of rounds instead of 81%), and 16-bit modes below 720 lines that the scaler enlarges (960x540, 800x600, 640x480).
- **Gain:** write ceiling 4.8 to 14-20 MB/s (model), with no RTL.
- **Cost:** entries in `Picasso96Settings`. The scaled modes depend on the scaler rewrite's S3 stage (every RTG mode scaled to 720 lines); today they show small or cut.
- **Recommendation:** do it once S3 is in.

### R3. The 16 MB SDRAM Zorro III board becomes RTG video memory (Paul's option)

- **What:** board 1 (`$40000000`, 16 MB, SDRAM banks 2 and 3, 8 MB each) stops being fast RAM and becomes the card's video memory. The driver takes its base and size from the board instead of `AllocMem`.
- **What already works:** the hardware can show a framebuffer there today. `SetPanning` maps a `$40xxxxxx` address to SDRAM bit 24 (`minimig.card.asm:716-726`), and the fetch address is 25 bits (`minimig_virtual_top.v:551`).
- **Gain:**
  - Memory is fixed. The "FAST must be Maximum" rule and the silent fallback into DDR3 go away.
  - 16 MB instead of 4 MB: room for offscreen bitmaps on the card (P96 keeps them there once BIF_BLITTER is set), several screens, double buffering. A 1280x720 16-bit screen is 1.84 MB.
  - Zorro II RAM (bank 1) is no longer starved while a 720p16 screen shows; it gets one slot per round again.
  - It makes R4 possible, and R8, R10 and R12 practical.
  - On its own it does **not** raise the write speed into the visible framebuffer: the one-burst-per-bank-per-round limit moves with it.
- **What changes:**
  - Autoconfig (`rtl/minimig/minimig_autoconfig.v` and its ROM): board 1 is offered without the "add to the memory list" flag and with its own product ID, selected by a setting.
  - Firmware: one OSD item on the Memory page, "SDRAM Z3 board: Fast RAM / RTG", stored in the configuration.
  - Driver: `FindCard` uses `FindConfigDev`, sets `MemoryBase` and `MemorySize` from the board, and keeps the `AllocMem` path when the board is not found.
  - `sdram_ctrl`: nothing. The TG68K.vhd decode (`sel_z3ram`, `TG68K.vhd:898`) stays.
  - Caching: the CPU must not hold framebuffer writes back (copyback). Today that is a manual MMU-Configuration line for Zorro II. For the new board it has to be checked what mmu.library does with a Zorro III board that is not memory (not checked). The safest form is to force write-through for that window in the CPU bridge, so no MMU line is needed.
- **What is lost:** 16 MB of SDRAM fast RAM. With DDR3 there are 256 MB left, so nothing in practice. DDR3 is only on this board: the other tops (`minimig_mist_top.v`, `minimig_de10lite_top.vhd`, `minimig_de0_nano_top.vhd`) have none and are not built at present. With the setting at "Fast RAM" (the default, and the only value where `haveddr3` is false) they behave as today, and the driver's fallback keeps RTG working there from Zorro II memory. "Boards: DDR3 only" removes board 1 today (`doc/workbench-setup.md:207-209`); in RTG mode it should stay offered. Vendor-neutral: yes, no device primitives.
- **Cost:** about 20 LUT, firmware menu item, about 60 lines of driver.
- **Risk:** low to medium. The doc notes that the Zorro III boards depend on the configuration's CPU field (`doc/hardware.md`, "unverified"); the autoconfig chain needs its bench (`sim/autoconfig`) rerun.
- **Recommendation:** do it. It is the base for the rest.

### R4. Stripe the video memory over the two banks

- **What:** inside the video memory, let one address bit (for example bit 12, 4 KB stripes) choose between bank 2 and bank 3. The scan-out then alternates banks as it sweeps, and the CPU can use slot 1 for the bank the scan-out is not in. The existing bank checks in `sdram_ctrl` do the rest; the change is the same bit permutation in two places, the CPU's SDRAM address (`TG68K.vhd:1220-1225`) and the fetch address (`minimig_virtual_top.v:541-544`).
- **Gain (model, `stripe_model.py`):** at 1280x720 16-bit the CPU's share of rounds for the framebuffer goes from 17% to 53-59%, a write ceiling of about 16 MB/s instead of 4.8 (3.3x). At 1024x768 16-bit, 6.1 to 18.5.
- **Limit found by the model:** 32-byte stripes underrun the FIFO (the reservation does not cover a bank change every second round). 64 bytes and up were clean; use 256 bytes or more.
- **Cost:** wiring, about 0 LUT. No change inside `sdram_ctrl`.
- **Risk:** medium. The model is simplified; this needs an RTL bench of `sdram_ctrl` with `VideoStream` and a writing CPU before a build. The CPU address path is timing-sensitive, but this adds no logic level.
- **Depends on:** R3 (two banks that hold nothing else), R1 (that the memory is the limit).
- **Recommendation:** do it with R3.

### R5. Driver fixes

- **What:**
  - `WaitVerticalSync`: wait on VPOSR/VHPOSR against the programmed blank. The chipset beam counter is the RTG raster, so this is a few lines.
  - `SetPanning`: add `YOffset * BytesPerRow + XOffset * bytes per pixel` to the address and store both offsets in the BoardInfo. Vertical panning then works wherever the row length is a multiple of 16 bytes (all current modes). Horizontal panning stays coarse until R10.
  - `FindCard`: refuse memory the display cannot read (accept only `$200000-$9FFFFF` and `$40000000-$40FFFFFF`) instead of showing garbage; a `VIDEOMEMORY` tool type for the size.
  - Restore `ScreenToFront` in `Expunge`.
- **Gain:** correctness against the P96 documentation; a clear failure instead of a garbage screen.
- **Cost:** about 60 lines of assembler, no RTL. **Risk:** low.
- **Recommendation:** do it.

### R6. VBlank interrupt

- **What:** set BIF_VBLANKINTERRUPT, implement `SetInterrupt` as an enable flag, and `Cause()` the BoardInfo's SoftInterrupt from the existing VERTB server (`minimig.card.asm:1223`). The commented-out code is still there (`:1206-1262`).
- **Gain:** P96's own vertical-blank services (synchronised screen flips, double buffering) work as on other cards.
- **Cost:** about 25 lines, driver only. **Risk:** low; the original author disabled it with "FIXME" (`:532`) without saying why.
- **Recommendation:** do it with R5, test with a double-buffered program.

### R7. Hardware mouse sprite

- **What:** a small overlay in the RTG pixel path (before the scaler): position registers, a 2-bit image in LUT RAM, three colours. Driver: SetSprite, SetSpritePosition, SetSpriteImage, SetSpriteColor and BIF_HARDWARESPRITE.
- **Gain:** the pointer no longer flickers or vanishes during drawing, and pointer moves stop costing framebuffer reads and writes on the starved path. It scales with the picture in the scaled modes.
- **Cost:** about 150-250 LUT, 0 or 1 block RAM, about 100 lines of driver. In the clk_114 domain, away from the failing CPU path. Vendor-neutral.
- **Risk:** low to medium (pixel alignment between CLUT and HiColor modes).
- **Recommendation:** worth it; independent of the rest.

### R8. Hardware fill and copy

- **What:** a small blitter as a third SDRAM client for FillRect and BlitRect, working in 16-byte bursts, with BIF_BLITTER and WaitBlitter in the driver.
- **Gain at 1280x720 16-bit (arithmetic from the model's round shares):** fill about 19 MB/s instead of 4.8 (4x); copy about 9.5 MB/s instead of 3.8 (2.5x). With R4 roughly three times that again. For comparison, ZZMiSTerRTG reports 4.3-6.5x on fills and 3.4-4.2x on scrolling against an unaccelerated driver, and 1.45-1.8x on text with template acceleration.
- **Cost:**
  - About 500-800 LUT and one block RAM for a row buffer.
  - `sdram_ctrl` has no 8-word write: writes are two words because the data bus is busy with the other slot's read (`sdram_ctrl.v:800-818`). A write burst needs a round in which the other slot is not reading. This is the risky part, in a module with a history of subtle bugs.
  - Coherency: the CPU's caches hold framebuffer lines. Blitter writes must invalidate them in `cpu_cache_new` (the chip-write snoop port is the model) and the video memory must stay out of the 68040's data cache.
  - Offscreen bitmaps must be on the card, so R3 first.
  - MiSTer's `rtg_blit.v` is the reference design but not reusable as is: it drives a 64-bit Avalon port into DDR3 with a 16 KiB row buffer.
- **Risk:** high. Timing is tight and the FPGA is at 79% LUT.
- **Recommendation:** decide after R1-R4. If the striped write path gives 16 MB/s, the blitter's extra gain may not justify the risk.

### R9. Own CRTC for RTG

- **What:** horizontal and vertical counters for the RTG raster in the RTG block, programmed through the Akiko registers, instead of BEAMCON0's DUAL bit and the AGA beam counter.
- **Gain:** the chipset keeps PAL or NTSC timing while RTG shows, so system timing no longer depends on the RTG mode. The VTOTAL lock (`agnus_beamcounter.v:250`), the per-frame register rewrite and the 16-pixel line-length step go away. `SetSwitch` and `SetDisplay` become real.
- **Cost:** about 150-250 LUT, a driver rewrite of SetGC/SetSwitch, and a sync mux at the scaler's input (it would take RTG syncs while RTG is on).
- **Risk:** medium. It touches the scaler's input; do not start before the scaler rewrite has merged.
- **Recommendation:** later. It is the clean fix for the fragile points in Part 1, but nothing is visibly broken with the tuned 50 Hz modes.

### R10. Stride, start offset and split

- **What:** a stride register and a word-exact start in `VideoStream` (restart the fetch address per line), and a split line for screen dragging (BIB_VGASCREENSPLIT, SetSplitPosition).
- **Gain:** screens larger than the display with smooth scrolling; dragging one RTG screen over another.
- **Cost:** about 100-200 LUT. A restart per line costs up to 15 wasted bytes per line, negligible. Dragging needs fixed card memory (AllocCardMemAbs), so R3.
- **Risk:** medium (FIFO restart in mid-frame; the icepi-zero sibling documents the same constraint).
- **Recommendation:** low priority unless Paul misses screen dragging.

### R11. 16-byte write bursts for the CPU

- **What:** combine sequential CPU writes into one 16-byte SDRAM write.
- **Gain:** up to 4x on sequential fills and copies into SDRAM, for all fast RAM there, not only RTG.
- **Cost and risk:** the same `sdram_ctrl` write-burst problem as R8, plus a combining buffer in `cpu_cache_new` that must stay coherent with the scan-out and the chip snoop. High risk.
- **Recommendation:** not now. R4 gives a similar factor for RTG at almost no cost.

### R12. 32-bit true colour

- **What:** a 32-bit fetch format (two words per pixel) and the format in the driver.
- **Limit:** one bank delivers 113 MB/s. 1280x720 32-bit at 50 Hz needs 184 MB/s, so it does not fit. 960x540 (104 MB/s) and 800x600 (96 MB/s) fit, with the CPU at 720p16-like duty; the scaler brings them to 720 lines. Packed 24-bit at 720p needs 138 MB/s and does not fit either.
- **Cost:** about 60-100 LUT, driver tables. Needs R3 for the memory.
- **Recommendation:** optional; only if true colour matters to Paul.

### R13. Framebuffer in DDR3

- **What:** move the framebuffer to the DDR3 board and scan out from there.
- **Why not now:** the DDR3 port serves one 16-byte request per about 200 ns through a clock-domain crossing, about 80 MB/s for all clients (`findings/ddr3/ddr3-only-plan.md:141-143`). A 720p16 scan-out alone needs 92 MB/s. It needs a streaming second client with long bursts, which is the new-controller work already assessed there.
- **Gain if done:** the SDRAM is free of RTG; 32-bit 720p becomes possible.
- **Recommendation:** not recommended now. R3 with R4 reaches most of the practical gain on the SDRAM for a fraction of the work.

### R14. Check the VTOTAL lock

- **What:** from a 1280x720 RTG Workbench, open a 640x480 RTG screen (and back), and read the frame's line count (the scaler measures it).
- **Why:** VTOTAL writes are ignored while DUAL is set (`agnus_beamcounter.v:250`); the driver cannot change it on an RTG-to-RTG switch unless the OS clears BEAMCON0 in between.
- **If it fails:** a small fix is to let the driver's write through (for example a VTOTAL register on the Akiko side); R9 removes the cause.

---

## Comparison: where should the framebuffer live?

| Option                              | Scan-out capacity         | CPU write ceiling at 720p16 | Video memory | Work                         |
| ----------------------------------- | ------------------------- | --------------------------- | ------------ | ---------------------------- |
| Today: Zorro II RAM, bank 1         | 113 MB/s                  | 4.8 MB/s (model)            | 4 MB         | None                         |
| R3: SDRAM Z3 board, banks 2 and 3   | 113 MB/s                  | 4.8 MB/s (model)            | 16 MB        | Small                        |
| R3 + R4: the same, striped          | 113 MB/s                  | about 16 MB/s (model)       | 16 MB        | Small, plus one RTL bench    |
| R13: DDR3                           | 80 MB/s today, too little | Unknown                     | Up to 256 MB | Large                        |

## Not checked

- Nothing was measured on the board; R1 and R14 are the checks.
- The CPU-side write rate of the AP68040 core into SDRAM was not derived.
- How mmu.library maps a non-memory Zorro III board (R3).
- The uaegfx and ZZ9000 columns are from memory; the icepi-zero driver source was not read.
- LUT figures are estimates, not synthesis results.
- The slot models are simplified (no chipset use of slot 1, a CPU that always has a write pending, one-clock register delays ignored).
