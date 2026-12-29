# I01 `$DFF1EC` and `$DFF1F4` on our scan-out
The other ten samples of the library and the public demos show their picture this way (S4). 400 to 800 LUTs. The first step of the approved SAGA screen.

What a direct assembler program needs (seen 2026-12-29): write `$DFF1EC` L picture address, `$DFF1E6` W modulo (0), `$DFF1F4` W mode (`$0B05` = 640x360, 32 bit); read the old
values back at `$DFE1EC`, `$DFE1E6`, `$DFE1F4` and restore them at the end. Without these three the program runs, but its picture is not shown.
