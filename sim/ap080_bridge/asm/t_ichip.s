; sim/ap080_bridge: what the AP68080 behind rtl/soc/ap68080_minimig.sv keeps
; in its instruction cache, and which writes drop it again.  From
; sim/ap040_bridge.  Every test runs; a failure sets its bit in the bench's
; mask ($DE0000) and the program goes on.
; assembled with vasmm68k_mot -Fbin -m68040
;
;   1  a tight loop in chip RAM runs from the instruction cache: its
;      fetches over 1000 iterations are one line fill (<= 8 transfers)
;   2  a store into a cached chip-RAM routine, then a call of it at once,
;      ten times: the new code runs
;   3  a chipset DMA write into a cached chip-RAM routine (the program
;      polls for the DMA's end): the new code runs (the snoop)
;   4  data from chip RAM is not cached (the data cache is on): a read
;      after a DMA write sees the new value
;   5  the loop in fast RAM ($200000) runs from the cache
;   6  ... in the ROM ($F80000)
;   7  ... in slow RAM ($C00000, configured)
;   8  ... NOT outside the windows: $A00000, and $C80000 (slow RAM not
;      configured there): every iteration fetches
;   9  ... NOT in chip RAM while ichip_ena is low (a smaller chip RAM, or
;      the ROM overlay): after other code the loop is fetched again
;  10  the filter: DMA and processor writes to a chip line no fetch has
;      cached invalidate nothing; a DMA write to a cached line does
;  12  a wait loop for the DMA's end at the end of a line, and the code
;      that the DMA writes right behind it, fetched while the loop waits: if
;      the first look says "done" the new code runs, whenever it was written
;  13  the same with long divisions in front of the loop: what was fetched
;      long before the write is fetched again too
;  11  +irq=1: interrupts of random levels all the time; every one is taken
;      once, and the program does not notice

FAILREG	equ	$DE0000
DONEREG	equ	$DE0002
WLO	equ	$DE0010
WHI	equ	$DE0014
FCNT	equ	$DE0018
XCNT	equ	$DE001C
PKDATA	equ	$DE0020
PKADDR	equ	$DE0024
ICHIPEN	equ	$DE0028
PKBUSY	equ	$DE002C
IRQACK	equ	$DE0034		; write: the request goes; read: +irq
IRQCNT	equ	$DE0038		; requests so far
IRQN	equ	$3800		; taken so far
PKDLY	equ	$DE003C		; the next poke waits so many clocks more

STUB	equ	$8000		; chip RAM routines, far from the program
STUB3	equ	$8400
DATA4	equ	$9000
LOOP9	equ	$A000		; never executed before test 9
NOCODE	equ	$100000		; a chip page no fetch touches

tfail	macro
	move.w	#\1,(FAILREG).l
	endm

; tests 12 and 13; \1 the number, \2 long divisions in front of the loop
behind	macro
	moveq	#0,d5			; the DMA's delay: 0 to 1980 clocks
.d\@:	move.l	#$70014E71,(.new\@).l	; moveq #1,d0 ; nop
	move.l	d5,(PKDLY).l
	move.l	#$70024E71,(PKDATA).l
	move.l	#.new\@,d4
	move.l	#12345678,d6
	moveq	#1,d7
	bra	.go\@
	cnop	0,64
	rept	(64-4*\2-14)/2
	nop
	endr
.go\@:	move.l	d4,(PKADDR).l
	rept	\2
	divs.l	d7,d6
	endr
	tst.l	(PKBUSY).l
	bne.s	.w\@
.new\@:	moveq	#1,d0
	nop
	cmp.l	#2,d0
	beq.s	.k\@
	tfail	\1
.k\@:	add.l	#20,d5
	cmp.l	#2000,d5
	bcs	.d\@
	bra.s	.e\@
.w\@:	tst.l	(PKBUSY).l
	bne.s	.w\@
	jmp	(.new\@).l
.e\@:
	endm

; the loop at \1 (copied there): 1000 iterations, the fetch count in D2
runloop	macro
	move.l	#$528151C8,(\1).l	; addq.l #1,d1 ; dbra d0,*-2
	move.l	#$FFFC4E75,(\1+4).l	; ... ; rts
	cpusha	bc			; (fast RAM: the code out of the data cache)
	move.l	#\1,(WLO).l
	move.l	#\1+16,(WHI).l
	clr.l	(FCNT).l
	move.w	#999,d0
	jsr	(\1).l
	move.l	(FCNT).l,d2
	endm

; poke \1 = \2 behind the processor's back, wait for the DMA's end
poke	macro
	move.l	\2,(PKDATA).l
	move.l	#\1,(PKADDR).l
.w\@:	tst.l	(PKBUSY).l
	bne.s	.w\@
	endm

	org	0
	dc.l	$3400
	dc.l	start
	rept	23
	dc.l	unexp
	endr
	rept	6			; autovectors 1 to 6
	dc.l	irq
	endr
	rept	225
	dc.l	unexp
	endr

	org	$400
start:
	move.l	#$80008000,d0		; data and instruction caches on
	movec	d0,cacr
	cinva	bc
	clr.l	(IRQN).l
	tst.w	(IRQACK).l
	beq.s	t1
	move.w	#$2000,sr

;----------------------------------------------- 1 a chip-RAM loop, cached
t1:	move.l	#loop1,(WLO).l
	move.l	#loop1e,(WHI).l
	clr.l	(FCNT).l
	move.w	#999,d0
	bra.s	loop1
	cnop	0,16
loop1:	addq.l	#1,d1
	dbra	d0,loop1
loop1e:	move.l	(FCNT).l,d2
	cmp.l	#8,d2
	bls.s	t2
	tfail	1

;------------------------------------------- 2 a store, then a call at once
t2:	move.l	#$70014E75,(STUB).l	; moveq #1,d0 ; rts
	moveq	#0,d0
	jsr	(STUB).l
	moveq	#9,d5
	move.l	#$70204E75,d1
.l2:	move.l	d1,(STUB).l
	moveq	#0,d0
	jsr	(STUB).l
	bsr	expect
	beq.s	.k2
	tfail	2
.k2:	add.l	#$00010000,d1
	dbra	d5,.l2

;------------------------------------------------- 3 a DMA write, snooped
	move.l	#$70014E75,(STUB3).l
	moveq	#0,d0
	jsr	(STUB3).l
	moveq	#9,d5
	move.l	#$70304E75,d1
.l3:	poke	STUB3,d1
	moveq	#0,d0
	jsr	(STUB3).l
	bsr	expect
	beq.s	.k3
	tfail	3
.k3:	add.l	#$00010000,d1
	dbra	d5,.l3

;------------------------------------------------ 4 chip data not cached
	move.l	#$11111111,(DATA4).l
	move.l	(DATA4).l,d2
	move.l	(DATA4).l,d2
	move.l	#$22222222,d3
	poke	DATA4,d3
	move.l	(DATA4).l,d2
	cmp.l	d3,d2
	beq.s	t5
	tfail	4

;------------------------------------------- 5-7 loops in the other windows
t5:	runloop	$200100
	cmp.l	#8,d2
	bls.s	t6
	tfail	5
t6:	runloop	$F80100
	cmp.l	#8,d2
	bls.s	t7
	tfail	6
t7:	runloop	$C00100
	cmp.l	#8,d2
	bls.s	t8
	tfail	7

;----------------------------------------------- 8 outside: every fetch
t8:	runloop	$A00100
	cmp.l	#1000,d2
	bcc.s	.k8
	tfail	8
.k8:	runloop	$C80100
	cmp.l	#1000,d2
	bcc	t9
	tfail	8

;---------------------------------------------- 9 chip RAM, ichip_ena low
t9:	move.w	#0,(ICHIPEN).l
	runloop	LOOP9
	rept	512			; 1 KB of other code: fetch keeps its last blocks (T024)
	nop
	endr
	moveq	#0,d0
	jsr	(LOOP9).l
	move.l	(FCNT).l,d3
	move.w	#1,(ICHIPEN).l
	cmp.l	d2,d3
	bhi.s	t10
	tfail	9

;----------------------------------------------------------- 10 the filter
t10:	clr.l	(XCNT).l
	moveq	#19,d5
.l10:	poke	NOCODE,d5		; DMA into a line with no code
	move.l	d5,(NOCODE+4).l		; ... and the processor
	dbra	d5,.l10
	move.l	(XCNT).l,d2
	beq.s	.k10
	tfail	10
.k10:	jsr	(STUB3).l
	move.l	#$70014E75,d3
	poke	STUB3,d3		; a cached line: invalidated
	move.l	(XCNT).l,d2
	bne.s	t12
	tfail	10
t12:

	behind	12,0
	behind	13,12

done:	tst.w	(IRQACK).l
	beq.s	.k11
	move.w	#$2700,sr
	move.w	#0,(IRQACK).l		; (the bench raises no more)
	move.l	(IRQCNT).l,d2
	cmp.l	(IRQN).l,d2
	beq.s	.k11
	subq.l	#1,d2			; one may wait, masked
	cmp.l	(IRQN).l,d2
	beq.s	.k11
	tfail	11
.k11:
	move.w	#$600D,(DONEREG).l
	bra.s	*

; D0 must be the immediate of the MOVEQ in D1's upper word (Z set if so)
expect:
	move.l	d1,d2
	swap	d2
	ext.w	d2
	ext.l	d2
	cmp.l	d2,d0
	rts

irq:	addq.l	#1,(IRQN).l
	move.w	#1,(IRQACK).l
	tst.w	(IRQACK).l		; the request is gone before the RTE
	rte

unexp:
	tfail	31
	bra	done
