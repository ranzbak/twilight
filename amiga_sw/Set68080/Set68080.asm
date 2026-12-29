; Set68080 [OFF/S] [AMMX/S] -- set (OFF: clear) bit 10 of ExecBase->AttnFlags, by
; which programs find an Apollo 68080 and its AMMX instructions.  Only on the AP68080:
; it must run PACKUSWB, the youngest of the instructions in lib/AP68040-faster/doc/
; AMMX.md, and after the key of lib/AP68080/doc/ISA.md C11 its PCR register (MOVEC
; $808) must be readable and say 68080.  On another CPU both trap, caught here, and
; the flag stays as it is: one Startup-Sequence for a 68080 and an MMU core.
; AMMX: also on a 68040 core with AMMX (FAST_AMMX=1), which has no PCR.
; Not before 68040.library is there (SetPatch loads it): MMULib's 680x0.library takes a
; CPU whose PCR can be read for a 68060 and loads 68060.library, which clears exec's mark
; for an FPU; the next new task then ends in guru 8000000E, in the FRESTORE of the switch.
; A flag that is set already is a real 68080's, or an earlier run's: nothing is touched.
; Return code: 0 done, 5 not a 68080 or no 68040.library yet (below 10, or a script would end), 20 bad
; arguments or no dos.library 36.

_LVOSupervisor   equ	-30
_LVOForbid       equ	-132
_LVOPermit       equ	-138
_LVOFindName     equ	-276
_LVOFindTask     equ	-294
_LVOOpenLibrary  equ	-552
_LVOCloseLibrary equ	-414
_LVOReadArgs     equ	-798
_LVOFreeArgs     equ	-858
_LVOPutStr       equ	-948
AttnFlags	equ	296
LibList		equ	378
tc_TrapCode	equ	50
AFB_68080	equ	10
PCR_KEY		equ	$04400101	; what a real 68080's PCR reads after reset

	section	code,code
start:	moveq	#20,d7
	move.l	4.w,a6
	lea	dosname(pc),a1
	moveq	#36,d0
	jsr	_LVOOpenLibrary(a6)
	tst.l	d0
	beq	.x
	move.l	d0,a5
	exg	a5,a6
	lea	template(pc),a0
	move.l	a0,d1
	move.l	#off,d2
	moveq	#0,d3
	jsr	_LVOReadArgs(a6)
	exg	a5,a6			; a6 = exec, a5 = dos
	lea	badtxt(pc),a2
	move.l	d0,d6
	beq	.say
	moveq	#0,d7
	lea	offtxt(pc),a2
	tst.l	off
	beq.s	.on
	jsr	_LVOForbid(a6)
	and.w	#~(1<<AFB_68080),AttnFlags(a6)
	jsr	_LVOPermit(a6)
	bra	.say
.on:	lea	wastxt(pc),a2
	btst	#AFB_68080-8,AttnFlags(a6)
	bne	.say
	bsr	probe
	moveq	#5,d7
	lea	notxt(pc),a2
	tst.l	d0
	beq	.say
	jsr	_LVOForbid(a6)
	lea	LibList(a6),a0
	lea	libname(pc),a1
	jsr	_LVOFindName(a6)
	move.l	d0,d2
	jsr	_LVOPermit(a6)
	lea	earlytxt(pc),a2
	tst.l	d2
	beq	.say
	exg	a5,d5			; (Supervisor takes the routine in a5)
	lea	key(pc),a5
	jsr	_LVOSupervisor(a6)
	exg	a5,d5
	lea	mmutxt(pc),a2
	or.l	ammx,d0
	beq	.say
	moveq	#0,d7
	lea	ontxt(pc),a2
	jsr	_LVOForbid(a6)
	or.w	#1<<AFB_68080,AttnFlags(a6)
	jsr	_LVOPermit(a6)
.say:	exg	a5,a6
	move.l	a2,d1
	jsr	_LVOPutStr(a6)
	move.l	d6,d1
	beq.s	.nofree
	jsr	_LVOFreeArgs(a6)
.nofree:
	exg	a5,a6
	move.l	a5,a1
	jsr	_LVOCloseLibrary(a6)
.x:	move.l	d7,d0
	rts

; d0 = 1: PACKUSWB runs and gives the right bytes, 0: not
probe:	movem.l	d2-d7/a2-a4,-(sp)
	sub.l	a1,a1
	jsr	_LVOFindTask(a6)
	move.l	d0,a3
	move.l	tc_TrapCode(a3),a4
	lea	trap(pc),a0
	move.l	a0,tc_TrapCode(a3)
	lea	res,a2
	clr.l	(a2)
	dc.w	$FE3C,$0101,$0001,$0002,$0003,$4567	; load #,d1
	dc.w	$FE3C,$0001,$F800,$07E0,$00FE,$0012	; load #,d0
	dc.w	$FE02,$0106				; packuswb d0,d1,d2
	dc.w	$FE12,$2004				; store d2,(a2)
	nop
back:	move.l	a4,tc_TrapCode(a3)
	moveq	#0,d0
	cmp.l	#$00FFFE12,(a2)
	bne.s	.no
	cmp.l	#$010203FF,4(a2)
	bne.s	.no
	moveq	#1,d0
.no:	movem.l	(sp)+,d2-d7/a2-a4
	rts

; exec's trap handler comes here in supervisor mode with the vector number
; above the exception frame
trap:	addq.l	#4,sp
	move.l	#nommx,2(sp)
	rte
nommx:	lea	res,a2
	clr.l	(a2)
	bra.s	back

; d0 = 1: PCR is there now and says 68080, 0: not.
; Supervisor mode, where exec takes a trap for a crash: so vector 4 is ours for
; the two instructions, with interrupts off
key:	movem.l	d1-d2/a0-a2,-(sp)
	moveq	#0,d2
	or.w	#$0700,sr
	movec	vbr,a0
	move.l	$10(a0),d1
	lea	.back(pc),a1
	move.l	a1,$10(a0)
	move.l	sp,a2
	move.l	#PCR_KEY,d0
	dc.w	$4E7B,$0808		; movec d0,pcr
	dc.w	$4E7A,$0808		; movec pcr,d0
	swap	d0
	cmp.w	#PCR_KEY>>16,d0
	bne.s	.back
	moveq	#1,d2
.back:	move.l	a2,sp			; the frame of the trap, if there was one
	move.l	d1,$10(a0)
	move.l	d2,d0
	movem.l	(sp)+,d1-d2/a0-a2
	rte

dosname:	dc.b	"dos.library",0
libname:	dc.b	"68040.library",0
template:	dc.b	"OFF/S,AMMX/S",0
badtxt:		dc.b	"Set68080 [OFF] [AMMX]",10,0
ontxt:		dc.b	"68080 flag set",10,0
wastxt:		dc.b	"68080 flag was set already, nothing changed",10,0
offtxt:		dc.b	"68080 flag cleared",10,0
notxt:		dc.b	"Not a 68080: no AMMX. 68080 flag not set",10,0
earlytxt:	dc.b	"68040.library is not loaded: run Set68080 after SetPatch. 68080 flag not set",10,0
mmutxt:		dc.b	"Not a 68080 but a 68040 with AMMX. 68080 flag not set (Set68080 AMMX sets it)",10,0
		dc.b	"$VER: Set68080 1.3 (29.12.2026)",0

	section	data,bss
off:	ds.l	1			; ReadArgs' two results
ammx:	ds.l	1
res:	ds.l	2
