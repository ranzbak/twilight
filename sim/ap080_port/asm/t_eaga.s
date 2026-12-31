; sim/ap080_port, leg eaga: the registers of the EAGA screen through the core and TG68K.vhd (eaga = 1).  The bench complains
; about every chipset cycle at an address that is not the chipset's, and compares palette, pointer and mode at the end.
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

; 1: written at $DFFxxx, read at $DFExxx in the next instruction; the chipset sees the writes too (11 cycles)
test:	lea	CUST,a4
	lea	-$1000(a4),a3
	moveq	#1,d0
	move.w	#$0A02,$1F4(a4)
	move.w	$1F4(a3),d1
	cmp.w	#$0A02,d1
	bne	bad
	move.l	#$10203040,$1EC(a4)
	move.l	$1EC(a3),d1
	cmp.l	#$10203040,d1
	bne	bad
	move.w	#$0B05,$1F4(a4)
	move.w	#$FFF0,$1E6(a4)
	move.b	$1F5(a3),d1
	cmp.b	#$05,d1
	bne	bad
	move.b	$1F4(a3),d1
	cmp.b	#$0B,d1
	bne	bad
	move.b	#$77,$1C1(a4)		; a byte goes to both halves
	move.l	#$11223344,$1C3(a4)	; odd: $11 to 1C2, $2233 to 1C4, $44 to 1C6
	move.l	$1C0(a3),d1
	cmp.l	#$77771111,d1
	bne	bad
	move.l	$1C4(a3),d1
	cmp.l	#$22334444,d1
	bne	bad
	move.w	$1F4(a4),d1		; the chipset's to answer, and no write of ours
	move.w	d1,$1F4(a3)		; the chipset's as well
	move.w	d1,$DF01F4
	move.w	$1F4(a3),d1
	cmp.w	#$0B05,d1
	bne	bad
; 2: the line
	moveq	#2,d0
	move.l	$204(a4),d1
	cmp.l	#$00012300,d1
	bne	bad
; 3: Akiko's sequencer: palette and pointer, its own registers between them
	moveq	#3,d0
	move.l	#$00005AFF,d1		; [number, R, G, B] is [i, i, ~i, $5A]
	moveq	#0,d2
.pal:	move.l	d2,d3
	lsl.w	#8,d3
	move.b	d2,d3
	swap	d3			; i, i
	move.b	d2,d3
	not.b	d3
	lsl.w	#8,d3
	move.b	#$5A,d3
	move.l	d3,$388(a4)
	addq.w	#1,d2
	cmp.w	#256,d2
	bne.s	.pal
	move.l	$B80110,d1
	cmp.l	#$83208320,d1
	bne	bad
	lea	$800(a4),a0
	move.l	#$01000101,d1
	moveq	#15,d2
.img:	move.l	d1,(a0)+
	add.l	#$00020002,d1
	dbf	d2,.img
	move.w	#$0111,$3A2(a4)
	move.l	#$02220333,$3A4(a4)
	move.l	$B80110,d1
	cmp.l	#$83208320,d1
	bne	bad
; 4: the new pointer's: words on its own strobe (the bench compares them), read as 0; a colour as ApolloLib writes it, a long at 4n + 2
	moveq	#4,d0
	move.l	#$01020304,$390(a4)
	move.l	#$01020304,$394(a4)
	move.l	#$01020304,$3A8(a4)
	move.l	#$00A1B2C3,$3AA(a4)
	move.l	#$05060708,-$2000(a4)
	move.l	#$05060708,-$1804(a4)
	move.l	$390(a4),d1
	bne	bad
	rts
