# N05 The whole chain

Real RISC-V, firmware, `a2065.v` and UART in one simulation (as `sim/l3`/`sim/host_bridge/verilator`), joined to `openaars-net` through a pty or a file.
Measure: RISC-V time per second at 200 KB/s in each direction and both, with and without a disk running; the worst time an event waits; packets lost.
Over 25 % of the RISC-V, or the disk more than 10 % slower: CRC and escapes move into the FPGA (about 150 LUTs), contract first.
