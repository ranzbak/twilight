; blitf.s - memtest.s with -DBLITF (run.sh ROM=blitf): the RTG blitter beside the CPU's stores to the DDR3 (DDR3_POST).
; Test 07, 16 times: the CPU writes 256 bytes in the card, its last store right in front of the store that starts a copy of them;
; then it goes on storing, 1,024 long words to one line or to a stretch of Fast RAM, or waits.  The copy must be the new bytes: the
; blitter has waited for them.  And it must not wait for the stores behind the start: tb_kick.sv measures its wait.
go	macro				; the first long word last: the blitter reads it first; then start: copy
	move.l	d3,($1000,a2)		; (two in front of it, so that some are still on their way)
	move.l	d3,($1040,a2)
	move.l	d3,(a2)
	move.l	#1,(20,a5)
	endm
	mode	1			; written through (not cached, a store waits for the one before, and the stream has pauses)
	stage	$07
	lea	(RTAB).w,a1
	suba.l	a2,a2			; the card
	suba.l	a6,a6			; the 128 MB of Fast RAM on the DDR3
	move.l	(NREG).w,d7
.find:	move.l	(12,a1),d0
	and.w	#$E000,d0
	cmp.w	#$8000,d0		; Zorro III, not memory
	bne.s	.mem
	move.l	(a1),a2
.mem:	cmp.l	#$8000000,(4,a1)
	bne.s	.no
	move.l	(a1),a6
.no:	lea	(16,a1),a1
	subq.l	#1,d7
	bne.s	.find
	moveq	#0,d0
	moveq	#1,d1
	move.l	a2,a0
	move.l	a2,d7
	beq	bad
	move.l	a6,d7
	beq	bad
	add.l	#$902000,a2
	lea	($2000,a2),a3
	add.l	#$6000,a6
	lea	($B80800).l,a5
	moveq	#0,d7
.round:	move.l	#$904000,(a5)		; to, from, bytes from row to row, 64 bytes by 4 rows
	move.l	#$902000,(4,a5)
	move.l	#$00400040,(8,a5)
	move.l	#$00400004,(12,a5)
	move.l	d7,d2
	mulu.l	#$9E3779B9,d2
	move.l	a2,a0
	move.l	d2,d3
	not.l	d2
	move.l	d2,(a0)+
	not.l	d2
	add.l	#$01234567,d2
	moveq	#62,d6
.fill:	move.l	d2,(a0)+
	add.l	#$01234567,d2
	dbra	d6,.fill
	move.l	a6,a1
	move.w	#255,d6
	btst	#1,d7
	bne.s	.rest
	btst	#0,d7
	bne.s	.far
	go
.one:	rept	4
	move.l	d6,(a1)
	endr
	dbra	d6,.one
	bra.s	.wait
.far:	go
.far1:	rept	4
	move.l	d6,(a1)+
	endr
	dbra	d6,.far1
	bra.s	.wait
.rest:	go
.wait:	move.w	($B801C0).l,d0
	btst	#0,d0
	bne.s	.wait
	cinva	dc
	move.l	d7,d0
	mulu.l	#$9E3779B9,d0
	move.l	a3,a0
	moveq	#63,d6
.cmp:	move.l	(a0),d1
	cmp.l	d0,d1
	bne	bad
	addq.l	#4,a0
	add.l	#$01234567,d0
	dbra	d6,.cmp
	addq.l	#1,d7
	cmp.w	#16,d7
	bne	.round
	bra	pass
