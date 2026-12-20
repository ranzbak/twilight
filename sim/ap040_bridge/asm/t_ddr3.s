; sim/ap040_bridge: code and data in a DDR3 fast RAM board's window
; ($48000000, as the OS places DDR3 board 0; the bench memory there aliases
; the low 16 MB).  Run with PROG=t_ddr3 Z3BLK=16 (z3ram_blk bit 4: a DDR3
; board in $4xxxxxxx) -- every test must pass; with Z3BLK=0 tests 2 and 3
; fail (control: the window is what makes it cacheable).
; findings/rtg-review/cpu-path.md.
;
;   1  the loop in Zorro II fast RAM ($200000) runs from the I-cache
;   2  the loop at $48009000 runs from the I-cache (<= 8 fetch transfers)
;   3  a data read loop over 1 KB at $48010000, twice: the second pass
;      makes no bus transfers (the data cache holds it)
;   4  write, then at once read the same long word through its chip RAM
;      alias ($48020000 = $020000): the read must see the write, so a
;      posted write (the bridge's POSTWR) completes before the next transfer
;   5  line reads from the window, each line entered at a different long word
;      (0, 4, 8, 12, ...): every long word reads back what the chip RAM alias
;      wrote, so a burst's beats come in the core's wrapped order
;   6  those 64 lines took at most 64 data requests (bursts; with BURSTM=0,
;      the port answering every line with TBI, 256: fails, the control)
;   the fetch-count lines print the cycle numbers

FAILREG	equ	$DE0000
DONEREG	equ	$DE0002
WLO	equ	$DE0010
WHI	equ	$DE0014
FCNT	equ	$DE0018
DCNT	equ	$DE0030

tfail	macro
	move.w	#\1,(FAILREG).l
	endm

runloop	macro
	move.l	#$528151C8,(\1).l	; addq.l #1,d1 ; dbra d0,*-2
	move.l	#$FFFC4E75,(\1+4).l	; ... ; rts
	cpusha	bc
	move.l	#\1,(WLO).l
	move.l	#\1+16,(WHI).l
	clr.l	(FCNT).l
	move.w	#999,d0
	jsr	(\1).l
	move.l	(FCNT).l,d2
	endm

	org	0
	dc.l	$3400
	dc.l	start
	rept	254
	dc.l	unexp
	endr

	org	$400
start:	move.l	#$80008000,d0
	movec	d0,cacr
	cinva	bc

	runloop	$200100
	cmp.l	#8,d2
	bls.s	t2
	tfail	1
t2:	runloop	$48009000
	cmp.l	#8,d2
	bls.s	t3
	tfail	2

; 3: data transfers of the second pass over 1 KB (DCNT counts data reads)
t3:	moveq	#1,d6
.pass:	clr.l	(DCNT).l
	movea.l	#$48010000,a0
	move.w	#255,d0
.r:	add.l	(a0)+,d1
	dbra	d0,.r
	move.l	(DCNT).l,d2
	dbra	d6,.pass
	tst.l	d2
	beq.s	t4
	tfail	3

; 4: a posted write, then a read of it over the chip bus
t4:	movea.l	#$48020000,a0
	movea.l	#$00020000,a1
	move.l	#$12345678,d3
	move.w	#63,d0
.w:	move.l	d3,(a0)+
	cmp.l	(a1)+,d3
	bne.s	.f4
	add.l	#$01010101,d3
	dbra	d0,.w
	bra.s	t5
.f4:	tfail	4

; 5: line reads entered at long word d4 of each line, wrapping
t5:	movea.l	#$00030000,a0
	move.l	#$A0000000,d3
	move.w	#255,d0
.w5:	move.l	d3,(a0)+
	addq.l	#1,d3
	dbra	d0,.w5
	clr.l	(DCNT).l
	movea.l	#$48030000,a0
	move.l	#$A0000000,d3
	moveq	#63,d0
	moveq	#0,d4
.l5:	move.l	d4,d5
	moveq	#3,d6
.k5:	move.l	d5,d7
	andi.l	#3,d7
	move.l	d3,d2
	add.l	d7,d2
	lsl.l	#2,d7
	cmp.l	(a0,d7.l),d2
	bne.s	.f5
	addq.l	#1,d5
	dbra	d6,.k5
	addq.l	#1,d4
	lea	16(a0),a0
	addq.l	#4,d3
	dbra	d0,.l5
	move.l	(DCNT).l,d2
	cmp.l	#64,d2
	bls.s	fin
	tfail	6
	bra.s	fin
.f5:	tfail	5
fin:	move.w	#$600D,(DONEREG).l
.h:	bra.s	.h
unexp:	tfail	30
	bra.s	fin
