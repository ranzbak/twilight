# Looking into the running machine

Building, loading and flashing: [building.md](building.md). This file is about the logic analyser (ILA) in an image, and
what to look at on the board before an image is kept. The commands were used with the 68040 images of September 2026; they
**have not been run with the AP68080**, but the probes are still built.

Every command starts from the repository root. `N` is the name of the build under `build/`. One Vivado session at a time can
use the JTAG cable.

## An image with the ILA

Argument 2 of `tools/vivado/build_ap040.tcl` is `1`, and argument 6 must be `1024`, or the samples do not fit into the block RAM:

```bash
N=my_ila
mkdir -p build ~/captures
FASTRAM_ILA=0 IMPL_EFFORT=high tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/build_ap040.tcl \
    -tclargs $PWD/build/$N 1 $PWD 1 10 1024 > build/$N.log 2>&1
```

It fits only without most of the switches: an ILA wants about 60 block RAM tiles, and the full image has 7 left. The `.ltx` file next
to the bitstream belongs to it; the capture scripts want both.

## "Did it boot?", without looking at the screen

```bash
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/ila_boot_probe.tcl \
    -tclargs $PWD/build/$N ~/captures/boot 1 150
python3 tools/vivado/ila_bus_decode.py ~/captures/boot_now.csv --longs --pc
```

Arguments: the bitstream's directory, the prefix of the output, `1` = load the bitstream first, seconds to wait. The head of the
script describes a machine that has booted.

## The RTG driver's accesses

```bash
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/ila_rtg_capture.tcl \
    -tclargs $PWD/build/$N ~/captures/rtg.csv 10 always
python3 tools/vivado/rtg_decode.py ~/captures/rtg.csv
```

The third argument is in **minutes**. When `=== armed: ACTIVATE AN RTG SCREEN MODE NOW` appears, switch on an RTG mode. `qual`
in place of `always` keeps only samples with an access; with few accesses its window never fills, and Vivado says `No data to upload`.

## Problems

| Symptom | Cause |
|---|---|
| `NO ... PROBE` | the image on the board has no such probe, or the directory is another build's |
| a capture waits for ever | `wait_on_hw_ila -timeout` counts minutes |
| the JTAG connection drops | another Vivado session is open; or the board's power (USB) |

## Before an image is kept

1. Timing met ([building.md](building.md#checking-timing)), and `sim/kick` boots with the same core.
2. Loaded over JTAG after a power cycle: Workbench comes up from the hard disk image, no missing pieces in the icons.
3. A demo with much blitter work to the end, with Chip slots on Fast; one boot with Turbo none and Chip slots Standard: these are
   paths that the other settings do not use.
4. An RTG screen, judged after a cold start.
5. Only then the flash.
