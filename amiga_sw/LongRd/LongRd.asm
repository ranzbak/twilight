; LongRd -- doc/backlog.md, Roots2 "rootsozoomer": its raster wait reads
; VPOSR/VHPOSR as ONE longword (move.l vposr(a6),d0), and the effect breaks
; only on the pipelined core (stage_ab_origcore2, the original core on the
; same SoC, is clean).  A real 68040 turns that read into two word cycles,
; $DFF004 then $DFF006.  This checks what the core hands back:
;   1  100000 x move.l $DFF004, each followed by move.w $DFF004: the high
;      word must carry VPOSR's chip ID (bits 14-8); count the reads where it
;      does not, and the reads whose two halves are equal; print the first.
;   2  the demo's own waitline #$12C, 100 times: after each exit read the
;      line with two word reads; count the exits that are not on line $12C.
; Forbid() around both, interrupts stay on.  Self-contained, no NDK.

_LVOForbid       equ	-132
_LVOPermit       equ	-138
_LVOOpenLibrary  equ	-552
_LVOCloseLibrary equ	-414
_LVORawDoFmt     equ	-522
_LVOPutStr       equ	-948
custom		equ	$dff000
vposr		equ	$004
vhposr		equ	$006

waitline macro
.\@:	move.l	vposr(a5),d0
	lsr.l	#8,d0
	and.w	#$1ff,d0
	cmp.w	\1,d0
	bne.s	.\@
	endm

	section	code,code
start:	move.l	4.w,a6
	lea	dosname(pc),a1
	moveq	#36,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,dosbase
	beq	.x
	lea	custom,a5
	move.w	vposr(a5),d0
	lsr.w	#8,d0
	and.l	#$7f,d0
	move.l	d0,args			; chip ID as VPOSR shows it
	lea	fmt0(pc),a0
	bsr	say

	move.l	4.w,a6
	jsr	_LVOForbid(a6)
; 1: longword reads against a word read
	moveq	#0,d5			; high word without the chip ID
	moveq	#0,d6			; both halves equal
	moveq	#0,d4			; first bad longword
	move.l	#99999,d7
.l1:	move.l	vposr(a5),d0
	move.w	vposr(a5),d1
	move.l	d0,d2
	swap	d2			; d2.w = the longword's high word
	move.w	d2,d3
	eor.w	d1,d3
	and.w	#$7f00,d3		; chip ID bits must match
	beq.s	.c2
	addq.l	#1,d5
	tst.l	d4
	bne.s	.c2
	move.l	d0,d4
.c2:	cmp.w	d0,d2
	bne.s	.c3
	addq.l	#1,d6
.c3:	subq.l	#1,d7
	bpl.s	.l1
	movem.l	d4-d6,res1
; 2: the demo's waitline, 100 times
	moveq	#0,d5			; exits not on line $12C
	moveq	#0,d4			; first wrong line
	moveq	#99,d7
.l2:	waitline #$12c
	move.w	vposr(a5),d1		; V8 in bit 0
	move.w	vhposr(a5),d2		; V7-0 in the high byte
	and.w	#1,d1
	lsl.w	#8,d1
	lsr.w	#8,d2
	or.w	d2,d1			; the line, from two word reads
	cmp.w	#$12c,d1
	beq.s	.w2
	addq.l	#1,d5
	tst.l	d4
	bne.s	.w2
	moveq	#0,d4
	move.w	d1,d4
	or.l	#$10000,d4		; mark "set" (line 0 is possible)
.w2:	waitline #$12e			; leave $12C before the next round
	dbra	d7,.l2
	movem.l	d4-d5,res2
	move.l	4.w,a6
	jsr	_LVOPermit(a6)

	movem.l	res1(pc),d4-d6
	move.l	d5,args
	move.l	d6,args+4
	move.l	d4,args+8
	lea	fmt1(pc),a0
	bsr	say
	movem.l	res2(pc),d4-d5
	move.l	d5,args
	and.l	#$ffff,d4
	move.l	d4,args+4
	lea	fmt2(pc),a0
	bsr	say
	move.l	4.w,a6
	move.l	dosbase(pc),a1
	jsr	_LVOCloseLibrary(a6)
.x:	moveq	#0,d0
	rts

say:	movem.l	a2-a3/a6,-(sp)
	lea	args(pc),a1
	lea	.pc(pc),a2
	lea	buf(pc),a3
	move.l	4.w,a6
	jsr	_LVORawDoFmt(a6)
	move.l	dosbase(pc),a6
	lea	buf(pc),a0
	move.l	a0,d1
	jsr	_LVOPutStr(a6)
	movem.l	(sp)+,a2-a3/a6
	rts
.pc:	move.b	d0,(a3)+
	rts

dosbase:	dc.l	0
res1:		ds.l	3
res2:		ds.l	2
args:		ds.l	4
dosname:	dc.b	"dos.library",0
fmt0:	dc.b	"LongRd: VPOSR chip ID $%02lx",10,0
fmt1:	dc.b	"1 move.l $DFF004 x100000: %ld without chip ID, %ld halves equal, first bad $%08lx",10,0
fmt2:	dc.b	"2 waitline #$12C x100: %ld exits not on $12C, first at line $%03lx",10,0
	even
buf:	ds.b	160
