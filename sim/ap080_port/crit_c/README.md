# The critic's bench of DDR3_LINEW (H02 step C)

Needs: what `../run.sh` needs, and the core with LINE_WB in `lib/AP68080` (a link or a copy; it must have the repair of CPUSHP, fee67d4 or later).
`VASM=<vasmm68k_mot>`, `JOBS` for Verilator, `P` runs at a time.

```
bash run.sh build c                                      # POST, LINE64, LINEW, B2B=1 by default; LINEW=0 B2B=0: the machine before
bash run.sh run c 101 130 3000 +snd +blt +irqp=3000 +scan +eng        # random programs, memory compared at the end
bash run.sh run c 501 512 2000 +scan +eng +hard +resets=100 +cutbrd   # the board's reset in the middle of line writes; +cutlw: the CPU's alone
bash fence.sh                                            # what a fence and a push cost each other, with and without the fence repair, and with LINEW=0
bash faults.sh [<name> ..]                               # planted faults, against these programs and against the author's
bash same_fastram.sh                                     # LINEW=0 is the ddr3_fastram of before (yosys)
```

| | result |
|---|---|
| wrong data in memory | none in any run of the design |
| found | the fence starved by a long push (1,694 clocks; repaired: 9c1a861e) and CPUSHP that went on in another page (older; repaired: core fee67d4) |
| planted faults that only this bench finds | keep, half, busy, mark (the core's `tb_extw` was not tried with them), held (`held.py`) |
| that nothing finds | rdpass, beside, sent, rstack, drop, idle: by reading, terms with a margin; nobody has proved it |

`rules.py` repairs a false alarm in a copy of `../store_rules.sv`: a byte that holds 00, then another value, then 00 again is called "old" (seed 32).
