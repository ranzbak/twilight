; SPDX-License-Identifier: GPL-2.0-only
; memtest.s - a 512 KB ROM of our own for sim/kick (run.sh ROM=memtest): the whole path from the CPU to every memory, on the real
; wrapper, chipset and controllers.  It checks itself.  COLOR00 is its display and the bench's signal:
;   $0nn  test nn begins    $0F0 (green) PASS    $F00 (red) FAIL, with the record at $400: test, mode, expected, read, address
;   $A0n  the bench shall reset the machine soon, way n (kick.cpp, own_reset)
; Tests, for every memory that is there (chip, slow, and each board that autoconfig finds, configured as Kickstart does it):
;   01  walking addresses, all memories written before any is read
;   02  every way to write: byte, word, long, misaligned, MOVEM, MOVE16, 64 bits; read back in three ways, then from memory itself
;   03  copies from every memory to every memory
;   04  more dirty lines than the ways of a set, across the memories; then 72 KB through the 64 KB data cache
;   05  the blitter writes chip RAM while the CPU copies
;   06  code: changed by the CPU in every memory, and by the blitter in chip RAM while it is cached and while it runs
; in four modes: 0 caches off, 1 write-through, 2 copyback, 3 data not cached.  PARAM bit 0: once without interrupts; bit 1: once
; with vertical blank interrupts, about 8 in a millisecond (the handler puts the beam back to the last lines), each of which counts
; in every memory; bit 2: resets.  Dirty lines in every memory, then a reset while the CPU is busy in some way; after it the machine
; is configured again and every byte must be there:
;   11 keyboard, the CPU on the chip bus    12 OSD, storing in copyback memory    13 the firmware halts the chip bus to load a ROM,
;   MOVEM to chip RAM    14 the RESET instruction    15 keyboard, in STOP    16 keyboard, all 64 KB of the cache dirty
;   17 the CPU has halted (double fault): no data check, it must start again    18 hard reset (RAM controllers too): the same
; vasmm68k_mot -Fbin -m68040 -no-opt [-DM080=0: without 64-bit accesses; CPUSHA behind changed code, as a 68040 needs]
	ifnd	M080
M080	equ	1
	endif

REC	equ	$400		; test, mode, expected, read, address
TEST	equ	REC
MODE	equ	REC+4
PHASE	equ	$420
MAGIC	equ	$424
NREG	equ	$428		; memories in RTAB: base, size, kind (0 chip, 1 slow, 2 board), er_Type and product
VBLS	equ	$42C		; vertical blank interrupts so far, 0: off
NEXTZ3	equ	$430
WMODE	equ	$434		; the mode test 02 writes in
CODEB	equ	$438		; test 06: where the blitter's code is
HICHIP	equ	$43C		; not 0: chip RAM above 2 MB
RTAB	equ	$480
STACK	equ	$4000
COL	equ	$DFF180
CUST	equ	$DFF000
; in the middle of every memory (MID = base + size / 2):
WIN	equ	$1000		; tests 02, 03, 06
CNT	equ	$3000		; the interrupt handler's counter
KEEP	equ	$4000		; what a reset must leave
SETS	equ	$8000		; tests 04
BUF	equ	$180000		; chip RAM: blitter
CODE	equ	$1A0000
NEWC	equ	$1A8000

stage	macro				; number
	move.w	#\1,(COL).l
	move.l	#\1,(TEST).w
	endm
mode	macro
	moveq	#\1,d0
	bsr	setmode
	endm

	org	$F80000
rom:	dc.l	STACK,start
PARAM:	dc.l	7

	org	$F80100
start:	move.w	#$2700,sr
	lea	(CUST).l,a4
	move.w	#$7FFF,($9A,a4)
	move.w	#$7FFF,($9C,a4)
	move.w	#$7FFF,($96,a4)
	move.b	#3,($BFE201).l		; the ROM overlay off
	move.b	#2,($BFE001).l
	cinva	bc
	moveq	#0,d0
	movec	d0,vbr
	movec	d0,dtt0
	movec	d0,dtt1
	movec	d0,itt0
	movec	d0,itt1
	lea	(8).w,a0
	move.w	#253,d1
.v:	move.l	#unexp,(a0)+
	dbra	d1,.v
	move.l	#vblank,($6C).w
	clr.l	(VBLS).w
	move.l	#$80008000,d0
	movec	d0,cacr
	stage	$00
	bsr	config
	ifd	BLITF
	include	"blitf.s"
	endif
	ifd	WBANK
	include	"wbank.s"
	endif
	cmp.l	#$4D454D54,(MAGIC).w
	beq	warm
	clr.l	(PHASE).w

	move.l	(PARAM).l,d0
	btst	#0,d0
	beq.s	.irq
	bsr	alltests
.irq:	move.l	(PARAM).l,d0
	btst	#1,d0
	beq.s	.res
	bsr	irqon
	bsr	alltests
	bsr	irqoff
.res:	move.l	(PARAM).l,d0
	btst	#2,d0
	beq.s	pass
	move.l	#$4D454D54,(MAGIC).w
	bra	nextreset
pass:	clr.l	(MAGIC).w
	move.w	#$0F0,(COL).l
	bra.s	*

;---------------------------------------- d0 expected, d1 read, a0 where
bad:	movem.l	d0/d1/a0,(REC+8).w
	move.w	#$F00,(COL).l
	bra.s	*
unexp:	move.l	(2,sp),a0		; an exception that nobody ordered: PC, format and vector
	moveq	#0,d0
	moveq	#0,d1
	move.w	(6,sp),d1
	bra.s	bad

; d0: 0 to 3.  Dirty lines go out first
setmode:
	move.l	d0,(MODE).w
	cpusha	dc
	movem.l	.cacr(pc,d0.w*8),d0/d1
	movec	d1,dtt0
	movec	d0,cacr
	rts
.cacr:	dc.l	0,0, $80008000,0, $80008000,$00FFC020, $80008000,$00FFC040

;---------------------------------------- autoconfig, in the order Kickstart writes the registers
; one byte of the board's ROM: d2 = offset (er_...), result d0
erb:	lea	($E80000).l,a0
	lsl.w	#2,d2
	move.b	(a0,d2.w),d0
	move.b	(2,a0,d2.w),d1
	and.w	#$F0,d0
	lsr.b	#4,d1
	or.b	d1,d0
	rts
config:	lea	(RTAB).w,a1
	clr.l	(NREG).w
	clr.l	(HICHIP).w
	move.l	#$40000000,(NEXTZ3).w
	clr.l	(a1)+			; chip RAM
	move.l	#$200000,(a1)+
	clr.l	(a1)+
	clr.l	(a1)+
	addq.l	#1,(NREG).w
	lea	($C00000).l,a0		; slow RAM: is it there?
	move.l	(a0),d0
	move.l	#$5A5A1234,(a0)
	move.w	#$4321,($DFF09A).l	; (something else on the bus)
	move.l	(a0),d1
	move.l	d0,(a0)
	cmp.l	#$5A5A1234,d1
	bne.s	.hi
	move.l	a0,(a1)+
	move.l	#$180000,(a1)+
	move.l	#1,(a1)+
	clr.l	(a1)+
	addq.l	#1,(NREG).w
.hi:	lea	($400000).l,a0		; chip RAM above 2 MB: is it there?  Not from $200000: this way its middle is the Zorro II board's, which
	move.l	(a0),d0			; it replaces (kick.cpp, +chip8m=2: at a reset, with dirty lines of that board)
	move.l	#$5A5A1234,(a0)
	move.w	#$4321,($DFF09A).l
	move.l	(a0),d1
	move.l	d0,(a0)
	cmp.l	#$5A5A1234,d1
	bne.s	.next
	move.l	a0,(HICHIP).w
	move.l	a0,(a1)+
	move.l	a0,(a1)+		; $400000 bytes
	clr.l	(a1)+
	clr.l	(a1)+
	addq.l	#1,(NREG).w
	move.l	(PARAM).l,d0
	btst	#2,d0
	bne	.next			; the rest only without resets: the Zorro II board leaves nothing in its middle
	lea	($780100).l,a0		; without the bank bit this would be the ROM's $F80100
	move.l	#$5A5A1234,(a0)
	cpusha	bc
	move.l	#$46FC2700,d0		; "start", its first instruction
	move.l	($F80100).l,d1
	cmp.l	d0,d1
	bne	bad
	move.l	#$200000,(a1)+		; $200000-$3FFFFF
	move.l	#$200000,(a1)+
	clr.l	(a1)+
	clr.l	(a1)+
	move.l	#$700000,(a1)+		; and the top megabyte once more
	move.l	#$100000,(a1)+
	clr.l	(a1)+
	clr.l	(a1)+
	addq.l	#2,(NREG).w
.next:	moveq	#4,d2			; er_Manufacturer, inverted: 0 or $FFFF: no board
	bsr	erb
	tst.b	d0
	beq	.done
	cmp.b	#$FF,d0
	beq	.done
	moveq	#0,d2			; er_Type, not inverted
	bsr	erb
	moveq	#0,d3
	move.b	d0,d3
	moveq	#1,d2			; er_Product
	bsr	erb
	not.b	d0
	lsl.w	#8,d3
	move.b	d0,d3			; d3: type, product
	moveq	#2,d2			; er_Flags
	bsr	erb
	not.b	d0
	move.b	d0,d4
	move.w	d3,d5			; size
	lsr.w	#8,d5
	and.w	#7,d5
	move.w	d3,d0
	and.w	#$C000,d0
	cmp.w	#$8000,d0
	beq.s	.z3
	cmp.w	#$C000,d0
	bne	.done
	move.l	#$800000,d6		; Zorro II: 0 is 8 MB, else 32 KB << n
	tst.w	d5
	beq.s	.z2s
	move.l	#$8000,d6
	lsl.l	d5,d6
.z2s:	btst	#13,d3			; memory?
	bne.s	.z2ram
	move.b	#$00,($E8004A).l	; no: a card, at $E90000
	move.b	#$E9,($E80048).l
	bra	.next
.z2ram:	move.l	#$200000,d0
	move.b	#$00,($E8004A).l
	move.b	#$20,($E80048).l
	bra.s	.add
.z3:	btst	#5,d4			; Zorro III, extended size: 16 MB << n, else as Zorro II
	beq.s	.z3n
	move.l	#$1000000,d6
	lsl.l	d5,d6
	bra.s	.z3b
.z3n:	move.l	#$800000,d6
	tst.w	d5
	beq.s	.z3b
	move.l	#$8000,d6
	lsl.l	d5,d6
.z3b:	move.l	(NEXTZ3).w,d0
	add.l	d6,d0
	subq.l	#1,d0
	move.l	d6,d1
	neg.l	d1
	and.l	d1,d0			; aligned to its size
	move.l	d0,d1
	add.l	d6,d1
	move.l	d1,(NEXTZ3).w
	move.l	d0,d1
	swap	d1
	move.w	d1,($E80044).l
	move.b	d1,($E80048).l
	and.w	#$F,d4			; the memory behind it may be smaller: 2 is 64 KB
	cmp.w	#2,d4
	blo.s	.add
	subq.w	#2,d4
	move.l	#$10000,d6
	lsl.l	d4,d6
.add:	move.l	d0,(a1)+
	move.l	d6,(a1)+
	move.l	#2,(a1)+
	moveq	#0,d1
	move.w	d3,d1
	move.l	d1,(a1)+
	addq.l	#1,(NREG).w
	cmp.l	#12,(NREG).w
	blo	.next
.done:	rts

; d0 = number of a memory: a1 its middle, d1 its size, a0 its entry
mid:	move.l	d0,d1
	lsl.l	#4,d1
	lea	(RTAB).w,a0
	add.l	d1,a0
	move.l	(a0),a1
	move.l	(4,a0),d1
	lsr.l	#1,d1
	add.l	d1,a1
	add.l	d1,d1
	rts

;---------------------------------------- interrupts
beam	macro				; to line 310 of 312
	move.w	#$8001,($2A,a4)
	move.w	#$3600,($2C,a4)
	endm
irqon:	mode	1
	moveq	#0,d5
.c:	move.l	d5,d0
	bsr	mid
	move.l	#1,(CNT,a1)
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.c
	move.l	#1,(VBLS).w
	move.w	#$0020,($9C,a4)
	move.w	#$C020,($9A,a4)
	move.w	#$2000,sr
	beam
	rts
irqoff:	move.w	#$2700,sr
	move.w	#$7FFF,($9A,a4)
	move.l	(VBLS).w,d1		; 30 at least, or they did not run
	moveq	#30,d0
	lea	(VBLS).w,a0
	cmp.l	d0,d1
	blo	bad
	clr.l	(VBLS).w
	rts
vblank:	movem.l	d0-d2/a0/a1/a4,-(sp)
	lea	(CUST).l,a4
	move.w	($1E,a4),d1
	move.w	#$20,($9C,a4)
	btst	#5,d1
	beq	unexp
	move.l	(NREG).w,d2
.l:	move.l	d2,d0
	subq.l	#1,d0
	bsr	mid
	lea	(CNT,a1),a0
	move.l	(a0),d1
	move.l	(VBLS).w,d0
	cmp.l	d0,d1
	bne	bad
	addq.l	#1,(a0)
	subq.l	#1,d2
	bne.s	.l
	addq.l	#1,(VBLS).w
	beam
	move.w	($1E,a4),d1		; (the request is gone before the RTE)
	movem.l	(sp)+,d0-d2/a0/a1/a4
	rte

;---------------------------------------- copy a0 to a1, d7 bytes, a multiple of 64; both on the same place in a line.  Only a2-a3, d0-d3 change
copies:	dc.l	w_b,w_w,w_l,w_l1,w_w1,w_l2,w_mm,w_16
	ifne	M080
	dc.l	w_q,w_q1
	else
	dc.l	w_l,w_l1
	endif
; d6: which one
copy:	movem.l	d6/a0/a1,-(sp)
	move.l	(copies,pc,d6.w*4),a2
	jsr	(a2)
	movem.l	(sp)+,d6/a0/a1
	rts
w_b:	move.w	d7,d0
	subq.w	#1,d0
.l:	move.b	(a0)+,(a1)+
	dbra	d0,.l
	rts
w_w:	move.w	d7,d0
	lsr.w	#1,d0
	subq.w	#1,d0
.l:	move.w	(a0)+,(a1)+
	dbra	d0,.l
	rts
w_l:	move.w	d7,d0
	lsr.w	#2,d0
	subq.w	#1,d0
.l:	move.l	(a0)+,(a1)+
	dbra	d0,.l
	rts
w_l1:	move.w	d7,d0			; long words at odd addresses
	lsr.w	#2,d0
	subq.w	#2,d0
	move.b	(a0)+,(a1)+
.l:	move.l	(a0)+,(a1)+
	dbra	d0,.l
	move.w	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	rts
w_w1:	move.w	d7,d0			; words at odd addresses
	lsr.w	#1,d0
	subq.w	#2,d0
	move.b	(a0)+,(a1)+
.l:	move.w	(a0)+,(a1)+
	dbra	d0,.l
	move.b	(a0)+,(a1)+
	rts
w_l2:	move.w	d7,d0			; long words between two
	lsr.w	#2,d0
	subq.w	#2,d0
	move.w	(a0)+,(a1)+
.l:	move.l	(a0)+,(a1)+
	dbra	d0,.l
	move.w	(a0)+,(a1)+
	rts
w_mm:	movem.l	d4-d6,-(sp)
	move.w	d7,d0
	lsr.w	#5,d0
	subq.w	#1,d0
.l:	movem.l	(a0)+,d1-d6/a2-a3
	movem.l	d1-d6/a2-a3,(a1)
	lea	(32,a1),a1
	dbra	d0,.l
	movem.l	(sp)+,d4-d6
	rts
w_16:	move.w	d7,d0
	lsr.w	#4,d0
	subq.w	#1,d0
.l:	move16	(a0)+,(a1)+
	dbra	d0,.l
	rts
	ifne	M080
w_q:	move.w	d7,d0			; 64 bits
	lsr.w	#3,d0
	subq.w	#1,d0
.l:	dc.w	$FE18,$0101		; load (a0)+,d1
	dc.w	$FE19,$1004		; store d1,(a1)+
	dbra	d0,.l
	rts
w_q1:	move.w	d7,d0			; 64 bits at odd addresses
	lsr.w	#3,d0
	subq.w	#2,d0
	move.b	(a0)+,(a1)+
.l:	dc.w	$FE18,$0101
	dc.w	$FE19,$1004
	dbra	d0,.l
	move.l	(a0)+,(a1)+
	move.w	(a0)+,(a1)+
	move.b	(a0)+,(a1)+
	rts
	endif

;---------------------------------------- compare d7 bytes: a2 as it should be, a0 the memory.  d0-d3 change
cmp_l:	move.w	d7,d3
	lsr.w	#2,d3
	subq.w	#1,d3
.l:	move.l	(a2)+,d0
	move.l	(a0)+,d1
	cmp.l	d0,d1
	dbne	d3,.l
	bne.s	.b
	rts
.b:	subq.l	#4,a0
	bra	bad
cmp_b:	move.w	d7,d3
	subq.w	#1,d3
	moveq	#0,d0
	moveq	#0,d1
.l:	move.b	(a2)+,d0
	move.b	(a0)+,d1
	cmp.b	d0,d1
	dbne	d3,.l
	bne.s	.b
	rts
.b:	subq.l	#1,a0
	bra	bad
cmp_m:	move.w	d7,d3			; misaligned
	lsr.w	#2,d3
	subq.w	#2,d3
	addq.l	#3,a0
	addq.l	#3,a2
.l:	move.l	(a2)+,d0
	move.l	(a0)+,d1
	cmp.l	d0,d1
	dbne	d3,.l
	bne.s	.b
	rts
.b:	subq.l	#4,a0
	bra	bad

;==================================================================================
alltests:
	bsr	walk
	mode	0
	bsr	ways
	mode	1
	bsr	ways
	bsr	pairs
	mode	2
	bsr	ways
	bsr	pairs
	bsr	sets
	mode	3
	bsr	ways
	mode	2
	bsr	blit
	bsr	code
	mode	1
	bsr	blit
	bsr	code
	rts

;---------------------------------------- 01
walk:	stage	$01
	mode	1
	bsr	.both
	mode	2
.both:	lea	.wr(pc),a3
	bsr.s	.all
	lea	.rd(pc),a3
	bsr.s	.all
	mode	3			; memory itself
	lea	.rd(pc),a3
.all:	moveq	#0,d5
.r:	move.l	d5,d0
	bsr	mid
	move.l	(a0),d4			; base
	move.l	d1,d6			; size
	moveq	#4,d2
.a:	move.l	d4,a0			; base + 2^n
	add.l	d2,a0
	jsr	(a3)
	move.l	d4,a0			; the end - 2^n
	add.l	d6,a0
	sub.l	d2,a0
	jsr	(a3)
	add.l	d2,d2
	cmp.l	d6,d2
	blo.s	.a
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	rts
.wr:	cmp.l	#$20000,a0
	blo.s	.x
	move.l	a0,d0
	ror.l	#7,d0
	not.w	d0
	move.l	d0,(a0)
.x:	rts
.rd:	cmp.l	#$20000,a0
	blo.s	.x
	move.l	a0,d0
	ror.l	#7,d0
	not.w	d0
	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	rts

;---------------------------------------- 02
ways:	stage	$02
	move.l	(MODE).w,(WMODE).w
	move.l	#128,d7
	moveq	#0,d5
.r:	moveq	#0,d6
.w:	bsr.s	.adr			; each way 128 bytes, from another place of the pattern
	bsr	copy
	addq.l	#1,d6
	cmp.w	#10,d6
	bne.s	.w
	moveq	#0,d6
.c:	bsr.s	.adr
	move.l	a0,a2
	move.l	a1,a0
	move.l	d6,d0
	divu.w	#3,d0
	swap	d0
	jsr	(.cmp,pc,d0.w*4)
	addq.l	#1,d6
	cmp.w	#10,d6
	bne.s	.c
	mode	3
	moveq	#0,d6
.m:	bsr.s	.adr
	move.l	a0,a2
	move.l	a1,a0
	bsr	cmp_l
	addq.l	#1,d6
	cmp.w	#10,d6
	bne.s	.m
	move.l	(WMODE).w,d0
	bsr	setmode
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	rts
.cmp:	bra.w	cmp_l
	bra.w	cmp_b
	bra.w	cmp_m
.adr:	move.l	d5,d0			; a0 pattern, a1 window
	bsr	mid
	lea	(WIN,a1),a1
	move.l	d6,d0
	lsl.l	#7,d0
	add.l	d0,a1
	lea	(pat).l,a0
	add.l	d0,a0
	move.l	d5,d0
	add.l	(WMODE).w,d0
	lsl.l	#4,d0
	add.l	d0,a0
	rts

;---------------------------------------- 03
pairs:	stage	$03
	move.l	#256,d7
	moveq	#2,d6
	moveq	#0,d5			; from
.f:	move.l	d5,d0
	bsr	mid
	lea	(WIN,a1),a1
	move.l	d5,d0
	lsl.l	#5,d0
	lea	(pat).l,a0
	add.l	d0,a0
	move.l	a0,-(sp)
	bsr	w_l
	moveq	#0,d4			; to
.t:	move.l	d4,d0
	bsr	mid
	lea	(WIN+$200,a1),a3
	move.l	d5,d0
	lsl.l	#8,d0
	add.l	d0,a3
	move.l	d5,d0
	bsr	mid
	lea	(WIN,a1),a0
	move.l	a3,a1
	move.l	a3,-(sp)
	bsr	copy
	move.l	(sp)+,a0
	move.l	(sp),a2
	bsr	cmp_l
	addq.l	#1,d6			; another way each time
	cmp.w	#10,d6
	bne.s	.ok
	moveq	#2,d6
.ok:	addq.l	#1,d4
	cmp.l	(NREG).w,d4
	bne.s	.t
	addq.l	#4,sp
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.f
	rts

;---------------------------------------- 04: long words 16 KB apart are in one set of the data cache
sets:	stage	$04
	lea	.wr(pc),a3
	bsr.s	.all
	lea	.rd(pc),a3
	bsr.s	.all
	mode	3
	lea	.rd(pc),a3
	bsr.s	.all
	mode	2
	; 72 KB of the last board
	move.l	(NREG).w,d0
	subq.l	#1,d0
	bsr	mid
	lea	(SETS,a1),a1
	move.l	a1,a0
	move.w	#4607,d3
.f:	move.l	a0,d0
	not.l	d0
	move.l	d0,(a0)+
	move.l	a0,(a0)+
	lea	(8,a0),a0		; the other half of the 16 bytes stays
	dbra	d3,.f
	move.l	a1,a0
	move.w	#4607,d3
.g:	move.l	a0,d0
	not.l	d0
	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	addq.l	#4,a0
	move.l	a0,d0
	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	lea	(12,a0),a0
	dbra	d3,.g
	rts
.all:	moveq	#0,d5
.r:	move.l	d5,d0
	bsr	mid
	lea	(SETS,a1),a0
	moveq	#5,d6
.l:	moveq	#3,d2			; four lines side by side
.s:	jsr	(a3)
	lea	(68,a0),a0
	dbra	d2,.s
	lea	($4000-272,a0),a0
	dbra	d6,.l
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	rts
.wr:	move.l	a0,d0
	rol.l	#5,d0
	move.l	d0,(a0)
	rts
.rd:	move.l	a0,d0
	rol.l	#5,d0
	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	rts

;---------------------------------------- 05
bwait	macro
.bw\@:	btst	#6,($002,a4)
	bne.s	.bw\@
	endm
bstart	macro				; destination in a1, words (up to 1024) in d0
	move.w	#$8240,($096,a4)
	btst	#6,($002,a4)
	bwait
	move.l	#$FFFFFFFF,($044,a4)
	clr.l	($064,a4)
	move.l	a1,($054,a4)
	lsl.w	#2,d0			; rows of 16 words
	or.w	#16,d0
	move.w	d0,($058,a4)
	endm
blit:	stage	$05
	move.l	#256,d7
	moveq	#0,d5
	move.w	#$1357,d4
.r:	lea	(BUF).l,a1		; fill 1024 words
	move.l	#$01F00000,($040,a4)
	move.w	d4,($074,a4)
	move.w	#1024,d0
	bstart
	move.l	d5,d0			; meanwhile from the pattern to chip RAM, to a memory, and back to chip RAM
	bsr	mid
	lea	(WIN,a1),a3
	lea	(pat+64).l,a0
	lea	(BUF+$1000).l,a1
	move.l	a3,-(sp)
	bsr	w_mm
	move.l	(sp)+,a3
	lea	(BUF+$1000).l,a0
	move.l	a3,a1
	bsr	w_l1
	lea	(-256,a1),a0
	lea	(BUF+$1100).l,a1
	bsr	w_16
	lea	(pat+64).l,a2
	lea	(BUF+$1100).l,a0
	bsr	cmp_l
	bwait
	lea	(BUF).l,a0
	move.w	d4,d0
	swap	d0
	move.w	d4,d0
	move.w	#511,d3
.c:	move.l	(a0)+,d1
	cmp.l	d0,d1
	dbne	d3,.c
	subq.l	#4,a0
	bne	bad
	ror.w	#3,d4
	not.b	d4
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne	.r
	rts

;---------------------------------------- 06
code:	stage	$06
	; by the CPU, in every memory: moveq #n,d0 ; rts
	moveq	#0,d5
.r:	move.l	d5,d0
	bsr	mid
	lea	(WIN,a1),a0
	moveq	#8,d4
.n:	move.w	#$7000,d2
	move.b	d4,d2
	swap	d2
	move.w	#$4E75,d2
	move.l	d2,(a0)
	ifeq	M080
	cpusha	bc
	endif
	jsr	(a0)
	move.l	d0,d1
	moveq	#0,d0
	move.b	d4,d0
	cmp.l	d0,d1
	bne	bad
	lea	(20,a0),a0		; three of four in the same line as the last
	dbra	d4,.n
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	; by the blitter: 16 routines, a line each; then the same above 2 MB, if chip RAM is there
	move.l	#CODE,(CODEB).w
.hi:	move.l	(CODEB).w,a0
	moveq	#0,d6
	bsr	.make
	bsr	.call
	moveq	#4,d5
.b:	add.w	#$10,d6
	lea	(NEWC).l,a0
	bsr	.make
	move.l	(CODEB).w,a1
	move.l	#NEWC,($050,a4)
	move.l	#$09F00000,($040,a4)
	move.w	#512,d0
	bstart
	btst	#0,d5
	beq.s	.w
	move.l	(CODEB).w,a0
	lea	(15*64,a0),a0		; run the last one all the time: the old number, or the new
	moveq	#15,d2
	add.w	d6,d2
.p:	jsr	(a0)
	move.l	d0,d1
	move.l	d2,d0
	cmp.l	d0,d1
	beq.s	.w
	sub.w	#$10,d0
	cmp.l	d0,d1
	bne	bad
	btst	#6,($002,a4)
	bne.s	.p
.w:	bwait
	bsr	.call
	dbra	d5,.b
	move.l	#CODE+$400000,d0
	tst.l	(HICHIP).w
	beq.s	.nohi
	cmp.l	(CODEB).w,d0
	beq.s	.nohi
	move.l	d0,(CODEB).w
	bra	.hi
.nohi:	rts
.make:	moveq	#15,d3
	move.w	#$7000,d2
	move.b	d6,d2
	swap	d2
	move.w	#$4E75,d2
.m:	move.l	d2,(a0)
	add.l	#$10000,d2
	lea	(64,a0),a0
	dbra	d3,.m
	rts
.call:	move.l	(CODEB).w,a0
	move.l	d6,d2
	moveq	#15,d3
.j:	jsr	(a0)
	move.l	d0,d1
	move.l	d2,d0
	cmp.l	d0,d1
	bne	bad
	addq.l	#1,d2
	lea	(64,a0),a0
	dbra	d3,.j
	rts

;==================================================================================
; the resets
;==================================================================================
nextreset:
	addq.l	#1,(PHASE).w
	move.l	(PHASE).w,d0
	add.w	#$10,d0
	move.l	d0,(TEST).w
	move.w	d0,(COL).l
	cmp.l	#$19,d0
	beq	pass
	mode	2
	move.l	#1024,d7		; 1 KB of every memory, dirty where it can be
	moveq	#0,d5
.r:	bsr	keep
	move.l	a2,a0
	bsr	w_l
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	move.l	(NREG).w,d0		; a counter in the last board
	subq.l	#1,d0
	bsr	mid
	lea	(SETS,a1),a3
	clr.l	(a3)
	clr.l	(4,a3)
	moveq	#0,d1
	move.l	(PHASE).w,d0
	jmp	(.go-4,pc,d0.w*4)
.go:	bra.w	.kbd
	bra.w	.osd
	bra.w	.load
	bra.w	.inst
	bra.w	.stop
	bra.w	.full
	bra.w	.halt
	bra.w	.hard
.kbd:	move.w	#$A01,(COL).l
.k:	move.l	(BUF).l,d0		; the chip bus, and two stores
	addq.l	#1,d1
	move.l	d1,(a3)
	move.l	d1,(4,a3)
	bra.s	.k
.osd:	move.w	#$A02,(COL).l
.o:	addq.l	#1,d1
	move.l	d1,(a3)
	move.l	d1,(4,a3)
	bra.s	.o
.load:	move.w	#$A03,(COL).l
	lea	(BUF).l,a0
.l:	addq.l	#1,d1
	move.l	d1,(a3)
	move.l	d1,(4,a3)
	movem.l	d0-d7/a0-a5,(a0)
	bra.s	.l
.inst:	move.l	#1,(a3)
	reset
	bra	start
.stop:	move.l	#1,(a3)
	move.w	#$A01,(COL).l
	stop	#$2700
	bra	unexp
.full:	move.l	(NREG).w,d0		; 64 KB in the last board but the counter's line
	subq.l	#1,d0
	bsr	mid
	lea	(SETS+64,a1),a0
	move.w	#16383-16,d3
.d:	move.l	a0,(a0)+
	dbra	d3,.d
	move.l	#1,(a3)
	move.w	#$A01,(COL).l
	bra.s	*
.halt:	move.w	#$A01,(COL).l
	move.w	(COL-$17E).l,d0		; (the write is out)
	move.w	(COL-$17E).l,d0
	moveq	#0,d0			; a double fault: the address error's vector is odd
	movec	d0,vbr
	move.l	#1,($C).w
	move.l	#$FFFFFFFF,a0
	jmp	(a0)
.hard:	move.w	#$A04,(COL).l
	bra.s	*

; d5 = number of a memory: a1 its kept 1 KB, a2 the pattern
keep:	move.l	d5,d0
	bsr	mid
	lea	(KEEP,a1),a1
	move.l	d5,d0
	add.l	(PHASE).w,d0
	lsl.l	#5,d0
	lea	(pat).l,a2
	add.l	d0,a2
	rts

warm:	move.l	(PHASE).w,d0
	add.w	#$10,d0
	move.l	d0,(TEST).w
	move.w	d0,(COL).l
	cmp.w	#$17,d0			; the halted CPU has the interrupt vectors on its conscience; the RAM controllers forget nothing either
	bhs	.no
	mode	3
	move.l	#1024,d7
	moveq	#0,d5
.r:	bsr	keep
	move.l	a1,a0
	bsr	cmp_l
	addq.l	#1,d5
	cmp.l	(NREG).w,d5
	bne.s	.r
	move.l	(NREG).w,d0		; the counter: at most the second store is missing
	subq.l	#1,d0
	bsr	mid
	lea	(SETS,a1),a0
	move.l	(a0),d1
	move.l	d1,d0
	beq	bad
	cmp.l	#4,(PHASE).w
	bge.s	.one
	move.l	(4,a0),d0
	cmp.l	d0,d1
	beq.s	.big
	addq.l	#1,d0
	cmp.l	d0,d1
	bne	bad
	bra.s	.big
.one:	moveq	#1,d0
	cmp.l	d0,d1
	bne	bad
.big:	cmp.l	#6,(PHASE).w
	bne	.no
	lea	(64,a0),a0
	move.w	#16383-16,d3
.d:	move.l	a0,d0
	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	addq.l	#4,a0
	dbra	d3,.d
.no:	bra	nextreset

;---------------------------------------- the pattern
	cnop	0,64
pat:
	rept	1024
	dc.l	(REPTN*$1E3779B1)^((REPTN*$05EBCA77)>>9)
	endr
	dcb.b	$1000000-*,$FF
