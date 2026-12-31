# sim/ddr3_cpu

This bench does **not run in this repository**. It simulates the 68040 cores (AP68040), which stayed in
[MinimigAGA_TC64](https://github.com/ranzbak/MinimigAGA_TC64): `run.sh` needs their submodules
`lib/AP68040*`, `rtl/soc/ap68040_minimig.sv` and `rtl/cpu040/dpram.v`. It is kept for its models of the
SDRAM and the board delays (`real_sdram.vh`, `placement_monitor.vh`) and for its notes.
For the AP68080 use `sim/ap080_port`, `sim/ap080_bridge` and `sim/kick`.
