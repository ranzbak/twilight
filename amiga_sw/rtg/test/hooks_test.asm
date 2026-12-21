; hooks_test -- runs minimig.card's 0.6 engine hooks under vamos (test_hooks.sh).
;
; The card's source is included whole (-DCARDTEST): its long-word register
; writes (FBW) go to FbLog, which appends <offset.w value.l> to a log, and
; the card logs (CARDTEST) each blit's destination rectangle ($F00-$F0C),
; CPUSHL lines ($F10), CPUSHA ($F14), status reads ($F1C) and word-window
; starts ($F20); this file Supervisor() calls ($F18) and calls of
; Picasso96's routine ($F24).  Every op (hops.i, made by test_hooks.sh, with
; the templates, patterns, bitmaps and lines it points at; also WaitBlitter
; and BltCtl changes) is framed by <$FFF0 n> and <$FFF4 calls of Picasso96's
; routine>.
; The log goes to the file fb.log; test_hooks.sh runs a model of the engine
; on it and compares the pixels with Picasso96's semantics.

        section test,code
        machine 68040
_LVOOpen        equ     -30             ; dos.library (the card includes no dos LVOs)
_LVOClose       equ     -36
_LVOWrite       equ     -48
OP_HOOK equ     0                       ; 0 BlitTemplate 1 BlitPattern 2 BlitPlanar2Chunky 3 DrawLine
                                        ; 4 WaitBlitter 5 BltCtl = d0 6 WaitBlitter, SH_RUN cleared
OP_D    equ     4                       ; d0-d7 as the hook gets them
OP_A1   equ     36                      ; BlitPlanar2Chunky: the BitMap (else the RenderInfo)
OP_A2   equ     40                      ; the struct (BlitPlanar2Chunky: unused)
OP_OFF  equ     44                      ; RenderInfo: Memory - MemoryBase
OP_BPR  equ     48                      ;   BytesPerRow
OP_FMT  equ     52                      ;   RGBFormat
OP_SIZE equ     56
VRAMSZ  equ     $60000
LOGSZ   equ     $200000

main:   move.l  4.w,a6
        lea     _LVOSupervisor(a6),a0   ; vamos runs user mode: the routine just runs
        move.w  #$4ef9,(a0)+            ; JMP fakesuper
        move.l  #fakesuper,(a0)
        lea     dosn(pc),a1
        moveq   #36,d0
        jsr     _LVOOpenLibrary(a6)
        move.l  d0,dosb
        beq     .x
        move.l  #logb,logp
        lea     bi,a0
        move.l  #regs,PSSO_BoardInfo_RegisterBase(a0)
        move.l  #vram+15,d0
        andi.w  #$fff0,d0
        move.l  d0,PSSO_BoardInfo_MemoryBase(a0)
        move.l  #VRAMSZ,PSSO_BoardInfo_MemorySize(a0)
        move.l  d0,-(sp)                ; MemoryBase: the log's first entry
        move.w  #$fff8,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        lea     stub(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitTemplateDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitPatternDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitPlanar2ChunkyDefault(a0)
        move.l  a1,PSSO_BoardInfo_DrawLineDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitRectDefault(a0)   ; (0.5's BlitPattern path)
        lea     BltFeat,a0
        move.b  #$3e,(a0)               ; FT_FAST .. FT_LINE
        bsr     runops
        move.l  dosb,a6                 ; the log to fb.log
        move.l  #logn,d1
        move.l  #1006,d2                ; MODE_NEWFILE
        jsr     _LVOOpen(a6)
        move.l  d0,d4
        beq.s   .c
        move.l  d4,d1
        move.l  #logb,d2
        move.l  logp,d3
        sub.l   d2,d3
        jsr     _LVOWrite(a6)
        move.l  d4,d1
        jsr     _LVOClose(a6)
.c:     movea.l 4.w,a6
        movea.l dosb,a1
        jsr     _LVOCloseLibrary(a6)
.x:     moveq   #0,d0
        rts

fakesuper:
        move.l  a5,-(sp)
        move.w  #$F18,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        jmp     (a5)

stub:   addq.l  #1,softc                ; Picasso96's routine (a call of it)
        move.l  softc,-(sp)
        move.w  #$F24,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        rts

SetCtl: move.l  d0,BltCtl
        rts

WaitNoRun:                              ; as if the engine had been seen idle since the last start
        lea     BltShadow+SH_RUN,a1
        sf      (a1)
        jmp     WaitBlitter

FbLog:  move.l  a0,-(sp)                ; FBW: 8(sp) the offset, 10(sp) the value
        movea.l logp,a0
        cmpa.l  #logb+LOGSZ-6,a0
        bhs.s   .f
        move.w  8(sp),(a0)+
        move.l  10(sp),(a0)+
        move.l  a0,logp
.f:     movea.l (sp)+,a0
        rts

runops: movem.l d2-d7/a2-a6,-(sp)
        lea     optab,a4
        moveq   #0,d7
.op:    tst.l   OP_HOOK(a4)
        bmi     .done
        move.l  d7,-(sp)                ; (the hooks may change d7)
        move.l  d7,-(sp)
        move.w  #$fff0,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        clr.l   softc
        clr.w   regs+BLT_STAT           ; the registers are memory, and this is BLT_DST's
                                        ; high word too: an odd one polls as busy for ever
        lea     bi,a0
        lea     ri,a1
        move.l  PSSO_BoardInfo_MemoryBase(a0),d0
        add.l   OP_OFF(a4),d0
        move.l  d0,(a1)
        move.w  OP_BPR+2(a4),4(a1)
        move.l  OP_FMT(a4),8(a1)
        move.l  OP_HOOK(a4),d0
        add.w   d0,d0
        lea     hooks(pc),a3
        move.w  (a3,d0.w),d0
        lea     hooks(pc,d0.w),a3
        lea     ri,a1
        movea.l OP_A2(a4),a2
        cmpi.l  #2,OP_HOOK(a4)
        bne.s   .call
        movea.l OP_A1(a4),a1            ; the BitMap
        lea     ri,a2
.call:  movem.l OP_D(a4),d0-d7
        lea     bi,a0
        move.l  a4,-(sp)
        jsr     (a3)
        movea.l (sp)+,a4
        move.l  softc,-(sp)
        move.w  #$fff4,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        move.l  (sp)+,d7
        addq.l  #1,d7
        lea     OP_SIZE(a4),a4
        bra     .op
.done:  movem.l (sp)+,d2-d7/a2-a6
        rts

hooks:  dc.w    BlitTemplate-hooks,BlitPattern-hooks,BlitPlanar2Chunky-hooks,DrawLine-hooks
        dc.w    WaitBlitter-hooks,SetCtl-hooks,WaitNoRun-hooks

dosn:   dc.b    "dos.library",0
logn:   dc.b    "fb.log",0
        even

        section data,data
optab:
        include "hops.i"

        section bss,bss
dosb:   ds.l    1
softc:  ds.l    1
logp:   ds.l    1
bi:     ds.b    PSSO_BoardInfo_SizeOf
ri:     ds.l    3
regs:   ds.b    256
vram:   ds.b    VRAMSZ+16
logb:   ds.b    LOGSZ

        section test,code
        include "minimig.card.asm"
