; wbank.s - C02, a part of memtest.s (vasm -DWBANK=1): stores that change between slow RAM (SDRAM bank 0) and another memory of the SDRAM (Zorro II: bank 1, or the
; last board, the SDRAM's Zorro III board: banks 2 and 3), with every distance from 0 to 63 turns of a short loop, while the chipset fetches a picture from chip RAM.
; Then every word must be there, and 64 KB of chip RAM must be as before.  Test $21 uncached, $22 write-through, $23 copyback, $24 and $25 see below.  How to run it: README.md.
WN	equ	1024
	move.w	#$7FFF,($9A,a4)
	lea	($40000).l,a0		; chip RAM: a pattern that the picture shows
	move.w	#16383,d1
	move.l	#$12345678,d0
.w0:	move.l	d0,(a0)+
	add.l	#$01030507,d0
	dbra	d1,.w0
	cpusha	dc
	move.l	#$2C81F4C1,($8E,a4)	; a picture of 4 high resolution planes, all from the pattern
	move.l	#$003C00D4,($92,a4)
	move.w	#$C200,($100,a4)
	clr.w	($102,a4)
	clr.w	($104,a4)
	move.w	#-80,($108,a4)
	move.w	#-80,($10A,a4)
	clr.w	($1FC,a4)
	lea	($60000).l,a0		; the Copper's list, for the plane pointers
	move.l	a0,($80,a4)
	move.l	#$00E00004,(a0)+
	move.l	#$00E20000,(a0)+
	move.l	#$00E40004,(a0)+
	move.l	#$00E62000,(a0)+
	move.l	#$00E80004,(a0)+
	move.l	#$00EA4000,(a0)+
	move.l	#$00EC0004,(a0)+
	move.l	#$00EE6000,(a0)+
	moveq	#-2,d0
	move.l	d0,(a0)+
	cpusha	dc
	move.w	#$8380,($96,a4)
	moveq	#0,d6
.wm:	lea	.wmode(pc),a0		; the modes of setmode: 3, 1, 2
	moveq	#0,d0
	move.b	(a0,d6.w),d0
	bsr	setmode
	move.w	d6,d0
	add.w	#$21,d0
	move.w	d0,(COL).l
	move.l	(NREG).w,d0		; the last memory
	lsl.l	#4,d0
	lea	(RTAB-16).w,a2
	add.l	d0,a2
	move.l	(a2),a2
	add.l	#$2000,a2		; (bank 2)
	lea	($C02000).l,a3
	move.l	#$5A000000,d4
	move.w	#WN-1,d5
	move.l	a2,a0
	move.l	a3,a1
.ws:	move.l	d4,(a0)
	lea	(64,a0),a0		; every store in another line, as in a program that touches one field of many things
	move.w	d5,d1
	and.w	#63,d1
.wd:	dbra	d1,.wd
	move.l	d4,(a1)
	lea	(64,a1),a1
	move.w	d5,d1
	lsr.w	#4,d1
	and.w	#63,d1
.we:	dbra	d1,.we
	addq.l	#1,d4
	dbra	d5,.ws
	cpusha	dc
	move.l	#$5A000000,d0
	move.w	#WN-1,d5
.wc:	move.l	(a2),d1
	move.l	a2,a0
	cmp.l	d0,d1
	bne	bad
	move.l	(a3),d1
	move.l	a3,a0
	cmp.l	d0,d1
	bne	bad
	lea	(64,a2),a2
	lea	(64,a3),a3
	addq.l	#1,d0
	dbra	d5,.wc
	bsr	.wchip
	addq.w	#1,d6
	cmp.w	#3,d6
	bne	.wm
; Tests $24 (uncached) and $25 (copyback: the lines go out in the CPUSH): a clear of the CPU's caches between the store to the board and the one to slow RAM.  The
; clear empties the tables of cpu_cache_new too, and a request that waits for the end of that comes in any phase.
	sub.l	#WN*64,a2
	moveq	#3,d6
.xm:	moveq	#3,d0
	cmp.w	#3,d6
	beq.s	.xu
	moveq	#2,d0
.xu:	bsr	setmode
	move.w	d6,d0
	add.w	#$21,d0
	move.w	d0,(COL).l
	move.l	a2,a0
	lea	($C02000).l,a3
	move.l	a3,a1
	move.l	#$6B004000,d4
	move.w	#WN-1,d5
.xv:	move.l	(4,a4),d0		; from the top of the picture on: the chipset reads chip RAM meanwhile
	and.l	#$1FF00,d0
	cmp.l	#$3000,d0
	bne	.xv
.xs:	move.l	d4,(a0)
	moveq	#31,d1			; A is in the SDRAM long before
.xd:	dbra	d1,.xd
	move.l	d4,d1
	and.w	#31,d1
	btst	#5,d4
	beq.s	.xe
	addq.l	#1,d7
	swap	d7
.xe:	dbra	d1,.xe			; another phase
	cmp.w	#3,d6
	bne.s	.xc
	cinvl	ic,(a1)			; (a line: the program stays in the instruction cache, and the store waits for the clear)
	move.l	d4,(a1)
	bra.s	.xn
.xc:	move.l	d4,(a1)
	cpusha	dc
.xn:	lea	(64,a0),a0
	lea	(64,a1),a1
	addq.l	#1,d4
	dbra	d5,.xs
	cpusha	dc
	move.l	#$6B004000,d0
	move.w	#WN-1,d5
.xk:	move.l	(a2),d1
	move.l	a2,a0
	cmp.l	d0,d1
	bne	bad
	move.l	(a3),d1
	move.l	a3,a0
	cmp.l	d0,d1
	bne	bad
	lea	(64,a2),a2
	lea	(64,a3),a3
	addq.l	#1,d0
	dbra	d5,.xk
	bsr	.wchip
	sub.l	#WN*64,a2
	addq.w	#1,d6
	cmp.w	#5,d6
	bne	.xm
	move.w	#$0380,($96,a4)
	bra	pass
.wchip:				; the picture in chip RAM, as it was written
	lea	($40000).l,a0
	move.w	#16383,d5
	move.l	#$12345678,d0
.wp:	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	addq.l	#4,a0
	add.l	#$01030507,d0
	dbra	d5,.wp
	rts
.wmode:	dc.b	3,1,2,0
