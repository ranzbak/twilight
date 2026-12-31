; sim/ap080_port +resets +hard: lines of a DDR3 board read one after the other, for resets in the middle of one.  The first
; thing after a reset is a line again, whose data were written before it: old answers and lost requests show.
DDR	equ	$50020000
	org	0
	dc.l	$3400,start
	rept	254
	dc.l	bad
	endr
	org	$400
start:	move.l	#$80008000,d0
	movec	d0,cacr
	lea	DDR,a0
	tst.w	$F200			; written before?
	beq.s	.f
	bsr.s	chk
.f:	move.l	a0,a1
	move.l	#$A0000001,d3
	move.w	#255,d1
.w:	move.l	d3,(a1)+
	add.l	#$01020304,d3
	dbf	d1,.w
	cinva	dc
	bsr.s	chk
	move.w	#1,$F200
	move.w	#200,d5
.l:	cinva	dc
	bsr.s	chk
	dbf	d5,.l
	move.w	#$600D,$F102
	bra.s	*
chk:	move.l	a0,a1
	move.l	#$A0000001,d3
	move.w	#255,d1
.k:	cmp.l	(a1)+,d3
	bne.s	bad
	add.l	#$01020304,d3
	dbf	d1,.k
	rts
bad:	move.w	#1,$F100
	move.w	#$BAD0,$F102
	bra.s	*
