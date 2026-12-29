# I07 Empty parts of a layer

Paul, 2026-12-29: masked layers over the whole screen (parallax) are often mostly see-through. Not decided, nothing built.

Now: a see-through texel is not written, and a line of 16 bytes without a changed pixel is not sent. With add and multiply the old colours are read all the same: `honig_pix` asks for
the line long before the texel is there. Black added and white multiplied count as drawn.

Simulated: `honig_draw` alone, bilinear, 16-bit target, no turn, rows of 640, the three streams on one shared bus of 4 clocks a line; no display, no other traffic. Clocks a pixel:

| texture | copy | add, multiply | on the board, m2c (Masagin's CardCost) |
|---|---|---|---|
| a picture | 1.22 | 1.43 | 1.6 and 2.0 |
| all see-through | 1.22 | 1.22 | not measured |
| all black, not see-through | 1.22 | 1.43 | not measured |

- An empty pixel costs its clock and its texel whatever memory does. So leaving out the read of the old colour gains next to nothing here.
- Not writing for black added / white multiplied: 1.43 -> 1.22 there, 15 %. Tens of LUTs or less (E). The depth value must still be written.
- **The program gains most**: from the mask, once, a list of the filled runs of each row, and a job a run. An empty stretch then costs nothing. A gap is worth a second job from about 15 to 20
  pixels (24 clocks a job). Turned layers: tiles, leaving out the empty ones. Works on Apollo's unit too.
