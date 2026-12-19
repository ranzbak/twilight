# HDMI: one native-pixel scaler for RTG and chipset (plan, 2026-12-18)

Status: S0 done (bench and model), S1.. open. Branch video-scaler (= openaars-040-56mhz 7599d193),
worktree MinimigAGA_TC64-scaler. Replaces steps A2, A3, B5, B6 and D of
findings/hdmi/borders-aspect-plan.md (in the main checkout, untracked). Builds
on findings/scaler/plan.md (exact-ratio vertical, linear light).

Paul's decision (2026-12-18): one scaler for RTG and chipset. Store pixels
natively, step a fractional source x per HD pixel, blend only the edge pixel
(sharp-bilinear; Area as the alternative, from the OSD Scaling item). Do the
same vertically, with run-time steps in place of the fixed 2/5 and 1/3.

## 1. What the code does today (read 2026-12-18)

pal_to_hd_upsample.sv (856 lines):
- Time path, :235-286. Samples are taken from the end of the hsync to its next
  start. Step = (count/64)/DIV - 1 quarter clk_114: 5 clk_114 at 50 Hz (3.2 HD
  px per lores pixel), 4.5 at 60 Hz (3.56). Each sample is a nearest-neighbour
  pick, so hires lands at 1.6 HD px per pixel (widths 1/2) and RTG 640 at 1.45
  (widths 1/2).
- RTG 1:1, :316-428. One word per RTG strobe, only for frames of 736..775
  lines. Two known faults: r_wcnt saturates (it is cleared only at line ends,
  and vsync lines never end, :371/:414/:421), and the vertical anchor RTG_VB*
  assumes a fixed back porch (pal_to_ddr.sv:275-283).
- r_wend / r_wres per buffer, :288-314 and :776-790. The ring is 16 x 2048
  words of 24 bits (bram_tdp, 24 RAMB36), :172-198.
- Exact ratio, :632-683. y += RATIO_STEP (2/5, 1/3) per HD line. y0 = YB - p,
  with p from r_tph (RATIO_TPH = 2^24/T_line for a fixed 227-CCK line). The
  window is centred by moving the restart (RATIO_VB, through r_vp_bias :447).
  The lag stays within 2..15.
- Read side, :600-755. Line-rate read pointer (ring of 8), r_rd_off, a
  window, and black outside r_wend. CRT outputs, :757-844: line phase
  r_c_new/old and o_line_hires. o_line_hires is unused: pal_to_ddr.sv:165/343
  leaves w_m_lhires dangling.

crt_post.v:
- Gamma path: WROM (:90-109) and B/C (:135-147, 3 DSP with HAS_VBLEND 0).
- Linear path L1-L5 (:148-181): SDEC, then lw0/lw1 from SWROM {hz60, kern,
  phase}, then SENC.
- SWROM kernels 0/1 are box overlaps whose width depends on the ratio
  (scl_mkroms.py weights()). Kernels 2/3 (beams) depend on the phase only.
- ENC(DEC(c)) == c for all 256 codes, and rtl_blend(c, c, 32768, 0) == c
  (checked 2026-12-18). So a picture at weight 1.0 passes the linear path bit
  for bit, and RTG 1:1 stays pixel-exact through it.

pal_to_ddr.sv:
- r_crt_ok (< 400 lines, RTG off) gates both the ratio mode and the CRT
  effects, :166-197.
- Upsampler parameters, :262-345: DE_X 61, CRT_LAT 9, LIN_LAT 3, RTG_BASE50/60
  = 226/224 - CRT_LAT - DE_X.

Pixel strobes:
- minimig_virtual_top.v:478-489. VGA_PIXEL = RTG strobe while RTG is on,
  else vga_strobe. vga_strobe is a free-running counter, 1 in 4 clk_114 at
  15 kHz and 1 in 8 at 31 kHz. It exists for the dither module and is not
  phase-locked to anything.
- The chipset RGB carries one superhires sample per CLK_28 = 4 clk_114 in
  every mode. A lores pixel is 4 equal samples, a hires pixel 2
  (crt_beamh.v:4-8). crt_beamh locks its 1-in-4 phase to the hsync's rising
  edge (:29-30). The capture can do the same; it needs no strobe from the
  core.
- A 15 kHz line is 7264 clk_114 (227 CCK, PAL and NTSC on this core). Without
  the sync that leaves 6736 clk = 1684 samples (bench sync hpos 37..69).

Scandoubler: on openaars amber's dblscan is already off whenever any HDMI
CRT/scaling item is set (minimig.v:470-490, :865). Only Scaling "line rate"
with all effects off still sends 31 kHz to HDMI. openaars has no VGA
connector, only HDMI (minimig_openaars_top.v:578).

Budget (build/hdmimerge_v4v01_553d448, util_hier.rpt):
- Whole design: 49,418 LUTs (78 %), 84 RAMB36 + 40 RAMB18, 47 DSP.
- pal_to_ddr: 1,773 LUTs, 41 RAMB36 + 1 RAMB18, 19 DSP. Of that: upsampler
  815 LUTs and 24 RAMB36; crt_post 100 LUTs, 13 RAMB36 + 1 RAMB18, 9 DSP;
  crt_beamh 476 LUTs, 10 DSP.
- WNS: clk_148 +0.321 ns, clk_114 +0.664 ns.

## 2. Architecture

```
clk_114                                     | clk_148
crt_beamh -> WRITER -> ring BRAM 16k x 48  ---> READER -> crt_post (2-D linear) -> E LUT/mask/bloom -> gen
             MEASURE -> SEQUENCER (per frame) -> static geometry registers ---^
```

### 2.1 Writer (clk_114): native capture, two samples per word
- **Chipset.** One sample every 4 clk_114. The phase is locked to the hsync
  edge, like crt_beamh's PH0; a parameter CHIP_PH sets it and the bench
  calibrates it to the middle of the stable window. Capture runs from the
  hsync's end to its next start, as today. 1684 samples per 15 kHz line,
  about 840 at 31 kHz, black blanking included. There is no DIW and no DE:
  the whole line fits at the chipset scale (1684 x 2/3 = 1123 HD px < 1280),
  so overscan is never cut.
- **RTG.** One sample per i_pix_stb delayed by RTG_STB_LAT, the existing tap.
  Sample 0 is the line's first strobe.
- **Packing.** Samples are paired: even into [23:0], odd into [47:24]. One
  48-bit word is written per pair, and a line with an odd count is flushed at
  its end. The BRAM becomes bram_tdp DATA 48 ADDR 14: same bits, same 24
  RAMB36, inferred, so the core stays vendor-neutral.
- **Stride.** Set per frame at the restart: the smallest power of two that is
  at least ceil(Wmax/2) words, where Wmax = 1684 for chipset 15 kHz and the
  measured W for RTG. 1024 words gives D = 16 lines, 512 gives 32, 256 gives
  64.
  - Chipset 15 kHz: D 16, as today.
  - RTG up to 1024 wide: D 32. Up to 512 wide: D 64.
  - Slot = line mod D, address = {slot, word}. Writer and reader switch the
    stride together at the restart (the r_rtg_on pattern, :349-401).
- **Line advance.** Every input line advances the writer, as the ratio mode
  does today (w_line_end with w_rat_in = 1, :371). No more vsync-lines-don't-
  advance case.

### 2.2 Measure (clk_114, per input field)
- **N:** input lines per field. r_vp_n1 already holds it (:504).
- **T:** clk_114 per line, from r_vp_cyc at the hsync (:497).
- **RTG W:** the largest sample count of any line. The count is cleared at
  *every* hsync, which is fix A2: no saturation.
- **RTG top and H:** the first line with a strobe, counted from the real
  vsync, and the number of lines with strobes. This is fix A3: no RTG_VB.
- The chipset needs no W or H. Its geometry is constant (2.3).

### 2.3 Geometry (sequencer, clk_114, at each restart, about 60 clocks)

The units are samples and source lines. dx = samples per HD px; dy = lines per
HD row; s = 1/dy.

- **Genlock band (the constraint everything follows).** The HD frame is 750
  lines locked to one input field of N lines, so the reader consumes
  q = N/750 lines per HD row of time. Showing dy lines per row drifts the lag
  by 720 x (q - dy) lines down the frame, and that must fit the ring:
  |720 (q - dy)| <= D - 4. So dy = clamp(dy_fit, q - (D-4)/720,
  q + (D-4)/720). This is why the chipset only gets 2.5x/3x today: a drift of
  12 in a ring of 16.
- **Chipset 15 kHz.** These are constants, the same numbers as today
  vertically, so the vertical picture stays bit-identical:
  - dy = 2/5 (PAL) or 1/3 (NTSC), YB, and VB = RATIO_*; YB moved up 6 / 5
    whole lines to centre the window (same line phases; see S0).
  - dx = 20/13 samples per HD px = 2.6 HD px per lores pixel (PAL), 14/9 =
    2.571 (NTSC): the true PAR (Q1).
  - CX is the sample at HD x 639.5. It is calibrated so the standard 320-wide
    window (DIW lowres 129..448) is centred.
- **Chipset 31 kHz** (varbeamen modes only, once the scandoubler is forced
  off; see S4). dy = q, the zero-drift rule: the whole field shown, like line
  rate but evenly. dx = dy x PAR31 (PAR31 = 1: productivity is square). No H
  is needed.
- **RTG.** Square pixels:
  - dy_fit = max(W/1280, H/720), both constant multiplies; then clamp to the
    band; dx = dy.
  - c0 = W/2 - (639.5 + HPOS) dx.
  - y0 = top_rel + H/2 - 359.5 dy, where top_rel = top - restart line.
  - The picture is pillar/letterboxed, with a centred crop if the clamp made
    dy smaller than dy_fit.
- **Restart move VB** (RTG and chipset 31k; the chipset 15k constants stay).
  - lag(r) = (R0 + r) q - (y_r - L) - p.
  - Pick the integer L (the restart in input lines, fed into r_vp_bias in
    place of RATIO_VB / RTG_VB) so min(lag(0), lag(719)) = 2.
  - R0 = HD lines from the restart to row 0 (15 + latency, calibrated). p is
    from TPH below.
- **TPH** = K/T per frame, which replaces the RATIO_TPH constant. K is chosen
  so that T = 7264 gives 1764, keeping the chipset bit-identical. RTG lines
  are not 227 CCK, so a constant is wrong there.
- **Kernel gain.** G = 1/(k dx): k = 0.5 for sharp, 1 for area. Gy = 1/(k dy).
  These are run-time reciprocals.
- **Hardware.** One 25x18 DSP multiplier stepped through the ops above. One
  radix-2 sequential divider (about 20 clocks) is used twice per frame: 1/dx,
  then K/T. The outputs are static registers read by clk_148 15+ HD lines
  later. That is the r_rtg_w pattern (:349-360), and the blanket
  clk_114->clk_148 set_max_delay (wizard.xdc:45) already covers it.
- **Rejected alternative:** the OSD RISC-V computing the geometry. RTL keeps
  mode switches frame-exact and adds no firmware/register interface.

### 2.4 Reader (clk_148, one HD px per 2 clocks)
- **Horizontal position.** A per-line accumulator lo(n) = c0 + n dx - k dx/2:
  the left edge of the output pixel's box, in samples, Q11.24 (S0: Q16
  leaves a code-35 seam where a 2/3 step puts a box edge on a sample edge).
  Taps are i0 = floor(lo), i0+1, i0+2.
- **Box weights** (box width b = k dx; area k = 1, sharp k = 0.5):
  - w0 = (i0 + 1 - lo) G clamped to 1; w2 = max(0, lo + b - (i0 + 2)) G;
    w1 = 1 - w0 - w2.
  - The same formula as scl_mkroms.py weights(), so horizontal and vertical
    kernels match.
  - dx <= 2 means at most 3 taps. Two 16x16 multiplies per pixel, 2 DSP.
- **Fetch.** A window of 2 words (4 samples) per line, cur and next, with one
  word prefetched. dx <= 2 samples is at most 1 new word per HD px per line,
  and the two reads per HD px port B gives today (picture slot + the w_hdfall
  slot, :804-809) are exactly enough. The taps are selected in gamma (8-bit)
  from the window by i0[0].
- **Vertical.** As today (:659-683), with r_step / r_y0 as registers. The
  chipset keeps y in 2^-20 and the 8-bit phase r_yn[19:12] (SWROM bit for
  bit). RTG needs y in 2^-24 and a 16-bit phase: the 8-bit bucket centre is
  1/512 line off and leaves a code-13 seam at 800x600 Area (S0).
- **Black.** Taps outside [0, W) give 0. Rows whose line lies outside
  [top, top+H) (RTG) or before the first written line give 0. This replaces
  r_wend / r_rend / r_rend2.
- **Limits.** dx > 2 (wider than 2560) and dy > 2 are clamped: shown cropped.
  Vertical stays 2-tap, so area at dy > 1 (RTG 1024x768: 1.067) drops a
  sliver of the third line; the weights are renormalised to a, a+1.

### 2.5 crt_post: 2-D in linear light
- **L1 decode.** 6 taps per channel per pixel (3 cur, 3 next). Three
  dual-port copies of SDEC per channel, each read every clock with its port
  pair (cur j, next j). That is +6 RAMB18.
- **L1h horizontal.** h = s1 + w0 (s0 - s1) + w2 (s2 - s1): 2 multiplies per
  channel per line, 12 DSP. The result is rounded to 18 bits once. At weight
  1.0 this is exact, so RTG 1:1 stays bit-exact (see 1).
- **L2-L5 vertical, unchanged.**
  - Kernels 0/1: lw0/lw1 computed per HD line from the phase and Gy, with the
    formula above. For chipset 2.5x/3x the fixed-point result is chosen to
    equal today's SWROM entries bit for bit; the tables leg pins that.
  - Kernels 2/3 (beams) stay in SWROM, addressed by phase only. That is 512 x
    36, the hz60 bit dropped: the beam weights never depended on the ratio.
- **Delete.** WROM, gamma B/C, i_phase, and the w_bypass logic. Every picture
  goes through the linear path.
- **Unchanged after the blend:** stages F (bloom), D (unused 3-tap) and E.
  CRT_LAT/LIN_LAT collapse into one latency constant.

## 3. Output geometry (choices for Paul marked Q)

| Source | rule | dx | dy | shown |
|---|---|---|---|---|
| PAL 15k lores 320x256 / 288 | true PAR, 2.5 rows/line | 20/13 smp = 2.6 px/lores | 2/5 | 832 x 640 (288: 720); whole line 1095 px |
| NTSC 15k 320x200 / 240 | 3 rows/line | 14/9 = 2.571 px/lores | 1/3 | 823 x 600 / 720 |
| hires / superhires | same samples | 1.3 / 0.65 px per pixel | | sharp: edge blend; shres: use Area (Q3) |
| RTG 640x480, N 517 (Paul's) | square fit | 0.667 | 0.667 | 960 x 720, drift +16 of D-4 = 28 |
| RTG 800x600, N 625 | | 0.833 | 0.833 | 960 x 720, drift 0 |
| RTG 1024x768, N 806 (60 Hz path) | | 1.067 | 1.067 | 960 x 720, drift +6 |
| RTG 1280x720, N 754 | 1:1 | 1 | 1 | pixel-exact, as today |
| RTG 320x256, N ~270 | D 64 | 0.356 | 0.356 | 900 x 720 |
| RTG 1280x1024, N 1066 | | 1.42 | 1.42 | 900 x 720 |
| chip 31k productivity 640x480/525 | dy = q | 0.7 | 0.7 | 914 x 686 |
| chip 31k DblPAL 640x512/625 | dy = q | 0.833 | 0.833 | 768 x 614 |

Q1 (chipset PAR): decided, the true figures (section 8): PAL 2.6 px per
lores (PAR 1.04, dx 20/13), NTSC 2.571 (0.857, dx 14/9). The 8/3 (exact
4:3) alternative is dropped.

Q2: OSD "Aspect: 4:3 / Fill" (old B7) costs only a second dx constant now,
since uneven widths are gone. Take it?

Q3 (superhires):
- With Sharp, the box (0.75 samples) is smaller than the sample spacing
  (1.5), so shres dithers can alias.
- Options: (a) document "Area for superhires", or (b) force b = max(k dx, 1)
  sample.
- Not (c), box = dx whenever dx > 1: that would make chipset Sharp always
  soft.
- Recommend (a).

Q4 (Scaling values): "line rate" goes away (fw/ctrl/ui_tabs.c:415).
- Recommend Sharp / Area only, with an old value 2 read as Sharp.
- "Nearest" (k = 0) could stay for free in the weight formula, but it brings
  back uneven widths.

Q5 (RTG HPOS/VPOS): keep them as user offsets on top of the centring (0 =
centred). Yes/no?

## 4. Stages

Each stage is one commit or a small series. The bench comes first and must be
seen failing.

Machine-load rules for every stage:
- Run benches under `nice -n 19` with SCALER_JOBS=2 GOLDEN_JOBS=2 (the
  scripts default to 8).
- At most 2 sims at a time, no Vivado until S6.
- Focused legs while iterating; the full set once at the end of each stage.

### S0: bench and model (no RTL) -- done 2026-12-18
- **tb_crt_frame.v.** +rtgcpp (any clk_114 per pixel; 1 stays the CLUT
  timing), +rtghs/+rtgha0/+rtgvs/+rtgfp, +rtgimg=F (RTG picture from hex,
  W x H words). Defaults unchanged.
- **The cols pattern** is a source file, not a +pat switch: `nat_model.py
  pattern MODE` writes it for +frame= (chipset) or +rtgimg= (RTG).
  Green: 1-px columns every 7 source px in bands (band p at x = p mod 7, so
  every column is tested; chipset: lowres, hires and shres sets). Red:
  1-px rows every 5 lines in 5 stripes (stripe q at line = q mod 5). The
  channels are independent tests; black gaps let nat_check find bands and
  stripes in any picture.
- **nat_model.py.** The fixed-point model of 2.4-2.5 on the source frame,
  at its own geometry (modes chip50, chip60, rtg640, rtg800). Selftest:
  vertical weights = crt_swrom.mem at 2.5x/3x; the model = scaler/scale.py
  (float) within 1 code (chipset 2, near black 3). Reading the RTL's
  per-row y/phase dump comes with the S2 reader (its dump format changes).
- **nat_check.py.** (a) e vs s: Area within 1/64 (1/256 is below the 8-bit
  output's quantisation), Sharp 0.5. (b) every column/line found. (c)
  monotonic, centroids within the ideal kernel's own error + 0.02 px (Area
  1/(8s); 0.05 is below what whole-pixel sampling allows); shres with Sharp
  exempt (Q3). (d) centre at (640, 360) within 0.5 px; chipset y 361
  (the study's window, one row low, which cuts the window's last line, PAL
  311 / NTSC 261, by one HD row).
- **Found: today's chipset picture is 15 rows high.** RATIO_YB puts row 0's
  centre at line 23.8 / 21.83 at *frame* line 0, but DE starts at frame
  line 15 (PAL_VT_TOP, since 10-27): the picture shows lines 29.6.. /
  26.7.., and its last 16 rows are black (natold50: lit rows 0..703). The
  model centres it by moving YB up 6 / 5 whole lines, so the line phases
  (and SWROM) stay as today. S2 does the same: the rat* geom legs' Y0
  becomes 23.8 / 21.83 at DE row 0.
- **scaler_run.sh legs.** natmodel (selftest + checks on the model, pass);
  natold50, natold640 (today's RTL; pass = nat_check fails). RTG 640x480
  bench timing: 1097 x 517 pixels of 4 clk_114 (50 Hz).
- **PNGs** in findings/hdmi/native-scaler-s0/ for risk 3 (`nat_model.py
  pngs DIR [NAME=HEX ...]`): {chip50,rtg640,rtg800}_{sharp,area}.png, the
  model's frames (chip50: the study's frame, hires WB3 text on grey and
  lowres pixel art at 2.6 px/lores; rtg*: the Workbench desktop at
  960x720); sheet_*.png, 4x crops Sharp/Area in linear light next to the
  same in gamma; today_chip50_sharp.png (rat50) and today_rtg640_sharp.png
  (today's RTL on the same desktop).

### S1: writer, packing, measurement (pal_to_hd_upsample.sv) -- done 2026-12-18 (with S2, one commit)
- **Replace:**
  - the time-path step (:235-286, r_line_count, the divider, DIV50/60,
    PAL_HD_H_RES*) with the chipset 1-in-4 strobe;
  - the RTG 1:1 write mux (:366, :373-428) with the native writer;
  - the BRAM with 48 bits.
- **Add:** measurement (2.2) and the per-frame stride.
- **The reader is broken in this stage** (picture legs off). S1 and S2 go
  together if Paul prefers one buildable commit; the tree builds either way.
- **New legs in scaler_run.sh.** wr50, wr60, wrlace, wr31 (chipset);
  wrrtg640, wrrtg720, wrrtgclut, wrrtgvs (vsync inside the active lines).
  - The checks come from a write-port log (tb hierarchical probe of
    r_wea/r_addra/r_dina).
  - Every source sample is stored exactly once, in order, at {slot, n/2}
    and half n&1. The chipset phase is stable (CHIP_PH: every lores pixel
    gives 4 equal samples).
  - W/H/top/N/T are right, W never saturates, and the stride is right.

### S2: reader + 2-D linear blend, constant geometry -- done 2026-12-18 (with S1)
- Reader 2.4, crt_post 2.5. Geometry registers come from constants:
  - chipset 15k: dx = 1.5, CX, and today's dy/YB/VB/TPH;
  - RTG: dx = dy = 1, centred by the measured W/top, VB still RTG_VB*.
- **Delete:**
  - the line-rate reader, ring of 8, i_ring16, r_next_buf/r_cur_read_buf
    (:200-212, :704-751);
  - r_rd_off/r_win_end and its offsets (:601-630);
  - r_wend/r_wres (:288-314, :776-818);
  - o_line_phase / r_c_* / o_line_hires (:824-844);
  - WROM and gamma B/C;
  - in pal_to_ddr: r_ratio/r_ring16, the ratio gating (r_crt_ok now gates
    only the CRT effects), and PAL_OFFSET_HZ*/H_RES/H_FP. RTG_BASE* becomes
    the one X origin.
- **Gates:**
  - rtg720, rtg1024, rtg720c pass rtg_check.py **unchanged**: the 1:1
    picture through the linear path is pixel-exact.
  - rat50/60, ratlace*, ratvp/vm* ring and geometry legs pass unchanged:
    the vertical is the same.
  - New nat50s/nat50a/nat60s/nat60a (chipset cols pattern, Sharp/Area):
    nat_check (a)-(d) and nat_model within +-1 code over HD frame 8.
  - The lin_* legs are rewritten to compare with nat_model on the source
    frame. They no longer use lr50/lr60 line-rate rows; ratrows, lr*, ring*
    (line rate) are deleted.
  - tables is extended: the run-time kernel 0/1 weights equal SWROM's for
    2.5x/3x, bit for bit.
- rtg768 and other non-720 RTG modes are knowingly wrong until S3.
- **Added gate (Paul 2026-12-18): the chipset fills the height.** The whole
  window, overscan included, covers HD rows 0..719, no letterbox: PAL lines
  24..311 at 2.5 rows a line, NTSC 22..261 at 3, every line its full share
  (the last one no longer cut by a row). Black rows only where the Amiga
  blanks. Bench: scaler_run.sh rat50 / rat60 window check (scl_check.py
  window: row 0's centre in line 24 / 22, row 719's in 311 / 261, the frame
  lit from its first lit line to row 719).

#### S1 + S2 as done (2026-12-18)
- **Writer** (pal_to_hd_upsample.sv "The writer"): chipset sample when
  r_ph == CHIP_PH (phase reset at the hsync), RTG sample per i_pix_stb
  (RTG_STB_LAT 1); pairs into bram_tdp 48 x 16k; stride code r_ws from
  the last frame's W (> 1024: 1024 words, > 512: 512, else 256); per frame
  W, top (from the restart's line 0, see deviations), H; the count cleared
  at every line end (A2). RTG rows come from the measured top (A3): rtg720
  measures top 11 against the restart in steady state.
- **Reader** (pal_to_hd_upsample.sv E0..E5): lo in Q14.24, hweights as
  nat_model (two 25x20 products, G per path and kernel as constants), two
  port-B reads per HD px, a 2-word window per line, self-healing prefetch;
  HPOS holds or double-steps the accumulator for |HPOS| pixels. Vertical
  as before (SWROM phase buckets). RTG: dx = dy = 1, x0 = (1280 - W) / 2,
  rows from the measured top, black outside W x H.
- **Geometry constants.** PAL dx 20/13, NTSC 14/9; row 0's centre at line
  24.2 / 22.1667 (full height, RATIO_YB50 -1.7279, RATIO_YB60 -2.7608 lines;
  RATIO_VB50/60 -14: ring lag 2..14 / 3..13 lines). X: XP50 198, XP60 196
  (pal_to_ddr), calibrated so rtg720 is 1:1 at x 0; C050/C060 put the
  chipset's DIW centre at HD x 639.5.
- **crt_post** (2.5): three SDEC copies per channel, H1..H4 horizontal
  (4 multiplies per channel), then the vertical L2..L5 as before; latency 15
  pixels. Bloom gated by the beam kernel. WROM, the gamma blend (B/C),
  i_phase / i_lin / i_scan / i_vblend / i_wwe removed.
- **Deleted:** the time path (line counter, divider, DIV/H_RES/OFFSET),
  the line-rate reader and ring of 8, i_ring16, r_wend/r_wres and r_rend*,
  r_rd_off/r_win_end, o_line_phase / o_line_hires, the RTG 1:1 special
  path (RTG_1TO1*, RTG_BASE, DE_X), the reset port; in pal_to_ddr
  r_ratio/r_ring16/CRT_LAT/LIN_LAT, CRT_WROM_FILE.
- **Deviations.**
  - No run-time vertical weights and no "tables extended" (SWROM stays,
    2048 x 36): with constant geometry the weights are SWROM's; S3 brings
    the run-time Gy.
  - Chipset 31 kHz has no geometry yet (it is shown with the 15 kHz
    constants, knowingly wrong until S4, like rtg768 until S3); crt_run.sh's
    vposdbl retired until then.
  - The measured top counts from the restart's line 0, not the real vsync
    (the restart is VB lines before vsync and fixed per path, so the same
    thing for S2's constant geometry; S3's sequencer takes top_rel as is).
    T is not measured yet (S3, with TPH = K/T).
  - The separate wr50/wr60/wrlace/wr31 write-log legs became: chipset
    writes proven end to end by nat50s/nat60s/nat50a/nat60a (RTL = model,
    max difference 0 codes), RTG writes by tb_crt_frame's coded-pixel write
    check (every pixel once, in order, at its word: rtg720, rtg1024,
    rtg720c, wrrtgvs, 0 bad) and the per-frame "wr frame" W x H.
  - crt_run.sh and run.sh were re-baselined here, not in S5 (all three
    suites pass at S2): see the commit and the scripts' "Retired in S2".
  - The bench's reference path (ref/, 662cd10) stays in tb_crt_frame for
    its pic/sig records but no leg compares pictures with it any more.
  - The chipset is always on the exact-ratio path now, so OSD config 0
    also glides from the real vsync to RATIO_VB at start-up (5 input lines
    a frame: HD frames 3..5 of 762/762/7xx lines, as Scaling Sharp did
    before). crt_run.sh measures still pictures in frame 6 and the VPOS
    legs from frame 9.
  - Re-baselined numbers (crt_run.sh): beammetric lowres cv at 2.6 HD px
    per lores pixel with the linear-light box: sharp 23.4 (was 26.8),
    medium 13.8 (15.8), soft 3.4 (4.0), sharp + bloom low 13.0 (14.9), the
    same tolerances; bloom high's border light x1.061 (was x1.043; bound
    +-6 % -> +-7 %).

### S3: sequencer (run-time geometry)
- 2.3 in full: band clamp, square fit, centring, VB/L, TPH = K/T, G/Gy. RTG
  goes through it. The chipset loads constants into the same registers.
  - A consistency leg runs the sequencer's formulas (Python, the same fixed
    point) on chipset inputs: they must give RATIO_VB/YB.
- **Delete:** RTG_VB50/60, RTG_1TO1*, RTG_BASE per mode, RATIO_STEP*/YB* as
  module parameters (they stay as chipset constants).
- **New legs** (+rtg* plusargs, HD frames 8, 9, lag check 2..D-1 on every
  leg):
  - rtg640 (640x480, N 517, cpp 4, 50 Hz): 960x720 at x0 160, nat_check
    (a)-(d), Sharp and Area;
  - rtg640v (N 525, drift 24 at D 32);
  - rtg800;
  - rtg768: replaces the "mono" leg; 960x720 now;
  - rtg320 (D 64);
  - rtgclamp: a mode outside the band; the picture is smaller or cropped,
    never torn;
  - rtgbp13/17/25: back porch varied; row 0 = line 0 in every case, which
    retires A3;
  - rtgvsin: vsync inside the active lines; W does not saturate, which
    retires A2;
  - rtgsw: 640x480 -> 1280x720 -> 640x480 at frame N; at most 1 bad frame
    per switch, then exact. The restart jumps at once (Q6): no glide.

#### S3 as done (2026-12-19)
- **Sequencer** (pal_to_hd_upsample.sv "The sequencer", clk_114): at each
  write restart it takes the frame that ended (W, H, top, T, the restart's
  place P0 in its line) and gives d, G (Sharp / Area), V (Sharp / Area), y
  of HD line 0, TOP and the restart move L. One restoring divider (48 steps,
  six divisions, ~330 clk_in) and one constant multiplier; every product and
  sum registered. sim/hdmi_upsample/nat_seq.py rtg() is the definition, bit
  for bit; nat_model.py's RTG modes take their integers from it.
- **Reader**: RTG x and y from the sequencer, taken at HD line 8 (the r_rtg_w
  pattern); black until the geometry holds (r_sval: a whole RTG frame
  measured and the restart at its move), so one to three black frames at a
  mode change. y in Q24 (36 bits) for both paths; the chipset loads its
  constants into the same registers and is bit-identical to S2. HD lines
  0..7 after a restart (blanking: rows start at VT_TOP 15) show no row.
- **Run-time vertical weights**: kernels 0/1 (Sharp / Area) w1 = clamp((e Gy
  + 2^17) >> 18 + 16384, 0..32768) from the phase (the chipset: its 8-bit
  bucket and exact Gy, = SWROM bit for bit, checked by scl_mkroms.py check;
  RTG: 16 bits). crt_post's SWROM keeps only the beams: 512 x 36.
- **Restart (VPOS)**: RTG adds L to the restart, its own VPOS moves y, not
  the restart. Q6 jump: a change of the geometry move (RATIO_VB, L), a mode
  change and power-up arm r_vp_jump; the next restart with the fields
  measured ignores the window rules (only "under N/2 is ignored" stays). An
  RTG mode switch keeps i_rtg = 1: once two fields are measured, a field
  more than VP_M lines off the last one (w_vp_nchg) restarts at its negedge
  (move 0, a virtual restart so clk_out gets it by r_vp_tgl) and counts as
  the first field seen, so the first move used comes from a whole field of
  the new mode. Without it (found by rtgsw) the cut field's N drove the
  watchdog (11-line HD frames for ~70 frames) and the sequencer's move from
  a frame spanning the switch swung for ~20 frames.
- **Deleted**: RTG_VB50/60 and RATIO_STEP*/YB*/VB* as module parameters
  (chipset localparams now); pal_to_ddr's r_ctl_hz60; crt_post's i_hz60;
  1536 of SWROM's 2048 entries; the RTG constant-geometry x0/DXR path.
- **Anomalies from S2.** "wr check: 1 bad" (rtg720 family, word 0d72 data 0):
  the chipset's sample count of the line in which RTG switched on was
  flushed as an RTG word at that line's end; the restart now clears the
  count (0 bad everywhere). wrrtgvs "H 714 of 715": the line the restart
  fell in is the next frame's line -1; the sequencer's move (L 16) puts the
  restart before the picture, H 715 (the leg is now rtgvsin and expects it
  from writer frame 6).
- **Deviations.**
  - q = QHD / T (time-based, T measured in clk_in at the hsync), not N / 750.
  - TPH = K / T is not used: RTG's y has no p-term (p = 1 - P0 / T enters L
    only); RATIO_TPH stays for the chipset.
  - The band is q -+ (D - 6) / 720, not (D - 4) / 720 (lag 2 at both ends
    and two lines for the drift inside one frame); d is also clamped to
    0.25 .. 2.
  - Centring on floor(W / 2), floor(H / 2), so odd sizes sit half a sample
    left / up.
  - Area at d > 1 renormalised by the clamp in the w1 formula (no table).
  - NTSC: RATIO_VB60 -13 and RATIO_YB60 -1.7608 (were -14 / -2.7608): what
    the sequencer gives on the chipset (seqcons); the same lines and phase
    buckets, so the same pictures, ring lag 2..12 (was 3..13). PAL
    unchanged (-14 / -1.7279).
  - LAGC (the reader's fixed lag, 0.35 line) calibrated in the bench:
    formula vs measured lag at rtg720 row 0 2.378 / 2.385.
  - RTG moves need two fields (predicted from n1 / p0, never interlaced);
    RTG has no 31 kHz rules (r_vp_dbl 0 for RTG).
  - The chipset start-up is one jump too: HD frame 3 of ~784 lines instead
    of S2's glide 762 / 762 / 7xx.
  - CX (the chipset's horizontal centre: sample 1156 of the line, 4 per
    lowres pixel, at HD x 639.5) is one named constant awaiting a board
    calibration (the V5 board shows PAL Workbench ~45 HD px left of the
    bench); C050 / C060 are expressed through it (values unchanged).
- **Legs** (scaler_run.sh): rtg640 / rtg640a / rtg640v, rtg720x480 (Paul's
  square timing), rtg800 / rtg800a, rtg768 / rtg768a, rtg320, rtgclamp,
  rtgbp13/17/25, rtgvsin (was wrrtgvs), rtgsw (640x480 -> 1280x720 ->
  640x480, i_rtg held: per switch the cut source field, the restart at the
  new length, one jump; up to 3 odd HD frames allowed, measured 2 and 3:
  750 / 755 and 750 / 747 / 762, 2..3 black frames), sw720 / sw720b (Paul's
  exact 720p mode 16-bit / 8-bit from Workbench: 2 odd frames 707 / 752,
  black 2, 0 vsync faults), seqcons.
- **Re-baselined**: scaler_run.sh rtgvsin expects H 715 (was 714);
  crt_run.sh rtg / rtg0 use +rtg720 (the PAL picture with i_rtg, S2's
  source, has no RTG geometry and stays black); the reader shows no row on
  HD lines 0..7 after a restart (bench "wrongline" counted them). Every RTG leg: RTL = model (0 codes), nat_check, ring lag
  in 2..D-1, vsync check.
- PNGs: findings/hdmi/native-scaler-s3/ (desktop 640x480, 720x480 square,
  800x600, and Paul's 720p after the switch).

### S4: one input rate on openaars -- done 2026-12-19 (with S5, one commit)
- minimig.v:482-487: crt_any = 1 under MINIMIG_OPENAARS, so dblscan is always
  off and HDMI always gets 15 kHz, except the chipset's native 31 kHz modes.
- The chip31 rule (dy = q) goes through the sequencer.
- The +dbl legs become "31 kHz source" legs: nat31 (cols pattern, dy = q,
  lag within D 32).
- The bench feeds +dbl's doubled lines as a native 625-line field; the
  amber gating needs no sim.

### S5: tests and docs re-baselined, OSD -- done 2026-12-19 (with S4)
- **golden.sh.** Re-record all 22 legs after Paul has seen the S2/S3 PNGs.
  Every pic/sig/fsig record changes: horizontal everywhere, plus the
  vertical of the former line-rate legs. Then check that hd records are
  unchanged where the leg was already exact-ratio (none in golden today; all
  use Scaling 0).
- **crt_run.sh, run.sh.** Done in S2 (see S1 + S2 as done). Left for here:
  osd2off's golden p50 check (back on once the golden set is re-recorded),
  vposdbl (S4).
- **Firmware.** ui_tabs.c:415 v_scaling (Q4) and config.c:628 mapping.
- **Edges: CRT / Full** (section 8, side blackout): two sample constants
  (CRT: 1408 samples centred on DIW lowres 129..448's centre; Full: the
  whole line) compared in the reader where it blacks taps outside [0, W)
  (pal_to_hd_upsample.sv, r_tv1, marked), chipset only; the OSD item and
  its config bit.
- **Docs.** Module headers. findings/scaler/plan.md and
  borders-aspect-plan.md marked superseded where this plan replaces them.
  README: RTG modes must be ~50/60 Hz frames; any resolution then fills the
  screen.

#### S4 + S5 as done (2026-12-19, one commit)
- **S4, minimig.v**: `crt_any = 1` under MINIMIG_OPENAARS (other boards keep
  0), so `dblscan = _15khz && !varbeamen && !crt_any` is always 0 there:
  HDMI gets 15 kHz, or the chipset's own 31 kHz modes. Other readers of
  dblscan / crt_any: amber's scanline input was already tied 0 on openaars;
  amber's selcsync goes to 1 at 15 kHz but vga_selcs is not used by
  minimig_openaars_top.v (no VGA connector; amber's output is the HDMI
  input); VGA_PIXEL / vga_strobe still follow the 15 kHz setting and feed
  only pal_to_ddr's RTG strobe, which the chipset path ignores. The boot
  F1/F2 scandoubler choice changes nothing for HDMI on openaars.
- **S4, chip31 through the sequencer**: the writer latches "31 kHz" (r_vp_dbl)
  at each restart (r_c31_on; r_seq_on = RTG or chip31, synchronised to the
  reader as r_seq_o, which now selects every run-time geometry register in
  place of r_rtg_o). Sequencer for chip31: d = q (dx = dy), the picture
  anchored at the real vsync line (top = the restart move, no measured
  TOP), centre (N1 + N2) / 4 lines; VPOS = the chipset's i_hd_voffset in
  31 kHz lines through the sequencer (r_vp_s no longer doubles it; the 2M
  window rules and the n2 prediction stay). nat_seq.py rtg(c31 = (N1, N2))
  is the definition.
- **S5 Aspect**: Fill = PAL dx 5/4, NTSC dx 9/8 (the old 60 Hz scale was
  9/8 too). Measured (lit width, Edges Full, the CRT bench frame): PAL
  1209 px (old RTL 7599d193: x 41..1249 = 1209; new x 1..1209, the 40 px
  left of the old is the centring on the DIW centre, CX unchanged), NTSC
  1272 px (x 1..1272; the old one cropped at both sides). With Edges CRT:
  PAL Fill 1126 px, NTSC Fill 1252 px; 4:3 PAL 916 (CRT) / 1095 (Full).
- **S5 Edges**: samples outside [EC0, EC1) = [CX - 704 - 282, CX + 704 -
  282) = [170, 1578) of the write are black at the reader's r_tv1 (chipset
  only; Full and RTG compare against [0, W)). Vertical not cropped.
- **S5 config bits**: crt_cfg[3:2] = {Edges Full, Aspect Fill} (were the
  Lores Filter's, reserved since 10-26; [5:4] stay reserved); OSD command
  0x34 first byte DDrrEFSS (userio_osd.v hdmi_geo); firmware
  config.scanlines bit 6 Fill (CONFIG_FILL), bit 7 Edges Full
  (CONFIG_EDGES_FULL); old configs never set them: 4:3, CRT. Scaling's
  "line rate" is gone (an old 2 or 3 loads as Sharp).
- **S5 RTG Video Pos**: 0 = centred (cfide pos_rtg resets to 0), reached by
  the firmware's VIDEOSCALE_SET_RTG on cores with OSD2_V_STATUS; the
  Video Pos items edit the pair of the screen that is on. Leg rtgpos.
- **Scanline + mask against the old RTL**: findings/hdmi/native-scaler-s5/
  (comparison.md, PNG pairs): same strength and shape; the scanline grid
  sits half an HD row later against the picture, the mask stays on HD
  columns.
- **Legs.** New in scaler_run.sh: nat50f / nat60f (Fill, RTL = model 0
  codes), edge50 / edge50w / edge50f / edge60f (widths), fillold50 /
  fillold60 (the CRT bench's frame, width / crop against the old), nat31 /
  nat31a / nat31vp (31 kHz source: the model renders from the bench's own
  ring writes, +wrdump, nat_model.py fromwr; RTL = model 0 codes, ring lag
  2..3 of D 32, no vsync fault), rtgpos (RTG HPOS +8 / VPOS +4 = rtg640
  moved). Retired: crt_run.sh vposdbl (nat31vp). Back on: crt_run.sh
  osd2off's golden p50 check. golden.sh: all 22 legs re-recorded.
- **Re-baselined in crt_run.sh**: dim, mask, mask2, maskmg, mask_dim,
  bloom, bloom_lo and beam_w* run with Edges Full (cfg bit 3): their
  regions lie in the left border, which Edges CRT blacks (beammetric's
  numbers are S2's again: 23.4 / 13.8 / 3.4 / 13.0). bypass31 / gate31
  take HD frames 7..8: chip31 shows from frame 6 (r_sval), so frames 3..4
  were black and gate31's "same pictures" compared black with black.
- **golden hd records** (HD frame lengths) against the old set: equal in
  every steady frame. Differences only at start-up and VPOS jumps, all
  known: HD frame 3 is S3's one start-up jump (PAL 784, NTSC 794, f60 938;
  old: steady from frame 2); the VPOS legs jump in frame 3 and are steady
  from 4 (vp50 / vm50 / vp60 / vm60: 765 / 803 / 771 / 817; old glided over
  frames 3..4, vp50 with a frame of no vsync and one of two); vchg's change
  at frame 4 glides 762 / 762 / 755 (old 762 / 760 / 750; 0 vsync faults,
  lag 2..14); dbl / dblcrt frame 5 754 (chip31's first sequencer move; old
  750). No old leg was exact-ratio (all used
  Scaling 0), so none had to stay equal.
- **Deviations.**
  - chip31's top is not measured: measured from its own restart, the move
    chased it (L -2, -3, -5, ...). Its centre uses (N1 + N2) / 4, not H / 2
    (H changed with each move and L oscillated -2 / -3).
  - chip31 is centred horizontally on W / 2 (the bench's +dbl cols frame:
    x 274..1043, 20 px right of the DIW centre), not on CX.
  - Fill NTSC is 9/8 (not "the old width" exactly: the old 60 Hz picture
    was wider than the screen and cropped; 9/8 is its scale).
  - borders-aspect-plan.md is not in this worktree (untracked in the main
    checkout); it is superseded by this plan's S5 and section 8 and was
    not edited. findings/scaler/plan.md has a "superseded in part" note.
- **Open (not fixed)**: QHD assumes the exact 148.5 / 113.x clock ratio
  (S6 board check); an RTG switch between modes whose field lengths differ
  by 5 lines or less is not detected as a mode change.

### S6: one image, board (Paul)
- Build on Paul's go (build-at-the-end). Timing and utilisation against 5.
- Board checks: Workbench lores/hires/shres, Paul's RTG 640x480 and
  1280x720.
- C9 (the AVI InfoFrame) from the old plan can go in the same image.

Old plan steps:
- Survive: A1/A4 (as README text), B7 (Q2), C9 InfoFrame (unchanged, separate
  commit), D's auto-centring for the chipset (still a constant CX here).
- Absorbed: A2 (S1), A3 (S1/S3), B5 (S2), B6 (moot), B8 (S5), D 31 kHz (S4).
- Old section 6's "no vertical zoom but 2.5x/3x" no longer holds: any zoom
  inside the genlock band works.

## 5. Resources and timing (estimate)

| | LUT | BRAM | DSP |
|---|---|---|---|
| removed: time path, line-rate ring, RTG 1:1, r_wend/r_wres, r_c_*, offsets | -400 | | |
| removed: WROM + gamma B/C | -30 | -1 RAMB36 | -3 |
| SWROM 2048x36 -> 512x36 (beams) | | -1.5 RAMB36 | |
| writer pack + measure + stride | +150 | 0 (same 24 RAMB36, 48-bit) | |
| sequencer (multiplier, divider, about 15 steps) | +350 | | +1 |
| reader: accumulator, weights, window, tap mux | +450 | | +2 |
| crt_post: SDEC copies, L1h | +150 | +6 RAMB18 (= 3 RAMB36) | +12 |
| **net** | **about +700 (49.4k -> ~50.1k, 79 %)** | **about +0.5 tile (104 -> ~105/135)** | **+12 (47 -> ~59/240)** |

Timing:
- clk_148 has the least margin (WNS +0.321 ns, 3364 endpoints).
- Register every step. The accumulator (27-bit add) and the weight
  multiplies each get a full clock; do not rely on the 2-clock pixel through
  a multicycle constraint.
- The tap mux (4:1 x 8 bit x 6) is registered before the SDEC address, which
  is a BRAM.
- clk_114 gets simpler: the constant divider and the r_addra mux go. Keep
  the max_fanout on r_addra and the line-end reload (:156-178, :220-224).
- The sequencer's outputs are static. A per-frame toggle marks them valid;
  clk_148 uses them only from the next restart.

## 6. Risks

1. **Chipset sample phase (CHIP_PH).** The bench RGB is ideal. On the board,
   Denise -> amber -> red_reg may sit one clk_114 off (crt_beamh says the
   same). Every 4-clock sample is stable except where the register changes,
   so set CHIP_PH mid-window. One wrong phase shows as 1-sample jitter at
   colour edges; the board check is Workbench hires text.
2. **RTG modes that are not ~50/60 Hz frames** (the 1648x937 at 36.7 Hz
   case). They are still not genlockable. The band clamp keeps the ring safe,
   but the HD frame rate is the input's. Same as today; the README says so.
3. **Linear-light horizontal blending makes thin dark text on light
   backgrounds look thinner.** This was seen vertically in October. Paul
   judges it on the S2 PNGs before S5 re-records the goldens.
4. **Mode switches.** Geometry is one frame late (as today's W). Q6: the
   restart jumps at once when the geometry changes (no VP_M glide), so a
   mode switch costs at most one bad frame. rtgsw checks it.
5. **The bench rework is the largest part of the cost.** About 40 legs change
   class. Stage S5 is mostly test work; budget it.
6. **Removing r_wend** trades a per-buffer check for frame bounds. A mode
   switch can show one frame of stale words inside the new bounds. rtgsw
   checks for it.
7. **Interlace stays chipset-only.** An interlaced RTG mode is not a thing
   in this driver.

## 7. Open questions for Paul

- Q1: PAR, 8/3 (4:3 exact) or the true 2.6 / 2.571?
- Q2: Aspect Fill option?
- Q3: superhires with Sharp: document "use Area", or a minimum box?
- Q4: Scaling values Sharp/Area only (drop line rate), or keep Nearest?
- Q5: RTG Video Pos as offsets on top of auto-centring?
- Q6: jump instead of glide on a geometry change?
- Q7: S1+S2 as one commit (the picture never broken in history), or split
  with S1's write-log legs as the gate?
- Q8: force the scandoubler off on openaars always (S4)? It changes nothing
  for any user with a CRT setting on, and the "line rate" users get the new
  scaler.

## 8. Paul's answers (2026-12-18)

- Q1: the true PAR: PAL 2.6 HD px per lores pixel (dx 1.538), NTSC 2.571 (dx 14/9).
- Q2: yes, OSD "Aspect: 4:3 / Fill".
- Q6: jump at once on a geometry change (as a real Amiga monitor resyncs); no glide.
- Q7: S1 + S2 land as one commit.
- Q3: (a), document "use Area for superhires".
- Q5: keep RTG Video Pos as a small nudge on top of the centring, default 0/0 (for odd monitors).
- Q4: drop "line rate"; an old saved value reads as Sharp.
- Full height (2026-12-18, a gate of S1 + S2): the chipset picture fills the HD height with picture + overscan, no letterbox. PAL: the whole 288-line window (lines 24..311) covers rows 0..719 at 2.5 rows a line; NTSC lines 22..261 at 3. No black rows top or bottom except what the Amiga blanks; the last line (PAL 311 / NTSC 261) not cut by a row. Horizontal stays as planned (true PAR, pillarbox; Fill in S5).
- Side blackout (2026-12-18, for S5): a CRT never showed the far left and right of the line, and some demos have garbage bars there. Black out source samples outside a centred horizontal window, chipset only (RTG has a real DE). Default "CRT": 352 lores pixels (1408 samples) wide, centred on the standard window's centre (DIW lowres 129..448); OSD item "Edges: CRT / Full" (Full = the whole line). Two run-time sample constants compared in the reader, black outside; vertical is not cropped.
- Q8: yes, scandoubler always off for HDMI on openaars (S4). Paul asked what the boot-time scandoubler choice (F1/F2 = on, fw/ctrl/main.c:271-282) would do: on openaars nothing for HDMI; the bit stays saved for the other boards.
