;-----------------------------------------------------------------------------
; rtg_cpu_test.asm -- sim/ddr3_cpu --rtg: the CPU's rate into the RTG window
; on the DDR3 (findings/rtg-review/cpu-path.md).
;
; The loops are RtgBench's "CPU write/read 640x480" (four MOVE.L or ADD.L
; (a2)+ and a DBF), each phase over RTGBYTES; the bench prints the time of
; every phase marker, so a phase's rate is RTGBYTES / (t(next) - t(phase)).
; Caches as the board runs them: DE+IE, DTT0 copyback over $40000000-
; $5FFFFFFF (the RTG card and the DDR3 boards); the RTG window's copyback
; pages are cached write-through by the core (dc_wt, DC_WT_PAGE $40).
;
;   phase 2  MOVE.L stores into the RTG window        (timed)
;   phase 3  ADD.L loads from the RTG window          (timed, cold: write-through
;            does not allocate, so every line is a miss)
;   phase 4  pattern write + read-back compare in the window      code 40
;   phase 5  MOVE.L stores into DDR3 fast RAM, copyback (timed)
;   phase 6  CPUSHA DC, then ADD.L loads from that fast RAM (timed, misses)
;   phase 7  MOVE16 fast RAM -> RTG window             (timed)
;   phase 8  read-back of the MOVE16 copy              code 41
;   phase 9  MOVE.L stores into DDR3 fast RAM mapped write-through (DTT0
;            CM 00, as the OS mapped the DDR3 boards before 12-20) (timed,
;            ends at the phase 14 marker); read-back    code 42
;   phase 12 4 KB straight-line code from DDR3 fast RAM (timed, I-cache misses)
;
; Mailbox as asm/ddr3_cpu_test.asm: $1000 status, $1004 address, $1008
; expected, $100C got, $1010 phase.
;-----------------------------------------------------------------------------
MBOX      equ $00001000
STACKTOP  equ $00007000
RTGBASE   equ $40000000        ; the RTG card, DDR3 $F000000
DDRBASE   equ $48000000        ; DDR3 board 0, 128 MB (bench: Z3RAM3_BASE $48)
          ifnd      RTGBYTES
RTGBYTES  equ 1024
          endif
RTGLOOPS  equ RTGBYTES/16

          org       $0
          dc.l      STACKTOP
          dc.l      START
          rept      254
          dc.l      EXCEPT
          endr

START:    moveq     #0,d0
          move.l    d0,MBOX
          move.l    d0,MBOX+4
          move.l    d0,MBOX+16
          movec     d0,tc
          move.l    #$401FC020,d0      ; DTT0: $40-$5F, both modes, copyback
          movec     d0,dtt0
          moveq     #0,d0
          movec     d0,dtt1
          move.l    #$80008000,d0      ; DE + IE
          movec     d0,cacr
          moveq     #1,d7
          move.l    d7,MBOX+16

; phase 2: stores into the window, RtgBench's loop
          moveq     #2,d7
          move.l    d7,MBOX+16
          movea.l   #RTGBASE,a2
          move.l    #$A5A5A5A5,d0
          move.w    #RTGLOOPS-1,d1
p2:       move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          dbf       d1,p2

; phase 3: loads from the window
          moveq     #3,d7
          move.l    d7,MBOX+16
          movea.l   #RTGBASE,a2
          moveq     #0,d0
          move.w    #RTGLOOPS-1,d1
p3:       add.l     (a2)+,d0
          add.l     (a2)+,d0
          add.l     (a2)+,d0
          add.l     (a2)+,d0
          dbf       d1,p3
          move.l    d0,MBOX+20         ; (keep the sum visible)

; phase 4: a distinct value per longword, then read back and compare
          moveq     #4,d7
          move.l    d7,MBOX+16
          movea.l   #RTGBASE+$10000,a2
          move.l    #$C0DE0000,d2
          move.w    #RTGLOOPS*4-1,d1
p4w:      move.l    d2,(a2)+
          addq.l    #1,d2
          dbf       d1,p4w
          movea.l   #RTGBASE+$10000,a2
          move.l    #$C0DE0000,d2
          move.w    #RTGLOOPS*4-1,d1
p4r:      move.l    (a2)+,d3
          cmp.l     d2,d3
          bne       f40
          addq.l    #1,d2
          dbf       d1,p4r

; phase 5: stores into DDR3 fast RAM (copyback)
          moveq     #5,d7
          move.l    d7,MBOX+16
          movea.l   #DDRBASE,a2
          move.l    #$5A5A5A5A,d0
          move.w    #RTGLOOPS-1,d1
p5:       move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          dbf       d1,p5

; phase 6: push and invalidate the data cache, then load it back (misses)
          cpusha    dc
          moveq     #6,d7
          move.l    d7,MBOX+16
          movea.l   #DDRBASE,a2
          moveq     #0,d0
          move.w    #RTGLOOPS-1,d1
p6:       add.l     (a2)+,d0
          add.l     (a2)+,d0
          add.l     (a2)+,d0
          add.l     (a2)+,d0
          dbf       d1,p6
          move.l    d0,MBOX+24

; phase 7: MOVE16 from fast RAM into the window
          moveq     #7,d7
          move.l    d7,MBOX+16
          movea.l   #DDRBASE,a0
          movea.l   #RTGBASE+$20000,a1
          move.w    #RTGLOOPS-1,d1
p7:       move16    (a0)+,(a1)+
          dbf       d1,p7

; phase 8: the copy reads back as $5A5A5A5A
          moveq     #8,d7
          move.l    d7,MBOX+16
          movea.l   #RTGBASE+$20000,a2
          move.l    #$5A5A5A5A,d2
          move.w    #RTGLOOPS*4-1,d1
p8:       move.l    (a2)+,d3
          cmp.l     d2,d3
          bne       f41
          dbf       d1,p8

; phase 9: stores into DDR3 fast RAM mapped write-through, then read back
          move.l    #$401FC000,d0      ; DTT0: $40-$5F, write-through
          movec     d0,dtt0
          moveq     #9,d7
          move.l    d7,MBOX+16
          movea.l   #DDRBASE+$30000,a2
          move.l    #$3C3C3C3C,d0
          move.w    #RTGLOOPS-1,d1
p9:       move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          move.l    d0,(a2)+
          dbf       d1,p9
          moveq     #14,d7
          move.l    d7,MBOX+16
          movea.l   #DDRBASE+$30000,a2
          move.l    d0,d2
          move.w    #RTGLOOPS*4-1,d1
p9r:      move.l    (a2)+,d3
          cmp.l     d2,d3
          bne       f42
          dbf       d1,p9r
          move.l    #$401FC020,d0      ; DTT0: copyback again
          movec     d0,dtt0

; phase 10: a loop executing from DDR3 fast RAM (1000 x addq/dbra);
; phase 11: the same loop from chip RAM; phase 12: straight-line code from
; DDR3 (I-cache misses, timed); phase 13: end.  The bench prints
; the instruction-fetch transfer count at every phase marker: a cached
; loop makes one line fill, not 1000.
          move.l    #$528151C8,DDRBASE+$20000   ; addq.l #1,d1 ; dbra d0,*-2
          move.l    #$FFFC4E75,DDRBASE+$20004   ; ... ; rts
          cpusha    bc
          moveq     #10,d7
          move.l    d7,MBOX+16
          move.w    #999,d0
          jsr       DDRBASE+$20000
          moveq     #11,d7
          move.l    d7,MBOX+16
          move.w    #999,d0
          bsr       cloop
; phase 12: 4 KB of straight-line code (addq.l #1,d1) in DDR3 fast RAM, run
; once after CPUSHA BC: every line is an instruction-cache miss (line fills)
          movea.l   #DDRBASE+$30000,a0
          move.l    #$52815281,d2
          move.w    #1023,d1
p12w:     move.l    d2,(a0)+
          dbf       d1,p12w
          move.w    #$4E75,(a0)
          cpusha    bc
          moveq     #12,d7
          move.l    d7,MBOX+16
          jsr       DDRBASE+$30000
          moveq     #13,d7
          move.l    d7,MBOX+16
          moveq     #1,d7
          move.l    d7,MBOX
done:     bra.s     done

f42:      moveq     #42,d7
          bra.s     report
f40:      moveq     #40,d7
          bra.s     report
f41:      moveq     #41,d7
report:   subq.l    #4,a2
          move.l    a2,MBOX+4
          move.l    d2,MBOX+8
          move.l    d3,MBOX+12
          move.l    d7,MBOX
halt:     bra.s     halt
          cnop      0,16
cloop:    addq.l    #1,d1
          dbra      d0,cloop
          rts
EXCEPT:   moveq     #99,d7
          move.l    d7,MBOX
          bra.s     halt
