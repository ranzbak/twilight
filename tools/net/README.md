# openaars-net: the PC side of the network card

One USB cable to the board gives the PC a network interface to the Amiga (`oanet0`), a virtual serial port for ZModem and the log of the board.
Linux, Python 3.10 or newer, nothing to install besides `iproute2` (and `iptables` for the internet part, `lrzsz` for ZModem):

    sudo apt install python3 iproute2 iptables lrzsz

Test without board, root or network (25 seconds):

    cd tools/net
    ./openaars-net --selftest

## Once per start of the PC: the network interface

    sudo ip tuntap add dev oanet0 mode tap user "$USER"
    sudo ip addr add 192.168.70.1/24 dev oanet0
    sudo ip link set oanet0 up

Amiga: address 192.168.70.2, mask 255.255.255.0.  Undo (the address goes with it):

    sudo ip tuntap del dev oanet0 mode tap

If the PC has a firewall that is on (`sudo ufw status`), it answers ping but no other connection from the Amiga.  To let the Amiga in, and to undo that:

    sudo ufw allow in on oanet0
    sudo ufw delete allow in on oanet0

## Every time: the program

    ls -l /dev/serial/by-id/
    ./openaars-net --port /dev/serial/by-id/usb-Silicon_Labs_CP2105_..._if00-port0

- Take the `if00` port: that is where the log is, and only that half of the CP2105 does 2 Mbaud.  A "Permission denied": `sudo usermod -aG dialout "$USER"`, then log in again.
- Close other terminals on that port first.  While the program runs, nothing else can open the port.
- The log of the board appears on the screen, or with `--log FILE` in a file.  Messages of the program itself start with `openaars-net:`.
- The program waits for the board, connects when the card answers, and starts again by itself after a reset, another FPGA image or a pulled cable.
  With an image without the network card it is a terminal at 115,200 baud that only shows.  It also sends a HELLO of 12 bytes a second there.
- `--no-tap` works without the interface, `--stats` prints counters every 10 seconds, `--baud 921600` asks for another speed.  Stop with Ctrl-C.

"Longest read" in the counters says how full the kernel's buffer of 4,095 bytes has been.  At 4,095 bytes were probably lost: the PC was too busy.

## ZModem

`--serial-link ~/amiga-serial` gives the virtual serial port a fixed name.  Send a file, or receive one in the current folder:

    sz -b FILE < ~/amiga-serial > ~/amiga-serial
    rz -b < ~/amiga-serial > ~/amiga-serial

A terminal program works on it too; its speed setting does not matter.  What the Amiga sends while nobody reads is kept, about 100 KB, then the Amiga waits.

## Option: the Amiga on the internet, through this PC

This PC then passes on what the Amiga sends and gives it its own address.  Run all lines in one terminal and keep the output of the first (0 or 1) for the undo:

    sysctl -n net.ipv4.ip_forward
    sudo sysctl -w net.ipv4.ip_forward=1
    sudo iptables -t nat -A POSTROUTING -s 192.168.70.0/24 ! -o oanet0 -j MASQUERADE
    sudo iptables -I FORWARD 1 -i oanet0 -j ACCEPT
    sudo iptables -I FORWARD 1 -o oanet0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

Amiga: gateway 192.168.70.1, name server 9.9.9.9 or the one of your router.  With these lines the Amiga also reaches your home network.  Undo (all of it is gone after a restart of the PC as well):

    sudo iptables -D FORWARD -o oanet0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
    sudo iptables -D FORWARD -i oanet0 -j ACCEPT
    sudo iptables -t nat -D POSTROUTING -s 192.168.70.0/24 ! -o oanet0 -j MASQUERADE

and, only if the first line said 0:

    sudo sysctl -w net.ipv4.ip_forward=0
