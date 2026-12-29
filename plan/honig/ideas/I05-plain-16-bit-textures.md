# I05 Textures of plain 16-bit pixels (RGB565)

Asked on 2026-12-29 by the session that ports Metamorphosis: use the last finished picture as a texture and move or zoom it for the pictures in
between, so that the camera glides at 15 pictures a second or more while whole ones come at 3 or 4. **Decided by Paul on 2026-12-29: not built.**
Maggie 3D does not have it, and additions of our own make it harder to stay compatible later.

- What: a mode bit of ours; rows of a power of two, wrap or clamp, point sampled. A real V4 does not have it and would read the picture as DXT1.
- Cost, an estimate from reading `rtl/honig/honig_tex.v`, not synthesised: 120 to 250 LUTs, no DSP, no block RAM. The pixel pipeline alone has +1.10 ns;
  the risk is the whole image (93 to 97 % of the slices, timing met by 0.00 to 0.03 ns).
- A cache line holds 8 texels of one row, not 8 x 4: at least four times the texture reads at 1:1, bad for strongly turned pictures. Not simulated.
- First try it without hardware: the CPU makes DXT1 of the finished picture (640x360 = 14,400 blocks; a guess of 200 to 400 clocks each, 25 to 50 ms a
  picture). That should run on a V4 too and can use the filter. Only if that is too slow or too ugly is this idea worth its LUTs.
- **2026-12-29: not needed for now.** The Metamorphosis session tried the DXT1 way on the PC with 8 finished pictures: at most 0.4 % of the pixels are off by more
  than 40 of 255, by eye the same; 54 to 98 % of the blocks have one colour. Not covered yet: pictures with the demo's textures, and the CPU time.
