# S5: scanline and mask, old RTL against new RTL

Same chipset frame (`sim/hdmi_upsample/build/amiga_frame.hex`, PAL lowres
Workbench test card), `tb_crt_frame`, HD frame 6, Scaling Sharp.

- old: `rtl/openaars/adv7511/*` and `sim/hdmi_upsample` of 7599d193, in a
  scratch copy (never committed).
- new: video-scaler S5 with Aspect Fill + Edges Full (cfg bits 2 and 3), the
  only setting with the old picture width (old 1209 px, new 1209 px).

| pair    | old cfg | new cfg | effect                 |
|---------|---------|---------|------------------------|
| dim     | 0x1001  | 0x100d  | scanlines dim          |
| black   | 0x1002  | 0x100e  | scanlines black        |
| grille  | 0x1041  | 0x104d  | aperture grille + dim  |
| shadow  | 0x10c0  | 0x10cc  | shadow mask            |
| crt     | 0x1a7d  | 0x1a7d  | full CRT set (bits 2,3 were the old filter bits, now Fill + Full) |

PNG pairs (left old, right new, 4x, crops aligned on the picture):
`<effect>_bars.png` (top of the colour bars) and `<effect>_text.png`
(Workbench text). Numbers in `metrics.txt` (linear light).

## Verdict: no visible difference in strength or shape

- Picture position: new = old moved 41 px left and 1 row down. The left
  shift is the centring change (CX stays 1156, chipset picture centred on the
  DIW lowres 129..448 centre); it matches the ~45 HD px the board shows.
- Scanlines: the 5-row profile (2 source lines over 5 HD rows) has the same
  three levels in both on the blue background: dim 0.086 / 0.130 / 0.203,
  black 0.050 / 0.112 / 0.229. On the white bar min/max: dim 0.542 old vs
  0.531 new, black 0.306 vs 0.298, crt 0.742 vs 0.740. Strength unchanged.
- Scanline phase: relative to the picture top the line grid sits half an HD
  row (0.2 source line) later in new (old line boundaries at top+1.5 and
  top+4 rows, new at top+2 and top+4.5). That is the y of row 0 from the
  new sequencer, not a change in the effect; with 2.5 rows per line both
  phases occur in every frame anyway. Not visible in the pairs.
- Mask: grille (period 3) and shadow (period 2) have the same per-phase
  R/G/B levels in both, cyclically rotated by the 41 px move: the mask stays
  anchored to HD columns, as before.
