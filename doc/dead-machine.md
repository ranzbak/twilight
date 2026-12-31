# The machine is dead after a load

A black, grey or white screen after a bitstream was loaded, and the same file
works another time. **Do not load it again first**: that wipes out what could
say why. Go down this ladder, one step at a time, and note at which step the
machine comes back. Each step resets a little more than the one before.

All commands are run from the top of the source tree. Vivado must not have the
JTAG cable open elsewhere.

## 0. Look first

Does the OSD open? If it does, the clock, the firmware and the HDMI chip are
alive, and it is the Amiga side that stands still.

Save the boot log of UART1 (115200 baud, 8N1). It is only there if something was
listening during the load, so keep this running while you load images:

```sh
ls /dev/serial/by-id/          # UART1 is the first port of the CP2105, "if00"
P=$(ls /dev/serial/by-id/*CP2105*if00*)
stty -F "$P" 115200 raw -echo
cat "$P" | tee "$HOME/uart1-$(date +%m%d-%H%M).log"
```

The line about the DDR3 memory:

| Line | Meaning |
|---|---|
| `DDR3: read window 4 (51-54), tries 1` | good; 4 is the widest there is |
| `DDR3: read window 4 (51-54), tries 2` | good now, but the first try failed: note it |
| `DDR3: WARNING: narrow read window 2 (..)` | it runs at the edge: wrong data are possible |
| `DDR3: WARNING: calibration FAILED, tries 4: no DDR3 memory` | the CPU waits for ever at its first access to that memory, early in the boot. Step 2 |
| `DDR3: WARNING: the calibration has not ended` | the DDR3's PLL never locked, or the DDR3 part is held in reset. New tries and step 2 do not reset that PLL: only a new load or power off does. Note it, then step 4 |
| `DDR3: unknown (an older core)` | the image is older than this message |
| no line at all | the firmware did not get that far: SD card, or firmware and bitstream that do not match ([troubleshooting.md](troubleshooting.md)) |

## 1. Reset the Amiga and the firmware

As a short press of the reset button:

```sh
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/remote_button.tcl -tclargs 1 300 0
```

The firmware reads the reset button, so this step needs a living firmware: the
OSD opens, or a new boot log appears on UART1. If neither happens, nothing was
reset and this step says nothing; go on with step 2.

It lives again: the FPGA and its memories are good. Something went wrong in the
start itself: the order in which things woke up, the ROM's upload, the SD card.

## 2. Hard reset

Everything behind the board's reset line, with the memory controllers; the DDR3
is started and calibrated anew. The bitstream stays:

```sh
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/remote_button.tcl -tclargs 2 100 0
```

It lives again, and the firmware was alive in step 1: a memory controller, most
likely the DDR3's calibration. Compare the DDR3 line of the new boot log with the
first one.

This step also restarts the host CPU, which runs the firmware. If the firmware
was dead in step 1, a machine that lives again proves nothing about the DDR3: it
may have been the firmware alone.

In images from before task B03 (i8b and older) a hard reset could itself leave
the DDR3 port dead, so with those only a machine that comes back says something.

## 3. Read the FPGA back

Only for a developer who has a good load of the same file to compare with. It
reads the configuration and the block RAMs, not the registers, and it may disturb
the running design, so it comes after the resets. Not tried on this board yet:

```sh
cat > /tmp/readback.tcl <<'EOF'
open_hw_manager
connect_hw_server
open_hw_target
current_hw_device [lindex [get_hw_devices] 0]
readback_hw_device -force -readback_file [lindex $argv 0] [current_hw_device]
close_hw_manager
EOF
tools/vivado/viv -mode batch -nolog -nojournal -source /tmp/readback.tcl -tclargs "$HOME/dead.rbd"
```

The block RAMs that are written while the machine runs differ anyway. Which bit is
which: `write_bitstream -logic_location_file -mask_file` on the image's routed
checkpoint.

## 4. Load the same file again

```sh
tools/vivado/viv -mode batch -nolog -nojournal -source tools/vivado/program.tcl -tclargs <the same .bit>
```

It lives again, and step 2 did not help: a block RAM or a register that no reset
reaches, or the clock was not steady when the registers started.

## 5. Switch the board off

Ten seconds, then load the same file. It lives again only now: something outside
the FPGA kept a bad state: the SD card, the HDMI chip, the mouse, the SDRAM.

If it is dead even then, it is not chance: treat it as a broken image.

## Note down

The file, how many loads of it were good and how many dead, the step that helped,
and both boot logs. One good load proves little: with one dead load in three,
eight good ones in a row are chance in 4 % of the cases.

## The values of `remote_button.tcl`

`-tclargs <value> [<ms> <value> ...]`: the value, how long it stays, the next one.
It keeps the last value, so always end with 0.

| Value | What it holds down |
|---|---|
| 0 | nothing |
| 1 | the reset button. Short (`1 300 0`): step 1. 3 seconds (`1 4000 0`): the FPGA loads the image in its **flash**, not the one you loaded over JTAG |
| 2 | the board's reset line (`2 100 0`): step 2 |
| 3 | both; no use for it |
