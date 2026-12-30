# I08 Warp3D programs on Honig

2026-12-30, from SAGADriver 3.4 (Paul's download; read by path in `~/.cache/saga-driver`, never committed). Read from the files' constants and text only; nothing has been run.

**Corrects the study:** it says that no program writes the Maggie registers but through `maggie.library`. Two libraries of the same package do:
- `Warp3D.library` 4.2, "soft3d.library for Vampire/Maggie3D 1.00 build Jul 6 2025": addresses from `$DFF250` on, among them the quadratic steps `$DFF268`/`$DFF26C`, light, depth.
- `Maggie3D.library` 1.5: `$DFF250` and on, and a software version ("MaggieEmulation"). It waits for the unit with `BTST #14,$DFF002`, and looks at `$DFF3FC`.

So old Warp3D games and programs may run on Honig as it is. In place already: the registers, busy in bit 14 of `$DFF002` (M07), the board number in `$DFF3FC`.

To check, in this order:
1. In the emulator with the Honig model: do both libraries open, which path do they take (hardware or software), which registers and mode bits do they write? Do they use the quadratic mode (mode bit 5) or the
   divide per pixel (bit 10), which Honig does not build? They may write 0 to those steps, as `maggie.library` does.
2. Which form of the FPU instructions they use (BANK, as our core has, or the `$FCxx` form it lacks).
3. A small Warp3D program of our own on the board, then a real game that Paul has.

No RTL from this without Paul's word; a mode of Maggie 3D that turns out to be missing may be added (it is theirs, not one of our own).
