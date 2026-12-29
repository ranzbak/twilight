; sim/ap080_port, leg maggie: the span unit's registers through the core and TG68K.vhd (maggie = 1).  The bench answers for
; the chipset ($DFF002 reads $A345, bit 14 clear) and complains about every chipset cycle at the unit's addresses.
FAILREG	equ	$F100
DONEREG	equ	$F102
CUST	equ	$DFF000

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

; 1: identity, in all sizes, and what the program writes there changes nothing
test:	lea	CUST,a4
	moveq	#1,d0
	move.w	#$1234,$3EA(a4)
	move.l	#$12345678,$3FC(a4)
	move.w	$3EA(a4),d1
	cmp.w	#12847,d1
	bne	bad
	move.w	$3FC(a4),d1
	cmp.w	#$0510,d1
	bne	bad
	move.l	$3E8(a4),d1
	cmp.l	#12847,d1
	bne	bad
	move.b	$3FC(a4),d1
	cmp.b	#$05,d1
	bne	bad
	move.b	$3EB(a4),d1
	cmp.b	#$2F,d1
	bne	bad
; 2: the registers, every size and alignment; the bench compares them at the end
	moveq	#2,d0
	lea	$250(a4),a0
	move.l	#$01020304,d1
	moveq	#2,d2
.a:	move.l	d1,(a0)+		; 250, 254, 258
	add.l	#$11111111,d1
	dbf	d2,.a
	move.l	#$00550008,$25C(a4)	; a job
	move.w	#$2222,$25E(a4)		; and the next at once
	move.w	#$3333,$260(a4)
	move.l	#$44445555,$262(a4)	; bit 1 = 1
	move.b	#$66,$266(a4)		; a byte goes to both halves
	move.l	#$77778888,$269(a4)	; odd: $77 to 268, $7788 to 26A, $88 to 26C
	movem.l	d1-d5,$270(a4)
	move.l	#$9999AAAA,$24E(a4)	; the core makes two words of it: $9999 is the chipset's, $AAAA to 250
	move.l	#$BBBBCCCC,$28E(a4)	; $CCCC is the chipset's
; 3: busy, in the next instruction, and in every way to read it
	moveq	#3,d0
	bsr	.wait
	move.w	#4,$25E(a4)
	btst	#6,$002(a4)
	beq	bad
	bsr	.wait
	move.w	#4,$25E(a4)
	move.l	$002(a4),d1
	and.l	#$FFFF0000,d1
	cmp.l	#$E3450000,d1
	bne	bad
	bsr	.wait
	move.l	#$00550004,$25C(a4)
	move.l	(a4),d1
	and.l	#$0000FFFF,d1
	cmp.l	#$0000E345,d1
	bne	bad
	bsr	.wait
	move.w	#4,$25E(a4)
	move.w	$002(a4),d1
	cmp.w	#$E345,d1
	bne	bad
	move.w	#4,$25E(a4)
	move.w	$264(a4),d1
	btst	#0,d1
	beq	bad
	moveq	#4,d0
	bsr	.wait
	move.w	$264(a4),d1
	btst	#0,d1
	bne	bad
	move.w	$002(a4),d1		; idle: the chipset's own word
	cmp.w	#$A345,d1
	bne	bad
	move.w	$264+2(a4),d1		; a write-only register reads 0
	bne	bad
; 4: what stays the chipset's: the blitter pointer, its mirrors above and below the unit's registers, and in the megabyte
	move.w	#$1111,$050(a4)
	move.l	#$22223333,$24C(a4)
	move.w	#$4444,$290(a4)
	move.w	#$5555,$450(a4)
	move.w	#$6666,$DF0250
; 5: what registers cost: 32 longs, for the bench's clock
	moveq	#7,d2
.b:	move.l	d1,$278(a4)
	move.l	d1,$278(a4)
	move.l	d1,$278(a4)
	move.l	d1,$278(a4)
	dbf	d2,.b
	rts
.wait:	btst	#6,$002(a4)
	bne.s	.wait
	rts
