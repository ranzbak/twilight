; make test: Set68080 with a stand-in for exec and dos, on the reference model of lib/AP68080 (tb/tb_ap68080.sv's
; memory map: $F100 failure number, $F102 the verdict, $F2E8 bit 3 AMMX, bits 6:5 PCR_MODE).
; Run by run: return code, AttnFlags, vector 4 as it was, Forbid and Permit in pairs, and whether PCR can be read.
BASE	equ	$A000			; exec and dos in one
FLAGS	equ	BASE+296
VT	equ	$8000			; the vectors, VBR is not 0
TASK	equ	$B000
	org	0
	dc.l	$F000,boot
	org	$400
boot:	move.l	#$80008000,d0
	cinva	bc
	movec	d0,cacr
	lea	(VT).l,a0
	movec	a0,vbr
	move.w	#255,d0
.v:	move.l	#exctrap,(a0)+
	dbf	d0,.v
	move.l	#super,(VT+33*4).l	; TRAP #1
	move.l	#kreadpcr,(VT+34*4).l	; TRAP #2
	lea	(BASE).l,a0
	move.l	a0,(4).w
lvo	macro
	move.w	#$4EF9,\1(a0)
	move.l	#\2,\1+2(a0)
	endm
	lvo	_LVOSupervisor,lsuper
	lvo	_LVOForbid,forbid
	lvo	_LVOPermit,permit
	lvo	_LVOFindTask,ftask
	lvo	_LVOFindName,findname
	lvo	_LVOOpenLibrary,openlib
	lvo	_LVOCloseLibrary,done
	lvo	_LVOReadArgs,readargs
	lvo	_LVOFreeArgs,done
	lvo	_LVOPutStr,done
	move.l	#guru,(TASK+tc_TrapCode).l
	lea	($E000).l,a0
	move.l	a0,usp
	move.w	#0,sr
; d6 = AMMX, d5 = PCR can be read once the key is written, d4 = it can now
	move.b	($F2EB).l,d5
	moveq	#0,d6
	btst	#3,d5
	sne	d6
	and.w	#$60,d5
	cmp.w	#$40,d5
	seq	d4
	tst.w	d5
	sne	d5
	and.b	d6,d4
	and.b	d6,d5
; \1 1 OFF, 2 AMMX; AttnFlags before; return code and AttnFlags on a 68080; on a CPU with AMMX and no PCR; without AMMX; \9 = 1: the key is written
case	macro
	addq.w	#1,(num).l
	move.w	#\2,(FLAGS).l
	move.l	#\1&1,(argoff).l
	move.l	#\1&2,(argoff+4).l
	movem.l	d4-d6,-(sp)
	jsr	start
	movem.l	(sp)+,d4-d6
	move.w	#\3,d1
	move.w	#\4,d2
	tst.b	d5			; 68080: PCR can be read, or could be with the key
	bne.s	.a\@
	move.w	#\5,d1
	move.w	#\6,d2
	tst.b	d6
	bne.s	.a\@
	move.w	#\7,d1
	move.w	#\8,d2
.a\@:	ifne	\9
	move.b	d5,d4
	endc
	bsr	check
	endm
	case	0,$044F,0,$044F,0,$044F,0,$044F,0	; the flag is there: a real 68080
	case	1,$044F,0,$004F,0,$004F,0,$004F,0	; OFF
	clr.l	(lib).l				; before SetPatch: no 68040.library, so the key is not written
	case	0,$004F,5,$004F,5,$004F,5,$004F,0
	case	2,$004F,5,$004F,5,$004F,5,$004F,0
	move.l	#1,(lib).l
	case	0,$004F,0,$044F,5,$004F,5,$004F,1
	case	0,$044F,0,$044F,0,$044F,0,$044F,0
	case	1,$044F,0,$004F,0,$004F,0,$004F,0
	case	2,$004F,0,$044F,0,$044F,5,$004F,1	; AMMX: on a 68040 with AMMX too
	case	0,$004F,0,$044F,5,$004F,5,$004F,1
	move.w	#$600D,($F102).l
	bra	*

check:	cmp.w	d0,d1
	bne	guru
	cmp.w	(FLAGS).l,d2
	bne	guru
	cmp.l	#exctrap,(VT+4*4).l
	bne	guru
	tst.w	(nest).l
	bne	guru
	cmp.l	#guru,(TASK+tc_TrapCode).l
	bne	guru
	trap	#2			; d0.b: PCR can be read
	cmp.b	d0,d4
	bne	guru
	rts
guru:	move.w	(num).l,($F100).l
	move.w	#$BAD0,($F102).l
	bra	*

; as exec: a trap in supervisor mode is a crash, else the number goes onto the frame and tc_TrapCode gets it
exctrap:
	btst	#5,(sp)
	bne	guru
	subq.l	#4,sp
	move.l	d0,-(sp)
	moveq	#0,d0
	move.w	14(sp),d0
	and.w	#$FFF,d0
	lsr.w	#2,d0
	move.l	d0,4(sp)
	move.l	(sp)+,d0
	move.l	(TASK+tc_TrapCode).l,-(sp)
	rts
super:	jmp	(a5)
kreadpcr:
	move.l	#.no,(VT+4*4).l
	move.l	sp,a0
	dc.w	$4E7A,$1808		; movec pcr,d1
	moveq	#0,d0
	cmp.l	#PCR_KEY,d1
	seq	d0
	bra.s	.x
.no:	move.l	a0,sp
	moveq	#0,d0
.x:	move.l	#exctrap,(VT+4*4).l
	rte
lsuper:	trap	#1
done:	rts
forbid:	addq.w	#1,(nest).l
	rts
permit:	subq.w	#1,(nest).l
	rts
ftask:	move.l	#TASK,d0
	rts
findname:				; the library list and the right name, or nothing
	moveq	#0,d0
	cmp.l	#BASE+378,a0
	bne.s	.no
	cmp.l	#'6804',(a1)
	bne.s	.no
	move.l	(lib).l,d0
.no:	rts
openlib:
	move.l	a6,d0
	rts
readargs:
	move.l	d2,a0
	move.l	(argoff).l,(a0)
	move.l	(argoff+4).l,4(a0)
	move.l	#1,d0
	rts
argoff:	dc.l	0,0
lib:	dc.l	1
num:	dc.w	0
nest:	dc.w	0
	include	"test_set68080.i"
