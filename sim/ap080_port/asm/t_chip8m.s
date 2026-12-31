; sim/ap080_port: 8 MB of chip RAM (TG68K.vhd's chip8m): $200000-$7FFFFF on the chipset bus, with the caches off and
; on.  Longs at the ends of the four 2 MB blocks, all written before any is read; then sizes and misaligned accesses
; over a block's end.  Only instruction forms of the core's t_skel.s.
FAILREG	equ	$F100
DONEREG	equ	$F102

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
	move.w	#$600D,DONEREG
stop:	bra.s	stop
unexp:	moveq	#99,d0
bad:	move.w	d0,FAILREG
fail:	move.w	#$BAD0,DONEREG
	bra.s	fail

tab:	dc.l	$1FFFC0,$200000,$2F0000,$3FFFC0,$400000,$5FFFC0,$600000,$7FFFC0
tabe:

; 1: eight windows of 16 long words
test:	lea	tab,a2
	move.l	#$A0000001,d3
	moveq	#7,d6
.w:	move.l	(a2)+,a0
	moveq	#15,d1
.x:	move.l	d3,(a0)+
	add.l	#$01020304,d3
	dbf	d1,.x
	dbf	d6,.w
	lea	tab,a2
	move.l	#$A0000001,d3
	moveq	#1,d0
	moveq	#7,d6
.r:	move.l	(a2)+,a0
	moveq	#15,d1
.y:	cmp.l	(a0)+,d3
	bne	bad
	add.l	#$01020304,d3
	dbf	d1,.y
	dbf	d6,.r
; 2: over the end of a block
	lea	$3FFFF8,a0
	move.l	#$11223344,(a0)
	move.l	#$55667788,4(a0)
	move.l	#$99AABBCC,8(a0)
	moveq	#2,d0
	move.l	6(a0),d2
	cmp.l	#$778899AA,d2
	bne	bad
	moveq	#3,d0
	move.l	#$DEADBEEF,5(a0)
	move.l	4(a0),d2
	cmp.l	#$55DEADBE,d2
	bne	bad
	moveq	#4,d0
	move.l	8(a0),d2
	cmp.l	#$EFAABBCC,d2
	bne	bad
	moveq	#5,d0
	move.b	#$5A,3(a0)
	move.w	#$C33C,(a0)
	move.l	(a0),d2
	cmp.l	#$C33C335A,d2
	bne	bad
	rts
