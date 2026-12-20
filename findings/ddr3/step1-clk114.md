# DDR3 step 1: the island on clk_114, no clock domain crossing

Branch `ddr3-clk114`. Step 1 only (Paul, 12-19): the existing ultra-embedded
controller and PHY now run at clk_114's frequency, PHASE-LOCKED to clk_114, and
`ddr3_cdc` is gone from the default build. Step 2 (a new scheduling controller,
~400 MB/s) is not started.

## Clock plan

The Minimig MMCM is untouched. A PLLE2 is cascaded behind it, fed by the
clk_114 BUFG; its feedback goes through a BUFG and its RST is held while the
MMCM is unlocked (`clk_114_locked` = `pll_locked_minimig`), as UG472 asks of a
cascaded PLL.

| output   | divide | frequency    | use                                   | was (50 MHz in) |
|----------|--------|--------------|---------------------------------------|-----------------|
| VCO      | x12    | 1361.25 MHz  | PLLE2 -2 range 800..1866              | 1200 MHz        |
| CLKOUT0  | /12    | 113.4375 MHz | `clk_ddr`: controller + PHY fabric = DDR3 CK | 100 MHz   |
| CLKOUT1  | /3     | 453.75 MHz   | `clk_ddr4x`: OSERDES/ISERDES          | 400 MHz         |
| CLKOUT3  | /3 90° | 453.75 MHz   | `clk_ddr4x_90`: DQS                   | 400 MHz         |
| CLKOUT2  | /7     | 194.46 MHz   | `clk_ddr_ref`: IDELAYCTRL (190..210)  | 200 MHz         |

PFD = 113.4375 MHz (19..450), every output on a BUFG (<= 628 MHz at -2).
IDELAYE2 `REFCLK_FREQUENCY` = 194.464.

Decision: the controller runs on CLKOUT0, not on clk_114 itself. Both are
the same frequency and phase-locked, so Vivado times every path between them
as synchronous (no clock groups, no max-delay), but keeping the fabric clock on
the PLL means the OSERDES CLK/CLKDIV pair and the CK pin all come from one
PLL, which is what the PHY's OSERDES/ISERDES need.

Controller: `DDR_MHZ` 113 (the core takes an integer; CYCLE_TIME_NS = 8, so
every timing it derives is rounded the safe way for 8.815 ns): tRCD/tRP 2,
tRFC 33 cycles, refresh every 882 cycles = 7.78 us (< 7.8 us), start delay
75000 cycles = 661 us. DLL-off, CL6/CWL6 as before; DLL-off is allowed for
tCK >= 8 ns.

Old clocking stays selectable: `DDR3_CLK114 = 0` in `minimig_openaars_top`
(-> `ddr3_top.CLK114`, `ddr3_fastram.SYNC`) gives the 100 MHz island off
clk_50 with `ddr3_cdc`, fixed sample point and no calibration. It needs
`fpga/openaars/aars_v5.0/xc7a100t/ddr3_clk100.xdc` added after `ddr3.xdc`
(the async group and the CDC rules moved there).

## The CPU side without the CDC

`ddr3_fastram #(.SYNC(1))`: the backend's request registers drive the
controller port directly. `req_valid` = new request or held request
(`req_hold`, until `req_accept`), `cdc_ready` = nothing in flight
(`inflight` clears on `resp_valid`), read data taken straight from
`resp_rdata` (the controller holds it until the next read). `req_hold` and
`inflight` are outside the backend reset so a reset during a request drains
like the CDC did. The CPU protocol of `ddr3_fastram` is unchanged.

## Read calibration

The old sample point (rdlat 5 / rdsel 11) was measured on the board at 100 MHz
and does not carry over to a new clock, so `ddr3_top` now finds it at start-up,
after the controller's init and before `init_done`:

1. write one 16-byte line, `CAL_LINE` (a different word in every beat), to
   address 0 through the core port. The data costs no mux: `ddr3_fastram`
   holds its request registers at address 0 / `CAL_LINE` in reset, and the CPU
   side is in reset until `init_done`;
2. for P = 24..63 (P = 8*rdlat + sel, sel = rdsel[2:0], rdsel[3] = 0; one step
   = 1/8 cycle = 1.10 ns) set the PHY, read the line 16 times; P passes if
   every read returns `CAL_LINE`;
3. take the widest run of passing P, apply its centre (lower middle when even).
   A window narrower than 2 samples = calibration failed: `init_done` stays
   low, so the CPU stalls on its first board-3 access rather than running on
   corrupt RAM.

`cal_status[13:0]` = {done, fail, first[5:0], last[5:0]}; on the VIO as
`probe_in8` in BIST builds, decoded by `tools/vivado/ddr3_bist.tcl`.

The BIST is now optional (`ddr3_top.BIST` = `DDR3_BIST_VIO`): a calibration
that drove the BIST made the BIST live and cost +494 LUT, so the calibration
has its own one-line write/read and production builds leave the BIST out.

## Size (OOC, `tools/vivado/ooc_ddr3`)

Same design both times: Minimig MMCM, `ddr3_top`, `ddr3_fastram`
(+ `cpu_cache_new`) driven by an LFSR. Old = CLK114=0 with BIST (= HEAD);
new = CLK114=1, BIST off (production).

|              | LUT  | FF   | slices |
|--------------|------|------|--------|
| old (HEAD)   | 1651 | 1697 | 648    |
| new          | 1728 | 1319 | 579    |
| delta        | +77  | -378 | -69    |

Inside: fastram+cdc 89 -> 40 LUT (437 FF of CDC gone); island 476 -> 598
(BIST -80, PHY 3 -> 104: the read-sample select is now a run-time mux instead
of a constant; calibration FSM + 128-bit compare in the rest). Within the
+100 LUT budget; FF and slices go down.

## Timing (OOC, place and route, xc7a100tfgg676-2)

| clock        | period | WNS old | WNS new | WHS new |
|--------------|--------|---------|---------|---------|
| clk_114      | 8.815  | 1.126   | 0.933   | 0.081   |
| clk_ddr      | 10.000 / 8.815 | 2.254 | 0.818 | 0.068 |
| dll_28       | 35.262 | 5.465   | 2.818   | 0.147   |

Inter-clock (new): clk_ddr -> clk_114 setup 3.957 / hold 0.081 (24
endpoints), clk_114 -> clk_ddr setup 2.117 / hold 0.087 (406 endpoints).
Pulse width: clk_ddr4x/90 0.611; IDELAYCTRL ref max-period 0.122 (5.264 limit
vs 5.142 period).

Worst clk_114 path is the existing `cpu_cache_new` tag compare (from the tag
RAM), not new logic. Worst clk_ddr path is the controller's reset fanout
(`rst_sync_q` -> `u_core/active_row_q` R pins, 0 logic levels, 7.0 ns route);
if the full build misses there, a `max_fanout` on that reset or dropping the
reset from `active_row_q` is the fix.

## Simulation

All on branch `ddr3-clk114`. Island legs in xsim (unisims, Micron model), the final set run in parallel on the sim VM after the model_data fix below; the full runs' 4b check (calibration window = the linear grid's widest passing run) passes at all three skews. The window is 4 samples (4.4 ns) wide and moves with the strobe skew, as it should.

| bench / leg | result |
|---|---|
| sim/ddr3 (iverilog), SYNC=1 default | 10 passed, 0 failed |
| sim/ddr3, CDC=1 (old island) | 10 passed, 0 failed |
| sim/ddr3_island 4000 ps QUICK | 20 passed, 0 failed; calibration window P 51..54, centre rdlat 6 / rdsel 4 |
| sim/ddr3_island 4000 ps QUICK, MUTANT=1 (`DDR3_CAL_MUTANT`: centre + 4 samples = one beat late) | **19 passed, 1 failed** as it must: "calibrated sample point reads LFSR data clean" fails with 256/256 lines wrong |
| sim/ddr3_island 4000 ps CALSTUCK (DQ[0] stuck at 0) | 4 passed: calibration completes, reports FAIL, init_done stays low |
| sim/ddr3_island 4000 ps QUICK, OLDCLK=1 (old 100 MHz island) | 18 passed, 0 failed |
| sim/ddr3_island full 1000 ps | 22 passed, 0 failed; window P 49..52, centre rdlat 6 / rdsel 2 |
| sim/ddr3_island full 4000 ps | 22 passed, 0 failed; window P 51..54, centre rdlat 6 / rdsel 4 |
| sim/ddr3_island full 8000 ps | 22 passed, 0 failed; window P 55..58, centre rdlat 7 / rdsel 0 |
| sim/ddr3_island `./run.sh` (all three skews in parallel in one tree) | 22 passed, 0 failed each, same windows |
| sim/ddr3_island QUICK 1000 / 8000 ps | 20 passed, 0 failed each, same windows |
| sim/ddr3_cpu `--ap040` (pipelined core), new clocking | 2 passed, 0 failed (also after the model_data fix, identical timings) |
| sim/ddr3_cpu `--ap040`, `XDEFS="-d OLDCLK"` (baseline, same tree) | 2 passed, 0 failed |
| sim/ddr3_cpu `FASTER=1 CPU_RATIO=2 --ap040`, new AND old clocking | both stop 62 us after CPU release: the faster core's sim-only predecode cross-check (`ap68040_fetch.sv` line 260) trips on X words it fetches from uninitialised chip RAM (SDRAM row 2, col 72..79). Identical with OLDCLK, so pre-existing and not DDR3 |
| sim/ddr3_full | fails elaboration (VRFC 10-3180: no port `cpuena`, `cpuRD`, `cpuWR`, ...): stale since Stage E2, same at HEAD; only its `ddr3_top` instance got the new ports |

New island tests: 2b (calibration done, not failed, window >= 2), 3 (the
calibrated point reads the LFSR pattern clean, every skew), 4b (full runs:
the calibrated window equals the widest passing run of the linear grid
P = 24..63). The bench's own centre computation needed a 7-bit sum (6-bit
first + last wrapped at window 51..54).

Bench changes: `ddr3_island` (clk_114 generator, `OLDCLK`, `DDR3_CAL_MUTANT`
via `MUTANT=1`, `CALSTUCK`, latency print), `ddr3` (`CDC=1`), `ddr3_cpu`
(`XDEFS="-d OLDCLK"`); all run scripts take `SIMWRAP` (sim slot prefix).

### Bench bug found on the way: parallel runs shared one DDR3 memory

The first full island legs (1000/4000/8000 ps, run in parallel on the sim
VM) all failed "controller init_done": calibration found no passing sample
point at all (`fail 1`, window 0..63), and a QUICK leg launched next to another
leg failed the same way. The same QUICK leg passed locally (window 51..54), and
passed on the VM too when run alone, with byte-identical sources on both
machines (md5 of every file in project.prj and the unisim sources compared).
`+CALDBG` (new: prints the calibration write and the first read of each point)
shows identical reads on both machines when run alone.

Cause: the Micron model (`lib/core_ddr3_controller/tb/ddr3_core_xc7/ddr3.v`,
`MAX_MEM`) keeps each bank in a file `<model_data>/%m.<bank>`, opened `wb+`
(truncated) at time 0, and `<model_data>` defaults to `/tmp` (the log says
"WARNING: no +model_data option specified, using /tmp"). Every run of a bench
on one machine therefore uses the same `/tmp/ddr3_island_tb.u_ram.open_bank_file.N`
(and `/tmp/ddr3_cpu_tb.u_ram...`): a run that starts later truncates the
memory of one that has already written its data. The calibration writes its
line once and then reads it 640 times, so it saw every read wrong.

Fix: `sim/ddr3_island`, `sim/ddr3_cpu` and `sim/ddr3_full` run.sh pass
`-testplusarg model_data+<run dir>`. This also covers `ddr3_island/run.sh`
with no skew argument, which has always started its three skews in parallel,
and is the probable cause of the "unexplained" false failure of two concurrent
sim/ddr3_cpu runs recorded in its run.sh (2026-09-06).

## Latency and bandwidth

Island request port, row hit (sim, ext_read): **18 clk_ddr cycles =
159 ns** request to response for a 16-byte line (19 = 167 ns at 8 ns strobe skew, where the
calibration picks rdlat 7; 30 on a row miss = 264 ns).
Old island: 17 clk100 cycles = 170 ns at its port, plus the two `ddr3_cdc`
crossings on top (roughly 4-6 cycles of the two clocks, ~40-50 ns).

One line in flight at a time (the CPU side allows no more), so the ceiling is
about 16 B / 159 ns = **~100 MB/s** (old ~75-80 MB/s). The step-2 target of
~400 MB/s needs pipelined requests, which this controller does not do.

sim/ddr3_cpu, the 68k pattern program (pipelined core, CPU_RATIO 1), CPU
release to phase 8: old 1030.3 us, new 1020.1 us (-1.0%). That program is
mostly cache-bound; the gain is on DDR3 misses only. CPU release moves from
232 to 338 us of sim time (calibration, ~100 us; on the board it adds about
the same to the 661 us start delay).

## Risks

* DLL-off at 113 MHz is unproven on the board; the part is specified for
  DLL-off up to 125 MHz, but the read window will be narrower in ns
  (eye ~ 4 samples of 1.10 ns in sim).
* OOC timing only. The full image (80% LUT, 96.9% slices) was not built; the
  clk_ddr WNS 0.818 and the reset fanout path are the ones to watch.
* IDELAYCTRL reference pulse slack 0.122 ns (194.46 MHz against a 190 MHz
  minimum).
* SERDES and IDELAY rates are 13.4% higher than the board-proven 100 MHz island.
* Calibration depends on `ddr3_fastram` holding address 0 / `CAL_LINE` in its
  request registers while in reset; the two `CAL_LINE` constants must match
  (every bench fails otherwise).
* The island bench's BIST does not count X reads as errors (pre-existing); the
  new tests compare explicitly.

## Not checked

Full build fit/timing, board, temperature drift (calibration runs once at
start-up), `sim/ddr3_full` (stale since Stage E2: it uses the old
`cpuAddr`/`cpustate`/`cpuena` ports and fails elaboration at HEAD too).

## Board test

BIST image first (JTAG only, nothing to flash):

1. `tools/vivado/viv -mode batch -source tools/vivado/build_bist.tcl -tclargs <report-dir>`
   (sets `DDR3_BIST_VIO=1`; the VIO now has `probe_in8` = `cal_status`, the
   script regenerates an existing 8-input `vio_ddr3`).
2. `tools/vivado/viv -mode batch -source tools/vivado/ddr3_bist.tcl -tclargs <bitstream> "0 1 2 3 4 5 6" 28 program`
   (patterns 0..6, 2^28 bytes = 256 MB). It prints the calibration
   first: expect `done 1 fail 0`, a window of several samples, and the
   chosen rdlat/rdsel. Then its grid and all 7 patterns over 256 MB: all
   clean at the calibrated point, and the grid's passing window should match
   the calibration window.
3. Cold start, then again after 30 min warm (calibration runs once at
   start-up, so a window that drifts to its edge shows up here).

Then the normal image (`DDR3_CLK114=1` is the default) with fast RAM on DDR3
(board 3), booting on a COPY of the HDF, and the usual memory test / xSysInfo.

Fallback without a code change: `DDR3_CLK114 = 0` in
`minimig_openaars_top.v` and add `ddr3_clk100.xdc` to the build after
`ddr3.xdc`.
