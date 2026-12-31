# R01 A repository of its own for the 68080 system

Asked for by Paul, 2026-12-31: this is no longer a classic Amiga core. Own repository, the dependencies as submodules, the newest working state on `main`.
**Paul agreed, 2026-12-31 ("Yes, make it so").** Name: **Twilight**, repository `Twilight-080` (Paul, 2026-12-31 15:20; before that `OpenAARS-080`). He did not say public or private, so it starts **private**; opening it is his step. It is created on GitHub after H01 has run on the board. Preparation (parts 1 and 2 below) started 2026-12-31 on branch `cc-r01`.

## Proposal
- Start from `core-complete` **with its full history** (credits, GPL, merges from upstream stay possible). First step is a second remote on the same local repository: worktrees and running agents notice nothing.
- `main` = the newest state that has run on the board. Work goes on branches; each board image gets a tag.
- Submodule: AP68080. Out: the three AP68040 submodules, the 68040 build and the boards we do not build, unless a bench still needs them.
- To judge one by one, as submodules or left in: OSD CPU, DDR3 controller, HRTmon, our Amiga tools.
- MinimigAGA_TC64 stays as the classic line (68040), with a line in its README that points here. Paul's old branches are not touched.
- The name must not be Apollo's or Vampire: those are the names of other people's products.

## To settle first
- The ap68080 repository is private. A public repository with a private submodule cannot be built by others.
- Look through files and history for material that must not be published again (ROMs, drivers, demo data).

## Parts
1. Look through all files and the whole history for what must not be published; judge each dependency: submodule or left in.
2. Branch `cc-r01`: the 68040 submodules, builds and unused boards out, README new. Merged after H01.
3. Create the repository, push, tag, fresh clone, proof. Coordinator only.

## Order
After H01 is merged and its image has run on the board; before S08, X01, V01 and D01.

## Proof
A fresh clone with `--recurse-submodules` on another folder builds the same firmware, passes the benches, and gives an image whose figures match, from the README's commands only.
