# B01 Scaler line buffers of the exact length

`rtl/openaars/adv7511/pal_to_hd_upsample.sv`: its line memory takes 24 block RAMs.  Give the buffers the length the picture needs; about 6 block RAMs less, no LUT more than 20.
The picture stays the same bit for bit in every mode: `sim/hdmi_upsample/run.sh` and its golden pictures, PAL and NTSC, RTG 640x360, 1280x720, 4:3.
First say on one page where the 24 go (width, depth, how many lines, which are never written) and what 7-series block RAM allows (36x1024, 18x2048, 9x4096); then change it.
Count with yosys (`synth_xilinx`) before and after.

## Where the 24 block RAMs went (2026-12-30)
One ring of 16384 words x 48 bits; a word is two samples of 24 bits.  In 7-series block RAM that is 24 pieces, whichever width is taken (16384x2: 24; 4096x9: 4 x 6).
All 48 bits are needed: AGA and the RTG palette modes have 8 bits a colour.  The lines had a power of two of room each:

| Input | Samples a line | Words used | Words of room | Lines of room | Lines the reader needs |
|---|---:|---:|---:|---:|---:|
| PAL, NTSC 15 kHz, lowres to super-hires (always one sample per CLK_28) | 1684 | 842 | 1024 | 16 | 14.4 / 12.5 |
| 31 kHz chipset | 842 | 421 | 512 | 32 | 4 |
| RTG 1280 | 1280 | 640 | 1024 | 16 | 4 to 13 |
| RTG 640 to 1024 | 640-1024 | 320-512 | 512 | 32 | 4 to 28 |
| RTG up to 512 | 320-512 | 160-256 | 256 | 64 | 4 to 31 |

So with PAL 182 of every 1024 words (18 %) were never written, with RTG 1280 38 %.  4:3, Fill and the edges change what is read, not what is stored.
Block RAM of 7 series: 512x72, 1024x36, 2048x18, 4096x9, 8192x4, 16384x2, 32768x1.  12288 words = 8192 deep (8192x4, 12 pieces) + 4096 deep (4096x9, 6 pieces) = 18.

## What changed
- `RING_WORDS` (parameter of `pal_to_hd_upsample`): 12288, or 16384 with the old limits.
- The lines lie one after another without gaps; a table of 64 start addresses (half a block RAM) tells the reader where a line begins.
- The chipset's lines below the picture (from 296 after the restart, vertical blanking) are not stored.  Without this PAL interlace overwrote words
  that the last rows still read: found by the new word check, not visible in the picture comparison.
- The genlock band (how far reader and writer may drift apart in a frame) follows the width: 58 lines to 384 samples, 44 to 512, 26 to 816, 20 to 1024
  (19 if the reader is the faster one), 10 to 1664, 7 above.  A mode that needs more is scaled a little differently, as the old bands did; it is not torn.
- A line longer than 2048 samples is cut at 2048: nothing goes into the next line, W is measured as 2048 (before: the reader wrapped round in the line).
- `tb_crt_frame.v`: every ring word carries its line and place, every read of a shown sample is checked, and the highest fill is printed ("words U of S").
  New legs in `scaler_run.sh`: rtgtall (1024x768, 886 lines), ringw1024 / 1664 / 2048 (the worst case of each width) and ringw2100 (line too long).

## Result (2026-12-30)
| yosys, `pal_to_hd_upsample` alone | Before | 12288 words | 16384 words |
|---|---:|---:|---:|
| RAMB36 / RAMB18 | 24 / 0 | 18 / 1 | 24 / 1 |
| LUT cells | 2624 | 2581 | 2634 |
| Flip-flops | 2537 | 2498 | 2497 |

`synth_xilinx -family xc7`; yosys 0.52 stops on initial values in its DSP step, so they were dropped just before it.  Not built with Vivado.

- Old and new RTL side by side, 67 legs, every HD frame from the second on compared by hash of the picture and of the output pins: 60 the same in every
  frame (all PAL, NTSC, 640x360, 1280x720, 4:3, Fill, and every timing in `Picasso96Settings.txt` but 1024x768).  Golden pictures: 20 of 22 legs as recorded.
- In six legs one frame per mode change differs (off, sw, sw720b, nat31*; also golden dbl, dblcrt, re-recorded for that frame).  The old ring
  shows wrong lines in that frame too.  It is not always one frame: the critic's 592 random switches gave two or more wrong frames in 46, with the
  old ring as with the new; in three frames only the new ring was wrong.  Some switches never recover: B02.
- 1024x768 with 886 lines a frame: about 666 rows by 888 columns, before 671 by 895.  The whole picture is there, nothing is cut off; the bench finds
  every source line and column, equal to the model, no wrong word read.  1024x768 with 806 lines still fills 720 rows, unchanged.
- Highest fill of the ring: 11929 of 12288 words (PAL interlace); RTG 11799 (1664 wide, worst case).
- Mode with too few lines a frame for its width (the reader is faster than the writer): the limit makes the picture a little larger, not smaller, and the sides
  are cut, as before.  1024x480 with 560 lines: 21 columns a side, before 14.  None in the settings file.

## Repairs after the critic (2026-12-30)
- The bands did not all fit at their widest line.  832x1117 in 1201 lines tore one row a frame, 832x1088 in 1164 two; 1024x1149 in 1175 lines (the
  reader faster than the writer) one.  The band of 26 lines now ends at 816 samples, and 817 to 1024 samples have 19 lines in the direction that
  tore.  The sum per band is in the comment at `band_of`.  No mode of `Picasso96Settings.txt` changes.
- New legs: ringw512, ringw816, ringw832, ringw1024b, the worst or nearly worst mode for each edge from a sweep of 12000 random timings a width.
  Planted: the band of 58 lines at 512 samples (251842 wrong reads) and that of 26 at 832 (764); ringw512 and ringw832 fail.
- Passed: ringw*, rtgtall, rtg768, rtg800, rtg1024, rtg720c, rat50 (PAL), rat60 (NTSC).
- Run again by the coordinator on the commit itself (426cb455): ringw512, ringw816, ringw832, ringw1024b, all pass. The whole set of 71 legs runs with B02.
