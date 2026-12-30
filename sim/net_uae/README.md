# The network card against UAE's A2065

The firmware's Am7990 (`fw/ctrl/net/lance.c`) and UAE's `a2065.cpp`, on which the Amiga driver works, get the same script of Amiga accesses and frames.
Compared: every register read, all 32 KB of card RAM (descriptors and buffers), the interrupt, every frame sent. The contract is `plan/complete/net-contract.md`;
where its section 6 says "not as UAE", that text is the reference and the script is not compared from there on (counted by name).

## Run

    sudo apt install g++                                 # C++20, with the address sanitizer
    export UAE_SRC=~/work/fsuae-openaars/src             # any FS-UAE source tree; its a2065.cpp (GPL) is compiled from there, never copied
    LANCE=../../fw/ctrl/net/lance.c ./run.sh             # directed tests, 2000 random scripts with three timings of the firmware, the real driver's script
    ./run.sh                                             # the same with standin.c, a small LANCE of the tester's
    ./run.sh --mutants                                   # the bench's own test: every planted error must be found by the check named in mutants.txt

With the real register file (needs `verilator`): `RTL=../../rtl/net/a2065.v LANCE=... ./run.sh`. The model of the logic then runs beside the RTL, every access goes to both,
and what they read, CSR0, the interrupt and at the end the whole RAM must be the same. The two sides take turns, 1 to 6 clocks apart; two accesses in one clock, the serial
port, IRQPEND and the autoconfig chain are not covered here but in the RTL's own bench. Without UAE on the machine: `NO_UAE=1 ./run.sh --directed`.

`net_hw.h` is taken from beside `LANCE`, else from `fw/ctrl/net`, else from `NET_HW`. Single pieces: `--directed`, `--random --seed N --count N`, `--test NAME`, `--list`,
`--play FILE` for a script. A random script that fails is cut down to the shortest one with the same failure and printed; it can be played.

## The parts

| | |
|---|---|
| `uae_ref.cpp`, `uae_stub.h` | UAE's card with stubs around it. Two things are turned the contract's way: the order of the FCS bytes, and a transmit pointer that waits instead of walking on |
| `card.cpp` | the register file after the contract, and a watch: the firmware may write only into what it owns, and RINT and TINT come after the descriptor is given back |
| `bench.cpp` | scripts, comparison, shortening, the random scripts: rings of 1 to 16, chained and odd buffers, wrap round the end of the RAM, missed frames, filters, stop and restart |
| `directed.h` | the cases of section 6; a STOP and restart of the driver at every single access of the firmware; a model of a2065.device 2.16 (from its code) that runs between the firmware's accesses |
| `rtl_card.cpp` | the bus of `a2065.v` for the bench |
| `scripts/driver.txt` | what the real a2065.device does in FS-UAE: every access and frame, from `fsuae/` |

The firmware runs `at-once` (after every access), `late` (only when the script waits), or `between` (the Amiga's next accesses fall between those of the firmware).

## In FS-UAE

`fsuae/` puts `card.cpp` and `lance.c` beside UAE's card, in a copy of FS-UAE that must be configured and built already, and lets the real driver ping the emulator's gateway:

    cp -r ~/work/fsuae-openaars ~/work/fsuae-net         # once
    cd fsuae && ./nettest.sh                             # the Amiga program; needs VSCode's "Amiga C/C++" extension and sana2.h (SANA2=<directory>)
    LANCE=../../../fw/ctrl/net/lance.c ./make.sh
    DRIVER=<a2065.device> ./run.sh                       # UAE's card, then ours; no window appears

The driver must be somebody's own copy (Aminet: `a2065v216a`); it is not in the repository. In the glue, our card touches UAE's `uae_int_requested` only when its interrupt
changes: other threads set their bits in that word without a lock, and writing it on every line lost the disk's interrupt (9 of 10 boots hung without any firmware running).

## Known differences that are accepted

- After a STOP the firmware may still put up to about 40 words of a frame into the old receive buffer. Descriptors and CSR0 are not touched. The driver's layout never changes.
- INIT and STRT in one write with other DTX or DRX bits than before: UAE takes the old ones; tested by `init-and-strt`, left out of the comparison.
- An init block that runs over the end of the 32 KB: UAE reads behind its RAM there (found by the address sanitizer), the card goes on at the start. Left out of the comparison.

## UAE, the data sheet and the driver

No copy of the data sheet is at hand: that column is from memory. "Driver" is a2065.device 2.16, read from its code.

| | UAE | Am7990 | The driver needs | Contract |
|---|---|---|---|---|
| FCS behind a received frame | high byte first | order of the line | only the 4 bytes in the length: it takes RMD3 - 18 | line |
| Transmit descriptor not owned | walks on | waits | waits: uses its 4 descriptors in turn | waits |
| Transmit without TDMD | looks every 16 lines | looks every 1.6 ms | no, it always writes `$48` | looks |
| Under 60 bytes to send | BUFF, UFLO, transmitter off | goes out short | no, it pads to 60 | goes out; under 14 dropped with TINT |
| Over 1,514 bytes to send | goes out | BABL | cannot happen | not sent, BABL and TINT |
| Status bits left in a descriptor | stay | written anew | clears them itself | written anew |
| MODE_LOOP | ignored, goes to the line | comes back | not used | comes back |
| DTCR without ADD_FCS | cuts 4 bytes | sends as it is | not used (mode is 0 or `$8000`) | cuts |
| LADRF | any bit: all multicast | hash | the hash: it sets one bit an address | hash |
| Promiscuous, multicast, LADRF 0 | dropped | taken | taken | taken |
| No descriptor left in a frame | marks the one it does not own, receiver off, no interrupt | BUFF, ERR in the last own one | cannot happen: buffers of 1536 bytes | data sheet |
| INIT and STRT in one write | DTX, DRX of the old mode | new mode | not used: INIT, IDON interrupt, `$140`, `$42` | new mode |
| STOP with INIT or STRT, while stopped | does INIT, STRT | only STOP | not used | only STOP |
| STOP | also CSR3 = 0 | also CSR3 = 0 | writes CSR3 after it each time | CSR3 = 0 |
| Address filter | the card's own MAC, translated | PADR | PADR | PADR |
| Order of writes in a descriptor | status first, then the length | status last | status last: it looks at OWN between interrupts | status last (watched) |
| OWN without STP | walks on, leaves OWN | clears OWN, walks on | cannot happen | clears OWN, walks on |
| A chain that ends in a descriptor not owned | marks that one | marks the last own one | cannot happen | as UAE |
