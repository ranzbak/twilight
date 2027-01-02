# Programming the board without building

For a ready-made package from the releases page (`twilight-<version>-<board>.zip`).
You need the package for **your** board ([which board do you have?](building.md#choose-the-board)),
a JTAG cable on the core board's JTAG header, and one of these free programs.
The full Vivado is only needed to build the core yourself.

| Program | Size | Try it (`twilight.bit`, until power-off) | Write the flash (`twilight.mcs`) |
| --- | --- | --- | --- |
| [openFPGALoader](https://github.com/trabucayre/openFPGALoader) | small | FTDI-type cables and others (`openFPGALoader --list-cables`); not the Xilinx Platform Cable USB in 0.5.0 | not with 0.5.0: it has no flash support for this FPGA's package (FGG676) |
| Vivado Lab Edition, from AMD's download page (needs an AMD account, no licence) | much smaller than Vivado | every cable Vivado knows | yes |
| Vivado, any edition | large | the same | yes |

This project itself has only been programmed with the full Vivado 2023.2. The
openFPGALoader and Lab Edition steps follow from what those programs offer and
**have not been tried on this board yet**: please report how it went.

> **Forced air cooling is required.** This core works the FPGA much harder than
> the earlier ones: put a heatsink on the FPGA and a fan that blows on it, before
> you load the core for the first time. A fan motor can disturb the board's
> supply; if USB drops out or the board acts up with the fan on, put a
> capacitor across the fan's supply wires.

Prepare the SD card first: copy `sdcard/` from the package to its root and add a
Kickstart ROM ([getting-started.md](getting-started.md#preparing-the-sd-card)). The firmware on the
card and the bitstream belong together; replace both.

## Try it first

The core runs until power-off and the flash stays as it is.

**openFPGALoader:**

```bash
openFPGALoader --list-cables                    # find the name of your cable
openFPGALoader -c ft232 twilight.bit            # ft232: put your cable's name here
```

**Vivado Lab Edition or Vivado:** Open Hardware Manager → Open Target → Auto
Connect → right-click `xc7a100t_0` → Program Device → choose `twilight.bit` → Program.

The board boots from the SD card; **F12** opens the menu. No picture, or a
message on the screen: [troubleshooting.md](troubleshooting.md).

## Write it to the flash

Only after the step above worked. From then on the board starts by itself at
power-on. In the Hardware Manager of Vivado Lab Edition or Vivado:

1. Right-click `xc7a100t_0` → Add Configuration Memory Device → the flash of your board:
   `mt25ql128-spi-x1_x2_x4` (packages `qmtech` and `qmtech-aars-v4`) or
   `n25q64-3.3v-spi-x1_x2_x4` (packages `qmtech-v01` and `qmtech-v01-aars-v4`).
2. Program Configuration Memory Device with `twilight.mcs`; tick Erase, Program and Verify.
3. Power-cycle the board.

Writing replaces the core that was in the flash. To go back, write the `.mcs`
of the earlier package the same way, with its own firmware on the SD card.
