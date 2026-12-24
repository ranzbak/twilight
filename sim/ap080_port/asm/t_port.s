; sim/ap080_port: a DDR3 board's window ($50000000) through TG68K.vhd's line port and unit port, with the caches off
; and on: bytes, words, long words, misaligned ones, a line entered at each of its long words, and code.
; Only instruction forms of the core's t_skel.s.
FAILREG	equ	$F100
DONEREG	equ	$F102
DDR	equ	$50000000

	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	unexp
	endr

	org	$400
start:	moveq	#1,d5
again:	bsr	test
	move.l	#$80008000,d0
	movec	d0,cacr
	dbf	d5,again
	bsr	test
	move.w	#$600D,DONEREG
stop:	bra.s	stop
unexp:	moveq	#99,d0
bad:	move.w	d0,FAILREG
fail:	move.w	#$BAD0,DONEREG
	bra.s	fail

; 1: a line of long words written, read back entered at long word 0, 1, 2, 3, 0, ...
; (first the code of 3, so that it has long left the store queue: addq.l #1,d2; dbf d1,*-2; rts)
test:	lea	DDR+$20000,a1
	move.l	#$528251C9,(a1)
	move.l	#$FFFC4E75,4(a1)
	lea	DDR,a0
	move.l	#$A0000001,d3
	move.w	#255,d1
.w:	move.l	d3,(a0)+
	add.l	#$01020304,d3
	dbf	d1,.w
	lea	DDR+$8000,a1		; the same in the lines the cache does not hold
	lea	DDR,a0
	move.w	#255,d1
.c:	move.l	(a0)+,(a1)+
	dbf	d1,.c
	lea	DDR+$8000,a0
	move.l	#$A0000001,d3
	moveq	#0,d4
	moveq	#63,d1
.l:	moveq	#3,d6
.k:	move.l	d4,d7
	and.l	#3,d7
	move.l	d7,d2
	mulu	#$0304,d2		; long word d7 of the line: d3 + d7 * $01020304
	add.l	d3,d2
	move.l	d7,d0
	mulu	#$0102,d0
	swap	d0
	add.l	d0,d2
	lsl.l	#2,d7
	moveq	#1,d0
	cmp.l	(a0,d7.l),d2
	bne	bad
	addq.l	#1,d4
	dbf	d6,.k
	addq.l	#1,d4
	lea	16(a0),a0
	add.l	#$04080C10,d3
	dbf	d1,.l
; 2: sizes and misaligned accesses, across a line too
	lea	DDR+$10000,a0
	move.l	#$01234567,(a0)
	move.l	#$89ABCDEF,4(a0)
	move.b	#$5A,1(a0)
	move.w	#$C33C,5(a0)
	moveq	#2,d0
	cmp.l	#$015A4567,(a0)
	bne	bad
	cmp.l	#$89C33CEF,4(a0)
	bne	bad
	move.l	3(a0),d2
	cmp.l	#$6789C33C,d2
	bne	bad
	move.l	#$13579BDF,14(a0)
	move.l	14(a0),d2
	cmp.l	#$13579BDF,d2
	bne	bad
	move.w	16(a0),d2
	cmp.w	#$9BDF,d2
	bne	bad
; 3: the code written above
	lea	DDR+$20000,a1
	moveq	#0,d2
	move.w	#99,d1
	jsr	(a1)
	moveq	#3,d0
	cmp.l	#100,d2
	bne	bad
	rts
