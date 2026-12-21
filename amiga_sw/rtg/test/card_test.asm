; card_test -- runs minimig.card's blitter hooks under vamos (test_card.sh).
;
; The card's source is included whole (-DCARDTEST: PushDC without its
; privileged instructions, its counters still count).  The registers are
; plain memory: before each op every blitter word is set to $FEFE (a value
; the card never writes there, and an idle status), afterwards the words the
; card wrote are merged into a model of what the engine holds.  After each
; op WaitBlitter, as Picasso96 calls it.  The ops (ops.i, made by
; test_card.sh) run three times: with CTL_ALLREGS + CTL_PUSHFIRST (every
; register, the 0.4 path, the push before the start: the reference), with
; the card's defaults (the push deferred to WaitBlitter), and with
; CTL_PUSHAFTER.  One line an op:
;   op <n> <started> <ctrl> <dst> <src> <dstride> <sstride> <width> <height>
;      <pat> <CPUSHA> <CPUSHL lines> <register writes> <software calls>
;      <CPUSHA + CPUSHL lines in the hook itself> <deferred pushes done>
; test_card.sh compares the runs and checks the push decisions.

; (minimig.card.asm ends with END: it comes last, in this code section)
        section test,code
        machine 68040
_LVOVPrintf     equ     -954            ; dos.library (the card includes no dos LVOs)
SENT    equ     $FEFE
NREG    equ     11                      ; words $C0-$D4
OP_HOOK equ     0                       ; 0 FillRect 1 InvertRect 2 BlitRect 3 NoMask 4 BlitPattern
OP_D    equ     4                       ; d0-d7 as the hook gets them
OP_BPR  equ     36                      ; both RenderInfos' BytesPerRow
OP_OFF1 equ     40                      ; RenderInfo 1 (a1): Memory - MemoryBase
OP_OFF2 equ     44                      ; RenderInfo 2 (NoMask's destination, a2)
OP_PAT  equ     48                      ; BlitPattern: Size | DrawMode << 8
OP_SIZE equ     52
VRAMSZ  equ     $80000

main:   move.l  4.w,a6
        lea     _LVOSupervisor(a6),a0   ; vamos runs user mode: the routine just runs
        move.w  #$4ef9,(a0)+            ; JMP fakesuper
        move.l  #fakesuper,(a0)
        lea     dosn(pc),a1
        moveq   #36,d0
        jsr     _LVOOpenLibrary(a6)
        move.l  d0,dosb
        beq     .x
        lea     bi,a0
        move.l  #regs,PSSO_BoardInfo_RegisterBase(a0)
        move.l  #vram+15,d0
        andi.w  #$fff0,d0
        move.l  d0,PSSO_BoardInfo_MemoryBase(a0)
        move.l  #VRAMSZ,PSSO_BoardInfo_MemorySize(a0)
        lea     stub(pc),a1
        move.l  a1,PSSO_BoardInfo_FillRectDefault(a0)
        move.l  a1,PSSO_BoardInfo_InvertRectDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitRectDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitRectNoMaskCompleteDefault(a0)
        move.l  a1,PSSO_BoardInfo_BlitPatternDefault(a0)
        lea     BltCtl,a0
        move.l  #(1<<CTL_ALLREGS)|(1<<CTL_PUSHFIRST),(a0)
        bsr.s   runops
        lea     BltCtl,a0
        clr.l   (a0)
        bsr.s   runops
        lea     BltCtl,a0
        move.l  #1<<CTL_PUSHAFTER,(a0)
        bsr.s   runops
        movea.l dosb,a1
        jsr     _LVOCloseLibrary(a6)
.x:     moveq   #0,d0
        rts

fakesuper:
        jmp     (a5)

stub:   addq.l  #1,softc                ; Picasso96's routine (a call of it)
        rts

FbLog:  rts                             ; the 0.6 hooks' register writes (BltFeat 0 here: none; test_hooks.sh)

runops: movem.l d2-d7/a2-a6,-(sp)
        lea     optab,a4
        moveq   #0,d7
.op:    tst.l   OP_HOOK(a4)
        bmi     .done
        move.l  d7,-(sp)
        lea     regs+BLT_DST,a0
        moveq   #NREG-1,d0
.s:     move.w  #SENT,(a0)+
        dbf     d0,.s
        lea     snap0,a0
        bsr     snap
        lea     bi,a0
        move.l  PSSO_BoardInfo_MemoryBase(a0),d0
        lea     ri1,a1
        move.l  d0,(a1)
        move.l  OP_OFF1(a4),d1
        add.l   d1,(a1)
        move.w  OP_BPR+2(a4),4(a1)
        lea     ri2,a1
        move.l  d0,(a1)
        move.l  OP_OFF2(a4),d1
        add.l   d1,(a1)
        move.w  OP_BPR+2(a4),4(a1)
        lea     pat,a1
        move.b  OP_PAT+3(a4),PAT_Size(a1)
        move.b  OP_PAT+2(a4),PAT_DrawMode(a1)
        move.l  OP_HOOK(a4),d0
        add.w   d0,d0
        lea     hooks(pc),a1
        move.w  (a1,d0.w),d0
        lea     hooks(pc,d0.w),a3
        movem.l OP_D(a4),d0-d7
        lea     bi,a0
        lea     ri1,a1
        lea     ri2,a2
        cmpi.l  #4,OP_HOOK(a4)
        bne.s   .call
        lea     pat,a2
.call:  jsr     (a3)
        move.l  (sp)+,d7
        lea     regs+BLT_DST,a0         ; the words written: into the engine model
        lea     engm,a1
        moveq   #NREG-1,d0
.m:     move.w  (a0)+,d1
        cmpi.w  #SENT,d1
        beq.s   .k
        move.w  d1,(a1)
.k:     addq.l  #2,a1
        dbf     d0,.m
        lea     snapm,a0                ; the hook's own pushes
        bsr     snap
        clr.w   regs+BLT_STAT           ; (BLT_DST's high word: an odd one polls as busy)
        lea     bi,a0
        jsr     WaitBlitter
        lea     snap1,a0
        bsr     snap
        lea     args,a1
        move.l  d7,(a1)+
        moveq   #0,d0
        cmpi.w  #SENT,regs+BLT_CTRL
        sne     d0
        neg.b   d0
        move.l  d0,(a1)+
        lea     engm,a0
        moveq   #0,d0
        move.w  BLT_CTRL-BLT_DST(a0),d0
        move.l  d0,(a1)+
        move.l  BLT_DST-BLT_DST(a0),(a1)+
        move.l  BLT_SRC-BLT_DST(a0),(a1)+
        move.w  BLT_DSTRIDE-BLT_DST(a0),d0
        move.l  d0,(a1)+
        move.w  BLT_SRCSTRIDE-BLT_DST(a0),d0
        move.l  d0,(a1)+
        move.w  BLT_WIDTH-BLT_DST(a0),d0
        move.l  d0,(a1)+
        move.w  BLT_HEIGHT-BLT_DST(a0),d0
        move.l  d0,(a1)+
        move.l  BLT_PAT-BLT_DST(a0),(a1)+
        lea     snap0,a0
        lea     snap1,a2
        moveq   #3,d1
.d:     move.l  (a2)+,d0
        sub.l   (a0)+,d0
        move.l  d0,(a1)+
        dbf     d1,.d
        move.l  snapm,d0                ; CPUSHA + CPUSHL lines before WaitBlitter
        add.l   snapm+4,d0
        sub.l   snap0,d0
        sub.l   snap0+4,d0
        move.l  d0,(a1)+
        move.l  snap1+16,d0             ; deferred pushes done
        sub.l   snap0+16,d0
        move.l  d0,(a1)+
        move.l  dosb,a6
        move.l  #fmt,d1
        move.l  #args,d2
        jsr     _LVOVPrintf(a6)
        addq.l  #1,d7
        lea     OP_SIZE(a4),a4
        bra     .op
.done:  movem.l (sp)+,d2-d7/a2-a6
        rts

snap:   move.l  BltCnt+4*10,(a0)+       ; CPUSHA, CPUSHL lines, register writes, software calls,
        move.l  BltCnt+4*11,(a0)+       ; deferred pushes
        move.l  BltCnt+4*20,(a0)+
        move.l  softc,(a0)+
        move.l  BltCnt+4*30,(a0)+
        rts

hooks:  dc.w    FillRect-hooks,InvertRect-hooks,BlitRect-hooks
        dc.w    BlitRectNoMaskComplete-hooks,BlitPattern-hooks

dosn:   dc.b    "dos.library",0
fmt:    dc.b    "op %ld %ld %lx %lx %lx %ld %ld %ld %ld %lx %ld %ld %ld %ld %ld %ld",10,0
        even

        section data,data
optab:
        include "ops.i"
        dc.l    -1

        section bss,bss
dosb:   ds.l    1
softc:  ds.l    1
bi:     ds.b    PSSO_BoardInfo_SizeOf
ri1:    ds.l    3
ri2:    ds.l    3
pat:    ds.b    20
regs:   ds.b    256
engm:   ds.w    NREG
snap0:  ds.l    5
snapm:  ds.l    5
snap1:  ds.l    5
args:   ds.l    16
vram:   ds.b    VRAMSZ+16

        section test,code
        include "minimig.card.asm"
