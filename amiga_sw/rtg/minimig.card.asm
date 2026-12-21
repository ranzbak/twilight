; Minimig.card - P96 RTG driver for the Minimig Amiga core

; Adapted by Alastair M. Robinson from a similar project
; for the Replay board - WWW.FPGAArcade.COM

; Replay.card - P96 RTG driver for the REPLAY Amiga core
; Copyright (C) FPGAArcade community
;
; Contributors : Jakub Bednarski, Mike Johnson, Jim Drew, Erik Hemming, Nicolas Hamel
;
; This software is licensed under LPGLv2.1 ; see LICENSE file


; 0.1 - Cut down to the bare bones...

        machine 68020

        incdir  "text_include:"

        include P96BoardInfo.i
        include P96ModeInfo.i
        include P96CardStruct.i
        include hardware/custom.i

        include lvo/exec_lib.i
        include lvo/intuition_lib.i
        include lvo/expansion_lib.i
        include exec/exec.i
        include intuition/intuitionbase.i
        include libraries/expansionbase.i
        include libraries/configvars.i
        include hardware/intbits.i
        include exec/interrupts.i

; If you define the Debug Symbol make sure the monitor file is in
; sys:storage/monitors - debug output seems to crash the system if
; it happens during startup.

;debug

HasBlitter
;blitterhistory
HasSprite
; The split line for screen dragging (R10, BIF_VGASCREENSPLIT, SetSplitPosition)
HasSplit

; The core's RTG raster (rtl/rtg/rtg_crtc.v, R9; findings/rtg-review/r9-crtc.md).
; Its registers, RegisterBase + (the window $B80160-$B8017F):
CRTC_STATUS     equ     $60     ; read: {$C7, 0, IE, ON, pending, vblank}
CRTC_HTOTAL     equ     $68     ; last clock of a line (clk_114 units)
CRTC_HACT       equ     $6A     ; last blank clock
CRTC_HSSTRT     equ     $6C
CRTC_HSSTOP     equ     $6E
CRTC_VTOTAL     equ     $70     ; last line of a frame
CRTC_VACT       equ     $72     ; last blank line
CRTC_VSSTRT     equ     $74
CRTC_VSSTOP     equ     $76
CRTC_ON         equ     $78
CRTC_DISP       equ     $7A
CRTC_IE         equ     $7C
CRTC_ACK        equ     $7E

beacon:
        move.l  #8191,d0
.loop
        move.w  d0,$dff180
        dbf     d0,.loop
        rts

BUG MACRO
        IFD     debug

        ifnc    "","\9"
        move.l  \9,-(sp)
        endc
        ifnc    "","\8"
        move.l  \8,-(sp)
        endc
        ifnc    "","\7"
        move.l  \7,-(sp)
        endc
        ifnc    "","\6"
        move.l  \6,-(sp)
        endc
        ifnc    "","\5"
        move.l  \5,-(sp)
        endc
        ifnc    "","\4"
        move.l  \4,-(sp)
        endc
        ifnc    "","\3"
        move.l  \3,-(sp)
        endc
        ifnc    "","\2"
        move.l  \2,-(sp)
        endc

        jsr     bugprintf

        dc.b    \1,$d,$a,0
        even

        adda.w  #(NARG-1)*4,sp

        ENDC
        ENDM

****************************************************************************
;       section ReplayRTG,code
****************************************************************************

MEMORY_SIZE EQU $400000
; the SDRAM Zorro III board offered as video memory (OSD System, "SDRAM Z3
; board" = RTG; rtl/minimig/minimig_autoconfig_rom.v)
VRAM_MANUFACTURER EQU $139c
VRAM_PRODUCT    EQU $12
MEMF_REPLAY EQU (1<<14)


;------------------------------------------------------------------------------
ProgStart:
;------------------------------------------------------------------------------

        moveq   #-1,d0
        rts

        IFD     debug
        bra.b   _bugprintf_end
bugprintf:
                movem.l d0-d1/a0-a3/a6,-(sp)
                move.l  $4.w,a6
                move.l  28(sp),a0
                lea     32(sp),a1
                lea     .putch(pc),a2
                move.l  a6,a3
                jsr     beacon
                jsr     -522(a6)                ; _LVORawDoFmt

.skip           move.l  28(sp),a0
.end:           move.b  (a0)+,d0
                bne.b   .end
                move.l  a0,d0
                addq.l  #1,d0
                and.l   #$fffffffe,d0
                move.l  d0,28(sp)
                movem.l (sp)+,d0-d1/a0-a3/a6
                rts

.putch:         move.l  a3,a6
                jmp     -516(a6)                ; _LVORawPutChar (execPrivate9)
_bugprintf_end:
        rts
        ENDC

;------------------------------------------------------------------------------
RomTag:
;------------------------------------------------------------------------------

        dc.w    RTC_MATCHWORD
        dc.l    RomTag
        dc.l    ProgEnd
        dc.b    RTF_AUTOINIT    ;RT_FLAGS
        dc.b    1               ;RT_VERSION
        dc.b    NT_LIBRARY      ;RT_TYPE
        dc.b    0               ;RT_PRI
        dc.l    MinimigCard
        dc.l    IDString
        dc.l    InitTable
CardName:
        dc.b    'Minimig',0
MinimigCard:
        dc.b    'minimig.card',0,0
        dc.b    '$VER: '
IDString:
        dc.b    'minimig.card 0.8 (21.12.2026)',0
        dc.b    0
expansionLibName:
        dc.b    'expansion.library',0
intuitionLibName:
        dc.b    'intuition.library',0
        cnop    0,4

; RtgBench (amiga_sw/RtgBench) finds the blitter's counters and switch through
; this long after the card base proper (0 when the driver has no blitter part)
CARD_BLTSTATS   EQU     CARD_SIZEOF

InitTable:
        dc.l    CARD_SIZEOF+4   ;DataSize
        dc.l    FuncTable       ;FunctionTable
        dc.l    DataTable       ;DataTable
        dc.l    InitRoutine
FuncTable:
        dc.l    Open
        dc.l    Close
        dc.l    Expunge
        dc.l    ExtFunc
        dc.l    FindCard
        dc.l    InitCard
        dc.l    -1
DataTable:
        INITBYTE        LN_TYPE,NT_LIBRARY
        INITBYTE        LN_PRI,206
        INITLONG        LN_NAME,MinimigCard
        INITBYTE        LIB_FLAGS,LIBF_SUMUSED|LIBF_CHANGED
        INITWORD        LIB_VERSION,1
        INITWORD        LIB_REVISION,0
        INITLONG        LIB_IDSTRING,IDString
        INITLONG        CARD_NAME,CardName
        dc.w            0,0

;------------------------------------------------------------------------------
InitRoutine:
;------------------------------------------------------------------------------

;       BUG "Minimig.card InitRoutine()"

        movem.l a5,-(sp)
        movea.l d0,a5
        move.l  a6,CARD_EXECBASE(a5)
        move.l  a0,CARD_SEGMENTLIST(a5)
        ifd     HasBlitter
        lea     BltStats(pc),a1
        move.l  a1,CARD_BLTSTATS(a5)
        endc
        lea     expansionLibName(pc),a1
        moveq   #0,d0
        jsr     _LVOOpenLibrary(a6)

        move.l  d0,CARD_EXPANSIONBASE(a5)
        beq.s   .fail

        lea     intuitionLibName(pc),a1
        moveq   #0,d0
        jsr     _LVOOpenLibrary(a6)
        move.l  d0,CARD_INTUITIONBASE(a5)
        bne.s   .exit

.fail
        movem.l d7/a5/a6,-(sp)
        move.l  #(AT_Recovery|AG_OpenLib|AO_ExpansionLib),d7
        movea.l $4.w,a6
        jsr     _LVOAlert(a6)

        movem.l (sp)+,d7/a5/a6
.exit:
        move.l  a5,d0
        movem.l (sp)+,a5
        rts

;------------------------------------------------------------------------------
Open:
;------------------------------------------------------------------------------

        addq.w  #1,LIB_OPENCNT(a6)
        bclr    #3,CARD_FLAGS(a6)



        IFD blitterhistory
        move.l  a0,-(sp)
        lea     $80000,a0
        moveq.l #16,d0
.fill:
        clr.l   (a0)+
        dbra    d0,.fill

        move.l  (sp)+,a0
        ENDC

        move.l  a6,d0
        rts

;------------------------------------------------------------------------------
Close:
;------------------------------------------------------------------------------

        moveq   #0,d0
        subq.w  #1,LIB_OPENCNT(a6)
        bne.b   .exit

        btst    #3,CARD_FLAGS(a6)
        beq.b   .exit

        bsr.b   Expunge

.exit:
        rts

;------------------------------------------------------------------------------
Expunge:
;------------------------------------------------------------------------------

        movem.l d2/a5/a6,-(sp)
        movea.l a6,a5
        movea.l CARD_EXECBASE(a5),a6
        tst.w   LIB_OPENCNT(a5)
        beq.b   .remove

.delay:
        bset    #3,CARD_FLAGS(a5)
        moveq   #0,d0
        bra.b   .exit

.remove:
        move.l  OrigScreenToFront(pc),d0
        beq.b   .unpatched
        movea.l CARD_INTUITIONBASE(a5),a1
        lea     ScreenToFrontPatch(pc),a0
        cmpa.l  _LVOScreenToFront+2(a1),a0      ; JMP target: still ours?
        bne.b   .delay          ; patched over us: unloading would leave a dangling jump
        movea.l #_LVOScreenToFront,a0
        jsr     _LVOSetFunction(a6)
.unpatched:
        move.l  CARD_SEGMENTLIST(a5),d2
        movea.l a5,a1
        jsr     _LVORemove(a6)

        movea.l CARD_EXPANSIONBASE(a5),a1
        jsr     _LVOCloseLibrary(a6)
        movea.l CARD_INTUITIONBASE(a5),a1
        jsr     _LVOCloseLibrary(a6)

        moveq   #0,d0
        movea.l a5,a1
        move.w  LIB_NEGSIZE(a5),d0
        suba.l  d0,a1
        add.w   LIB_POSSIZE(a5),d0
        jsr     _LVOFreeMem(a6)

        move.l  d2,d0
.exit:
        movem.l (sp)+,d2/a5/a6
        rts

;------------------------------------------------------------------------------
ExtFunc:
;------------------------------------------------------------------------------

        moveq   #0,d0
        rts

;------------------------------------------------------------------------------
FindCard:
;------------------------------------------------------------------------------
;  BOOL FindCard(struct BoardInfo *bi)
;

;  FindCard is called in the first stage of the board initialisation and
;  configuration and is used to look if there is a free and unconfigured
;  board of the type the driver is capable of managing. If it finds one,
;  it immediately reserves it for use by Picasso96, usually by clearing
;  the CDB_CONFIGME bit in the flags field of the ConfigDev struct of
;  this expansion card. But this is only a common example, a driver can
;  do whatever it wants to mark this card as used by the driver. This
;  mechanism is intended to ensure that a board is only configured and
;  used by one driver. FindBoard also usually fills some fields of the
;  BoardInfo struct supplied by the caller, the rtg.library, for example
;  the MemoryBase, MemorySize and RegisterBase fields.

        movem.l d2/a2/a3/a6,-(sp)
        movea.l a0,a2
        movea.l a6,a3

        move.l  #MEMORY_SIZE,PSSO_BoardInfo_MemorySize(a2)
        move.l  #$b80100,(PSSO_BoardInfo_RegisterBase,a2)

        moveq   #0,d0
        move.w  $b8010e,d1
        and.w   #$fff0,d1
        sub.w   #$8320,d1   ; Is this the Chameleon/MiST RTG implementation?
        bne     .exit

        ; The SDRAM Zorro III board as video memory: configured by the OS,
        ; no memory linked from it.  All of it is the card's.
        movea.l CARD_EXPANSIONBASE(a3),a6
        suba.l  a0,a0
        move.l  #VRAM_MANUFACTURER,d0
        moveq   #VRAM_PRODUCT,d1
        jsr     _LVOFindConfigDev(a6)
        tst.l   d0
        beq.b   .alloc
        movea.l d0,a0
        bclr    #CDB_CONFIGME,cd_Flags(a0)      ; claimed by this driver
        move.l  cd_BoardSize(a0),PSSO_BoardInfo_MemorySize(a2)
        move.l  cd_BoardAddr(a0),d0
        moveq   #0,d2                           ; nothing allocated
        bra.b   .check

        ; Otherwise fast RAM (the board is fast RAM or absent), unless the
        ; display reads only the board (ID bit 0: the video memory is on the
        ; DDR3, findings/rtg-review/rtg-ddr3.md).
.alloc
        move.w  $b8010e,d1              ; (read as the ID check above)
        btst    #0,d1
        beq.b   .fastram
        BUG     "minimig.card: no RTG board (FAST below Maximum?)"
        bra     .fail
.fastram
        move.l  $4.w,a6
        move.l  #MEMORY_SIZE,d0
        addi.l  #$00001FF,d0            ; add 512 bytes-1
        move.l  #MEMF_24BITDMA|MEMF_FAST|MEMF_REVERSE,d1        ; Try $200000 RAM first
        jsr     _LVOAllocMem(a6)

        tst.l   d0
        bne.b   .ok

        move.l  #MEMORY_SIZE,d0
        addi.l  #$1ff,d0
        move.l  #MEMF_FAST|MEMF_REVERSE,d1
        jsr     _LVOAllocMem(a6)
        tst.l   d0
        bne.b   .ok

        ; If allocation failed, try a smaller chunk.
        move.l  #MEMORY_SIZE/2,PSSO_BoardInfo_MemorySize(a2)
        move.l  #MEMORY_SIZE/2,d0
        addi.l  #$1ff,d0
        move.l  #MEMF_FAST|MEMF_REVERSE,d1
        jsr     _LVOAllocMem(a6)
        tst.l   d0
        beq.b   .exit


.ok
        move.l  d0,d2                   ; the allocation, for FreeMem
        addi.l  #$000001FF,d0           ; add 512-1
        andi.l  #$FFFFFE00,d0           ; and with ~(512-1) to align memory

        ; The display fetches only Zorro II RAM ($200000-$9FFFFF) and the
        ; SDRAM Zorro III board ($40000000-$40FFFFFF): anything else (the
        ; DDR3 board) would show garbage, so it is refused.
.check
        move.l  d0,d1
        add.l   PSSO_BoardInfo_MemorySize(a2),d1        ; the end
        cmp.l   #$200000,d0
        blo.b   .notz2
        cmp.l   #$A00000,d1
        bls.b   .good
.notz2
        cmp.l   #$40000000,d0
        blo.b   .bad
        cmp.l   #$41000000,d1
        bls.b   .good
.bad
        BUG     "minimig.card: video memory at %lx cannot be displayed",d0
        tst.l   d2
        beq.b   .fail
        movea.l d2,a1
        move.l  PSSO_BoardInfo_MemorySize(a2),d0
        addi.l  #$1ff,d0
        move.l  $4.w,a6
        jsr     _LVOFreeMem(a6)
.fail
        moveq   #0,d0
        bra.b   .exit

.good
        move.l  d0,PSSO_BoardInfo_MemoryBase(a2)
        lea     AllocBase(pc),a0
        move.l  d2,(a0)

        moveq   #-1,d0
.exit
        movem.l (sp)+,d2/a2/a3/a6
        rts

; the AllocMem'd block of the fast RAM path (0: the Zorro III board)
AllocBase:
        dc.l    0

;------------------------------------------------------------------------------
VideoMemoryToolType:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  a1:  char **ToolTypes (InitCard's; may be NULL)
;  VIDEOMEMORY=<n> caps the video memory at n MB.  What an AllocMem'd block
;  holds beyond it goes back to the system.  All registers are kept.

        movem.l d0-d3/a0-a3/a6,-(sp)
        move.l  a1,d0
        beq.b   .done
        movea.l a0,a2
        movea.l a1,a3
        moveq   #63,d2                  ; at most 64 tool types
.next
        move.l  (a3)+,d0
        beq.b   .done
        movea.l d0,a0
        lea     VideoMemoryTT(pc),a1
.cmp
        move.b  (a1)+,d0
        beq.b   .num
        cmp.b   (a0)+,d0
        beq.b   .cmp
        dbf     d2,.next
        bra.b   .done
.num
        moveq   #0,d3
.dig
        moveq   #0,d0
        move.b  (a0)+,d0
        sub.b   #'0',d0
        cmp.b   #9,d0
        bhi.b   .got
        mulu.w  #10,d3
        add.l   d0,d3
        cmp.l   #4096,d3
        bhi.b   .done
        bra.b   .dig
.got
        swap    d3                      ; MB to bytes
        lsl.l   #4,d3
        beq.b   .done
        cmp.l   PSSO_BoardInfo_MemorySize(a2),d3
        bhs.b   .done
        move.l  AllocBase(pc),d0
        beq.b   .set
        movea.l PSSO_BoardInfo_MemoryBase(a2),a1
        adda.l  d3,a1                   ; the first byte given back
        add.l   PSSO_BoardInfo_MemorySize(a2),d0
        addi.l  #$1ff,d0                ; the allocation's end
        sub.l   a1,d0
        move.l  $4.w,a6
        jsr     _LVOFreeMem(a6)
.set
        move.l  d3,PSSO_BoardInfo_MemorySize(a2)
.done
        movem.l (sp)+,d0-d3/a0-a3/a6
        rts

VideoMemoryTT:
        dc.b    'VIDEOMEMORY=',0
        even

;------------------------------------------------------------------------------
ScreenToFrontPatch:
        cmp.l   ib_FirstScreen(a6),a0
        beq     .skip
        move.l  OrigScreenToFront,-(a7)
.skip
        rts
OrigScreenToFront:
        dc.l    0


; This turns out to cause memory corruption and crashes the host CPU
; so I'll backtrack on this.
;------------
;AllocCardMem:
;------------
;  a0:  struct BoardInfo
;  d0:  ulong size
;  d1:  bool force
;  d2:  bool system

;        move.l  a6,-(a7)
;        move.l  4,a6
;        move.l  d0,-(a7)
;        move.l  #MEMF_24BITDMA,d1 ; Prefer $200000 RAM
;        or.l    #MEMF_FAST,d1     ; leaving the larger 32-bit
;        or.l    #MEMF_REVERSE,d1  ; RAM chunk unbroken
;        jsr     _LVOAllocVec(a6)
;        tst.l   d0
;        bne     .done
;        move.l  (a7),d0
;        move.l  #MEMF_FAST,d1
;        or.l    #MEMF_REVERSE,d1
;        jsr     _LVOAllocVec(a6)
;.done
;        add.l   #4,a7
;        move.l  (a7)+,a6
;        rts

;-----------
;FreeCardMem:
;-----------
; a0 - struct BoardInfo
; a1 - membase
;        move.l  a6,-(a7)
;        jsr     _LVOFreeVec(a6)
;        move.l  (a7)+,a6
;        rts


;------------------------------------------------------------------------------
InitCard:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  a1:  char **ToolTypes

        bsr     VideoMemoryToolType
        bsr     CrtcToolTypes
        movem.l a2/a5/a6,-(sp)
        movea.l a0,a2

        move.l  CARD_INTUITIONBASE(a6),a1
        lea     ScreenToFrontPatch(pc),a0
        move.l  a0,d0
        move.l  #_LVOScreenToFront,a0
        move.l  4,a6
        jsr     _LVOSetFunction(a6)
        lea     OrigScreenToFront(pc),a0
        move.l  d0,(a0)

        move.w  #0,CardData_HWTrigger(a2)

        lea     CardName(pc),a1
        move.l  a1,PSSO_BoardInfo_BoardName(a2)
        move.l  #10,PSSO_BoardInfo_BoardType(a2)
        move.l  #0,PSSO_BoardInfo_GraphicsControllerType(a2)
        move.l  #0,PSSO_BoardInfo_PaletteChipType(a2)

        ori.w   #2,PSSO_BoardInfo_RGBFormats(a2) ; CLUT
        ori.w   #2048,PSSO_BoardInfo_RGBFormats(a2) ; R5G5B5
        ori.w   #1024,PSSO_BoardInfo_RGBFormats(a2) ; R5G6B5
        ori.w   #64,PSSO_BoardInfo_RGBFormats(a2) ; A8R8G8B8 (R12)

        move.w  #8,PSSO_BoardInfo_BitsPerCannon(a2)
        move.l  #MEMORY_SIZE-$40000,PSSO_BoardInfo_MemorySpaceSize(a2)
        move.l  PSSO_BoardInfo_MemoryBase(a2),d0
        move.l  d0,PSSO_BoardInfo_MemorySpaceBase(a2)
        add.l   PSSO_BoardInfo_MemorySize(a2),d0
        subi.l  #$4000,d0
        move.l  d0,PSSO_BoardInfo_MouseSaveBuffer(a2)

        ori.l   #(1<<20),PSSO_BoardInfo_Flags(a2)       ; BIF_INDISPLAYCHAIN
;       ori.l   #(1<<1),PSSO_BoardInfo_Flags(a2)        ; BIF_NOMEMORYMODEMIX

        lea     SetSwitch(pc),a1
        move.l  a1,PSSO_BoardInfo_SetSwitch(a2)
        lea     SetDAC(pc),a1
        move.l  a1,PSSO_BoardInfo_SetDAC(a2)
        lea     SetGC(pc),a1
        move.l  a1,PSSO_BoardInfo_SetGC(a2)
        lea     SetPanning(pc),a1
        move.l  a1,PSSO_BoardInfo_SetPanning(a2)
        lea     CalculateBytesPerRow(pc),a1
        move.l  a1,PSSO_BoardInfo_CalculateBytesPerRow(a2)
        lea     CalculateMemory(pc),a1
        move.l  a1,PSSO_BoardInfo_CalculateMemory(a2)
        lea     GetCompatibleFormats(pc),a1
        move.l  a1,PSSO_BoardInfo_GetCompatibleFormats(a2)
        lea     SetColorArray(pc),a1
        move.l  a1,PSSO_BoardInfo_SetColorArray(a2)
        lea     SetDPMSLevel(pc),a1
        move.l  a1,PSSO_BoardInfo_SetDPMSLevel(a2)
        lea     SetDisplay(pc),a1
        move.l  a1,PSSO_BoardInfo_SetDisplay(a2)
        lea     SetMemoryMode(pc),a1
        move.l  a1,PSSO_BoardInfo_SetMemoryMode(a2)
        lea     SetWriteMask(pc),a1
        move.l  a1,PSSO_BoardInfo_SetWriteMask(a2)
        lea     SetReadPlane(pc),a1
        move.l  a1,PSSO_BoardInfo_SetReadPlane(a2)
        lea     SetClearMask(pc),a1
        move.l  a1,PSSO_BoardInfo_SetClearMask(a2)
        lea     WaitVerticalSync(pc),a1
        move.l  a1,PSSO_BoardInfo_WaitVerticalSync(a2)
;       lea     (Reserved5,pc),a1
;       move.l  a1,(PSSO_BoardInfo_Reserved5,a2)
        lea     SetClock(pc),a1
        move.l  a1,PSSO_BoardInfo_SetClock(a2)
        lea     ResolvePixelClock(pc),a1
        move.l  a1,PSSO_BoardInfo_ResolvePixelClock(a2)
        lea     GetPixelClock(pc),a1
        move.l  a1,PSSO_BoardInfo_GetPixelClock(a2)

;        lea     AllocCardMem(pc),a1
;        move.l  a1,PSSO_BoardInfo_AllocCardMem(a2)
;        lea     FreeCardMem(pc),a1
;        move.l  a1,PSSO_BoardInfo_FreeCardMem(a2)

        move.l  #113440000,PSSO_BoardInfo_MemoryClock(a2)

        move.l  #0,(PSSO_BoardInfo_PixelClockCount+0,a2)
        move.l  #13,(PSSO_BoardInfo_PixelClockCount+4,a2)
        move.l  #6,(PSSO_BoardInfo_PixelClockCount+8,a2)
        move.l  #0,(PSSO_BoardInfo_PixelClockCount+12,a2)
        move.l  #5,(PSSO_BoardInfo_PixelClockCount+16,a2)        ; PixelClocks_32bit
;- Planar
;- Chunky
;- HiColor
;- Truecolor
;- Truecolor + Alpha

        move.w  #4095,(PSSO_BoardInfo_MaxHorValue+0,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxVerValue+0,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxHorValue+2,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxVerValue+2,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxHorValue+4,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxVerValue+4,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxHorValue+6,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxVerValue+6,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxHorValue+8,a2)
        move.w  #4095,(PSSO_BoardInfo_MaxVerValue+8,a2)

        move.w  #2048,(PSSO_BoardInfo_MaxHorResolution+0,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxVerResolution+0,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxHorResolution+2,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxVerResolution+2,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxHorResolution+4,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxVerResolution+4,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxHorResolution+6,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxVerResolution+6,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxHorResolution+8,a2)
        move.w  #2048,(PSSO_BoardInfo_MaxVerResolution+8,a2)

        lea     PSSO_BoardInfo_HardInterrupt(a2),a1
        lea     VBL_ISR(pc),a0
        moveq   #INTB_VERTB,d0
        tst.b   CrtcMode(pc)
        beq.b   .dualint
        lea     CRTC_ISR(pc),a0         ; the RTG raster's own vertical blank, INT2
        moveq   #INTB_PORTS,d0
.dualint
        move.l  a0,IS_CODE(a1)
        move.l  $4,a6
        jsr     _LVOAddIntServer(a6)

;       The Replay original drove VDE interrupt registers the Minimig lacks;
;       here VBL_ISR (the VERTB server above, DUAL) or CRTC_ISR (the PORTS
;       server, the core's RTG raster) Causes the SoftInterrupt.
        ori.l   #(1<<4),PSSO_BoardInfo_Flags(a2)        ; BIF_VBLANKINTERRUPT
        lea     SetInterrupt(pc),a1
        move.l  a1,PSSO_BoardInfo_SetInterrupt(a2)

        ifd     HasBlitter
        bsr     BlitterInit
        ENDC

        ifd     HasSplit
        ori.l   #(1<<6),PSSO_BoardInfo_Flags(a2)        ; BIF_VGASCREENSPLIT
        lea     SetSplitPosition(pc),a1                 ; WinUAE's PSSO_SetSplitPosition:
        move.l  a1,PSSO_BoardInfo_Reserved1Default(a2)  ; the slot after Reserved1
        ENDC

        ifd     HasSprite
        ori.l   #(1<<0),PSSO_BoardInfo_Flags(a2)        ; BIF_HARDWARESPRITE
        lea     SetSprite(pc),a1
        move.l  a1,PSSO_BoardInfo_SetSprite(a2)
        lea     SetSpritePosition(pc),a1
        move.l  a1,PSSO_BoardInfo_SetSpritePosition(a2)
        lea     SetSpriteImage(pc),a1
        move.l  a1,PSSO_BoardInfo_SetSpriteImage(a2)
        lea     SetSpriteColor(pc),a1
        move.l  a1,PSSO_BoardInfo_SetSpriteColor(a2)
        ENDC

        ori.l   #(1<<3),PSSO_BoardInfo_Flags(a2)        ; BIF_CACHEMODECHANGE
        move.l  PSSO_BoardInfo_MemoryBase(a2),(PSSO_BoardInfo_MemorySpaceBase,a2)
        move.l  PSSO_BoardInfo_MemorySize(a2),(PSSO_BoardInfo_MemorySpaceSize,a2)

        movea.l PSSO_BoardInfo_RegisterBase(a2),a0

        moveq   #-1,d0
.exit:
        movem.l (sp)+,a2/a5/a6
        rts

;------------------------------------------------------------------------------
SetSwitch:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d0.w:                BOOL state
;  this function should set a board switch to let the Amiga signal pass
;  through when supplied with a 0 in d0 and to show the board signal if
;  a 1 is passed in d0. You should remember the current state of the
;  switch to avoid unneeded switching. If your board has no switch, then
;  simply supply a function that does nothing except a RTS.
;
;  NOTE: Return the opposite of the switch-state. BDK


        movem.l d1-d6/a0-a6,-(a7)

        BUG     "SetSwitch %ld",d0
        move.w  PSSO_BoardInfo_MoniSwitch(a0),d1
        andi.w  #$FFFE,d1
        tst.b   d0
;        beq.b   .off   ; vasm -no-opt: no short branch to the next instruction

;        ori.w   #$0001,d1
.off:
        move.w  PSSO_BoardInfo_MoniSwitch(a0),d7
        cmp.w   d7,d0
        beq     .done
        move.w  d0,PSSO_BoardInfo_MoniSwitch(a0)

        tst.b   CrtcMode(pc)
        beq.b   .dual
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        moveq   #0,d1
        tst.b   d0
        sne     d1
        andi.w  #1,d1
        move.w  d1,CRTC_ON(a1)          ; the RTG picture on its own raster, or the chipset's
        bra.b   .done
.dual
        tst.b   d0
        beq.s   .done

        move.w  #5,CardData_HWTrigger(a0)
;        bsr     SetHardware

;        andi.l  #$1,d1
.done:
        move.l  d7,d0
        andi.w  #$0001,d0
        movem.l (a7)+,d1-d6/a0-a6
        rts

;------------------------------------------------------------------------------
SetDAC:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  d7: RGBFTYPE RGBFormat
;  This function is called whenever the RGB format of the display changes,
;  e.g. from chunky to TrueColor. Usually, all you have to do is to set
;  the RAMDAC of your board accordingly.

;       For Minimig the DAC setting and pixel clock interact, so despite the stipulation below, we set them together.
;        tst.w   PSSO_BoardInfo_MoniSwitch(a0)
;        beq     .done
;        move.w  #5,CardData_HWTrigger(a0)
        move.l  (PSSO_BoardInfo_RegisterBase,a0),a1
;        BUG "RGBFormat %ld",d7
        moveq   #1,d0
        cmp.l   #10,d7
        beq     .16bit
        moveq   #4,d0           ; bit 2: A8R8G8B8 (R12)
        cmp.l   #6,d7
        beq     .16bit
        moveq   #2,d0
.16bit
        move.w  d0,(6,a1)
;        move.w  d0,CardData_Control2(a0)
;        bsr     SetHardware
.done
        rts

;------------------------------------------------------------------------------
SetGC:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  a1: struct ModeInfo
;  d0: BOOL Border
;  This function is called whenever another ModeInfo has to be set. This
;  function simply sets up the CRTC and TS registers to generate the
;  timing used for that screen mode. You should not set the DAC, clocks
;  or linear start adress. They will be set when appropriate by their
;  own functions.

; For Minimig various factors interact so we store the register settings, and actually
; set the chips in SetDisplay

        movem.l d2-d7,-(sp)

        move.l  a1,PSSO_BoardInfo_ModeInfo(a0)
        move.w  d0,PSSO_BoardInfo_Border(a0)
        move.w  d0,d4 ; Border

        moveq   #0,d0
        move.b  PSSO_ModeInfo_Depth(a1),d0
        BUG     "Depth %ld",d0

        ; Since we're using the AGA registers for framing,
        ; and everything in AGA land is based around 3.545MHz colour clocks,
        ; we need to divide the various parameters accordingly.
        move.l  PSSO_ModeInfo_PixelClock(a1),d7
        divu    #35450,d7
        and.l   #$ffff,d7

        BUG     "Pixel clock divider %ld",d7

        move.w  #100,d0
        move.w  PSSO_ModeInfo_HorTotal(a1),d1
        mulu    d0,d1
        divu    d7,d1
        ext.l   d1
        subq    #1,d1
        move.w  d1,CardData_HTotal(a0)
        BUG     "HTotal: %ld",d1

        move.w  PSSO_ModeInfo_HorSyncStart(a1),d2
        mulu    d0,d2
        divu    d7,d2
        ext.l   d2
        move.w  d2,CardData_HSStart(a0)
        BUG     "HSStart: %ld",d2

        move.w  PSSO_ModeInfo_HorSyncSize(a1),d3
        add.w   PSSO_ModeInfo_HorSyncStart(a1),d3
        mulu    d0,d3
        divu    d7,d3
        ext.l   d3
        move.w  d3,CardData_HSStop(a0)
        BUG     "HSStop: %ld",d3

        move.w  PSSO_ModeInfo_HorTotal(a1),d4
        move.w  PSSO_ModeInfo_Width(a1),d1
;        add.w   #31,d1      ; Round up to multiple of 32
;        and.w   #$ffe0,d1
;        sub.w   d1,d4
        sub.w   PSSO_ModeInfo_Width(a1),d4
        mulu    d0,d4
        divu    d7,d4
        ext.l   d4
;        subq    #1,d4
        move.w  d4,CardData_HBStop(a0)
        BUG     "HBStop: %ld",d4


        move.w  PSSO_ModeInfo_VerTotal(a1),d0
        subq.w  #1,d0
        move.w  d0,CardData_VTotal(a0)
        BUG     "VTotal = %ld",d0

        move.w  PSSO_ModeInfo_VerSyncStart(a1),d1
        move.w  d1,CardData_VSStart(a0)
        BUG     "VSStart: %ld",d1

        move.w  d1,d2
        add.w   PSSO_ModeInfo_VerSyncSize(a1),d2
        move.w  d2,CardData_VSStop(a0)
        BUG     "VSStop: %ld",d2

        move.w  PSSO_ModeInfo_VerTotal(a1),d3
        sub.w   PSSO_ModeInfo_Height(a1),d3
;        addq.w  #1,d3
        move.w  d3,CardData_VBStop(a0)
        BUG     "VBStop: %ld",d3

        move.w  PSSO_ModeInfo_first_union(a1),d4
        lsl     #6,d3
        or.w    d3,d4
        move.w  d4,CardData_Control(a0)
        BUG     "Mode: %lx",d4

        move.w  #$1bc0,d1
        move.b  PSSO_ModeInfo_Flags(a1),d0
        lsr.b   #3,d0   ; Shift and mask sync polarity...
        and.w   #3,d0
        or.w    d0,d1
        move.w  d1,CardData_Beamcon0(a0)
        BUG     "BEAMCON0 %lx",d1

        tst.b   CrtcMode(pc)
        beq.b   .dualgc
        bsr     SetCrtc
.dualgc
        tst.w   PSSO_BoardInfo_MoniSwitch(a0)
        beq     .done
        move.w  #5,CardData_HWTrigger(a0)
;        bsr     SetHardware
.done
        movem.l (sp)+,d2-d7
        rts

;------------------------------------------------------------------------------
SetPanning:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  a1: UBYTE* Memory
;  d0: WORD Width
;  d1: WORD XOffset
;  d2: WORD YOffset
;  d7: RGBFTYPE RGBFormat
;  This function sets the view origin of a display which might also be
;  overscanned. In register a1 you get the start address of the screen
;  bitmap on the Amiga side. You will have to subtract the starting
;  address of the board memory from that value to get the memory start
;  offset within the board. Then you get the offset in pixels of the
;  left upper edge of the visible part of an overscanned display. From
;  these values you will have to calculate the LinearStartingAddress
;  fields of the CRTC registers.

;  On Minimig (R10, findings/rtg-review/r10-r12-stride-format.md) the fetch
;  restarts every line: start address (word-exact), stride and words per
;  line. CLUT pans in two-pixel steps. The start takes effect at the next
;  frame; stride and words per line at once.
        movem.l d2-d4/a2,-(sp)
        move.w  d1,PSSO_BoardInfo_XOffset(a0)
        move.w  d2,PSSO_BoardInfo_YOffset(a0)
        moveq   #2,d3                   ; bytes per pixel: HiColor
        cmpi.l  #1,d7                   ; RGBFB_CLUT
        bne.b   .notclut
        moveq   #1,d3
        bclr    #0,d1                   ; word-exact start
.notclut
        cmpi.l  #6,d7                   ; RGBFB_A8R8G8B8
        bne.b   .not32
        moveq   #4,d3
.not32
        mulu.w  d3,d0                   ; stride: Width x bytes per pixel
        mulu.w  d0,d2                   ; YOffset x stride
        mulu.w  d3,d1                   ; + XOffset x bytes per pixel
        add.l   d1,d2
        adda.l  d2,a1

        moveq   #0,d4                   ; words per line; 0 = no restart
        move.l  PSSO_BoardInfo_ModeInfo(a0),d1
        beq.b   .nomode
        movea.l d1,a2
        move.w  PSSO_ModeInfo_Width(a2),d4
        mulu.w  d3,d4
        lsr.l   #1,d4
.nomode
        movea.l PSSO_BoardInfo_RegisterBase(a0),a2
        move.w  d0,($08,a2)             ; stride
        move.w  d4,($0A,a2)             ; words per line
        move.l  a1,d0
        bsr     CardAddress
        BUG "Start address: %lx",d0
        move.l  d0,(a2)                 ; start address
        movem.l (sp)+,d2-d4/a2
        rts

; d0: an Amiga address in the video memory -> the scan-out's address (the
; SDRAM Zorro III board at $40000000 is SDRAM $1000000)
CardAddress:
        move.l  d0,d1
        and.l   #$00ffffff,d1
        and.l   #$ff000000,d0
        beq.b   .z2
        or.l    #$1000000,d1
.z2
        move.l  d1,d0
        rts

        ifd     HasSplit
;------------------------------------------------------------------------------
SetSplitPosition:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  d0.w: split position: from display line d0 - 1 on (counted from 0) the
;        picture comes from the start of the board memory, same stride
;        (WinUAE's uaegfx); 0 = no split
        move.w  d0,-(sp)
        move.l  PSSO_BoardInfo_MemoryBase(a0),d0
        bsr     CardAddress
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        move.l  d0,($0E,a1)             ; split address
        move.w  (sp)+,d0
        subq.w  #1,d0                   ; 0 -> $FFFF: off
        move.w  d0,($0C,a1)             ; split line
        rts
        ENDC


;------------------------------------------------------------------------------
CalculateBytesPerRow:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d0:  uae_u16 Width
;  d7:  RGBFTYPE RGBFormat
;  This function calculates the amount of bytes needed for a line of
;  "Width" pixels in the given RGBFormat.

        cmpi.l  #16,d7
        bcc.b   .exit

        move.w  .base(pc,d7.l*2),d1
        jmp     .base(pc,d1.w)

.base:
        dc.w    .pp_1Bit-.base
        dc.w    .pp_1Byte-.base
        dc.w    .pp_3Bytes-.base
        dc.w    .pp_3Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_4Bytes-.base
        dc.w    .pp_4Bytes-.base
        dc.w    .pp_4Bytes-.base
        dc.w    .pp_4Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_2Bytes-.base
        dc.w    .pp_1Byte-.base

.pp_4Bytes:
        add.w   d0,d0
.pp_2Bytes:
        add.w   d0,d0
        bra.b   .exit

.pp_3Bytes:
        move.w  d0,d1
        add.w   d0,d1
        add.w   d1,d0
        bra.b   .exit

.pp_1Bit:
        lsr.w   #3,d0

.pp_1Byte:

.exit:
;        add.w   #31,d0      ; Round up to multiple of 32 pixels
;        and.w   #$ffe0,d0
        rts

;------------------------------------------------------------------------------
CalculateMemory:
;------------------------------------------------------------------------------

        move.l  a1,d0
        rts

;------------------------------------------------------------------------------
SetColorArray:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  d0.w: startindex
;  d1.w: count
;  when this function is called, your driver has to fetch "count" color
;  values starting at "startindex" from the CLUT field of the BoardInfo
;  structure and write them to the hardware. The color values are always
;  between 0 and 255 for each component regardless of the number of bits
;  per cannon your board has. So you might have to shift the colors
;  before writing them to the hardware.

;       BUG     "SetColorArray ( %ld / %ld )",d0,d1

        lea     PSSO_BoardInfo_CLUT(a0),a1
        movea.l PSSO_BoardInfo_RegisterBase(a0),a0

        lea     (a1,d0.w),a1
        lea     (a1,d0.w*2),a1
        adda.l  #$300,a0
        lea     (a0,d0.w*4),a0

        bra.b   .sla_loop_end

.sla_loop:
        moveq   #0,d0
        move.b  (a1)+,d0
        lsl.w   #8,d0
        move.b  (a1)+,d0
        lsl.l   #8,d0
        move.b  (a1)+,d0

        move.l  d0,(a0)+
.sla_loop_end
        dbra    d1,.sla_loop

        rts

;------------------------------------------------------------------------------
SetDPMSLevel:
;------------------------------------------------------------------------------

        rts

;------------------------------------------------------------------------------
SetDisplay:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d0:  BOOL state
;  This function enables and disables the video display.
;
;  NOTE: return the opposite of the state

        BUG "SetDisplay %ld",d0
        tst.b   CrtcMode(pc)
        beq.b   .nodisp
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        moveq   #0,d1
        tst.b   d0
        sne     d1
        andi.w  #1,d1
        move.w  d1,CRTC_DISP(a1)        ; off: the RTG picture black, its raster running
.nodisp
        not.b   d0
        andi.w  #1,d0
        rts

;------------------------------------------------------------------------------
SetMemoryMode:
;------------------------------------------------------------------------------

        rts

;------------------------------------------------------------------------------
SetWriteMask:
;------------------------------------------------------------------------------

        rts

;------------------------------------------------------------------------------
SetReadPlane:
;------------------------------------------------------------------------------

        rts

;------------------------------------------------------------------------------
SetClearMask:
;------------------------------------------------------------------------------

        move.b  d0,PSSO_BoardInfo_ClearMask(a0)
        rts

;------------------------------------------------------------------------------
WaitVerticalSync:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  This function waits for the start of the next vertical blank.
        BUG     "WaitVerticalSync"

; A bare rts, as in 0.1: waiting on VPOSR here crashed the Amiga on the
; switch to an RTG mode (board, 2026-12-19; cause not found: Picasso96 may
; call this with interrupts off or from an interrupt).  With the tool type
; WAITVSYNC (off by default; only on the core's RTG raster) it polls the
; raster's vblank bit instead, each phase bounded (~2^18 reads, tens of ms)
; so it cannot hang whatever the raster does.
        tst.b   WaitVSync(pc)
        beq.b   .ret
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        move.l  #$40000,d1
.inblank
        move.w  CRTC_STATUS(a1),d0
        btst    #0,d0
        beq.b   .active
        subq.l  #1,d1
        bne.b   .inblank
        bra.b   .ret
.active
        move.l  #$40000,d1
.toblank
        move.w  CRTC_STATUS(a1),d0
        btst    #0,d0
        bne.b   .ret
        subq.l  #1,d1
        bne.b   .toblank
.ret
        rts

;------------------------------------------------------------------------------
Reserved5:
;------------------------------------------------------------------------------
;       BUG     "Reserved5"

;       movea.l PSSO_BoardInfo_RegisterBase(a0),a0
;       btst.b  #7,VDE_DisplayStatus(a0)        ;Vertical retrace
;       sne     d0
;       extb.l  d0
        rts

;------------------------------------------------------------------------------
SetClock:
;------------------------------------------------------------------------------

;       For minimig this gets set at the same time as all the other parameters

;       movea.l PSSO_BoardInfo_ModeInfo(a0),a1
;       movea.l PSSO_BoardInfo_RegisterBase(a0),a0
;       move.b  PSSO_ModeInfo_second_union(a1),d0
;       lsl.w   #8,d0
;       move.b  PSSO_ModeInfo_first_union(a1),d0
;       move.w  d0,VDE_ClockDivider(a0)
;       BUG     "VDE_ClockDivider = %lx",d0
        rts

;------------------------------------------------------------------------------
ResolvePixelClock:
;------------------------------------------------------------------------------
; ARGS:
;       d0 - requested pixel clock frequency
; RESULT:
;       d0 - pixel clock index

        movem.l d2/d3,-(sp)
        move.l  d0,d1                                           ; requested clock frequency
        moveq   #0,d3
        move.l  PixelClocksByFormat(pc,d7.l*4),d0
        beq     .err
        move.l  d0,a0

        move.l  (a0),d0
        BUG "resolve %ld",d1

        moveq   #0,d0                                           ; frequency index
.loop:
        cmp.l   (a0)+,d1
        beq.b   .done

        blt.b   .freq_lt_current

        addq.l  #1,d0   ; go to next frequency
        tst.l   (a0)    ; check if the last one
        bne.b   .loop

        subq.l  #1,d0   ; return to the last one
        bra.b   .get_current

.freq_lt_current:
        tst.l   d0
        beq.b   .get_current

        move.l  (-4,a0),d2      ; current clock frequency
        add.l   (-8,a0),d2      ; previous clock frequency
        sub.l   d1,d2
        sub.l   d1,d2
        bmi.b   .get_current    ; requested clock frequency is closer to the current one

.get_previous:
        move.l  (-8,a0),d1
        subq.l  #1,d0
        bra.b   .done

.get_current:
        move.l  (-4,a0),d1
.done:
        move.l  d1,PSSO_ModeInfo_PixelClock(a1)
        move.l  ControlWordsByFormat(pc,d7.l*4),d1
        move.l  d1,a0
        move.w  (a0,d0.w*2),d1
        move.w  d1,PSSO_ModeInfo_first_union(a1)        ; two consecutive bytes
        movem.l (sp)+,d2/d3
        rts
.err:
        moveq   #0,d0
        bra     .done

.rpc_BytesPerPixel:

        dc.b    0       ; RGBFB_NONE
        dc.b    1       ; RGBFB_CLUT
        dc.b    0       ; RGBFB_R8G8B8
        dc.b    0       ; RGBFB_B8G8R8
        dc.b    0       ; RGBFB_R5G6B5PC
        dc.b    0       ; RGBFB_R5G5B5PC
        dc.b    0       ; RGBFB_A8R8G8B8
        dc.b    0       ; RGBFB_A8B8G8R8
        dc.b    0       ; RGBFB_R8G8B8A8
        dc.b    0       ; RGBFB_B8G8R8A8
        dc.b    0       ; RGBFB_R5G6B5
        dc.b    2       ; RGBFB_R5G5B5
        dc.b    0       ; RGBFB_B5G6R5PC
        dc.b    0       ; RGBFB_B5G5R5PC
        dc.b    0       ; RGBFB_Y4U2V2
        dc.b    0       ; RGBFB_Y4U1V1

;------------------------------------------------------------------------------
GetPixelClock:
;------------------------------------------------------------------------------
        move.l  PixelClocksByFormat(pc,d7*4),d1
        beq     .skip
        move.l  d1,a0
        move.l  (a0,d0.l*4),d1
.skip
        move.l  d1,d0
        move.b  .gpc_BytesPerPixel(pc,d7.l),d1
        rts

.gpc_BytesPerPixel:

        dc.b    1       ; RGBFB_NONE
        dc.b    1       ; RGBFB_CLUT
        dc.b    3       ; RGBFB_R8G8B8
        dc.b    3       ; RGBFB_B8G8R8
        dc.b    2       ; RGBFB_R5G6B5PC
        dc.b    2       ; RGBFB_R5G5B5PC
        dc.b    4       ; RGBFB_A8R8G8B8
        dc.b    4       ; RGBFB_A8B8G8R8
        dc.b    4       ; RGBFB_R8G8B8A8
        dc.b    4       ; RGBFB_B8G8R8A8
        dc.b    2       ; RGBFB_R5G6B5
        dc.b    2       ; RGBFB_R5G5B5
        dc.b    2       ; RGBFB_B5G6R5PC
        dc.b    2       ; RGBFB_B5G5R5PC
        dc.b    2       ; RGBFB_Y4U2V2
        dc.b    1       ; RGBFB_Y4U1V1

ControlWords_invalid equ 0
ControlWordsByFormat:
        dc.l    ControlWords_invalid    ; RGBFB_NONE
        dc.l    ControlWords_8bit       ; RGBFB_CLUT
        dc.l    ControlWords_invalid    ; RGBFB_R8G8B8
        dc.l    ControlWords_invalid    ; RGBFB_B8G8R8
        dc.l    ControlWords_invalid    ; RGBFB_R5G6B5PC
        dc.l    ControlWords_invalid    ; RGBFB_R5G5B5PC
        dc.l    ControlWords_32bit      ; RGBFB_A8R8G8B8
        dc.l    ControlWords_invalid    ; RGBFB_A8B8G8R8
        dc.l    ControlWords_invalid    ; RGBFB_R8G8B8A8
        dc.l    ControlWords_invalid    ; RGBFB_B8G8R8A8
        dc.l    ControlWords_16bit      ; RGBFB_R5G6B5
        dc.l    ControlWords_16bit      ; RGBFB_R5G5B5
        dc.l    ControlWords_invalid    ; RGBFB_B5G6R5PC
        dc.l    ControlWords_invalid    ; RGBFB_B5G5R5PC
        dc.l    ControlWords_invalid    ; RGBFB_Y4U2V2
        dc.l    ControlWords_invalid    ; RGBFB_Y4U1V1

ControlWords_8bit:
        dc.w    $800d           ; clk/14 * 2
        dc.w    $800c           ; clk/13 * 2
        dc.w    $800b           ; clk/12 * 2
        dc.w    $800a           ; clk/11 * 2

        dc.w    $8009           ; clk/10 * 2
        dc.w    $8008           ; clk/9 * 2
        dc.w    $8007           ; clk/8 * 2
        dc.w    $8006           ; clk/7 * 2

        dc.w    $8005           ; clk/6 * 2
        dc.w    $8004           ; clk/5 * 2
        dc.w    $8003           ; clk/4 * 2
        dc.w    $8002           ; clk/3 * 2

        dc.w    $8001           ; clk/2 * 2

        dc.w    0,0

ControlWords_16bit:
        dc.w    $0006           ; clk/7

        dc.w    $0005           ; clk/6
        dc.w    $0004           ; clk/5
        dc.w    $0003           ; clk/4
        dc.w    $0002           ; clk/3

        dc.w    $0001           ; clk/2

        dc.w    0

; A8R8G8B8 (R12): two words per pixel, so at least 2 clk_114 a pixel
ControlWords_32bit:
        dc.w    $0006           ; clk/7
        dc.w    $0005           ; clk/6
        dc.w    $0004           ; clk/5
        dc.w    $0003           ; clk/4
        dc.w    $0002           ; clk/3
        dc.w    0


PixelClocks_invalid equ 0
PixelClocksByFormat:
        dc.l    PixelClocks_invalid     ; RGBFB_NONE
        dc.l    PixelClocks_8bit        ; RGBFB_CLUT
        dc.l    PixelClocks_invalid     ; RGBFB_R8G8B8
        dc.l    PixelClocks_invalid     ; RGBFB_B8G8R8
        dc.l    PixelClocks_invalid     ; RGBFB_R5G6B5PC
        dc.l    PixelClocks_invalid     ; RGBFB_R5G5B5PC
        dc.l    PixelClocks_32bit       ; RGBFB_A8R8G8B8
        dc.l    PixelClocks_invalid     ; RGBFB_A8B8G8R8
        dc.l    PixelClocks_invalid     ; RGBFB_R8G8B8A8
        dc.l    PixelClocks_invalid     ; RGBFB_B8G8R8A8
        dc.l    PixelClocks_16bit       ; RGBFB_R5G6B5
        dc.l    PixelClocks_16bit       ; RGBFB_R5G5B5
        dc.l    PixelClocks_invalid     ; RGBFB_B5G6R5PC
        dc.l    PixelClocks_invalid     ; RGBFB_B5G5R5PC
        dc.l    PixelClocks_invalid     ; RGBFB_Y4U2V2
        dc.l    PixelClocks_invalid     ; RGBFB_Y4U1V1

PixelClocks_8bit:
        dc.l    16205000        ; clk/14 * 2
        dc.l    17452307        ; clk/13 * 2
        dc.l    18906667        ; clk/12 * 2
        dc.l    20625454        ; clk/11 * 2

        dc.l    22688000        ; clk/10 * 2
        dc.l    25208889        ; clk/9 * 2
        dc.l    28360000        ; clk/8 * 2
        dc.l    32411000        ; clk/7 * 2

        dc.l    37810000        ; clk/6 * 2
        dc.l    45376000        ; clk/5 * 2
        dc.l    56720000        ; clk/4 * 2
        dc.l    75620000        ; clk/3 * 2

        dc.l    113440000       ; clk/2 * 2

        dc.l    0

PixelClocks_16bit:
        dc.l    16205000        ; clk/7
        dc.l    18906667        ; clk/6
        dc.l    22688000        ; clk/5
        dc.l    28360000        ; clk/4

        dc.l    37810000        ; clk/3
        dc.l    56720000        ; clk/2

        dc.l    0

PixelClocks_32bit:
        dc.l    16205000        ; clk/7
        dc.l    18906667        ; clk/6
        dc.l    22688000        ; clk/5
        dc.l    28360000        ; clk/4
        dc.l    37810000        ; clk/3
        dc.l    0


;------------------------------------------------------------------------------
SetInterrupt:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
;  d0.w: BOOL state
;  Turns the vertical blank SoftInterrupt on or off; VBL_ISR does the rest.

        lea     IntEnable(pc),a1
        tst.w   d0
        sne     (a1)
        tst.b   CrtcMode(pc)
        beq.b   .done
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        moveq   #0,d1
        tst.w   d0
        sne     d1
        andi.w  #1,d1
        move.w  d1,CRTC_IE(a1)          ; the raster's vertical blank on INT2
.done
        rts

IntEnable:
        dc.b    0               ; one board per driver, like OrigScreenToFront
CrtcMode:
        dc.b    0               ; the core's RTG raster (CrtcToolTypes), else DUAL
WaitVSync:
        dc.b    0               ; tool type WAITVSYNC (with CrtcMode only)
        even

;------------------------------------------------------------------------------
CRTC_ISR:
;------------------------------------------------------------------------------
;  The PORTS (INT2) server in CrtcMode: a1 is_Data (the BoardInfo).  INT2 is
;  shared (CIA-A, Gayle): only a pending RTG vertical blank is ours; it is
;  acknowledged in the core, then the SoftInterrupt Caused.  Returns Z set
;  always, so the chain goes on to the other servers.

        movem.l a1/a6,-(sp)
        movea.l PSSO_BoardInfo_RegisterBase(a1),a0
        move.w  CRTC_STATUS(a0),d0
        btst    #1,d0
        beq.b   .notours
        move.w  d0,CRTC_ACK(a0)
        tst.l   PSSO_BoardInfo_SoftInterrupt+IS_CODE(a1)
        beq.b   .notours        ; rtg.library has not set it up yet
        movea.l $4.w,a6
        lea     PSSO_BoardInfo_SoftInterrupt(a1),a1
        jsr     _LVOCause(a6)
.notours
        movem.l (sp)+,a1/a6
        moveq   #0,d0
        rts

;------------------------------------------------------------------------------
VBL_ISR:
;------------------------------------------------------------------------------

       movem.l a1/a6,-(sp)
       movea.l PSSO_BoardInfo_RegisterBase(a1),a6

        move.w  PSSO_BoardInfo_MoniSwitch(a1),d1
        beq     .skip

;        move.w  CardData_HWTrigger(a1),d0
;        beq     .skip
;        subq    #1,d0
;        bne     .skip

        move.l  a1,a0
        bsr     SetHardware

        moveq   #0,d0
.skip
        move.w  d0,CardData_HWTrigger(a1)

        tst.b   IntEnable(pc)
        beq.b   .no_soft_int
        tst.l   PSSO_BoardInfo_SoftInterrupt+IS_CODE(a1)
        beq.b   .no_soft_int    ; rtg.library has not set it up yet
        movea.l $4.w,a6
        lea     PSSO_BoardInfo_SoftInterrupt(a1),a1
        jsr     _LVOCause(a6)

.no_soft_int:
       movem.l (sp)+,a1/a6
        moveq   #0,d0
        rts


;------------------------------------------------------------------------------
GetCompatibleFormats:
;------------------------------------------------------------------------------

        moveq   #-1,d0
        rts

        ifd     HasSprite
; The hardware mouse sprite (rtl/rtg/rtg_sprite.v): registers at
; RegisterBase+$80 ($B80180: X, Y, enable, zoom, three colours), the 32 x 32
; image at RegisterBase+$200 ($B80300, 8 bytes a row: plane 0 as a long,
; plane 1 as a long).  Word and long writes only (akiko has no byte lanes).
SPR_X           EQU     $80
SPR_Y           EQU     $82
SPR_ENA         EQU     $84
SPR_ZOOM        EQU     $86
SPR_COL1        EQU     $88     ; red word, green:blue word; colour 2, 3 follow
SPR_IMAGE       EQU     $200
SPR_ROWS        EQU     32

;------------------------------------------------------------------------------
SetSprite:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d0:  BOOL activate
;  d7:  RGBFTYPE RGBFormat

        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        moveq   #0,d1
        tst.w   d0
        beq.s   .off
        moveq   #1,d1
.off:   move.w  d1,SPR_ENA(a1)
        moveq   #1,d0
        rts

;------------------------------------------------------------------------------
SetSpritePosition:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d7:  RGBFTYPE RGBFormat
;  bi->MouseX/Y: the image's top left in the bitmap (the hotspot applied),
;  minus the panning offset: the position on the display.

        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        move.w  PSSO_BoardInfo_MouseX(a0),d0
        sub.w   PSSO_BoardInfo_XOffset(a0),d0
        move.w  d0,SPR_X(a1)
        move.w  PSSO_BoardInfo_MouseY(a0),d0
        sub.w   PSSO_BoardInfo_YOffset(a0),d0
        move.w  d0,SPR_Y(a1)
        moveq   #1,d0
        rts

;------------------------------------------------------------------------------
SetSpriteColor:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d0.b: index (0..2: sprite colours 1..3)
;  d1.b: red, d2.b: green, d3.b: blue
;  d7:  RGBFTYPE RGBFormat

        andi.w  #$ff,d0
        cmpi.w  #2,d0
        bhi.s   .done
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        lsl.w   #2,d0
        lea     SPR_COL1(a1),a1
        adda.w  d0,a1
        andi.w  #$ff,d1
        move.w  d1,(a1)+                ; red
        move.b  d2,d1
        lsl.w   #8,d1
        move.b  d3,d1
        move.w  d1,(a1)                 ; green:blue
.done:  moveq   #1,d0
        rts

;------------------------------------------------------------------------------
SetSpriteImage:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo
;  d7:  RGBFTYPE RGBFormat
;  bi->MouseImage: two header words (longs with BIF_HIRESSPRITE), then per
;  line plane 0 and plane 1, a word each (16 pixels) or a long each (32).
;  BIF_BIGSPRITE: MouseWidth/Height count doubled pixels, the data is not;
;  the hardware zoom doubles it.
;  shortcut: rows past 32 of data are cut; a bigger store if pointers grow.

        movem.l d2-d4/a2,-(sp)
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        move.l  PSSO_BoardInfo_Flags(a0),d2
        moveq   #0,d3
        move.b  PSSO_BoardInfo_MouseHeight(a0),d3
        moveq   #0,d0
        btst    #17,d2                  ; BIB_BIGSPRITE
        beq.s   .nozoom
        moveq   #1,d0
        addq.w  #1,d3                   ; data lines: half the shown ones
        lsr.w   #1,d3
.nozoom:
        move.w  d0,SPR_ZOOM(a1)
        movea.l PSSO_BoardInfo_MouseImage(a0),a2
        move.l  a2,d0
        bne.s   .image
        moveq   #0,d3                   ; no image: a transparent sprite
.image:
        addq.l  #4,a2                   ; the header
        btst    #16,d2                  ; BIB_HIRESSPRITE
        beq.s   .lores
        addq.l  #4,a2
.lores:
        lea     SPR_IMAGE(a1),a1
        moveq   #0,d1
        moveq   #SPR_ROWS-1,d4
.row:   subq.w  #1,d3
        bmi.s   .clear
        btst    #16,d2
        bne.s   .hires
        move.w  (a2)+,(a1)+             ; plane 0, pixels 0..15
        move.w  d1,(a1)+
        move.w  (a2)+,(a1)+             ; plane 1
        move.w  d1,(a1)+
        bra.s   .next
.hires: move.l  (a2)+,(a1)+             ; plane 0, pixels 0..31
        move.l  (a2)+,(a1)+             ; plane 1
        bra.s   .next
.clear: move.l  d1,(a1)+
        move.l  d1,(a1)+
.next:  dbf     d4,.row
        movem.l (sp)+,d2-d4/a2
        moveq   #1,d0
        rts
        endc


        ifd     HasBlitter
;==============================================================================
; The RTG blitter (rtl/rtg/rtg_blit.v, findings/rtg-review/r8-blitter.md):
; fill and copy in the video memory.  Registers at RegisterBase+$C0
; ($B801C0), word writes (a long is two, high word first); a read there is
; STATUS: $B1 in the high byte when the engine is built in, bit 0 busy.
; Offsets are from MemoryBase (the SDRAM Zorro III board); widths and strides
; are bytes, the fill pattern is a long whose byte at address A is byte A mod 4.
; Everything the engine does not do goes to Picasso96's own routine (the
; ...Default pointer), after the engine is idle.
BLT_DST         EQU     $C0     ; long: offset 23:0
BLT_SRC         EQU     $C4
BLT_DSTRIDE     EQU     $C8
BLT_SRCSTRIDE   EQU     $CA
BLT_WIDTH       EQU     $CC     ; bytes; copy at most BLT_MAXCOPY
BLT_HEIGHT      EQU     $CE
BLT_PAT         EQU     $D0     ; long
BLT_CTRL        EQU     $D4     ; starts: bit 0 copy, bit 1 bottom-up, bit 2 invert
CTRL_TOPDOWN    EQU     8       ; BltStart: rows top-down even when the destination is
                                ; below the source (the engine ignores the bit)
BLT_STAT        EQU     $C0     ; read
BLT_MAXCOPY     EQU     4080    ; the row buffer
BLT_MAXW        EQU     16383   ; WIDTH has 14 bits
BLT_MAXH        EQU     4095    ; HEIGHT has 12 bits
; Defaults of the tunables (MinFill, MinCopy, PushMax below; RtgBench can
; change them at run time).  Smaller rectangles go to Picasso96's routine:
; the CPU is quicker.  Break-even n = E x r_cpu, E the engine path's extra
; cost per call, r_cpu the software routine's rate.  0.3 on the old image
; (rtgd3_v5): E = 39 us, fill 11.3 MB/s -> 460 bytes, copy 4.2 -> 175.  Now
; the CPU writes ~40 MB/s (P96's fill ~35), copies ~10 MB/s, and 0.5's E is
; ~20 us (fewer register writes and status reads, the push unchanged for
; small blits): fill ~700, copy ~200 (findings/rtg-review/card-05.md).
BLT_MINFILL     EQU     768
BLT_MINCOPY     EQU     256
; PushDC: CPUSHL per line while the rectangle has at most this many lines,
; else CPUSHA.  CPUSHL ~0.3 us a line; CPUSHA ~14 us to scan the 512 lines
; plus what it costs everything else (dirty lines written back, the caller's
; working set refetched): ~50 us on the board (0.3's 16x16 fill with and
; without OLDPUSH) -> ~170 lines.
PUSH_MAXLINES   EQU     192

; Counters, switches and tunables for RtgBench (amiga_sw/RtgBench/README.md),
; at the long CARD_BLTSTATS of the card base (BltStats).  BltCtl bits, all 0
; by default (the recommended paths):
CTL_SOFT        EQU     0               ; every hook to Picasso96's own routine (the engine idle first)
CTL_OLDPUSH     EQU     1               ; PushDC as in 0.2 (for an A/B)
CTL_ALLREGS     EQU     2               ; write all 11 registers every blit (0.4), not only the changed ones
CTL_ALWAYSPOLL  EQU     3               ; read the status before every start and in WaitBlitter (0.4),
                                        ; also when no blit was started since the engine was seen idle
CTL_NOTMPL      EQU     4               ; 0.6 hooks off one by one (Picasso96's routine; for an A/B):
CTL_NOHWPAT     EQU     5               ;   BlitTemplate, BlitPattern's engine pattern (0.5's copy trick
CTL_NOP2C       EQU     6               ;   then), BlitPlanar2Chunky, DrawLine
CTL_NOLINE      EQU     7
CTL_PUSHFIRST   EQU     8               ; 0.8: the cache push before each engine start, nothing
                                        ;   deferred (0.7; for an A/B)
CTL_PUSHAFTER   EQU     9               ; 0.8: the push right after each engine start, in the same
                                        ;   call (the overlap without the batching)
; Both 0 (0.8's default): an engine blit records its destination (PendAdd)
; and pushes nothing; WaitBlitter and every software fallback push the whole
; batch with one Supervisor() call (PendFlush), then wait for the engine.
; Up to PEND_MAX rectangles and PushMax lines a batch, else one CPUSHA.
PEND_MAX        EQU     8
PD_N            EQU     0               ; Pend: word, rectangles in the batch (-1: CPUSHA)
PD_LINES        EQU     4               ;   long, their lines (PushDC's count)
PD_LIST         EQU     8               ;   PEND_MAX x first byte, bytes a row, rows, stride
; 0.6 hooks: smaller ones go to Picasso96's routine.  Estimates, not
; measured (RtgBench's 0.5hooks pass is the A/B): ~5-10 us of register
; writes and cache push against the CPU's ~0.05 us a template pixel and
; ~0.2 us a line pixel.  A line pushes its bounding box's lines (CPUSHA past
; PushMax): long lines win less than their pixel count says.
HW_MINHOOK      EQU     128             ; pixels: BlitTemplate, BlitPattern, BlitPlanar2Chunky
HW_MINLINE      EQU     32              ; pixels: DrawLine
; the engine's long-word register write (CARDTEST: logged, test/hooks_test.asm)
        ifnd    CARDTEST
FBW     MACRO                           ; \1 a data register, \2 FB_*; a5 RegisterBase
        move.l  \1,\2(a5)
        ENDM
        else
FBW     MACRO
        move.l  \1,-(sp)
        move.w  #\2,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        ENDM
        endc
; (CARDTEST also logs at $F00-$F28: the pushed rectangle, CPUSHL, CPUSHA,
; status reads, word-window starts; test/test_hooks.py reads them)
COUNT   MACRO                           ; bump counter \1; changes no register
        move.l  a0,-(sp)
        lea     \1(pc),a0
        addq.l  #1,(a0)
        movea.l (sp)+,a0
        ENDM
; BltStart: write blitter register \2 from the word in \1 unless the engine
; already holds it (BltShadow, a3; a2 the registers); d6 counts the writes
WREG    MACRO
        cmp.w   \2-BLT_DST(a3),\1
        beq.s   .s\@
        move.w  \1,\2-BLT_DST(a3)
        move.w  \1,\2(a2)
        addq.l  #1,d6
.s\@:
        ENDM

;------------------------------------------------------------------------------
BlitterInit:
;------------------------------------------------------------------------------
;  a2: struct BoardInfo.  Only with the engine in the core and the SDRAM
;  Zorro III board as video memory (not the fast RAM fallback).
        movea.l PSSO_BoardInfo_RegisterBase(a2),a0
        move.w  BLT_STAT(a0),d0
        lsr.w   #8,d0
        cmpi.b  #$B1,d0
        bne.s   .none
        move.l  AllocBase(pc),d0
        bne.s   .none
        ori.l   #(1<<15),PSSO_BoardInfo_Flags(a2)       ; BIF_BLITTER
        lea     FillRect(pc),a1
        move.l  a1,PSSO_BoardInfo_FillRect(a2)
        lea     InvertRect(pc),a1
        move.l  a1,PSSO_BoardInfo_InvertRect(a2)
        lea     BlitRect(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitRect(a2)
        lea     BlitRectNoMaskComplete(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitRectNoMaskComplete(a2)
        lea     BlitPattern(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitPattern(a2)
        lea     WaitBlitter(pc),a1
        move.l  a1,PSSO_BoardInfo_WaitBlitter(a2)
        bsr     HwInit
        lea     BltHooked(pc),a1
        move.w  #1,(a1)
.none:  rts

;------------------------------------------------------------------------------
WaitBlitter:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo
        COUNT   BltCnt+4*8
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
BltSync:                                ; before the CPU touches the video memory: the
        bsr     PendFlush               ; pending push first (it overlaps the engine's work),
BltIdle:                                ; then the engine idle.  a1: RegisterBase; trashes d0
        btst    #CTL_ALWAYSPOLL,BltCtl+3(pc)
        bne.s   .wait
        tst.b   BltShadow+SH_RUN(pc)
        bne.s   .wait
        COUNT   BltCnt+4*21             ; no blit started since the engine was seen idle
        rts
.wait:
        ifd     CARDTEST
        FBW     d0,$F1C                 ; a status read, for the test
        endc
        move.w  BLT_STAT(a1),d0
        btst    #0,d0
        beq.s   .idle
        COUNT   BltCnt+4*9              ; a poll that found the engine busy
        bra.s   .wait
.idle:  move.l  a0,-(sp)
        lea     BltShadow+SH_RUN(pc),a0
        sf      (a0)
        movea.l (sp)+,a0
        rts

;------------------------------------------------------------------------------
FillRect:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo, a1: struct RenderInfo
;  d0.w x, d1.w y, d2.w width, d3.w height, d4.l pen, d5.b mask, d7 RGBFormat
        movem.l d0-d7/a0-a3,-(sp)
        COUNT   BltCnt+4*0
        btst    #CTL_SOFT,BltCtl+3(pc)
        bne     .off
        cmpi.b  #$ff,d5
        bne     .mask
        bsr     BltBpp
        cmpi.w  #3,d6                   ; 24 bit: the pattern does not repeat in a long
        beq     .fmt
        tst.w   d6
        beq     .fmt
        move.l  d4,a3                   ; the pen
        moveq   #0,d4
        move.w  4(a1),d4                ; ri->BytesPerRow
        andi.l  #$ffff,d0
        andi.l  #$ffff,d1
        andi.l  #$ffff,d2
        andi.l  #$ffff,d3
        mulu.w  d6,d0
        mulu.w  d4,d1
        add.l   d1,d0
        add.l   (a1),d0                 ; + ri->Memory: the first byte
        mulu.w  d6,d2                   ; bytes per row
        move.l  d2,d1
        mulu.w  d3,d1
        tst.l   d1
        beq     .small                  ; nothing to draw: Picasso96's routine, as before
        cmp.l   MinFill(pc),d1
        blo     .small
        move.l  d0,d1                   ; pixels on their own alignment
        or.l    d4,d1
        move.l  d6,d5
        subq.l  #1,d5
        and.l   d5,d1
        bne     .fmt
        move.l  a3,d1                   ; the pen, as a long of whole pixels
        cmpi.w  #4,d6
        beq.s   .pat
        cmpi.w  #2,d6
        beq.s   .p16
        andi.l  #$ff,d1
        move.l  d1,d5
        lsl.l   #8,d5
        or.l    d5,d1
.p16:   andi.l  #$ffff,d1
        move.l  d1,d5
        swap    d5
        or.l    d5,d1
.pat:   movea.l d1,a1
        moveq   #0,d7                   ; fill
        bsr     BltStart
        tst.l   d0
        bne     .soft                   ; (BltStart counted why)
        COUNT   BltCnt+4*1
        movem.l (sp)+,d0-d7/a0-a3
        rts
.off:   COUNT   BltCnt+4*12
        bra.s   .soft
.mask:  COUNT   BltCnt+4*13
        bra.s   .soft
.fmt:   COUNT   BltCnt+4*14
        bra.s   .soft
.small: COUNT   BltCnt+4*15
.soft:  movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a3
        move.l  PSSO_BoardInfo_FillRectDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
InvertRect:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo, a1: struct RenderInfo
;  d0.w x, d1.w y, d2.w width, d3.w height, d4.b mask, d7 RGBFormat
;  A copy onto itself, inverted.
        movem.l d0-d7/a0-a3,-(sp)
        COUNT   BltCnt+4*2
        btst    #CTL_SOFT,BltCtl+3(pc)
        bne.s   .off
        cmpi.b  #$ff,d4
        bne.s   .mask
        move.w  d2,d4                   ; width
        move.w  d3,d5                   ; height
        move.w  d0,d2                   ; the destination is the source
        move.w  d1,d3
        movea.l a1,a2
        moveq   #5,d6                   ; copy, invert
        bsr     BltCopy
        tst.l   d0
        bne.s   .soft
        COUNT   BltCnt+4*3
        movem.l (sp)+,d0-d7/a0-a3
        rts
.off:   COUNT   BltCnt+4*12
        bra.s   .soft
.mask:  COUNT   BltCnt+4*13
.soft:  movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a3
        move.l  PSSO_BoardInfo_InvertRectDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
BlitRect:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo, a1: struct RenderInfo
;  d0.w srcx, d1.w srcy, d2.w dstx, d3.w dsty, d4.w width, d5.w height,
;  d6.b mask, d7 RGBFormat
        movem.l d0-d7/a0-a3,-(sp)
        COUNT   BltCnt+4*4
        btst    #CTL_SOFT,BltCtl+3(pc)
        bne.s   .off
        cmpi.b  #$ff,d6
        bne.s   .mask
        movea.l a1,a2
        moveq   #1,d6                   ; copy
        bsr     BltCopy
        tst.l   d0
        bne.s   .soft
        COUNT   BltCnt+4*5
        movem.l (sp)+,d0-d7/a0-a3
        rts
.off:   COUNT   BltCnt+4*12
        bra.s   .soft
.mask:  COUNT   BltCnt+4*13
.soft:  movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a3
        move.l  PSSO_BoardInfo_BlitRectDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
BlitRectNoMaskComplete:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo, a1: source RenderInfo, a2: destination RenderInfo
;  d0.w srcx, d1.w srcy, d2.w dstx, d3.w dsty, d4.w width, d5.w height,
;  d6.b opcode (minterm), d7 RGBFormat.  Only the plain copy ($C).
        movem.l d0-d7/a0-a3,-(sp)
        COUNT   BltCnt+4*6
        btst    #CTL_SOFT,BltCtl+3(pc)
        bne.s   .off
        cmpi.b  #$c,d6
        bne.s   .mask
        moveq   #1,d6
        bsr     BltCopy
        tst.l   d0
        bne.s   .soft
        COUNT   BltCnt+4*7
        movem.l (sp)+,d0-d7/a0-a3
        rts
.off:   COUNT   BltCnt+4*12
        bra.s   .soft
.mask:  COUNT   BltCnt+4*13
.soft:  movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a3
        move.l  PSSO_BoardInfo_BlitRectNoMaskCompleteDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
BlitPattern:
;------------------------------------------------------------------------------
;  a0: struct BoardInfo, a1: struct RenderInfo, a2: struct Pattern
;  d0.w x, d1.w y, d2.w width, d3.w height, d4.b mask, d7 RGBFormat
;  JAM2 (each pixel one of the two pens, whatever was there before) and
;  taller than the pattern: Picasso96's routine draws the first period
;  (1 << Size rows), the engine copies the rest from the rows one period up,
;  top-down (CTRL_TOPDOWN), so every row it reads is final.  The pattern row
;  of a screen row repeats every period, so the copy is what Picasso96 would
;  have drawn.  Everything else, and what the engine will not take (BltCopy),
;  goes to Picasso96's routine.
PAT_Size        EQU     16              ; struct Pattern: UBYTE, the height is 1 << Size
PAT_DrawMode    EQU     17              ; UBYTE: JAM1 0, JAM2 1, COMPLEMENT 2, INVERSVID 4
        bsr     HwPattern               ; 0.6: the engine's pattern mode
        bne.s   .hwno
        rts
.hwno:  movem.l d0-d7/a0-a3,-(sp)
        COUNT   BltCnt+4*18
        btst    #CTL_SOFT,BltCtl+3(pc)
        bne     .all
        cmpi.b  #$ff,d4
        bne     .all
        move.b  PAT_DrawMode(a2),d5
        andi.b  #3,d5
        cmpi.b  #1,d5                   ; JAM2
        bne     .all
        moveq   #0,d6
        move.b  PAT_Size(a2),d6
        cmpi.w  #8,d6
        bhi     .all
        moveq   #1,d5
        lsl.w   d6,d5                   ; the period in rows
        cmp.w   d5,d3
        bls     .all                    ; not taller than one period
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync                 ; the CPU must not draw under a running blit
        movem.l (sp),d0-d4              ; (BltIdle trashes d0)
        movea.l 36(sp),a1
        move.w  d5,d3                   ; the first period
        movea.l PSSO_BoardInfo_BlitPatternDefault(a0),a3
        jsr     (a3)
        movem.l (sp),d0-d7/a0-a3
        moveq   #0,d6
        move.b  PAT_Size(a2),d6
        moveq   #1,d5
        lsl.w   d6,d5                   ; the period
        move.l  d5,-(sp)                ; (a long: the stack stays long-aligned)
        move.w  d2,d4                   ; BltCopy: width
        move.w  d3,d6
        sub.w   d5,d6
        move.w  d1,d3
        add.w   d5,d3                   ;   dsty: one period down
        move.w  d6,d5                   ;   height: the rest
        move.w  d0,d2                   ;   dstx = srcx
        movea.l a1,a2                   ;   the same bitmap
        moveq   #1,d6
        bset    #CTRL_TOPDOWN,d6        ;   copy, top-down
        bsr     BltCopy
        move.l  (sp)+,d6                ; the period
        tst.l   d0
        bne.s   .rest
        COUNT   BltCnt+4*19
        movem.l (sp)+,d0-d7/a0-a3
        rts
.rest:  movem.l (sp),d0-d4              ; the engine said no: the rest by Picasso96
        movea.l 32(sp),a0
        movea.l 36(sp),a1
        movea.l 40(sp),a2
        move.l  28(sp),d7
        add.w   d6,d1
        sub.w   d6,d3
        movea.l PSSO_BoardInfo_BlitPatternDefault(a0),a3
        jsr     (a3)
        movem.l (sp)+,d0-d7/a0-a3
        rts
.all:   movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a3
        move.l  PSSO_BoardInfo_BlitPatternDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
BltCopy:
;------------------------------------------------------------------------------
;  a0: BoardInfo, a1: source RenderInfo, a2: destination RenderInfo
;  d0-d5.w srcx, srcy, dstx, dsty, width, height; d6 CTRL; d7 RGBFormat
;  -> d0.l 0 started, -1 not (the caller goes software)
        movem.l d1-d7/a1-a3,-(sp)
        movea.l d6,a3                   ; CTRL
        bsr     BltBpp
        tst.l   d6
        beq.s   .fmt
        andi.l  #$ffff,d0
        andi.l  #$ffff,d1
        andi.l  #$ffff,d2
        andi.l  #$ffff,d3
        andi.l  #$ffff,d4
        andi.l  #$ffff,d5
        mulu.w  d6,d4                   ; bytes per row
        cmpi.l  #BLT_MAXCOPY,d4
        bhi.s   .wide
        move.l  d4,d7
        mulu.w  d5,d7
        tst.l   d7
        beq.s   .small
        cmp.l   MinCopy(pc),d7
        blo.s   .small
        mulu.w  d6,d0
        moveq   #0,d7
        move.w  4(a1),d7                ; source BytesPerRow
        mulu.w  d7,d1
        add.l   d0,d1
        add.l   (a1),d1                 ; the source's first byte
        mulu.w  d6,d2
        moveq   #0,d0
        move.w  4(a2),d0                ; destination BytesPerRow
        mulu.w  d0,d3
        add.l   d2,d3
        add.l   (a2),d3                 ; the destination's first byte
        move.l  d0,d6
        move.l  d3,d0                   ; BltStart's registers
        move.l  d4,d2
        move.l  d5,d3
        move.l  d6,d4
        move.l  d7,d5
        move.l  a3,d7
        bsr     BltStart
        bra.s   .x
.fmt:   COUNT   BltCnt+4*14
        bra.s   .no
.wide:  COUNT   BltCnt+4*16
        bra.s   .no
.small: COUNT   BltCnt+4*15
.no:    moveq   #-1,d0
.x:     movem.l (sp)+,d1-d7/a1-a3
        rts

;------------------------------------------------------------------------------
BltStart:
;------------------------------------------------------------------------------
;  a0: BoardInfo; d0.l destination, d1.l source (copy), d2.l bytes per row,
;  d3.l rows, d4.l destination stride, d5.l source stride, d7.l CTRL,
;  a1: fill pattern.  -> d0.l 0 started, -1 not: a rectangle outside the
;  video memory (a bitmap Picasso96 keeps in fast RAM) or over the engine's
;  WIDTH/HEIGHT fields.
;  The engine keeps its registers between blits (rtg_blit.v, rtg_blit2.v:
;  written only while idle, never changed by a blit), so only the words that
;  differ from the last blit's are written (BltShadow; CTL_ALLREGS: all, as
;  0.4).  A fill needs no source, a copy no pattern.
        movem.l d1-d7/a1-a3,-(sp)
        cmpi.l  #BLT_MAXW,d2
        bhi     .big
        cmpi.l  #BLT_MAXH,d3
        bhi     .big
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d4,d6
        add.l   d2,d6
        movea.l d6,a3                   ; the destination's span
        bsr     InVram
        tst.l   d6
        bne     .no
        btst    #0,d7
        beq.s   .push
        exg     d0,d1
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d5,d6
        add.l   d2,d6
        bsr     InVram
        exg     d0,d1
        tst.l   d6
        bne     .no
.push:  move.l  a3,d6
        bsr     DstPush
        movea.l PSSO_BoardInfo_RegisterBase(a0),a2
        exg     a1,a2
        move.l  d0,d6
        bsr     BltIdle
        move.l  d6,d0
        exg     a1,a2                   ; a2 registers, a1 pattern
        btst    #0,d7
        beq.s   .go
        btst    #CTRL_TOPDOWN,d7
        bne.s   .go
        cmp.l   d1,d0                   ; destination after the source:
        bls.s   .go                     ; rows bottom-up, from the last
        bset    #1,d7
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d4,d6
        add.l   d6,d0
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d5,d6
        add.l   d6,d1
.go:    sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d1
        lea     BltShadow(pc),a3
        moveq   #0,d6                   ; register writes
        btst    #CTL_ALLREGS,BltCtl+3(pc)
        bne     .all
        tst.b   SH_OK(a3)
        beq     .all
        swap    d0
        WREG    d0,BLT_DST
        swap    d0
        WREG    d0,BLT_DST+2
        WREG    d4,BLT_DSTRIDE
        WREG    d2,BLT_WIDTH
        WREG    d3,BLT_HEIGHT
        btst    #0,d7
        bne.s   .cp
        move.l  a1,d1                   ; fill: the pattern
        swap    d1
        WREG    d1,BLT_PAT
        swap    d1
        WREG    d1,BLT_PAT+2
        bra.s   .ctrl
.cp:    swap    d1                      ; copy: the source
        WREG    d1,BLT_SRC
        swap    d1
        WREG    d1,BLT_SRC+2
        WREG    d5,BLT_SRCSTRIDE
        bra.s   .ctrl
.all:   move.l  d0,BLT_DST(a2)          ; every register, as 0.4
        move.l  d1,BLT_SRC(a2)
        move.w  d4,BLT_DSTRIDE(a2)
        move.w  d5,BLT_SRCSTRIDE(a2)
        move.w  d2,BLT_WIDTH(a2)
        move.w  d3,BLT_HEIGHT(a2)
        move.l  a1,BLT_PAT(a2)
        moveq   #10,d6
        move.l  d0,BLT_DST-BLT_DST(a3)  ; what the engine holds now
        move.l  d1,BLT_SRC-BLT_DST(a3)
        move.w  d4,BLT_DSTRIDE-BLT_DST(a3)
        move.w  d5,BLT_SRCSTRIDE-BLT_DST(a3)
        move.w  d2,BLT_WIDTH-BLT_DST(a3)
        move.w  d3,BLT_HEIGHT-BLT_DST(a3)
        move.l  a1,BLT_PAT-BLT_DST(a3)
        st      SH_OK(a3)
.ctrl:  move.w  d7,BLT_CTRL(a2)
        ifd     CARDTEST
        FBW     d7,$F20                 ; a start, for the test
        endc
        st      SH_RUN(a3)              ; BltIdle reads the status again
        bsr     PendAfter
        addq.l  #1,d6
        lea     BltCnt+4*20(pc),a3
        add.l   d6,(a3)
        moveq   #0,d0
        bra.s   .x
.big:   COUNT   BltCnt+4*16
        bra.s   .ret
.no:    COUNT   BltCnt+4*17
.ret:   moveq   #-1,d0
.x:     movem.l (sp)+,d1-d7/a1-a3
        rts

;------------------------------------------------------------------------------
InVram:
;------------------------------------------------------------------------------
;  a0: BoardInfo, d0.l first byte, d6.l span -> d6.l 0 inside the video
;  memory, -1 not
        move.l  d0,-(sp)
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        cmp.l   PSSO_BoardInfo_MemorySize(a0),d0
        bhs.s   .out
        add.l   d0,d6
        cmp.l   PSSO_BoardInfo_MemorySize(a0),d6
        bhi.s   .out
        moveq   #0,d6
        bra.s   .x
.out:   moveq   #-1,d6
.x:     move.l  (sp)+,d0
        rts

; The privileged pieces of PushDC.  CARDTEST (amiga_sw/rtg/test, under
; vamos, which runs in user mode): none of them, the counters still count;
; each CPUSHL (its line) and CPUSHA is logged.
        ifnd    CARDTEST
PUSHL   MACRO
        cpushl  dc,(a0)
        ENDM
PUSHA   MACRO
        cpusha  dc
        ENDM
SRTE    MACRO
        rte
        ENDM
        else
PUSHL   MACRO
        move.l  a0,-(sp)
        move.w  #$F10,-(sp)
        jsr     FbLog
        addq.l  #6,sp
        ENDM
PUSHA   MACRO
        FBW     d0,$F14
        ENDM
SRTE    MACRO
        rts
        ENDM
        endc

;------------------------------------------------------------------------------
DstPush:
;------------------------------------------------------------------------------
;  An engine blit's destination (a0 BoardInfo, d0.l first byte, d2.l bytes
;  a row, d3.l rows, d4.l stride, d6.l span), before its start: CTL_PUSHFIRST
;  pushes it now (0.7), else it waits in the batch (PendAdd) for the next
;  BltSync, or for PendAfter right after the start (CTL_PUSHAFTER).  Keeps
;  every register.
        ifd     CARDTEST
        FBW     d0,$F00                 ; the rectangle, for the test
        FBW     d2,$F04
        FBW     d3,$F08
        FBW     d4,$F0C
        endc
        btst    #CTL_PUSHFIRST-8,BltCtl+2(pc)
        bne     PushDC
;------------------------------------------------------------------------------
PendAdd:
;------------------------------------------------------------------------------
;  d0.l first byte, d2.l bytes a row, d3.l rows, d4.l stride -> into the
;  batch; past PEND_MAX rectangles or PushMax lines (PushDC's count) the
;  batch becomes one CPUSHA.  No Supervisor(), no cache instruction.  The
;  count PD_N is written last, from the value read first: a PendFlush from
;  another task in between (WaitBlitter may come outside the board lock)
;  then pushes the old entries again and this one, it never loses it.
;  Keeps every register.
        movem.l d1/d5/a1,-(sp)
        COUNT   BltCnt+4*31
        lea     Pend(pc),a1
        move.w  PD_N(a1),d5
        bmi.s   .x                      ; a CPUSHA is pending: it covers this one
        bsr     PushLines
        add.l   PD_LINES(a1),d1
        cmp.l   PushMax(pc),d1
        bhi.s   .all
        cmpi.w  #PEND_MAX,d5
        bhs.s   .all
        move.l  d1,PD_LINES(a1)
        move.w  d5,d1
        lsl.w   #4,d1
        movem.l d0/d2-d4,PD_LIST(a1,d1.w)
        addq.w  #1,d5
        move.w  d5,PD_N(a1)
        bra.s   .x
.all:   move.w  #-1,PD_N(a1)
.x:     movem.l (sp)+,d1/d5/a1
        rts

;------------------------------------------------------------------------------
PendAfter:
;------------------------------------------------------------------------------
;  Right after an engine start: CTL_PUSHAFTER pushes the batch (only this
;  blit's rectangle in that mode) now.  Keeps every register.
        btst    #CTL_PUSHAFTER-8,BltCtl+2(pc)
        bne.s   PendFlush
        rts

;------------------------------------------------------------------------------
PendFlush:
;------------------------------------------------------------------------------
;  The pending batch, if any: one Supervisor() call, CPUSHL over each
;  recorded rectangle (PushDC's rule, CTL_OLDPUSH's too) or one CPUSHA.
;  68020/030: CacheClearE of the whole data cache.  Keeps every register.
;  Safe after the start, while the engine still writes: the window is
;  write-through (no dirty line to write back over the engine's bytes), and
;  the CPU reads no video memory until BltSync returns (Picasso96 calls
;  WaitBlitter first), so a line it read during the blit goes here.
        tst.w   Pend+PD_N(pc)
        bne.s   .go
        rts
.go:    movem.l d0-d6/a0-a2/a5-a6,-(sp)
        movea.l $4.w,a6
        move.w  AttnFlags(a6),d1
        andi.w  #(1<<3)|(1<<7),d1       ; AFF_68040 | AFF_68060
        bne.s   .sup
        lea     Pend(pc),a0             ; the batch taken first: one added meanwhile stays
        clr.w   PD_N(a0)
        clr.l   PD_LINES(a0)
        COUNT   BltCnt+4*30
        suba.l  a0,a0
        moveq   #-1,d0
        move.l  #$800,d1                ; CACRF_ClearD
        jsr     _LVOCacheClearE(a6)
        bra.s   .x
.sup:   lea     PendPush(pc),a5
        jsr     _LVOSupervisor(a6)
.x:     movem.l (sp)+,d0-d6/a0-a2/a5-a6
        rts

;------------------------------------------------------------------------------
PushDC:
;------------------------------------------------------------------------------
;  d0.l first byte, d2.l bytes per row, d3.l rows, d4.l stride, d6.l span.
;  The 68040's data cache keeps the video memory (write-through) and the
;  engine cannot reach it (the core is snooped only through the instruction
;  cache), so its lines of the destination must go before the CPU reads what
;  the engine wrote: CPUSHL per line of each row while the rectangle has at
;  most PushMax lines, else CPUSHA DC.  (CPUSHA scans all 512 lines and
;  pushes every dirty copyback line of fast RAM too, and leaves the cache
;  empty; a 16 x 16 fill needs 16-32 lines.)  The count is the first row's
;  lines times the rows, plus one a row when the stride is not a multiple of
;  16 (0.4: (bytes+31)/16 a row, at most 128).  The source needs nothing: the
;  window is write-through in the core (dc_wt), so memory holds every byte
;  the CPU wrote, and the store buffer and the engine's fence order it.
;  CTL_OLDPUSH: the rule of 0.2, CPUSHL over the whole span up to 1 KB (one
;  or two rows), else CPUSHA.
;  Picasso96 calls WaitBlitter before the CPU touches board memory again.
;  68020/030: CacheClearE.  0.8: only with CTL_PUSHFIRST (DstPush).
        movem.l d0-d1/d6/a0-a1/a5-a6,-(sp)
        movea.l $4.w,a6
        move.w  AttnFlags(a6),d1
        andi.w  #(1<<3)|(1<<7),d1       ; AFF_68040 | AFF_68060
        bne.s   .sup
        movea.l d0,a0
        move.l  d6,d0
        move.l  #$800,d1                ; CACRF_ClearD
        jsr     _LVOCacheClearE(a6)
        bra.s   .x
.sup:   lea     .push(pc),a5
        jsr     _LVOSupervisor(a6)
.x:     movem.l (sp)+,d0-d1/d6/a0-a1/a5-a6
        rts
.push:  bsr     PushRange
        SRTE

;------------------------------------------------------------------------------
PushLines:
;------------------------------------------------------------------------------
;  d0.l first byte, d2.l bytes a row, d3.l rows, d4.l stride -> d1.l the
;  lines PushDC's rule counts.  Keeps the rest.
        move.l  d6,-(sp)
        moveq   #15,d1
        and.l   d0,d1
        add.l   d2,d1
        addi.l  #15,d1
        lsr.l   #4,d1                   ; the first row's lines
        moveq   #15,d6
        and.l   d4,d6
        beq.s   .al
        addq.l  #1,d1                   ; rows on other alignments: at most one more
.al:    mulu.w  d3,d1
        move.l  (sp)+,d6
        rts

        machine 68040
;------------------------------------------------------------------------------
PendPush:
;------------------------------------------------------------------------------
;  Supervisor (PendFlush): the batch, then empty
        COUNT   BltCnt+4*30
        lea     Pend(pc),a2
        move.w  PD_N(a2),d5
        clr.w   PD_N(a2)
        clr.l   PD_LINES(a2)
        tst.w   d5
        bmi.s   .all
        beq.s   .x
        subq.w  #1,d5
        lea     PD_LIST(a2),a2
.r:     movem.l (a2)+,d0/d2-d4
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d4,d6
        add.l   d2,d6                   ; the span (CTL_OLDPUSH)
        bsr     PushRange
        tst.l   d1
        dbmi    d5,.r                   ; after a CPUSHA nothing is left
.x:     SRTE
.all:   bsr     PushAll
        SRTE

;------------------------------------------------------------------------------
PushRange:
;------------------------------------------------------------------------------
;  Supervisor: d0.l first byte, d2.l bytes a row, d3.l rows, d4.l stride,
;  d6.l span -> d1.l -1 after a CPUSHA, else 0; trashes d0 d6 a0 a1 a5
        btst    #CTL_OLDPUSH,BltCtl+3(pc)
        bne.s   .old
        bsr     PushLines
        cmp.l   PushMax(pc),d1
        bhi     PushAll
        suba.l  a5,a5                   ; lines pushed
        move.l  d3,d1
        subq.l  #1,d1
.row:   movea.l d0,a1
        adda.l  d2,a1                   ; the row's end
        move.l  d0,d6
        andi.w  #$fff0,d6
        movea.l d6,a0
.rl:    PUSHL
        addq.l  #1,a5
        lea     16(a0),a0
        cmpa.l  a1,a0
        blo.s   .rl
        add.l   d4,d0
        dbf     d1,.row
        lea     BltCnt+4*11(pc),a1
        move.l  a5,d6
        add.l   d6,(a1)
        moveq   #0,d1
        rts
.old:   cmpi.l  #1024,d6
        bhi     PushAll
        add.l   d0,d6                   ; the end
        andi.w  #$fff0,d0
        movea.l d0,a0
        move.l  d6,d1                   ; count the lines
        sub.l   d0,d1
        addi.l  #15,d1
        lsr.l   #4,d1
        lea     BltCnt+4*11(pc),a1
        add.l   d1,(a1)
.line:  PUSHL
        lea     16(a0),a0
        cmpa.l  d6,a0
        blo.s   .line
        moveq   #0,d1
        rts
PushAll:                                ; supervisor: CPUSHA -> d1.l -1; trashes a1
        lea     BltCnt+4*10(pc),a1
        addq.l  #1,(a1)
        PUSHA
        moveq   #-1,d1
        rts
        machine 68020

;==============================================================================
; 0.6: the engine's own hooks (rtg_blit2.v FASTREG TMPL PATT P2C LINE,
; findings/rtg-review/hw-hooks.md).  Programmed through the long-word window
; $B80800 (RegisterBase + FB_*), which the core decodes off Akiko and posts.
; Its registers overlap the word window's (DST, SRC, strides, size, PAT), so
; each of these hooks invalidates BltShadow.  Picasso96's semantics as WinUAE
; implements them (od-win32/picasso96_win.cpp: picasso_BlitTemplate,
; picasso_BlitPattern, PlanarToChunky) and the P96 driver docs (DrawLine);
; anything else goes to the ...Default routine.
FB_DST          EQU     $700    ; offset 23:0
FB_SRC          EQU     $704
FB_STR          EQU     $708    ; 31:16 destination stride, 15:0 source stride
FB_SIZE         EQU     $70C    ; 29:16 bytes a row, 11:0 rows
FB_PAT          EQU     $710    ; FG (a long of whole pixels, as FillRect's)
FB_CTRL         EQU     $714    ; starts (CTRL_*)
FB_BG           EQU     $718
FB_TDATA        EQU     $71C    ; the next long of the template RAM (512 longs)
FB_TCFG         EQU     $720    ; 8:0 RAM longs a row, 14:12 planes - 1, 19:16 pattern XOffset
FB_PCFG         EQU     $724    ; 7:0 the pattern's first row, 15:8 its rows - 1
FB_LMAJ         EQU     $728    ; line: byte step, major (two's complement)
FB_LMIN         EQU     $72C    ;       byte step, minor
FB_LERR         EQU     $730    ;       31:16 the work variable, 15:0 pixels
FB_LINC         EQU     $734    ;       31:16 2|sDelta|, 15:0 2|lDelta|
CTRL_JAM1       EQU     $0008   ; byte enables from the bits
CTRL_INV        EQU     $0080   ; INVERSVID
M_TMPL          EQU     $0010   ; CTRL 6:4 the mode
M_PATT          EQU     $0020
M_P2C           EQU     $0030
M_LINE          EQU     $0040
TRAM_LONGS      EQU     512
; STATUS bits 5:1 (BltFeat): what the engine has
FT_FAST         EQU     1
FT_TMPL         EQU     2
FT_PATT         EQU     3
FT_P2C          EQU     4
FT_LINE         EQU     5
; struct Template, Pattern, Line, BitMap (WinUAE include/picasso96.h PSSO_*)
TPL_Memory      EQU     0
TPL_BytesPerRow EQU     4       ; WORD
TPL_XOffset     EQU     6       ; UBYTE
TPL_DrawMode    EQU     7
TPL_FgPen       EQU     8
TPL_BgPen       EQU     12
PAT_Memory      EQU     0
PAT_XOffset     EQU     4       ; UWORD
PAT_YOffset     EQU     6
PAT_FgPen       EQU     8
PAT_BgPen       EQU     12
LN_X            EQU     0
LN_Y            EQU     2
LN_Length       EQU     4       ; pixels - 1
LN_dX           EQU     6       ; WORD, signed: the direction
LN_dY           EQU     8
LN_sDelta       EQU     10      ; WORD, a magnitude (rtg.library 40.3945; the docs say signed)
LN_lDelta       EQU     12
LN_twoSDminusLD EQU     14
LN_LinePtrn     EQU     16
LN_FgPen        EQU     20
LN_BgPen        EQU     24
LN_Horizontal   EQU     28      ; UWORD
LN_DrawMode     EQU     30      ; UBYTE
LN_Xorigin      EQU     32      ; WORD
LN_Yorigin      EQU     34
BM_BytesPerRow  EQU     0
BM_Depth        EQU     5
BM_Planes       EQU     8
RI_RGBFormat    EQU     8       ; struct RenderInfo

;------------------------------------------------------------------------------
HwInit:
;------------------------------------------------------------------------------
;  a0 RegisterBase, a2 BoardInfo (BlitterInit): the hooks the engine has
        move.w  BLT_STAT(a0),d0
        lea     BltFeat(pc),a1
        move.b  d0,(a1)
        btst    #FT_FAST,d0
        beq.s   .x
        btst    #FT_TMPL,d0
        beq.s   .t
        lea     BlitTemplate(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitTemplate(a2)
.t:     btst    #FT_P2C,d0
        beq.s   .p
        lea     BlitPlanar2Chunky(pc),a1
        move.l  a1,PSSO_BoardInfo_BlitPlanar2Chunky(a2)
.p:     btst    #FT_LINE,d0
        beq.s   .x
        lea     DrawLine(pc),a1
        move.l  a1,PSSO_BoardInfo_DrawLine(a2)
.x:     rts

;------------------------------------------------------------------------------
HwGate:
;------------------------------------------------------------------------------
;  d6 a BltCtl bit -> Z: neither it nor CTL_SOFT is set
        movem.l d0,-(sp)
        moveq   #1,d0
        lsl.l   d6,d0
        ori.l   #1<<CTL_SOFT,d0
        and.l   BltCtl(pc),d0
        movem.l (sp)+,d0
        rts

;------------------------------------------------------------------------------
HwMode:
;------------------------------------------------------------------------------
;  d5.l DrawMode (JAM1 0, JAM2 1, COMPLEMENT 2, INVERSVID 4), d4.b mask,
;  d7 RGBFormat -> d5.l the CTRL bits (no mode), d6.l bytes a pixel; Z: the
;  engine can.  8 bit only with mask $FF (WinUAE: 16/32 bit ignore it);
;  COMPLEMENT XORs the format's rgbmask, all ones only for CLUT and the
;  R5G6B5 formats; JAM2|COMPLEMENT draws nothing there: Picasso96's routine.
        movem.l d0-d1,-(sp)
        bsr     BltBpp
        moveq   #0,d1                   ; log2 bytes a pixel
        cmpi.l  #1,d6
        beq.s   .b1
        moveq   #1,d1
        cmpi.l  #2,d6
        beq.s   .ok
        moveq   #2,d1
        cmpi.l  #4,d6
        beq.s   .ok
        bra.s   .no
.b1:    cmpi.b  #$ff,d4
        bne.s   .no
.ok:    moveq   #0,d0
        btst    #2,d5
        beq.s   .ni
        move.w  #CTRL_INV,d0
.ni:    andi.l  #3,d5
        beq.s   .jam1
        cmpi.l  #1,d5
        beq.s   .lb
        cmpi.l  #2,d5
        bne.s   .no
        cmpi.l  #1,d7                   ; RGBFB_CLUT
        beq.s   .comp
        cmpi.l  #4,d7                   ; RGBFB_R5G6B5PC
        beq.s   .comp
        cmpi.l  #10,d7                  ; RGBFB_R5G6B5
        beq.s   .comp
        cmpi.l  #12,d7                  ; RGBFB_B5G6R5PC
        bne.s   .no
.comp:  ori.w   #5,d0                   ; a copy of the rectangle onto itself, inverted,
.jam1:  ori.w   #CTRL_JAM1,d0           ; where the bits are set
.lb:    lsl.l   #8,d1
        add.l   d1,d1
        or.l    d1,d0                   ; 10:9
        move.l  d0,d5
        move.w  #4,ccr                  ; Z
        bra.s   .x
.no:    move.w  #0,ccr
.x:     movem.l (sp)+,d0-d1
        rts

;------------------------------------------------------------------------------
HwRect:
;------------------------------------------------------------------------------
;  a0 BoardInfo, a1 RenderInfo, d0-d3.w X Y width height, d6.l bytes a
;  pixel -> d0.l the first byte, d1.l pixels a row, d2.l bytes a row, d3.l
;  rows, d4.l stride; Z: not empty, at least MinHook pixels, HwFit
        andi.l  #$ffff,d0
        andi.l  #$ffff,d1
        andi.l  #$ffff,d2
        andi.l  #$ffff,d3
        moveq   #0,d4
        move.w  4(a1),d4                ; ri->BytesPerRow
        mulu.w  d6,d0
        mulu.w  d4,d1
        add.l   d1,d0
        add.l   (a1),d0
        move.l  d2,d1
        mulu.w  d6,d2
        movem.l d5,-(sp)
        move.l  d1,d5
        mulu.w  d3,d5
        beq.s   .no                     ; empty
        cmp.l   MinHook(pc),d5
        blo.s   .small
        movem.l (sp)+,d5
        bra     HwFit
.small: COUNT   BltCnt+4*15
.no:    move.w  #0,ccr
        movem.l (sp)+,d5
        rts

;------------------------------------------------------------------------------
HwFit:
;------------------------------------------------------------------------------
;  a0 BoardInfo, d0.l first byte, d2.l bytes a row, d3.l rows, d4.l stride,
;  d6.l bytes a pixel -> Z: pixels on their own alignment (as FillRect),
;  within WIDTH/HEIGHT and inside the video memory
        movem.l d6,-(sp)
        subq.l  #1,d6
        and.l   d0,d6
        bne.s   .fmt
        move.l  (sp),d6
        subq.l  #1,d6
        and.l   d4,d6
        bne.s   .fmt
        cmpi.l  #BLT_MAXW,d2
        bhi.s   .big
        cmpi.l  #BLT_MAXH,d3
        bhi.s   .big
        move.l  d3,d6
        subq.l  #1,d6
        mulu.l  d4,d6
        add.l   d2,d6
        bsr     InVram
        tst.l   d6
        bne.s   .out
        movem.l (sp)+,d6                ; (Z from the tst)
        rts
.fmt:   COUNT   BltCnt+4*14
        bra.s   .no
.big:   COUNT   BltCnt+4*16
        bra.s   .no
.out:   COUNT   BltCnt+4*17
.no:    move.w  #0,ccr
        movem.l (sp)+,d6
        rts

;------------------------------------------------------------------------------
HwPen:
;------------------------------------------------------------------------------
;  d0.l pen, d6.l bytes a pixel -> d0.l a long of whole pixels
        move.l  d1,-(sp)
        cmpi.w  #4,d6
        beq.s   .x
        cmpi.w  #2,d6
        beq.s   .w
        andi.l  #$ff,d0
        move.l  d0,d1
        lsl.l   #8,d1
        or.l    d1,d0
.w:     andi.l  #$ffff,d0
        move.l  d0,d1
        swap    d1
        or.l    d1,d0
.x:     move.l  (sp)+,d1
        rts

;------------------------------------------------------------------------------
HwStart:
;------------------------------------------------------------------------------
;  a0 BoardInfo, d0.l first byte, d2.l bytes a row, d3.l rows, d4.l stride:
;  the destination's cache lines (DstPush), wait for the engine (its
;  registers and the template RAM are written only while it is idle) -> a5
;  RegisterBase.  BltShadow is no longer what the engine holds.
        movem.l d0/d6/a1,-(sp)
        move.l  d3,d6
        subq.l  #1,d6
        mulu.w  d4,d6
        add.l   d2,d6
        bsr     DstPush
        movea.l PSSO_BoardInfo_RegisterBase(a0),a5
        movea.l a5,a1
        bsr     BltIdle
        lea     BltShadow(pc),a1
        sf      SH_OK(a1)
        movem.l (sp)+,d0/d6/a1
        rts

; after FB_CTRL: BltIdle reads the status again
HWRUN   MACRO
        move.l  a1,-(sp)
        lea     BltShadow+SH_RUN(pc),a1
        st      (a1)
        movea.l (sp)+,a1
        bsr     PendAfter
        ENDM

;------------------------------------------------------------------------------
BlitTemplate:
;------------------------------------------------------------------------------
;  a0 BoardInfo, a1 RenderInfo, a2 struct Template, d0.w X, d1.w Y,
;  d2.w width, d3.w height, d4.b mask, d7 RGBFormat.
;  The CPU fills the template RAM a row at a time from the pixel at the
;  row's first 16-byte boundary (BFEXTU at XOffset - lead; the lead pixels'
;  bits are dropped by the byte enables), as many rows as fit in 512 longs,
;  starts the engine, and goes on with the next rows.
        movem.l d0-d7/a0-a6,-(sp)
        link    a6,#-24
        COUNT   BltCnt+4*22
        moveq   #CTL_NOTMPL,d6
        bsr     HwGate
        bne     .soft
        moveq   #0,d5
        move.b  TPL_DrawMode(a2),d5
        bsr     HwMode
        bne     .soft
        tst.w   TPL_BytesPerRow(a2)
        bmi     .soft
        bsr     HwRect
        bne     .soft
        btst    #0,d5                   ; COMPLEMENT: the row through the row buffer
        beq.s   .nc
        cmpi.l  #BLT_MAXCOPY,d2
        bhi     .soft
.nc:    ori.l   #M_TMPL,d5
        move.l  d5,-24(a6)              ; CTRL
        move.l  d6,d7
        lsr.l   #1,d7                   ; log2 bytes a pixel
        moveq   #15,d5
        lsr.l   d7,d5                   ; the most lead pixels
        add.l   d1,d5
        addi.l  #31,d5
        lsr.l   #5,d5                   ; RAM longs a row
        cmpi.l  #TRAM_LONGS,d5
        bhi     .soft
        move.l  d5,-8(a6)
        move.l  #TRAM_LONGS,d1
        divu.w  d5,d1
        andi.l  #$ffff,d1
        move.l  d1,-12(a6)              ; rows a batch
        move.l  d2,-4(a6)
        bsr     HwStart
        movea.l d0,a4                   ; this row's first byte
        move.l  d6,-(sp)
        move.l  TPL_FgPen(a2),d0
        bsr     HwPen
        FBW     d0,FB_PAT
        move.l  TPL_BgPen(a2),d0
        bsr     HwPen
        FBW     d0,FB_BG
        move.l  (sp)+,d6
        move.l  d4,d0
        swap    d0
        move.w  d4,d0
        FBW     d0,FB_STR
        move.l  -8(a6),d0
        FBW     d0,FB_TCFG
        move.l  -24(a6),d5
        movea.l TPL_Memory(a2),a3
.batch: move.l  -12(a6),d6
        cmp.l   d3,d6
        bls.s   .n
        move.l  d3,d6
.n:     move.l  d6,-20(a6)
        sub.l   d6,d3
        movea.l a5,a1
        bsr     BltIdle                 ; the last batch is done with the RAM
        move.l  a4,-16(a6)
        subq.l  #1,d6
.row:   moveq   #15,d1
        move.l  a4,d0
        and.l   d0,d1
        lsr.l   d7,d1                   ; lead pixels
        neg.l   d1
        moveq   #0,d0
        move.b  TPL_XOffset(a2),d0
        add.l   d0,d1
        move.l  -8(a6),d2
        subq.l  #1,d2
.grp:   bfextu  (a3){d1:32},d0
        FBW     d0,FB_TDATA
        moveq   #32,d0
        add.l   d0,d1
        dbf     d2,.grp
        move.w  TPL_BytesPerRow(a2),d0
        ext.l   d0
        adda.l  d0,a3
        adda.l  d4,a4
        dbf     d6,.row
        move.l  -16(a6),d0
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        FBW     d0,FB_DST
        FBW     d0,FB_SRC               ; COMPLEMENT: the rectangle itself
        move.l  -4(a6),d0
        swap    d0
        move.w  -18(a6),d0
        FBW     d0,FB_SIZE
        move.l  d5,d0
        FBW     d0,FB_CTRL
        HWRUN
        tst.l   d3
        bne     .batch
        COUNT   BltCnt+4*23
        unlk    a6
        movem.l (sp)+,d0-d7/a0-a6
        rts
.soft:  unlk    a6
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a6
        move.l  PSSO_BoardInfo_BlitTemplateDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
HwPattern:
;------------------------------------------------------------------------------
;  BlitPattern's registers (a0 BoardInfo, a1 RenderInfo, a2 struct Pattern,
;  d0-d3.w X Y width height, d4 mask, d7 RGBFormat) -> Z: the engine drew
;  it; every register kept.  The pattern's 1 << Size rows go into the
;  template RAM; the engine takes row (r + YOffset) & (rows - 1) for row r
;  and starts each at column (x + XOffset) & 15 (WinUAE picasso_BlitPattern).
        movem.l d0-d7/a0-a6,-(sp)
        link    a6,#-4
        moveq   #CTL_NOHWPAT,d6
        bsr     HwGate
        bne     .no
        btst    #FT_PATT,BltFeat(pc)
        beq     .no
        cmpi.b  #8,PAT_Size(a2)         ; at most 256 rows
        bhi     .no
        moveq   #0,d5
        move.b  PAT_DrawMode(a2),d5
        bsr     HwMode
        bne     .no
        bsr     HwRect
        bne     .no
        btst    #0,d5
        beq.s   .nc
        cmpi.l  #BLT_MAXCOPY,d2
        bhi     .no
.nc:    ori.l   #M_PATT,d5
        move.l  d5,-4(a6)
        bsr     HwStart
        movea.l d0,a4
        moveq   #0,d5
        move.b  PAT_Size(a2),d5
        moveq   #1,d1
        lsl.l   d5,d1
        subq.l  #1,d1                   ; rows - 1
        move.l  d1,d5
        movea.l PAT_Memory(a2),a3
.pr:    moveq   #0,d0
        move.w  (a3)+,d0
        FBW     d0,FB_TDATA
        dbf     d1,.pr
        move.w  PAT_YOffset(a2),d0
        and.w   d5,d0
        lsl.w   #8,d5
        or.w    d5,d0
        andi.l  #$ffff,d0
        FBW     d0,FB_PCFG
        moveq   #15,d0
        and.w   PAT_XOffset(a2),d0
        swap    d0
        FBW     d0,FB_TCFG
        move.l  PAT_FgPen(a2),d0
        bsr     HwPen
        FBW     d0,FB_PAT
        move.l  PAT_BgPen(a2),d0
        bsr     HwPen
        FBW     d0,FB_BG
        move.l  d4,d0
        swap    d0
        move.w  d4,d0
        FBW     d0,FB_STR
        move.l  a4,d0
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        FBW     d0,FB_DST
        FBW     d0,FB_SRC
        move.l  d2,d0
        swap    d0
        move.w  d3,d0
        FBW     d0,FB_SIZE
        move.l  -4(a6),d0
        FBW     d0,FB_CTRL
        HWRUN
        COUNT   BltCnt+4*18
        COUNT   BltCnt+4*28
        unlk    a6
        move.w  #4,ccr
        movem.l (sp)+,d0-d7/a0-a6
        rts
.no:    unlk    a6
        move.w  #0,ccr
        movem.l (sp)+,d0-d7/a0-a6
        rts

;------------------------------------------------------------------------------
BlitPlanar2Chunky:
;------------------------------------------------------------------------------
;  a0 BoardInfo, a1 struct BitMap, a2 RenderInfo, d0.w SrcX, d1.w SrcY,
;  d2.w DstX, d3.w DstY, d4.w SizeX, d5.w SizeY, d6.b MinTerm, d7.b Mask.
;  Minterm $C (copy) with mask $FF into an 8-bit bitmap: per row and 32
;  pixels from the row's first 16-byte boundary, a long of each plane (plane
;  0 first; a plane pointer 0 is all zeros, -1 all ones); the engine makes
;  pixel = {planes Depth-1 .. 0}, the planes above Depth 0 (WinUAE
;  PlanarToChunky).
        movem.l d0-d7/a0-a6,-(sp)
        link    a6,#-28
        COUNT   BltCnt+4*24
        cmpi.b  #$c,d6
        bne     .soft
        cmpi.b  #$ff,d7
        bne     .soft
        moveq   #CTL_NOP2C,d6
        bsr     HwGate
        bne     .soft
        cmpi.l  #1,RI_RGBFormat(a2)     ; RGBFB_CLUT
        bne     .soft
        moveq   #0,d7
        move.b  BM_Depth(a1),d7
        beq     .soft
        cmpi.w  #8,d7
        bhi     .soft
        subq.l  #1,d7                   ; planes - 1
        andi.l  #$ffff,d0
        move.l  d0,-4(a6)               ; SrcX
        movea.l a1,a3                   ; the bitmap
        moveq   #0,d6
        move.w  BM_BytesPerRow(a3),d6
        andi.l  #$ffff,d1
        mulu.w  d6,d1
        move.l  d1,-8(a6)               ; the source row's offset in each plane
        move.l  d6,-28(a6)              ; the bitmap's BytesPerRow
        move.l  d2,d0
        move.l  d3,d1
        move.l  d4,d2
        move.l  d5,d3
        movea.l a2,a1
        moveq   #1,d6
        bsr     HwRect
        bne     .soft
        move.l  d1,d5
        addi.l  #15+31,d5
        lsr.l   #5,d5                   ; groups of 32 pixels a row
        move.l  d5,-12(a6)
        move.l  d7,d6
        addq.l  #1,d6
        mulu.w  d6,d5                   ; RAM longs a row
        cmpi.l  #TRAM_LONGS,d5
        bhi     .soft
        move.l  #TRAM_LONGS,d6
        divu.w  d5,d6
        andi.l  #$ffff,d6
        move.l  d6,-16(a6)              ; rows a batch
        move.l  d2,-24(a6)              ; bytes a row
        bsr     HwStart
        movea.l d0,a4
        move.l  d4,d0
        swap    d0
        clr.w   d0
        FBW     d0,FB_STR
        move.l  d7,d0
        lsl.l   #8,d0
        lsl.l   #4,d0
        or.l    d5,d0
        FBW     d0,FB_TCFG
.batch: move.l  -16(a6),d6
        cmp.l   d3,d6
        bls.s   .n
        move.l  d3,d6
.n:     move.l  d6,-20(a6)
        sub.l   d6,d3
        movea.l a5,a1
        bsr     BltIdle
        move.l  a4,-(sp)                ; the batch's first byte
        subq.l  #1,d6
.row:   moveq   #15,d1
        move.l  a4,d0
        and.l   d0,d1
        neg.l   d1
        add.l   -4(a6),d1               ; SrcX - lead
        move.l  -12(a6),d2
        subq.l  #1,d2
.grp:   lea     BM_Planes(a3),a2
        move.l  d7,d5
.pl:    move.l  (a2)+,d0
        beq.s   .put                    ; zeros
        cmpi.l  #-1,d0
        beq.s   .put                    ; ones
        movea.l d0,a1
        adda.l  -8(a6),a1
        bfextu  (a1){d1:32},d0
.put:   FBW     d0,FB_TDATA
        dbf     d5,.pl
        moveq   #32,d0
        add.l   d0,d1
        dbf     d2,.grp
        move.l  -28(a6),d0
        add.l   d0,-8(a6)
        adda.l  d4,a4
        dbf     d6,.row
        move.l  (sp)+,d0
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        FBW     d0,FB_DST
        move.l  -24(a6),d0
        swap    d0
        move.w  -18(a6),d0
        FBW     d0,FB_SIZE
        move.l  #M_P2C,d0
        FBW     d0,FB_CTRL
        HWRUN
        tst.l   d3
        bne     .batch
        COUNT   BltCnt+4*25
        unlk    a6
        movem.l (sp)+,d0-d7/a0-a6
        rts
.soft:  unlk    a6
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a6
        move.l  PSSO_BoardInfo_BlitPlanar2ChunkyDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
DrawLine:
;------------------------------------------------------------------------------
;  a0 BoardInfo, a1 RenderInfo, a2 struct Line, d0.b mask, d7 RGBFormat.
;  Solid lines (LinePtrn all ones; all zeros: JAM2's BgPen, JAM1 nothing),
;  JAM1 and JAM2, with or without INVERSVID.  The engine steps as the P96
;  driver docs say (the Amiga blitter's line mode): draw, a major step, and
;  a minor one too when the work variable is not negative; +2|sDelta| a
;  step, -2|lDelta| a minor step; Length + 1 pixels.  The direction is the
;  sign of dX and dY, as in Picasso96's own routine: rtg.library passes
;  sDelta and lDelta as magnitudes, not signed as the docs say.  COMPLEMENT and
;  patterns: Picasso96's routine.
        movem.l d0-d7/a0-a6,-(sp)
        link    a6,#-16
        COUNT   BltCnt+4*26
        move.b  d0,d4                   ; the mask, for HwMode's rule
        moveq   #CTL_NOLINE,d6
        bsr     HwGate
        bne     .soft
        moveq   #0,d5
        move.b  LN_DrawMode(a2),d5
        btst    #1,d5                   ; COMPLEMENT
        bne     .soft
        andi.l  #5,d5                   ; JAM1/JAM2, INVERSVID (bit 7 FRST_DOT: COMPLEMENT only)
        bsr     HwMode
        bne     .soft
        move.l  d6,-16(a6)              ; bytes a pixel
        move.l  d5,d0
        andi.l  #$600,d0
        ori.l   #M_LINE,d0
        move.l  d0,-12(a6)              ; CTRL
        move.w  LN_LinePtrn(a2),d1
        btst    #7,d5                   ; INVERSVID
        beq.s   .ni
        not.w   d1
.ni:    move.l  LN_FgPen(a2),d0
        cmpi.w  #-1,d1
        beq.s   .pen
        tst.w   d1
        bne     .soft                   ; a pattern
        btst    #3,d5                   ; JAM1: nothing to draw
        bne     .none
        move.l  LN_BgPen(a2),d0         ; JAM2: all background
.pen:   bsr     HwPen
        move.l  d0,-4(a6)
        moveq   #0,d0
        move.w  LN_Length(a2),d0        ; L
        cmpi.l  #32767,d0
        bhi     .soft
        move.l  d0,d1
        addq.l  #1,d1
        cmp.l   MinLine(pc),d1
        blo     .soft
        move.w  LN_lDelta(a2),d2
        ext.l   d2
        bpl.s   .l1
        neg.l   d2
.l1:    add.l   d2,d2                   ; 2|l|
        move.w  LN_sDelta(a2),d3
        ext.l   d3
        bpl.s   .s1
        neg.l   d3
.s1:    add.l   d3,d3                   ; 2|s|
        move.l  d3,d1
        swap    d1
        move.w  d2,d1
        move.l  d1,-8(a6)               ; LINC
        ; the work variable this stepping has at the segment's start, from
        ; the line's origin: k major and m minor steps, 2|s|(k+1) - |l| -
        ; 2|l|m.  Picasso96 with another convention: its routine (counted)
        move.w  LN_X(a2),d1
        sub.w   LN_Xorigin(a2),d1
        bpl.s   .k1
        neg.w   d1
.k1:    move.w  LN_Y(a2),d5
        sub.w   LN_Yorigin(a2),d5
        bpl.s   .k2
        neg.w   d5
.k2:    tst.w   LN_Horizontal(a2)
        bne.s   .k3
        exg     d1,d5
.k3:    andi.l  #$ffff,d1
        andi.l  #$ffff,d5
        addq.l  #1,d1
        mulu.l  d3,d1
        mulu.l  d2,d5
        sub.l   d5,d1
        move.l  d2,d5
        lsr.l   #1,d5
        sub.l   d5,d1
        cmp.w   LN_twoSDminusLD(a2),d1
        bne     .conv
        ; minor steps m = (e0 + 2|s|(L-1)) / 2|l| + 1, none if L = 0 or that
        ; is negative, at most L: exact for this stepping (the box below)
        moveq   #0,d7
        tst.l   d0
        beq.s   .m
        tst.l   d2
        beq.s   .m
        move.l  d0,d1
        subq.l  #1,d1
        mulu.l  d3,d1
        move.w  LN_twoSDminusLD(a2),d5
        ext.l   d5
        add.l   d5,d1
        bmi.s   .m
        divu.l  d2,d1
        addq.l  #1,d1
        move.l  d1,d7
        cmp.l   d0,d7
        bls.s   .m
        move.l  d0,d7
.m:     move.w  LN_dX(a2),d1            ; the directions: major, minor
        move.w  LN_dY(a2),d2
        tst.w   LN_Horizontal(a2)
        bne.s   .mh
        exg     d1,d2
.mh:    tst.w   d1
        bpl.s   .a
        neg.l   d0
.a:     tst.w   d2
        bpl.s   .b
        neg.l   d7
.b:     moveq   #0,d1
        move.w  LN_X(a2),d1
        moveq   #0,d2
        move.w  LN_Y(a2),d2
        move.l  d1,d3                   ; the end
        move.l  d2,d5
        tst.w   LN_Horizontal(a2)
        beq.s   .v
        add.l   d0,d3
        add.l   d7,d5
        bra.s   .e
.v:     add.l   d7,d3
        add.l   d0,d5
.e:     cmp.l   d1,d3
        bge.s   .x1
        exg     d1,d3
.x1:    cmp.l   d2,d5
        bge.s   .y1
        exg     d2,d5
.y1:    tst.l   d1
        bmi     .soft
        tst.l   d2
        bmi     .soft
        sub.l   d1,d3
        addq.l  #1,d3                   ; pixels wide
        sub.l   d2,d5
        addq.l  #1,d5                   ; rows
        moveq   #0,d4
        move.w  4(a1),d4                ; stride
        move.l  -16(a6),d6
        mulu.l  d6,d1
        mulu.l  d4,d2
        add.l   d2,d1
        add.l   (a1),d1
        move.l  d1,d0                   ; the box's first byte
        move.l  d3,d2
        mulu.l  d6,d2                   ; bytes a row
        move.l  d5,d3
        bsr     HwFit
        bne     .soft
        bsr     HwStart
        moveq   #0,d0                   ; the first pixel
        move.w  LN_Y(a2),d0
        mulu.l  d4,d0
        moveq   #0,d1
        move.w  LN_X(a2),d1
        mulu.l  d6,d1
        add.l   d1,d0
        add.l   (a1),d0
        sub.l   PSSO_BoardInfo_MemoryBase(a0),d0
        FBW     d0,FB_DST
        move.l  -4(a6),d0
        FBW     d0,FB_PAT
        move.l  d6,d1                   ; x step
        tst.w   LN_dX(a2)
        bpl.s   .xs
        neg.l   d1
.xs:    move.l  d4,d2                   ; y step
        tst.w   LN_dY(a2)
        bpl.s   .ys
        neg.l   d2
.ys:    tst.w   LN_Horizontal(a2)
        bne.s   .ns
        exg     d1,d2
.ns:    FBW     d1,FB_LMAJ
        FBW     d2,FB_LMIN
        move.w  LN_twoSDminusLD(a2),d0
        swap    d0
        move.w  LN_Length(a2),d0
        addq.w  #1,d0
        FBW     d0,FB_LERR
        move.l  -8(a6),d0
        FBW     d0,FB_LINC
        move.l  -12(a6),d0
        FBW     d0,FB_CTRL
        HWRUN
.none:  COUNT   BltCnt+4*27
        unlk    a6
        movem.l (sp)+,d0-d7/a0-a6
        rts
.conv:  COUNT   BltCnt+4*29
.soft:  unlk    a6
        movea.l PSSO_BoardInfo_RegisterBase(a0),a1
        bsr     BltSync
        movem.l (sp)+,d0-d7/a0-a6
        move.l  PSSO_BoardInfo_DrawLineDefault(a0),-(sp)
        rts

;------------------------------------------------------------------------------
BltBpp:
;------------------------------------------------------------------------------
;  d7 RGBFormat -> d6.l bytes per pixel, 0 for the formats the engine skips
        moveq   #0,d6
        cmpi.l  #16,d7
        bhs.s   .x
        move.b  .tab(pc,d7.l),d6
.x:     rts
.tab:   dc.b    0,1,3,3,2,2,4,4,4,4,2,2,2,2,0,0

        cnop    0,4
        dcb.l   4,0                     ; 16 bytes either side: no cache line holds both
BltStats:                               ; RtgBench's view (CARD_BLTSTATS)
        dc.l    'RTGB'                  ; +0 magic
        dc.w    2                       ; +4 layout version (2: the tunables after the counters)
BltHooked:
        dc.w    0                       ; +6 1: the hooks are installed
BltCtl: dc.l    0                       ; +8 switch bits (CTL_*: bits 0-9)
        dc.l    32                      ; +12 counters that follow
BltCnt: ; +16: 0 FillRect calls, 1 FillRect engine, 2 InvertRect calls,
        ; 3 InvertRect engine, 4 BlitRect calls, 5 BlitRect engine,
        ; 6 BlitRectNoMaskComplete calls, 7 its engine, 8 WaitBlitter calls,
        ; 9 busy polls, 10 CPUSHA DC, 11 CPUSHL lines; software because of:
        ; 12 CTL_SOFT, 13 mask/minterm, 14 pixel format/alignment,
        ; 15 under MinFill/MinCopy, 16 over BLT_MAXCOPY/BLT_MAXW/BLT_MAXH,
        ; 17 outside the video memory; 18 BlitPattern calls, 19 BlitPattern
        ; with the engine; 20 blitter register writes (CTRL included),
        ; 21 status reads skipped (no blit running); 0.6: 22 BlitTemplate
        ; calls, 23 its engine, 24 BlitPlanar2Chunky calls, 25 its engine,
        ; 26 DrawLine calls, 27 its engine, 28 BlitPattern's engine pattern
        ; (also in 18), 29 DrawLine: work variable in another convention;
        ; 0.8: 30 deferred pushes done (batches: one Supervisor() or
        ; CacheClearE each), 31 engine blits put in a batch (31 / 30: blits
        ; a batch; CTL_PUSHFIRST: neither counts)
        dcb.l   32,0
        dc.l    5                       ; tunables that follow (longs, RtgBench may write them)
MinFill:
        dc.l    BLT_MINFILL             ; bytes: a smaller fill goes to Picasso96's routine
MinCopy:
        dc.l    BLT_MINCOPY             ; bytes: the same for a copy
PushMax:
        dc.l    PUSH_MAXLINES           ; lines: CPUSHL up to this many, else CPUSHA
MinHook:
        dc.l    HW_MINHOOK              ; pixels: smaller templates, patterns, planar to chunky by Picasso96
MinLine:
        dc.l    HW_MINLINE              ; pixels: shorter lines by Picasso96
; the driver's own (not RtgBench's): what the engine's registers hold, at
; their offsets from BLT_DST, then two flags
BltShadow:
        dcb.b   BLT_PAT+4-BLT_DST,0
SH_OK   EQU     BLT_PAT+4-BLT_DST       ; byte: the copy is valid (0 until the first blit)
SH_RUN  EQU     SH_OK+1                 ; byte: a blit was started since the engine was seen idle
        dc.b    0,0
BltFeat:
        dc.b    0,0                     ; byte: STATUS 7:0 at BlitterInit (FT_* the 0.6 hooks)
Pend:                                   ; 0.8: the deferred push (PendAdd, PendFlush)
        dc.w    0,0
        dc.l    0
        dcb.l   4*PEND_MAX,0
        dcb.l   4,0                     ; (the counters and the shadow are written on every
        endc                            ; call: keep code out of their lines)


;------------------------------------------------------------------------------
GetBytesPerPixel:
;------------------------------------------------------------------------------

        move.b  .BytesPerPixel(pc,d7.l),d7
        rts

.BytesPerPixel:

        dc.b    1       ; RGBFB_NONE
        dc.b    1       ; RGBFB_CLUT,
        dc.b    3       ; RGBFB_R8G8B8
        dc.b    3       ; RGBFB_B8G8R8
        dc.b    2       ; RGBFB_R5G6B5PC
        dc.b    2       ; RGBFB_R5G5B5PC
        dc.b    4       ; RGBFB_A8R8G8B8
        dc.b    4       ; RGBFB_A8B8G8R8
        dc.b    4       ; RGBFB_R8G8B8A8
        dc.b    4       ; RGBFB_B8G8R8A8
        dc.b    2       ; RGBFB_R5G6B5
        dc.b    2       ; RGBFB_R5G5B5
        dc.b    2       ; RGBFB_B5G6R5PC
        dc.b    2       ; RGBFB_B5G5R5PC
        dc.b    2       ; RGBFB_Y4U2V2
        dc.b    1       ; RGBFB_Y4U1V1


;==============================================================================
;------------------------------------------------------------------------------
CrtcToolTypes:
;------------------------------------------------------------------------------
;  a1:  char **ToolTypes (InitCard's; may be NULL)
;  CrtcMode when the core has the RTG raster (its status reads $C7xx; an
;  older core reads $8320 there) and the tool type NOCRTC is not set
;  (NOCRTC: the DUAL path, the fallback).  WAITVSYNC: WaitVerticalSync
;  waits for the raster's vertical blank.  All registers are kept.

        movem.l d0/a0,-(sp)
        move.w  $b80100+CRTC_STATUS,d0
        andi.w  #$ff00,d0
        cmpi.w  #$c700,d0
        bne.b   .done
        lea     NoCrtcTT(pc),a0
        bsr.b   FindToolType
        bne.b   .done
        lea     CrtcMode(pc),a0
        st      (a0)
        lea     WaitVSyncTT(pc),a0
        bsr.b   FindToolType
        beq.b   .done
        lea     WaitVSync(pc),a0
        st      (a0)
.done
        movem.l (sp)+,d0/a0
        rts

;------------------------------------------------------------------------------
FindToolType:
;------------------------------------------------------------------------------
;  a0:  the name, 0-terminated (a tool type starting with it matches)
;  a1:  char **ToolTypes (may be NULL)
;  d0:  -1 found, else 0 (and the Z flag)

        movem.l d1/a1-a3,-(sp)
        moveq   #0,d0
        move.l  a1,d1
        beq.b   .out
.next
        move.l  (a1)+,d1
        beq.b   .out
        movea.l d1,a2
        movea.l a0,a3
.cmp
        move.b  (a3)+,d1
        beq.b   .found
        cmp.b   (a2)+,d1
        beq.b   .cmp
        bra.b   .next
.found
        moveq   #-1,d0
.out
        movem.l (sp)+,d1/a1-a3
        tst.l   d0
        rts

NoCrtcTT:
        dc.b    'NOCRTC',0
WaitVSyncTT:
        dc.b    'WAITVSYNC',0
        even

;------------------------------------------------------------------------------
SetCrtc:
;------------------------------------------------------------------------------
;  a0:  struct BoardInfo, a1: struct ModeInfo (SetGC's; CardData_Control set)
;  The ModeInfo's timing on the core's raster, in clk_114 clocks: P96's
;  pixels times the clocks per pixel, (pixel clock divider + 1), half that
;  in CLUT (two pixels a fetch).  Line 0 / clock 0 start right after the
;  active area, as the DUAL path programs Agnus.  The frame is VerTotal - 1
;  lines like the DUAL path's (its VTOTAL is VerTotal - 2): the modes in
;  Picasso96Settings are tuned to 50 Hz on that (r9-crtc.md).

        movem.l d0-d4/a2,-(sp)
        movea.l PSSO_BoardInfo_RegisterBase(a0),a2
        move.w  CardData_Control(a0),d4
        move.w  d4,(4,a2)               ; pixel clock and CLUT now (DUAL: SetHardware per frame)
        move.w  d4,d3
        andi.w  #$f,d3
        addq.w  #1,d3                   ; clocks per fetch
        tst.w   d4
        bmi.b   .clut                   ; CLUT: 2 x clocks per pixel = clocks per fetch
        add.w   d3,d3                   ; HiColor: 2 x clocks per pixel
.clut
        move.w  PSSO_ModeInfo_HorTotal(a1),d0
        mulu.w  d3,d0
        lsr.l   #1,d0                   ; the line, clocks
        move.w  d0,d1
        subq.w  #1,d1
        move.w  d1,CRTC_HTOTAL(a2)
        move.w  PSSO_ModeInfo_Width(a1),d1
        mulu.w  d3,d1
        lsr.l   #1,d1
        move.w  d0,d2
        sub.w   d1,d2
        subq.w  #1,d2
        move.w  d2,CRTC_HACT(a2)
        move.w  PSSO_ModeInfo_HorSyncStart(a1),d1
        bpl.b   .hsp
        moveq   #0,d1                   ; negative (a front porch < 0): at the blank's start
.hsp
        mulu.w  d3,d1
        lsr.l   #1,d1
        move.w  d1,CRTC_HSSTRT(a2)
        move.w  PSSO_ModeInfo_HorSyncSize(a1),d2
        mulu.w  d3,d2
        lsr.l   #1,d2
        add.w   d1,d2
        cmp.w   d0,d2
        blo.b   .hse
        sub.w   d0,d2                   ; past the line's end: wraps into the next
.hse
        move.w  d2,CRTC_HSSTOP(a2)

        move.w  PSSO_ModeInfo_VerTotal(a1),d0
        subq.w  #2,d0
        move.w  d0,CRTC_VTOTAL(a2)
        sub.w   PSSO_ModeInfo_Height(a1),d0
        move.w  d0,CRTC_VACT(a2)
        move.w  PSSO_ModeInfo_VerSyncStart(a1),d1
        move.w  d1,CRTC_VSSTRT(a2)
        add.w   PSSO_ModeInfo_VerSyncSize(a1),d1
        move.w  d1,CRTC_VSSTOP(a2)
        movem.l (sp)+,d0-d4/a2
        rts

;==============================================================================

SetHardware:
        movem.l d0/a1,-(a7)
;        BUG     "Setting hardware registers"
        move.l  (PSSO_BoardInfo_RegisterBase,a0),a1

        move.w  (CardData_Control,a0),d0
        move.w  d0,(4,a1)
;        move.w  (CardData_Control2,a0),d0
;        move.w  d0,(6,a1)
        lea     $dff000,a1
        move.w  #0,(hcenter,a1)
        move.w  (CardData_HTotal,a0),(htotal,a1)
        move.w  #0,(hbstrt,a1)
        move.w  (CardData_HSStart,a0),(hsstrt,a1)
        move.w  (CardData_HSStop,a0),(hsstop,a1)
        move.w  (CardData_HBStop,a0),(hbstop,a1)

        move.w  (CardData_VTotal,a0),d0
        subq    #1,d0
        move.w  d0,(vtotal,a1)
        move.w  #0,(vbstrt,a1)
        move.w  (CardData_VSStart,a0),(vsstrt,a1)
        move.w  (CardData_VSStop,a0),(vsstop,a1)
        move.w  (CardData_VBStop,a0),(vbstop,a1)

        move.w  (CardData_Beamcon0,a0),(beamcon0,a1)

        movem.l (a7)+,d0/a1
        rts

ProgEnd:
        end
