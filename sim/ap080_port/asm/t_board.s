; sim/ap080_port, leg board: the memory map of the image (graphics card $40000000, DDR3 boards $48000000, $50000000,
; $54000000 and $56000000, SDRAM board $57000000) in the real decoder: a store to any other 16 MB from $01000000 to
; $FEFFFFFF changes none of them, and no two of them are the same memory.  Until 2027-01-01 the card also answered at
; $58, $60, $68, $70 and $78000000: a program that ran away upwards in Fast RAM painted the screen.
FAILREG	equ	$F100
DONEREG	equ	$F102
OFF	equ	$1000

	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	unexp
	endr

	org	$400
start:	moveq	#1,d5
again:	bsr	test
	move.l	#$80008000,d0		; the second time with the caches on
	movec	d0,cacr
	dbf	d5,again
	move.w	#$600D,DONEREG
stop:	bra.s	stop
unexp:	moveq	#99,d0
bad:	move.w	d0,FAILREG
fail:	move.w	#$BAD0,DONEREG
	bra.s	fail

; 1 to 14: this mark (in the order of the list) is gone; 20: read where nothing is, the card's mark came
test:	lea	marks(pc),a0
	move.l	#$C0DE0000,d1
.put:	move.l	(a0)+,d0
	beq.s	.puts
	move.l	d0,a1
	move.l	d1,OFF(a1)
	addq.l	#1,d1
	bra.s	.put
.puts:	cpusha	dc
	moveq	#1,d2			; the address's high byte
.all:	cmp.b	#$40,d2
	beq.s	.next
	cmp.b	#$48,d2
	blo.s	.store
	cmp.b	#$57,d2
	bls.s	.next
.store:	move.l	d2,d0
	ror.l	#8,d0
	move.l	d0,a1
	move.l	#$BAD0BAD0,OFF(a1)
	moveq	#20,d0
	move.l	OFF(a1),d3
	cmp.l	#$C0DE0000,d3
	beq	bad
.next:	addq.w	#1,d2
	cmp.w	#$FF,d2
	bne.s	.all
	cpusha	dc			; (also empties it)
	lea	marks(pc),a0
	move.l	#$C0DE0000,d1
	moveq	#0,d0
.get:	move.l	(a0)+,d3
	beq.s	.done
	addq.l	#1,d0
	move.l	d3,a1
	cmp.l	OFF(a1),d1
	bne	bad
	addq.l	#1,d1
	bra.s	.get
.done:	rts
marks:	dc.l	$40000000,$57000000,$40800000,$57800000,$48000000,$49000000,$4A000000,$4C000000,$4F800000
	dc.l	$50000000,$52000000,$54000000,$55000000,$56000000,0
