# N02 Network card: Am7990, link and log in the firmware

After `net-contract.md`, sections 2 to 4: `fw/ctrl/net/`.  A core without the card (ID reads 0) runs the firmware as before.
Host build with tests (`fw/ctrl/test/` style): `lance.c` against a model of the card RAM, `link.c` with damaged frames, bytes lost, speed fall-back.
Boot messages and `printf` keep working before, during and after a connection, also from an error page; output must not block the disk work.
Give in the hand-over: code size, RAM, worst time an event waits, instructions per packet and per byte (counted, not guessed).
Speed of the inner loops: a register access costs tens of clocks, so take two bytes at once (UDATA2) and a table for the CRC.
