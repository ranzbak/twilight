# oaserial.device

A serial port for terminal programs (NComm, Term) that runs over the network card and its USB cable to the PC, at about 180 KB/s.
It behaves like `serial.device`; at the other end `openaars-net` (`tools/net/`) gives the PC a virtual serial port for `sz`, `rz` or a terminal program.
No byte is lost: every byte is acknowledged, and both sides stop when the other one does not read.  TCP/IP can run at the same time over the same cable, but is not needed.

## Install on the Amiga

Needs an FPGA image and OSD firmware with the network card, Kickstart 2.0 or newer, a 68020 or better, and Commodore's `a2065.device`:

    Copy a2065.device   DEVS:Networks/
    Copy oaserial.device DEVS:

## Use

On the PC (its [README](../../tools/net/README.md) has the port's name and what to do about "Permission denied"):

    sudo apt install python3 lrzsz
    cd tools/net
    ./openaars-net --port /dev/serial/by-id/usb-Silicon_Labs_CP2105_..._if00-port0 --no-tap --serial-link ~/amiga-serial

Leave out `--no-tap` when the Amiga is on the network as well.

In NComm's serial settings: device `oaserial.device`, unit 0, 8 data bits, no parity, 1 stop bit.  Baud rate and handshake make no difference.
As soon as the terminal program opens the device, `openaars-net` says `the serial port is open on the Amiga`.  Then, in a second terminal on the PC:

    sz -b FILE < ~/amiga-serial > ~/amiga-serial       # to the Amiga
    rz -b < ~/amiga-serial > ~/amiga-serial            # from the Amiga, into the current folder

Term and others: the same device name and unit.  Choose large blocks and no carrier check where the program asks.

## What to know

- **The device stays in memory until the next reset** once a program has opened it, about 130 KB with its buffers: `a2065.device` never gives a waiting read back.  Closing it lets the next
  program open it.  A new version of the file works after a reset.
- One program at a time, unless both open it shared.
- When the PC does not answer (program stopped, cable out), the terminal program waits; it gets no error.  Its transfer goes on when the PC is back, and it can cancel as always.
  When `openaars-net` itself was started again in the middle of a transfer, what was on its way between the two is gone.
- A program that leaves without taking its requests back (AbortIO) gets no answer to them any more once the device is closed.
- What a program on the PC writes while no program on the Amiga has the device open waits, and arrives at the next one that opens it.
  After a reset of the Amiga it is thrown away.
- A break, parity, 7 bits, XON/XOFF and the baud rate are accepted and change nothing.  Carrier, CTS and DSR always read as ready.
- 32 KB wait in the driver each way.  `SDCMD_QUERY` never says more than the program's own buffer size (`io_RBufLen`).
- A frame that is damaged on the line costs half a second and no byte.

## Build

`oaserial.device` is in this directory, built.  To build it on a fresh Ubuntu:

    sudo apt install make
    sudo snap install code --classic
    code --install-extension BartmanAbyss.amiga-debug        # brings the compiler and elf2hunk
    cd amiga_sw/OaSerial
    make

`TOOLS=<directory with opt/bin/m68k-amiga-elf-gcc and elf2hunk>` if they are not in `~/.vscode/extensions`.

| File | |
|---|---|
| `device.c`, `sana.h` | the device: the program's requests, and the process that talks to `a2065.device` |
| `proto.c`, `proto.h` | the protocol, without Amiga calls.  Rules: `plan/complete/net-contract.md`, section 8; the PC's side is the class `Serial` in `tools/net/openaars-net` |

## Tests

    sudo apt install gcc python3 lrzsz
    make test                    # 1 minute: both sides of the protocol over a line that loses, doubles and reorders frames
    test/zmodem.py               # 30 seconds: sz and rz through both sides at the line's speed
    test/speed.py                # the protocol's speed by calculation, for several acknowledgement rates
    test/mutants.py proto; test/mutants.py pc       # planted faults, a few minutes each

The driver itself, in FS-UAE with the real `a2065.device`, the card's firmware (`fw/ctrl/net`) and `openaars-net`.  No window appears.
It needs a built FS-UAE source tree as `sim/net_uae/README.md` describes it, in a copy of its own (`make.sh` changes it), a Kickstart, a bootable Workbench directory and `a2065.device`:

    cp -r ~/work/fsuae-openaars ~/work/fsuae-n06            # once
    make build/oatest
    export AMIGA_ROM=<Kickstart 3.x> AMIGA_HD=<Workbench directory> DRIVER=<a2065.device>
    test/fsuae/make.sh                                      # once, and after changes in fw/ctrl/net
    test/fsuae/run.py cmds                                  # each of these about a minute
    test/fsuae/run.py blocks
    test/fsuae/run.py slow abort
    test/fsuae/run.py reset
    test/fsuae/run.py gone
    test/fsuae/run.py again
    test/fsuae/run.py --freeze stream=700000
    test/fsuae/run.py --lose 10 stream=500000
    test/fsuae/run.py --roadshow <Roadshow directory> stream=3000000             # TCP/IP beside it
    test/fsuae/run.py --roadshow <Roadshow directory> --offline stream=1500000
    test/mutants.py device                                  # planted faults, about 10 minutes

Real speed with the FPGA's RTL and the firmware: legs `serrx`, `sertx`, `serboth`, `sernet`, `serdisk` of `sim/net_chain`.
