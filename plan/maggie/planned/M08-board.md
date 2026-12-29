# M08 On the board

## Goal
Apollo's `maggie.library`, unmodified, with the sample `Windowed` (it shows its picture through RTG alone), then a program of ours that draws into an
RTG screen's own memory. A table of pictures a second with the unit and with the library's software spans.

## Acceptance
Pictures as the software spans give, but for the documented differences (filter, blending); 30 minutes without a fault; the four demos still run.

## The test picture (Paul, 2026-12-29)
`tools/maggie/flag.png`, the resistor colour code as a Progress flag, is the standard picture for Maggie: `python3 tools/maggie/png2dds.py tools/maggie/flag.png flag.dds`.
Straight and slanted edges, ten flat colours in known order and digits: a swapped colour, a shifted block or a wrong mip level is seen at once.
Source, from Paul: https://www.reddit.com/r/vexillology/comments/1v6dbeg/recreation_of_psychophysicists_resistor_colour/ (by its address a recreation of a design by
someone called Psychophysicist). Posted by u/Click423, about July 2026 (Paul read it there). Not read here: the designer's exact name and a licence are still open. Before this branch is pushed: permission and credit, or our own drawing of the idea with credit.
