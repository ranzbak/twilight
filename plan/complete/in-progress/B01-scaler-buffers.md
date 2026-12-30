# B01 Scaler line buffers of the exact length

`rtl/openaars/adv7511/pal_to_hd_upsample.sv`: its line memory takes 24 block RAMs.  Give the buffers the length the picture needs; about 6 block RAMs less, no LUT more than 20.
The picture stays the same bit for bit in every mode: `sim/hdmi_upsample/run.sh` and its golden pictures, PAL and NTSC, RTG 640x360, 1280x720, 4:3.
First say on one page where the 24 go (width, depth, how many lines, which are never written) and what 7-series block RAM allows (36x1024, 18x2048, 9x4096); then change it.
Count with yosys (`synth_xilinx`) before and after.
