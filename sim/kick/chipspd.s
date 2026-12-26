; SPDX-License-Identifier: GPL-2.0-only
; chipspd.s - what reads of Turbo chip RAM cost, for sim/kick (run.sh ROM=chipspd +turbo=3): each "test nn" line of the log is
; the end of the test before it.  All move 64 KB, except 3 (16,384 bytes read).
;   1 long words in sequence    2 the same 2 KB 32 times    3 bytes of a 1 KB table in a scattered order    4 the same with 8 KB
;   5 copy chip to chip         6 writes                    7 end
	org	$F80000
	dc.l	$4000,start
	dc.l	1
	org	$F80100
start:	move.w	#$2700,sr
	lea	($DFF000).l,a4
	move.w	#$7FFF,($9A,a4)
	move.w	#$7FFF,($9C,a4)
	move.w	#$7FFF,($96,a4)
	move.b	#3,($BFE201).l		; the ROM overlay off
	move.b	#2,($BFE001).l
	cinva	bc
	moveq	#0,d0
	movec	d0,dtt0
	movec	d0,dtt1
	movec	d0,itt0
	movec	d0,itt1
	move.l	#$80008000,d0
	movec	d0,cacr
	lea	($20000).l,a0
	move.w	#16383,d1
.f:	move.l	a0,(a0)+
	dbra	d1,.f
test	macro
	nop
	move.w	#\1,($180,a4)
	nop
	endm
	test	1
	lea	($20000).l,a0
	move.w	#1023,d1
.a:	rept	16
	move.l	(a0)+,d0
	endr
	dbra	d1,.a
	test	2
	moveq	#31,d2
.b:	lea	($20000).l,a0
	moveq	#31,d1
.c:	rept	16
	move.l	(a0)+,d0
	endr
	dbra	d1,.c
	dbra	d2,.b
	test	3
	move.w	#$3FF,d3
	bsr	table
	test	4
	move.w	#$1FFF,d3
	bsr	table
	test	5
	lea	($20000).l,a0
	lea	($40000).l,a1
	move.w	#1023,d1
.d:	rept	16
	move.l	(a0)+,(a1)+
	endr
	dbra	d1,.d
	test	6
	lea	($40000).l,a1
	move.w	#1023,d1
.e:	rept	16
	move.l	d1,(a1)+
	endr
	dbra	d1,.e
	test	7
	move.w	#$0F0,($180,a4)
.end:	bra.s	.end

table:	lea	($20000).l,a0
	moveq	#0,d0
	move.w	#16383,d1
.t:	add.w	#$2A5D,d0		; odd: every entry comes
	move.w	d0,d2
	and.w	d3,d2
	move.b	(a0,d2.w),d4
	dbra	d1,.t
	rts
	dcb.b	$1000000-*,$FF
