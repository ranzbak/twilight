Twilight @V@ for board "@B@"
source: https://github.com/ranzbak/twilight  commit @C@
CPU:    https://github.com/ranzbak/ap68080   commit @S@

Boards
  qmtech               QMTech XC7A100T core board (16 MB flash) on OpenAARS v5
  qmtech-aars-v4       the same core board on OpenAARS v4
  qmtech-v01           QMTech core board of schematic V01 (2021) on OpenAARS v5
  qmtech-v01-aars-v4   that board on OpenAARS v4
Use the package of your board only: the pins differ.

FORCED AIR COOLING IS REQUIRED: a heatsink on the FPGA and a fan blowing on it.
This core works the FPGA much harder than the earlier ones. Do not run it
without the fan, also not for a short test.

1. SD card (FAT32)
   Copy everything in sdcard/ to the root of the card.
   Add your own Kickstart ROM as KICK.ROM. It is not in this package: it is
   still sold, for example with Amiga Forever or AmigaOS 3.2.
   RV32OSDB.BIN and the bitstream belong together: always replace both.

2. Try it (gone after power-off). The full Vivado is not needed:
   Vivado Lab Edition (free): Hardware Manager, Program Device, twilight.bit
   or openFPGALoader -c <your JTAG cable> twilight.bit
   "openFPGALoader --list-cables" shows the cables it knows; the Xilinx
   Platform Cable USB is not one of them in version 0.5.0.
   More: doc/programming.md in the source.

3. Write it to the flash (starts by itself at power-on), only after step 2 worked
   Vivado Lab Edition or Vivado: Hardware Manager, Add Configuration Memory Device, program
   twilight.mcs with Erase, Program and Verify. Flash part:
   mt25ql128-spi-x1_x2_x4 (qmtech, qmtech-aars-v4) or
   n25q64-3.3v-spi-x1_x2_x4 (qmtech-v01, qmtech-v01-aars-v4)

4. On the Amiga
   amiga/minimig.card       Picasso96 driver, goes to LIBS:Picasso96/
   amiga/Set68080           goes to C:. For programs that need an Apollo 68080 put
                            C:Set68080 >NIL: in S:Startup-Sequence, after SetPatch
   Guide: doc/getting-started.md and doc/workbench-setup.md in the source.

SHA256SUMS has the check sums. Licence: GPL version 3 (LICENSE), the CPU GPL
version 2 or later; the source is at the addresses above.
