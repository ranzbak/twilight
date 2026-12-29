# Workbench setup

How to get a Workbench hard disk image that uses this machine properly: the
68040's FPU and MMU, the RTG screen, the sound card, the clock and the fast
RAM. Start with [getting-started.md](getting-started.md) if the board doesn't
boot yet.

Everything below is done inside AmigaOS unless it says otherwise. Steps that
were checked on this board say so; the rest is marked.

## 1. The base image: HstWB Installer

Build the Workbench HDF on a PC with
[HstWB Installer](https://hstwb.firstrealize.com/download), following its own
documentation. It needs your own AmigaOS installation files and a matching
Kickstart ROM (Amiga Forever has both). For this board:

- **Image size under 4 GB.** The SD card is FAT32, which can't hold a larger
  file.
- **Kickstart matching the OS.** Kickstart 3.1.4 (46.143) for OS 3.1.4, or
  3.2 (47.x) for OS 3.2. Put the ROM on the SD card and select it in the OSD
  (Memory → ROM).
- Copy the HDF to the SD card, then in the OSD: Harddisks → IDE on → Master →
  `Hardfile (disk img)` → choose the file. The OSD detects the image type by
  itself.

The image used for the board tests is built this way.

Set the OSD as in [getting-started.md](getting-started.md#settings-for-workbench)
(AGA, 2 MB chip RAM, FAST = Maximum, Turbo = KICK, Chip slots = Fast) and save the
configuration.

## 2. The 68040, its FPU and MMU: MMULib

The core is a 68040 with the MMU and the 68040's FPU hardware. Like a real
68040 it doesn't implement some FPU instructions (FSIN, FETOX, FLOGN, packed
decimal and others) in hardware. They trap, and a library has to emulate them:
the FPSP (floating-point software package). Without it, programs that use
those instructions crash.

Install Thomas Richter's **MMULib**: its `68040.library` (with the FPSP) and
`mmu.library`, both into `LIBS:`, following MMULib's own instructions. MMULib
is on Aminet (`util/libs/MMULib.lha`) (unverified link).

- **Checked:** `68040.library` version 40.2 from MMULib. Its FPSP passes 278
  checks on this CPU core in simulation, and AIBB's Beachball test (which uses
  the FPU) completes on the board.
- **SetPatch** loads `68040.library` at boot when it finds a 68040. Keep
  SetPatch as the first command in `S:Startup-Sequence`, as the standard
  script has it. (Standard AmigaOS behaviour, not checked separately here.)
- After a reboot, SysInfo or ShowConfig should report a 68040 with an FPU.

The OSD's Chipset page shows the CPU as `68040/FPU/MMU`: that's what the
bitstream contains, not a setting.

### Fast RAM needs CopyBack

Programs run at full speed only when the MMU marks the fast RAM CopyBack. On
the board (2026-12-20) xSysInfo gave **0.23x** a 68060@50 with the fast RAM
WriteThrough and **1.03-1.09x** with it CopyBack. With AmigaOS 3.2's own
`68040.library`, MMULib leaves the Zorro III fast RAM WriteThrough unless a
line says otherwise. Add these lines after `SetPatch` (and `CPU CHECKINSTALL`)
in `S:Startup-Sequence`:

```text
C:MuSetCacheMode 0x40000000 0x02000000 COPYBACK
C:MuSetCacheMode 0x48000000 0x10000000 COPYBACK
```

The second line covers the fast RAM of the 240 MB build with FAST = Maximum
and Boards = all: the four DDR3 boards and the SDRAM board,
`$48000000-$57FFFFFF`. The first line covers the 16 MB SDRAM board at
`$40000000` of older builds; on the 240 MB build `$40000000` is the RTG card,
which the core keeps write-through in hardware, so the line does no harm there.

**Check it** with MMULib's `MuScan` in a Shell: every fast RAM range should
say `CopyBack`, not `WriteThrough`. The addresses change with the OSD's FAST
and Boards settings: if `MuScan` shows a fast RAM range as `WriteThrough`,
take its start and size from `ShowConfig` and add a `MuSetCacheMode` line for
it.

**Don't use `ClearTTx` / `ClearMMU`** in `ENVARC:MMU-Configuration` for this.
`ClearMMU Memory` does make the fast RAM CopyBack, but it rebuilds the rest of
the map too, and on the board xSysInfo then dropped to **0.17x** (2026-12-20;
the cause is not known yet).

Details and sources: [findings/rtg-review/mmu-copyback.md](../findings/rtg-review/mmu-copyback.md).

## 3. RTG screen: Picasso96 and minimig.card

The core has a simple RTG (retargetable graphics) display for Picasso96. Its
driver is `minimig.card`, in [amiga_sw/rtg](../amiga_sw/rtg) in this
repository (by Alastair M. Robinson, LGPL 2.1).

**Install the driver** (from `amiga_sw/rtg/README`):

1. Install Picasso96 with its installer. When it asks for a card, pick any
   (the steps below assume PicassoIV). It creates a monitor file in
   `DEVS:Monitors`.
1. Rename that monitor file (`PicassoIV`) to `Minimig`.
1. Edit the icon's tool types: set `BOARDTYPE` to `minimig`.
1. Copy `minimig.card` to `LIBS:Picasso96/`.
1. Optionally, copy [amiga_sw/rtg/Picasso96Settings](../amiga_sw/rtg/Picasso96Settings)
   to `DEVS:` (it replaces your own Picasso96 screen modes): Paul's screen
   modes, tuned for the HDMI output of the current core (2026-12-18). The
   modes marked "active" in Picasso96Mode are the tuned ones.
1. Reboot, then run Picasso96Mode (Workbench → Prefs) to set up screen modes.

**Add the MMU line.** With `68040.library` and `mmu.library` loaded, the MMU
tables don't cover the RTG registers at `$B80000`, so the driver can't find
the board and Picasso96 says there's no board. Tell `mmu.library` about that
range. In a Shell:

```text
Echo >ENVARC:MMU-Configuration "SetCacheMode 0x00b80000 0x00080000 Valid IOSpace CacheInhibit"
Copy ENVARC:MMU-Configuration ENV:
```

Then reboot. If `ENVARC:MMU-Configuration` already exists, add the line
with an editor instead (`>` replaces the file).

**Where the screen lives.** The RTG screen memory is 16 MB of the DDR3
(since December 2026, `RTG_DDR3` in the openaars build). The core offers it
as an RTG card: ShowConfig lists product `$12` (manufacturer `$139c`) at
`$40000000`, 16 MB, which AmigaOS doesn't count as fast RAM. `minimig.card`
finds the card and takes all 16 MB for the screens (tool type
`VIDEOMEMORY=<MB>` on the `Minimig` monitor icon caps it). The DDR3 has its
own controller, so drawing doesn't wait for the chipset, and the display's
reads don't stop the CPU or the RTG blitter. The core keeps the card's
memory write-through by itself, so no `SetCacheMode` line is needed for it.

The card is offered with FAST at Maximum, or with Boards at "DDR3 only".
With less, there's no card, and the driver reports no board (the display
can't read Zorro II RAM in this build). (From the RTL and simulation; not
yet tried on the board.)

Images built with `RTG_DDR3 = 0` keep the older arrangement: the RTG screen
in Zorro II fast RAM (mark `$200000`-`$9FFFFF` write-through with
`SetCacheMode 0x00200000 0x00800000 Valid WriteThrough` in
`ENVARC:MMU-Configuration`), or on the SDRAM Zorro III board with the OSD's
**SDRAM Z3 board** set to **RTG**.

**Screen modes.** The HDMI output limits which modes give a stable picture.
The quickest start is the settings file
[amiga_sw/rtg/Picasso96Settings](../amiga_sw/rtg/Picasso96Settings) (see the
install steps above): it holds the modes that work best with the current
code. Since 2026-12-21 it also has 320x240 and 320x256 in 256 colours,
HiColor and TrueAlpha for games and demos that ask for a small screen
(shown 3x / 2.8x, like an AGA lowres screen; not yet tried on the board;
values and reasons in findings/rtg-review/lores-modes.md), and 640x400,
512x384, 400x300 and 640x360 in the same three depths (scaled to fill the
720 lines with square pixels; not yet tried on the board either), and
320x200 (1152x720; only with an FPGA image from rtg-lores 2026-12-21 or
later, whose scaler measures lines up to 16383 clk_114). The tables
below are older notes. These worked on Paul's display
(enter them in Picasso96Mode):

| Resolution | Depth   | Width | Height | Clock | il  | ds  | or   | Framesize | BorderSize | pos | syncsize | syncpol | freq  |
| ---------- | ------- | ----- | ------ | ----- | --- | --- | ---- | --------- | ---------- | --- | -------- | ------- | ----- |
| 1024x768   | HiColor | 1024  | 768    | 56.72 |     |     | hor  | 1279      | 8          | 0   | 64       |         | 44kHz |
|            |         |       |        |       |     |     | vert | 802       | 0          | 18  | 8        |         | 55Hz  |
| 800x600    | HiColor | 800   | 600    | 56.72 |     |     | hor  | 1280      | 24         | 96  | 64       |         | 44Khz |
|            |         |       |        |       |     |     | vert | 768       | 0          | 0   | 6        |         | 57Hz  |
| 832x480    | 256Col  | 832   | 480    | 28.36 |     |     | hor  | 1012      | 0          | 55  | 64       |         | 28kHz |
|            |         |       |        |       |     |     | vert | 560       | 0          | 38  | 8        |         | 50hz  |
| 720x480    | HiColor | 720   | 480    | 28.36 |     |     | hor  | 940       | 0          | 72  | 64       |         | 30kHz |
|            |         |       |        |       |     |     | vert | 588       | 0          | 98  | 8        |         | 51hz  |

Since the native scaler (December 2026) every RTG mode is scaled to the HD
screen with square pixels and centred: it fills the 720 rows (a mode wider
than 16:9 fills the 1280 columns instead), with black bars where it does
not fill. A 1280x720 mode (the ones below: 754 lines at 50 Hz, 757 at
60 Hz) is shown 1:1, one HD pixel per RTG pixel.

**Give every RTG mode a frame rate near 50 or 60 Hz** (the freq column of
the Picasso96 settings). The HDMI frame is locked to the RTG frame (one
750-line HD frame per RTG frame), so the TV sees the RTG mode's frame rate:
50 Hz takes the PAL path, 60 Hz the NTSC one, and a mode at, say, 72 Hz
gives a 720p72 signal most TVs reject. With the rate right, any resolution
fills the screen.

**Lower-bandwidth modes (2026-12-19, not yet tried on the board).** At
1280x720 HiColor the screen fetch takes about 81% of the memory rounds of
the Zorro II RAM bank, so drawing into the screen is slow
(findings/rtg-review/report.md, R2). The settings file also has these
modes, which the scaler enlarges to fill the screen:

| Resolution | Depth   | Clock | Framesize (hor x vert) | Sync pos / size (hor, vert) | Frame rate | Fetch share |
| ---------- | ------- | ----- | ---------------------- | --------------------------- | ---------- | ----------- |
| 1280x720   | 256Col  | 56.72 | 1504 x 754             | 0/22, 15/5                  | 50.1 Hz    | about 41%   |
| 960x540    | HiColor | 56.72 | 2000 x 568             | 16/64, 12/5                 | 50.0 Hz    | about 46%   |
| 800x600    | HiColor | 28.36 | 912 x 623              | 16/64, 12/5                 | 50.0 Hz    | about 42%   |
| 640x480    | HiColor | 28.36 | 1096 x 518             | 16/64, 12/5                 | 50.0 Hz    | about 27%   |

(1280x720 256Col was already there.) Picasso96Mode shows 49.9 Hz for the
three new ones; the chipset runs a frame of VerTotal - 1 lines (the
driver's VTOTAL), which makes it 50.0. The file is built from
`amiga_sw/rtg/Picasso96Settings.txt` by `amiga_sw/rtg/p96settings.py` (see
`amiga_sw/rtg/README`).

Two details of the picture: 256-colour (CLUT) modes sit one RTG pixel
further right than HiColor ones, and modes with the active area one clock
longer (`rtg_ext`) show one extra column. The RTG picture has its own Video
Pos pair (0 = centred): the OSD's Video Pos items move the screen that is
on, so the Amiga picture's position stays as it was.

**To be tried: 1280x720 modes that fill the screen 1:1.** These come from
the simulation bench (sim/hdmi_upsample, scaler_run.sh rtg legs), not yet
from the board. The driver sets the line length in colour clocks, so the
horizontal framesize moves in steps of 16 pixels at 56.72 MHz (32 at
113.44 MHz): 720p50's line falls between 1504 and 1520, and 720p60's between
2496 and 2528. The shorter one is the one to use: with 1520, four lines a
frame show twice. The vertical sync position (12) matters: with it the
picture's top line lands on the screen's top line, and with less (5) the
bottom two lines show twice. In general, a 1:1 mode whose frame has more
lines than the HD frame (750) needs a vertical sync position of 12 or more:
the picture falls a few lines behind during the frame. The horizontal
position does not move the picture (it is centred from the line's pixels).

| Resolution | Depth   | Width | Height | Clock  | il  | ds  | or   | Framesize | BorderSize | pos  | syncsize | syncpol | freq    |
| ---------- | ------- | ----- | ------ | ------ | --- | --- | ---- | --------- | ---------- | ---- | -------- | ------- | ------- |
| 1280x720   | HiColor | 1280  | 720    | 56.72  |     |     | hor  | 1504      | 0          | 96   | 64       |         | 37.7kHz |
|            |         |       |        |        |     |     | vert | 754       | 0          | 12   | 5        |         | 50Hz    |
| 1280x720   | 256Col  | 1280  | 720    | 113.44 |     |     | hor  | 2496      | 0          | 1088 | 64       |         | 45.4kHz |
|            |         |       |        |        |     |     | vert | 757       | 0          | 12   | 5        |         | 60Hz    |

**The mouse pointer is a hardware sprite.** The driver offers the core's
sprite to Picasso96, which uses it by default: the pointer doesn't flicker
while the screen is drawn, and it scales with the picture. It shows up to
32 x 32 pixels in three colours (64 x 64 with Picasso96's BIGSPRITE), in
the 256-colour and HiColor modes. A pointer taller than 32 lines is cut. To
go back to the software pointer, add the tool type `SOFTSPRITE=Yes` to the
monitor icon (`DEVS:Monitors/Minimig`) and reboot.

**Things to know:**

- Keep FAST at Maximum (or Boards at "DDR3 only"): only then is the RTG
  card offered. The driver refuses memory the display can't read, so
  without the card Picasso96 reports no board instead of showing a wrong
  picture.
- **Judge RTG only after a cold start.** Right after a bitstream is loaded
  over JTAG, the memory still holds the previous session and the result is
  unreliable: the same bitstream has both failed and worked, depending on
  this alone. Power-cycle, then test.

## 4. Sound

- **Paula** (the Amiga's own four channels) works as on any Amiga.
- **Toccata**: the core has a Toccata-compatible Zorro II sound card (an
  AD1848-style codec; playback only, recording is a stub). It appears in
  ShowConfig after the fast RAM boards. Use it through AHI with a Toccata
  driver (which driver package was used on this board is unverified). The
  card is offered only together with the Zorro III boards; see section 6.
- **WavPlay** ([amiga_sw/WavPlay](../amiga_sw/WavPlay)) plays 44.1 kHz 16-bit
  stereo WAV files through the core's extra audio channel (unverified on this
  build).
- Floppy and hard disk sounds come from `DRIVESND.BIN` on the SD card and are
  switched in the OSD; they're not an Amiga feature.

All audio leaves the board on the headphone output.

## 5. Real-time clock

The board has a battery-backed clock chip (PCF2123). The core presents it to
the Amiga as the standard Amiga clock (an Oki MSM6242 at `$DC0000`), so
AmigaOS uses it without a driver. As usual:

- `SetClock LOAD` in `S:Startup-Sequence` (the standard script has it) reads
  the time at boot.
- Set the time in Prefs → Time and save, or with `Date` and `SetClock SAVE`.

(Standard AmigaOS commands; the clock was tested with an A1200 setup.)

## 6. Fast RAM

The OSD's Memory page sets it. **FAST**:

| Setting    | Boards the Amiga gets                                                                           |
| ---------- | ----------------------------------------------------------------------------------------------- |
| none       | none                                                                                            |
| 2 MB, 4 MB | a Zorro II board of that size                                                                   |
| Maximum    | 8 MB Zorro II, the RTG card, 128 MB Zorro III on the DDR3, 16 MB Zorro III on the SDRAM (last), and the Toccata card |

**Boards: DDR3 only** leaves out the Zorro II board and the SDRAM Zorro III
board, so all fast RAM is on the DDR3. It's there to measure the DDR3 memory
on its own. The RTG card stays (section 3).

The SDRAM Zorro III board comes after the DDR3 board, so AmigaOS hands out
the faster DDR3 memory first.

**SDRAM Z3 board** (System page) has no effect in this build: the RTG card
is always on the DDR3, and the SDRAM board is always fast RAM. (In images
built with `RTG_DDR3 = 0`: **Fast RAM**, the default, or **RTG**, which
turns the 16 MB board into RTG video memory. Takes effect at reset.)

The Zorro III boards and the Toccata card are offered only when the saved
configuration's CPU field says 68020, which the 68040 build's OSD can't set.
See [troubleshooting.md](troubleshooting.md#no-zorro-iii-fast-ram) (found in
the RTL and simulation, unverified on the board).

Check what AmigaOS found with `ShowConfig` in a Shell, or with SysInfo.

### Let programs use the DDR3 board first

The DDR3 board has its own memory controller, so the CPU doesn't compete
with the chipset for it the way it does on the SDRAM boards. Programs running
from it are faster: SysInfo's SPEED test measured 0.83x an A4000/040 with
all boards and 0.88x with the DDR3 board alone. By default AmigaOS doesn't
prefer it, so [amiga_sw/DDR3First](../amiga_sw/DDR3First) raises its
priority. It keeps every board configured, which RTG needs.

1. Copy `amiga_sw/DDR3First/DDR3First` to `C:`. To rebuild it, run `make`
   in that directory; it needs `vasmm68k_mot` and nothing else.

1. In `S:Startup-Sequence`, add this line right after the `SetPatch` line:

   ```text
   C:DDR3First
   ```

   It prints nothing. It returns WARN (5) when there's no DDR3 board, for
   example with FAST below Maximum, and the Startup-Sequence carries on.

1. Reboot. SysInfo's memory list should show the 128 MB DDR3 board at
   priority 10, above the other fast RAM, and SPEED should come out near
   0.88x.

Things to know:

- It only affects memory allocated after it runs, so keep it early in the
  Startup-Sequence.
- RTG is not affected: its screen is on the RTG card, not in fast RAM.
- The board is found by its autoconfig IDs: manufacturer $1399, product $11,
  serial 3.

(Checked on the board, 2026-09-30: with DDR3First, xSysInfo's Dhrystone went from 33,265 to 33,807, 1.03x an A4000/040.)

## 7. Extras

- **Mouse wheel:** the core counts the PS/2 mouse's wheel in a Minimig
  register. `WheelDriver`
  ([amiga_sw/WheelDriver.adf](../amiga_sw/WheelDriver.adf)) turns it into
  scroll events.
- **HRTmon:** put `HRTMON.ROM` on the card, enable HRTmon on the Memory page,
  press Ctrl + Pause to enter it.

## 8. AMMX programs

Only for a bitstream built with `FAST_AMMX=1` ([building.md](building.md)); the
default build has no AMMX.

AMMX is the vector unit of the Apollo 68080: one instruction works on eight bytes
or four words at once, which helps with pictures, sound and video. This core has a part of it.

**How the part was chosen.** All of AMMX does not fit on the FPGA. We counted the
instructions in published 68080 programs and took the ones they use most, as long
as they cost little space. Instructions that only drive hardware a Minimig does
not have (the SAGA graphics chip, the Maggie 3D chip), or that hardly any program uses, were
left out. The full list, the counts and the reason for each omission are in the
CPU core's [AMMX.md](https://github.com/ranzbak/AP68040/blob/minimig-56mhz/doc/AMMX.md).

**Let programs find it.** AmigaOS reports a 68040. Many 68080 programs look at a
flag first and use their 68040 code, or refuse to start, when it is not set. The command
[Set68080](../amiga_sw/Set68080) sets that flag. Copy it to `C:`. This core is a 68040
with AMMX, not a 68080, so it wants to be asked; type this before you start such a program:

```
Set68080 AMMX
```

`Set68080 OFF` takes the flag back. On the 68080 core, plain `C:Set68080 >NIL:` in
`S:Startup-Sequence`, after `SetPatch`, is enough; on a 68040 core the same line does
nothing, so one card can serve both. Checked on the board with the 68080 core (2026-12-29:
xSysInfo then reports a 68080); *the 68040 core is not checked yet.*

**What to expect:**

- A program that uses a part of the 68080 this core does not have can crash or
  show nothing. Run `Set68080 OFF` first and it can use its 68040 code, if it
  has any.
- Run one AMMX program at a time. A normal Kickstart does not save the AMMX
  registers when it switches between programs, so two of them can spoil each
  other's data.

## Checklist

- [ ] HDF under 4 GB, IDE on, Master = the HDF, configuration saved
- [ ] Kickstart matches the OS version
- [ ] MMULib's `68040.library` and `mmu.library` in `LIBS:`, SetPatch first in the Startup-Sequence
- [ ] Picasso96 installed, `minimig.card` in `LIBS:Picasso96/`, monitor file `Minimig` with `BOARDTYPE=minimig`
- [ ] `ENVARC:MMU-Configuration` has the `SetCacheMode 0x00b80000 ...` line (and no `ClearTTx` / `ClearMMU`)
- [ ] `S:Startup-Sequence` has the `MuSetCacheMode ... COPYBACK` lines after `SetPatch`
- [ ] `MuScan` shows the fast RAM as `CopyBack`
- [ ] FAST = Maximum, Boards = all (or DDR3 only): ShowConfig lists the RTG card ($139c/$12 at $40000000)
- [ ] `C:DDR3First` right after SetPatch in the Startup-Sequence
- [ ] RTG judged after a cold start
