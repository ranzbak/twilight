; loops.s - very short samples and the CPU's own data: channel 0 loops over one word ($7F81), channel 1 over two, channel 2 has a sample of 8 words (length 0,
; that is 65536, in LEN0), and is switched off in line $80 of every frame; from line $A0 on the CPU gives it words ($1112, $1314, $1516, $1718) after each interrupt.
; Channel 3 starts a loop and gets the length 1 for the next round, as trackers do with samples that do not repeat.
	include	"own.i"
	lea	$A0(a4),a1
	lea	one(pc),a0
	move.l	a0,(a1)
	move.w	#1,4(a1)
	move.w	#300,6(a1)
	move.w	#64,8(a1)
	lea	two(pc),a0
	move.l	a0,$10(a1)
	move.w	#2,$14(a1)
	move.w	#300,$16(a1)
	move.w	#64,$18(a1)
	lea	eight(pc),a0
	move.l	a0,$20(a1)
	move.w	#LEN0,$24(a1)
	move.w	#300,$26(a1)
	move.w	#64,$28(a1)
	move.l	a0,$30(a1)
	move.w	#8,$34(a1)
	move.w	#300,$36(a1)
	move.w	#64,$38(a1)
	move.w	#$8203,$96(a4)
frame:	bsr.s	line0
	move.w	#$820C,$96(a4)
	moveq	#$40,d1
	bsr.s	line
	lea	one(pc),a0		; the repeat of channel 3: one empty word
	addq.l	#2,a0
	move.l	a0,$D0(a4)
	move.w	#1,$D4(a4)
	move.w	#$80,d1
	bsr.s	line
	move.w	#$000C,$96(a4)
	lea	eight(pc),a0
	move.l	a0,$D0(a4)
	move.w	#8,$D4(a4)
	move.w	#$A0,d1
	bsr.s	line
	lea	words(pc),a0
	moveq	#4-1,d2
.word	move.w	#$0200,$9C(a4)
	move.w	(a0)+,$CA(a4)
.wait	move.w	$1E(a4),d0
	btst	#9,d0
	beq.s	.wait
	dbf	d2,.word
	bra.s	frame
line0:	move.l	4(a4),d0
	and.l	#$1FF00,d0
	bne.s	line0
	rts
line:	move.l	4(a4),d0
	lsr.l	#8,d0
	and.w	#$1FF,d0
	cmp.w	d1,d0
	bne.s	line
	rts
words:	dc.w	$1112,$1314,$1516,$1718
one:	dc.w	$7F81,0
two:	dc.w	$2122,$2324
eight:	dc.w	$3132,$3334,$3536,$3738,$393A,$3B3C,$3D3E,$3F40
