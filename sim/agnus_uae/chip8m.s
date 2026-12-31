; chip8m.s - for chip8m.sh: every DMA engine but the disk's in 8 MB of chip RAM and over the 2 MB borders $200000, $400000, $600000 and $800000 (= 0).
; First a list of blits, then a picture with a second Copper list, five bitplanes, sprites, four sounds and one blit in each frame.
; LOW=1: the same inside the lowest 2 MB, over borders that are none.  Run by loader.s, in supervisor mode.
	ifnd	LOW
LOW	equ	0
	endif
	ifnd	FM
FM	equ	0			; FMODE
	endif
	if	LOW
X1	equ	$100000
X2	equ	$140000
X3	equ	$180000
END	equ	$200000
	else
X1	equ	$200000
X2	equ	$400000
X3	equ	$600000
END	equ	$800000
	endif
L0	equ	$50000			; in the lowest 2 MB either way
AREA	equ	$3000
COP2	equ	END-$400
SPR1	equ	END-$200
NULL	equ	END-$100
	org	$70000
	lea	$DFF000,a4
	lea	areas(pc),a2
	move.l	#$13579BDF,d0
.area	move.l	(a2)+,a0
	move.l	a0,d2
	beq.s	.blits
	move.l	(a2)+,d1
.fill	move.l	d0,(a0)+		; no two words alike for long, none left over from an earlier program
	rol.l	#5,d0
	add.l	#$9E3779B1,d0
	subq.l	#4,d1
	bgt.s	.fill
	bra.s	.area
.blits	lea	blits(pc),a2
.blit	move.w	(a2)+,d0
	beq.w	.shown
	move.w	d0,$40(a4)
	move.w	(a2)+,$42(a4)
	move.l	(a2)+,$44(a4)
	move.l	(a2)+,$50(a4)		; A
	move.l	(a2)+,$4C(a4)		; B
	move.l	(a2)+,$48(a4)		; C
	move.l	(a2)+,$54(a4)		; D
	move.w	(a2)+,$64(a4)
	move.w	(a2)+,$62(a4)
	move.w	(a2)+,$60(a4)
	move.w	(a2)+,$66(a4)
	move.w	(a2)+,$72(a4)		; BLTBDAT, BLTADAT
	move.w	(a2)+,$74(a4)
	move.w	(a2)+,$58(a4)
	bsr.w	waitb
	bra.w	.blit
.shown	lea	spr0(pc),a0
	lea	X3-16,a1
	bsr.w	spr
	lea	spr1(pc),a0
	lea	SPR1,a1
	bsr.w	spr
	clr.l	NULL
	clr.l	NULL+4
	clr.l	NULL+8
	clr.l	NULL+12
	lea	list1(pc),a0
	lea	X1-32,a1
	move.w	#(list1e-list1)/4-1,d0
	bsr.w	copy
	lea	list2(pc),a0
	lea	COP2,a1
	move.w	#(list2e-list2)/4-1,d0
	bsr.w	copy
	lea	$A0(a4),a0		; the sounds
	lea	sounds(pc),a1
	moveq	#4-1,d0
.snd	move.l	(a1)+,(a0)
	move.w	#16,4(a0)
	move.w	#400,6(a0)
	clr.w	8(a0)
	lea	16(a0),a0
	dbf	d0,.snd
	move.w	#2,$2E(a4)		; the Copper may write to the blitter
	move.l	#$09F00000,$40(a4)
	move.l	#-1,$44(a4)
	clr.l	$64(a4)
	move.l	#X1-32,$80(a4)
	rts

waitb	tst.b	$02(a4)
.w	btst	#6,$02(a4)
	bne.s	.w
	rts
copy	move.l	(a0)+,(a1)+
	dbf	d0,copy
	rts
spr	move.l	(a0)+,(a1)+		; 20 lines
	moveq	#20-1,d0
	move.l	#$8001F00F,d1
.s	move.l	d1,(a1)+
	rol.l	#3,d1
	dbf	d0,.s
	clr.l	(a1)+
	rts
spr0:	dc.w	$3C48,$5000
spr1:	dc.w	$4668,$5A00
sounds:	dc.l	X1-16,X2-16,X3-16,END-16
areas:	dc.l	$400,$2000,L0,$2000,X1-AREA,2*AREA,X2-AREA,2*AREA,X3-AREA,2*AREA,END-AREA,AREA,0

; con0, con1, masks, A, B, C, D, modulos A, B, C, D, BDAT, ADAT, size
blits:	dc.w	$09F0,0,-1,-1				; copy over two borders
	dc.l	X1-$40,0,0,X2-$20
	dc.w	0,0,0,0,0,0,(8<<6)|16
	dc.w	$09F0,0,-1,-1				; from the lowest 2 MB
	dc.l	L0,0,0,X3-$80
	dc.w	4,0,0,8,0,0,(16<<6)|10
	dc.w	$09F0,0,-1,-1				; and back
	dc.l	X3-$80,0,0,L0+$800
	dc.w	8,0,0,4,0,0,(16<<6)|10
	dc.w	$49F0,2,$0FFF,-1			; descending, shifted
	dc.l	X1+$3E,0,0,X3+$5E
	dc.w	2,0,0,-4,0,0,(10<<6)|7
	dc.w	$4FCA,$4000,-1,$F000			; a window with a mask, all four channels in different blocks
	dc.l	X1-$100,X2-$80,X3-$180,X3-$180
	dc.w	2,-20,28,28,0,0,(20<<6)|6
	dc.w	$4FCA,$4002,-1,$F000			; the same descending
	dc.l	X1+$100,X2+$80,X1+$380,X1+$380
	dc.w	2,-20,28,28,0,0,(40<<6)|6
	dc.w	$0DFC,0,-1,-1				; negative modulos larger than a line: backwards over the border
	dc.l	X2+$100,L0+$1000,0,X1+$180
	dc.w	-96,-32,0,-64,0,0,(16<<6)|8
	dc.w	$09F0,0,-1,-1				; the largest modulos
	dc.l	L0+$400,0,0,X2-$10000
	dc.w	0,0,0,$7FFE,0,0,(4<<6)|4
	dc.w	$09F0,0,-1,-1
	dc.l	L0+$400,0,0,X3+$10000
	dc.w	0,0,0,-$8000,0,0,(4<<6)|4
	dc.w	$09F0,$12,-1,-1				; exclusive fill
	dc.l	X2+$60,0,0,X2+$60
	dc.w	0,0,0,0,0,0,(12<<6)|10
	dc.w	$03AA,0,-1,-1				; C and D alone
	dc.l	0,0,X1-$20,X3-$20
	dc.w	0,0,6,-6,0,0,(6<<6)|9
	dc.w	$8BCA,$0001,-1,-1			; lines, 64 bytes a row: down over $200000
	dc.l	-10,0,X1-$400+8,X1-$400+8
	dc.w	-80,30,64,64,-1,$8000,(41<<6)|2
	dc.w	$8BCA,$0005,-1,-1			; up over $400000
	dc.l	10,0,X2+$200+8,X2+$200+8
	dc.w	-40,50,64,64,-1,$8000,(41<<6)|2
	dc.w	$3BCA,$0011,-1,-1			; and over $600000
	dc.l	-20,0,X3-$100+8,X3-$100+8
	dc.w	-60,40,64,64,-1,$8000,(41<<6)|2
	dc.w	$09F0,0,-1,-1				; over the end of the 8 MB, to 0-7
	dc.l	L0+$600,0,0,END-8
	dc.w	0,0,0,0,0,0,(1<<6)|8
	dc.w	$09F0,0,-1,-1				; and read from there
	dc.l	END-8,0,0,L0+$C00
	dc.w	0,0,0,0,0,0,(1<<6)|8
	dc.w	0

ptr	macro
	dc.w	\1,(\2)>>16,\1+2,(\2)&$FFFF
	endm
list1:	dc.w	$096,$000F,$1FC,FM,$100,$5200,$108,0,$10A,-80	; planes 1, 3, 5 go up in memory, 2 and 4 down
	ptr	$E0,X1-$1000
	ptr	$E4,X2+$1000
	ptr	$E8,X3-$800
	ptr	$EC,X1+$1400
	ptr	$F0,END-$1000
	ptr	$120,X3-16
	ptr	$124,SPR1
	ptr	$128,NULL
	ptr	$12C,NULL
	ptr	$130,NULL
	ptr	$134,NULL
	ptr	$138,NULL
	ptr	$13C,NULL
	ptr	$84,COP2
	dc.w	$1B01,$FFFE,$096,$800F
	dc.w	$6401,$FFFE,$08A,0
list1e:
list2:	ptr	$50,X3-$400
	ptr	$54,X2-$400
	dc.w	$058,(60<<6)|20
	dc.w	$F001,$FFFE,$180,$0123
	dc.l	$FFFFFFFE
list2e:
