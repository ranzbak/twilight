; g07.s - a ROM of our own for sim/kick (+own=1 +param=1): the six repairs of G07 on the whole machine, with the real Copper, Agnus and bus.
;  test 1  the Copper writes AUD0DAT and clears the request at once: the word plays, and a second interrupt comes at its end (P2)
;  test 2  a sample of 5 words by DMA, then a repeat of 2: kicktap.sv prints the words that are heard (P1)
;  test 3  a music player on the alarm of CIA B's clock: 3 interrupts of level 6 a frame (C1, C3)
; COLOR00 at the end: $0F0 all right, $F00 not; the tests that failed are bits in chip RAM $1000 and in COLOR01 (kicktap.sv prints it).
	org	$F80000
	dc.l	$4000,start
	dc.l	1
	org	$F80100
start:	move.w	#$2700,sr
	lea	($DFF000).l,a4
	move.w	#$7FFF,($9A,a4)
	move.w	#$7FFF,($9C,a4)
	move.w	#$7FFF,($96,a4)
	move.b	#3,($BFE201).l
	move.b	#2,($BFE001).l
	cinva	bc
	moveq	#0,d0
	movec	d0,vbr
	moveq	#0,d7			; what failed
	move.w	#$020,($1DC,a4)		; PAL
	move.w	#1,($180,a4)
	lea	(clist,pc),a0
	lea	($2000).l,a1
	moveq	#15,d0
.c:	move.l	(a0)+,(a1)+
	dbra	d0,.c
	move.w	#200,($A6,a4)
	move.w	#64,($A8,a4)
	move.l	#$2000,($80,a4)
	move.w	#$8280,($96,a4)
	move.w	d0,($88,a4)
	bsr	frame
	bsr	frame
	move.w	#$0080,($96,a4)		; the Copper off
	move.w	($1E,a4),d0
	btst	#7,d0
	bne.s	.ok1
	bset	#0,d7
.ok1:	move.w	#$0780,($9C,a4)
	bsr	frame
	move.w	#$0780,($9C,a4)
	bsr	frame			; the channel stops
	move.w	#2,($180,a4)
	lea	($3000).l,a0
	move.w	#$0101,d0
	moveq	#15,d1
.s:	move.w	d0,(a0)+
	add.w	#$0101,d0
	dbra	d1,.s
	move.l	#$3000,($A0,a4)
	move.w	#5,($A4,a4)
	move.w	#428,($A6,a4)
	move.w	#$8201,($96,a4)
	bsr	frame16
	move.l	#$3010,($A0,a4)
	move.w	#2,($A4,a4)
	bsr	frame
	move.w	#1,($96,a4)
	move.w	#3,($180,a4)
	lea	($BFD000).l,a6
	clr.w	($1010).l
	clr.l	($1014).l
	lea	(irq6,pc),a0
	move.l	a0,($78).l
	move.b	#0,($F00,a6)		; as Kickstart's server leaves the clock: running, not 0
	move.b	#$7F,($D00,a6)
	move.b	($D00,a6),d0
	bsr	frame16
	move.b	($D00,a6),d0
	move.w	#$2000,($9C,a4)
	move.b	#$80,($F00,a6)
	clr.b	($A00,a6)
	clr.b	($900,a6)
	clr.b	($800,a6)
	clr.b	($F00,a6)
	clr.b	($A00,a6)
	clr.b	($900,a6)
	clr.b	($800,a6)
	move.b	#$84,($D00,a6)
	move.w	#$E000,($9A,a4)
	move.w	#$2000,sr
	bsr	frame
	bsr	frame
	bsr	frame
	move.w	#$2700,sr
	move.w	#$7FFF,($9A,a4)
	move.l	($1014).l,d0
	move.w	d0,($184,a4)		; the number of interrupts: 9 or 10
	cmp.l	#8,d0
	bhs.s	.ok3
	bset	#2,d7
.ok3:	cmp.l	#11,d0
	bls.s	.ok4
	bset	#3,d7
.ok4:	move.w	d7,($1000).l
	move.w	d7,($182,a4)
	tst.w	d7
	bne.s	.bad
	move.w	#$0F0,($180,a4)
	bra.s	*
.bad:	move.w	#$F00,($180,a4)
	bra.s	*

irq6:	movem.l	d0-d1/a5,-(sp)
	lea	($BFD000).l,a5
	move.b	($D00,a5),d0
	move.w	#$2000,($DFF09C).l
	addq.l	#1,($1014).l
	and.b	#$7F,($F00,a5)
	clr.b	($A00,a5)
	clr.b	($900,a5)
	clr.b	($800,a5)
	or.b	#$80,($F00,a5)
	move.w	($1010).l,d1
	clr.b	($A00,a5)
	move.b	(mid,pc,d1.w),($900,a5)
	move.b	(low,pc,d1.w),($800,a5)
	addq.w	#1,d1
	cmp.w	#3,d1
	bne.s	.n
	moveq	#0,d1
.n:	move.w	d1,($1010).l
	movem.l	(sp)+,d0-d1/a5
	rte
mid:	dc.b	0,0,1
low:	dc.b	$10,$10,$19
	even

frame16:				; 16 lines
	move.w	#15,d6
.l:	move.b	(6,a4),d5
.m:	cmp.b	(6,a4),d5
	beq.s	.m
	dbra	d6,.l
	rts
frame:	move.w	#312,d6
.l:	move.b	(6,a4),d5
.m:	cmp.b	(6,a4),d5
	beq.s	.m
	dbra	d6,.l
	rts
clist:	dc.w	$4001,$FFFE,$009C,$0780,$00AA,$1122,$009C,$0080,$F001,$FFFE,$FFFF,$FFFE,$FFFF,$FFFE,$FFFF,$FFFE
	dcb.l	16,$FFFFFFFE
	org	$FFFFF0
	dcb.b	16,0
