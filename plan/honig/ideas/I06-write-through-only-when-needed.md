# I06 Write-through only when a job uses fast RAM

2026-12-29. Not designed further, not decided. Changes nothing a program can see, so it fits Paul's rule (nothing that Maggie 3D lacks), unlike the bit of I04.

Now any store to `$DFF200`-`$DFF2FF` pushes the data cache and makes every CPU store write-through until 1.2 ms after the last job (T083 in AP68080), wherever the job's memory is.

Measured on the board (m2c) by the Masagin session, its program CardCost, `../masagin/docs/board.md`; clocks a pixel, CPU drawing in cached fast RAM:

| | engine idle | within 1.2 ms of a job | while a job runs |
|---|---|---|---|
| run of 640 | 0.8 | 6.2 | 7.4 |
| solid 300 x 200 | 1.5 | 7.0 | 7.7 |
| slanted 20 x 340 | 13.4 | 20.6 | 24.7 |

Idea: card memory is write-through anyway. If target, depth buffer and texture of all jobs lie on the card, fast RAM can stay copyback. The first job with an address in fast RAM
does what happens now.

To solve first:
- The unit's writes drop lines by their address modulo 4 MB. That is safe now because no line is dirty; with copyback on, a dirty line that only looks the same must not be dropped.
- The push starts at the first store to any of the registers. It would have to wait for the address registers, and still be done before the job starts.
- It helps only programs whose textures are on the card. Ask Masagin and Gravity where theirs are; a texture the CPU writes for every picture costs more there.

Answer from the Masagin session, 2026-12-29 (its estimates): its textures are in fast RAM, about 60 MB for all scenes, so it would gain nothing as it is. One scene's textures (1 to 20 MB)
would mostly fit on the card, at about 28 ms a MB for copying them there. Gain then: thin shapes drawn straight on the card 32.8 -> 26.5 clocks a pixel, 20 % of the CPU's part. In its words
no reason to build it for Masagin alone. Gravity: not asked yet.
