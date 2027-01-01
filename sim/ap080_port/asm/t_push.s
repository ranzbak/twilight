; long pushes: a cache full of changed lines of one dirty block, then of four, and CPUSHA; each line leaves behind the other.  The bench asks for the fence of ddr3_fastram meanwhile (+fence).
DDR	equ	$50000000
MARK	equ	$F110
	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	bad
	endr
	org	$400
start:	move.l	#$500FC020,d0		; the board: copyback
	movec	d0,dtt0
	move.l	#$80008000,d0
	movec	d0,cacr
	moveq	#1,d6
round:	lea	DDR,a0
	move.w	#1023,d1
.a:	move.l	d1,(a0)
	tst.w	d6
	bne.s	.b
	move.l	d1,16(a0)
	move.l	d1,32(a0)
	move.l	d1,48(a0)
.b:	lea	64(a0),a0
	dbf	d1,.a
	move.w	d0,MARK
	cpusha	dc
	move.w	d0,MARK			; 1 and 3: the push
	dbf	d6,round
	move.w	#$600D,$F102
	bra.s	*
bad:	move.w	#1,$F100
	move.w	#$BAD0,$F102
	bra.s	*
