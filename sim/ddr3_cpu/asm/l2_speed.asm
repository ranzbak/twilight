;-----------------------------------------------------------------------------
; l2_speed.asm -- sim/ddr3_cpu, PROG=l2_speed.asm: what the second-level cache
; in front of the DDR3 (ddr3_fastram L2 = 1; -d NOL2D: 0) buys a CPU with
; caches of its own.  Not a pass/fail test: read the "program phase" times
; (phase 1 is preparation).  Needs XDEFS="-d STALL_MMU_N=3000000".
;   3    512 random loads in 16 KB (cached)
;   5    sequential, 8 KB just read, L1 emptied: the L2's best case
;   8    256 random loads in 4 KB, cache-inhibited (as the table walks read)
;   9   end
;-----------------------------------------------------------------------------
MBOX      equ $00001000
DDR       equ $41000000

mark      macro
          moveq     #\1,d7
          move.l    d7,MBOX+16
          endm
; \1 random loads: a0 base, d2 the offset mask (long aligned)
rnd       macro
          move.w    #\1-1,d1
          move.l    #$1234567,d0
.l\@:     mulu.l    #1664525,d0
          add.l     #1013904223,d0
          move.l    d0,d3
          swap      d3
          and.l     d2,d3
          add.l     (a0,d3.l),d4
          dbra      d1,.l\@
          endm
; sequential loads: a0 base, d1 long words
seqn      macro
          move.l    \1,a0
          move.w    #\2/4-1,d1
.l\@:     add.l     (a0)+,d4
          add.l     (a0)+,d4
          add.l     (a0)+,d4
          add.l     (a0)+,d4
          dbra      d1,.l\@
          endm

          org       $0
          dc.l      $7000
          dc.l      START
          rept      254
          dc.l      EXCEPT
          endr
START:    moveq     #0,d0
          move.l    d0,MBOX
          move.l    d0,MBOX+16
          movec     d0,tc
          move.l    #$4100C020,d0       ; DTT0: $41, copyback
          movec     d0,dtt0
          move.l    #$0000C020,d0       ; DTT1: $00, copyback (chip RAM data stays uncached)
          movec     d0,dtt1
          cinva     bc
          move.l    #$80008000,d0
          movec     d0,cacr
          mark      1
          seqn      #DDR,4096
          lea       DDR,a0
          move.l    #$3FFC,d2
          mark      3
          rnd       512
          mark      1
          cpusha    dc
          seqn      #DDR,2048
          cpusha    dc
          mark      5
          seqn      #DDR,2048
          mark      1
          cpusha    dc
          move.l    #$4100C040,d0       ; DTT0: cache-inhibited, serialised
          movec     d0,dtt0
          seqn      #DDR,256
          lea       DDR,a0
          move.l    #$0FFC,d2
          mark      8
          rnd       256
          mark      9
          moveq     #1,d0
          move.l    d0,MBOX
.h:       bra.s     .h
EXCEPT:   moveq     #99,d0
          move.l    d0,MBOX
.x:       bra.s     .x
