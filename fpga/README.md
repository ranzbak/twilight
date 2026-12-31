# Boards

`openaars/` is the OpenAARS IO board with a QMTech XC7A100T core board (Vivado, `project_1`); its subfolders hold the pins and timing rules of each
pair of boards. See the top-level [README](../README.md).

The boards of the older Minimig (MiST, Turbo Chameleon 64, DE0-Nano, DE10-Lite) are not here: nobody has built them since the TG68K left. The last
commits that had them are tag `d3_stable` (with the TG68K) and the history of this folder. The core stays free of Artix-7 parts where it can: those sit
behind switches that are off by default.
