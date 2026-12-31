; what a store, a line read and a line write to a DDR3 board cost, loop included.  A write to $F110 is a mark for the bench, which prints the clocks between two.
DDR	equ	$50000000
MARK	equ	$F110
	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	bad
	endr
	org	$400
start:	moveq	#0,d0
	movec	d0,cacr
	move.l	#$500FC020,d0		; the board: copyback
	movec	d0,dtt0
	moveq	#1,d7
twice:	lea	DDR,a0			; code warm on the second round
	move.l	#$80008000,d0
	movec	d0,cacr
; 1024 stores, the data cache off
	move.l	#$00008000,d0		; instructions cached, data not
	movec	d0,cacr
	bsr	mark
	move.w	#63,d1
.a:	rept	16
	move.l	d0,(a0)+
	endr
	dbf	d1,.a
	bsr	mark			; 1 -> 2: 1024 long words
	lea	DDR,a0
	move.w	#255,d1
.b:	move.l	d0,(a0)+
	addq.l	#1,d2
	addq.l	#1,d2
	mulu	d3,d3
	mulu	d3,d3
	mulu	d3,d3
	mulu	d3,d3
	dbf	d1,.b
	bsr	mark
	move.l	#$80008000,d0
	movec	d0,cacr
	lea	DDR+$40000,a0		; fills the cache with clean lines, 1024 lines
	bsr	mark
	move.w	#1023,d1
.c:	move.l	(a0),d2
	lea	64(a0),a0
	dbf	d1,.c
	bsr	mark			; 4 -> 5: 1024 lines read
	lea	DDR+$20000,a0		; writes all of 1024 lines: read, and dirty
	move.w	#1023,d1
.d:	rept	16
	move.l	d1,(a0)+
	endr
	dbf	d1,.d
	bsr	mark			; 5 -> 6
	lea	DDR,a0			; the same again elsewhere: each line now also throws out a dirty one
	move.w	#1023,d1
.e:	rept	16
	move.l	d1,(a0)+
	endr
	dbf	d1,.e
	bsr	mark			; 6 -> 7
	lea	DDR+$60000,a0		; one long word a line, each throws out a dirty line of four blocks
	move.w	#1023,d1
.f:	move.l	d1,(a0)
	lea	64(a0),a0
	dbf	d1,.f
	bsr	mark			; 7 -> 8
	lea	DDR+$20000,a0		; reads, each throws out a line with one dirty block; and what .d has written is there
	move.w	#1023,d1
.g:	move.l	60(a0),d2
	cmp.l	d1,d2
	bne	bad
	lea	64(a0),a0
	dbf	d1,.g
	bsr	mark			; 8 -> 9
	dbf	d7,twice
	move.w	#$600D,$F102
stop:	bra.s	stop
bad:	move.w	#$BAD0,$F102
	bra.s	bad
mark:	nop
	move.w	d1,MARK
	nop
	rts
