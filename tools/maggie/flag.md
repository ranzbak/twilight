# flag.svg and flag.png, the test picture

Resistor colour code pride flag.
Original design by perceptophore@bsky.social; remix by Andrey Yanev, https://github.com/LZ1AKX/PrideResistor
(posted by u/Click423, https://www.reddit.com/r/vexillology/comments/1v6dbeg/recreation_of_psychophysicists_resistor_colour/).
Licensed under CC BY-SA 4.0, https://creativecommons.org/licenses/by-sa/4.0/. This holds for the picture and for textures made from it, not for the rest of
this repository.

`flag.svg` is `pride_resistor_ANSI.svg` from there, unchanged (2026-12-29). Our changes: `flag.png` is drawn from it with the font Verdana, as the file names none;
`png2dds.py` scales that to a square with black below and packs it as DXT1.

    sed '0,/<svg/s//<svg font-family="Verdana"/' tools/maggie/flag.svg | rsvg-convert -w 1200 -h 750 -o tools/maggie/flag.png
    python3 tools/maggie/png2dds.py tools/maggie/flag.png flag.dds
