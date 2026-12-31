; code in chip RAM above 2 MB (chip8m): loops, calls, code that crosses the 2 MB borders, code written over by the CPU, an exception from there.
FAILREG	equ	$F100
DONEREG	equ	$F102
	org	0
	dc.l	$3400
	dc.l	start
	rept	30
	dc.l	unexp
	endr
	dc.l	trap0
	rept	223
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
trap0:	add.l	#$100,d3
	rte
tab:	dc.l	$1FFFE0,$200000,$2FFFF2,$3FFFD6,$400010,$5FFFEC,$6A5A5E,$7FFE00
test:	lea	tab,a2
	moveq	#7,d6
.w:	move.l	(a2)+,a0
	move.l	a0,a3
	lea	code,a1
	moveq	#(codee-code)/2-1,d1
.c:	move.w	(a1)+,(a0)+
	dbf	d1,.c
	nop
	cinva	bc
	moveq	#0,d3
	moveq	#59,d4
	jsr	(a3)
	moveq	#1,d0
	cmp.l	#60*7+$100+$1000,d3
	bne	bad
; patch the immediate: moveq #7 -> #9, by the CPU, without a cache instruction but a jump
	move.w	#$7409,patch-code(a3)
	moveq	#0,d3
	moveq	#59,d4
	jsr	(a3)
	moveq	#2,d0
	cmp.l	#60*9+$100+$1000,d3
	bne	bad
	dbf	d6,.w
	rts
	cnop	0,4
code:	bra.s	cin
csub:	add.l	#$1000,d3
	rts
cin:
patch:	moveq	#7,d2
	add.l	d2,d3
	move.l	d3,-(sp)
	movem.l	d2-d3,-(sp)
	movem.l	(sp)+,d2-d3
	move.l	(sp)+,d3
	dbf	d4,cin
	trap	#0
	bsr.s	csub
	move.l	ck(pc),d2
	cmp.l	#$12345678,d2
	bne.s	cno
	rts
cno:	moveq	#-1,d3
	rts
ck:	dc.l	$12345678
codee:
