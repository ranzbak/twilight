; SPDX-License-Identifier: GPL-2.0-only
; chip8m.s - amiga_sw/Chip8M/Chip8M.asm itself in a ROM of our own, on the real chipset (chip8m.sh puts the program behind this file): a
; few vectors of exec, dos and graphics that count and check.  WANTED: 1 the memory must be added, 2 refused, no memory there,
; 3 refused, the blitter does not reach it (a Zorro II board, configured to $200000 here).  WB=1: started from the Workbench.
; COLOR00: $0F0 right, $F00 wrong, with the record at $400 (expected, read: return code; address: the text)
LIB	equ	$2000
PROC	equ	$2800
ADDED	equ	$500		; calls of AddMemList
TEXT	equ	$504		; the text, 0: none
NEST	equ	$508		; Forbid minus Permit
BLIT	equ	$50C		; OwnBlitter minus DisownBlitter
REPLY	equ	$510		; calls of ReplyMsg
MSG	equ	$2900
	org	$F80000
	dc.l	$4000,go
PARAM:	dc.l	1
	org	$F80100
go:	move.w	#$2700,sr
	lea	$DFF000,a4
	move.w	#$7FFF,$9A(a4)
	move.w	#$7FFF,$96(a4)
	move.b	#3,$BFE201		; the ROM overlay off
	move.b	#2,$BFE001
	cinva	bc
	moveq	#0,d0
	movec	d0,vbr
	movec	d0,dtt0
	movec	d0,dtt1
	movec	d0,itt0
	movec	d0,itt1
	lea	8.w,a0
	move.w	#253,d1
.v:	move.l	#wrong,(a0)+
	dbf	d1,.v
	lea	$400.w,a0
	moveq	#$120/4-1,d1
.z:	clr.l	(a0)+
	dbf	d1,.z
	move.l	#$80008000,d0
	movec	d0,cacr
	move.w	#$8240,$96(a4)		; blitter DMA
	move.b	$E80000,d0
	and.b	#$E0,d0
	cmp.b	#$E0,d0
	bne.s	.nob
	move.b	#$00,$E8004A
	move.b	#$20,$E80048
.nob:	lea	LIB.w,a6
	move.l	a6,4.w
	lea	LIB-6.w,a0		; one base for the three libraries; a vector that is not named below: wrong
	move.w	#$400/6-1,d1
.j:	move.w	#$4EF9,(a0)
	move.l	#wrong,2(a0)
	subq.l	#6,a0
	dbf	d1,.j
vec	macro
	move.l	#\2,LIB-\1+2.w
	endm
	vec	120,rt			; Disable, Enable
	vec	126,rt
	vec	132,forbid
	vec	138,permit
	vec	198,alloc
	vec	210,rt			; FreeMem
	vec	294,task
	vec	372,getmsg
	vec	378,reply
	vec	384,rt			; WaitPort
	vec	414,rt			; CloseLibrary
	vec	534,typ
	vec	552,openl
	vec	618,addm
	vec	636,ccl
	vec	948,puts
	vec	228,wblit
	vec	456,own
	vec	462,disown
	move.l	#1-WB,PROC+$AC.w
	jsr	start
	moveq	#WB,d1			; the message goes back once, with the CPU still ours; and nothing else is left behind
	cmp.l	REPLY.w,d1
	bne	wrong
	cmp.l	NEST.w,d1
	bne	wrong
	tst.l	BLIT.w
	bne	wrong
	ifeq	WANTED-1
	moveq	#0,d1
	moveq	#1,d2
	lea	oktxt,a0
	else
	moveq	#5,d1
	moveq	#0,d2
	ifeq	WANTED-2
	lea	notxt,a0
	else
	lea	agntxt,a0
	endif
	endif
	ifne	WB
	sub.l	a0,a0
	endif
	move.l	d1,$408.w		; expected
	move.l	d0,$40C.w		; read
	move.l	TEXT.w,$410.w
	cmp.l	d1,d0
	bne.s	fl
	cmp.l	ADDED.w,d2
	bne.s	fl
	cmp.l	TEXT.w,a0
	bne.s	fl
	cpusha	bc
	move.w	#$0F0,$DFF180
	bra.s	*
wrong:	move.l	#$DDDD,$40C.w
fl:	cpusha	bc
	move.w	#$F00,$DFF180
	bra.s	*

rt:	rts
forbid:	addq.l	#1,NEST.w
	rts
permit:	subq.l	#1,NEST.w
	rts
own:	tst.l	NEST.w			; it may wait
	bne.s	wrong
	addq.l	#1,BLIT.w
	rts
disown:	subq.l	#1,BLIT.w
	rts
task:	move.l	#PROC,d0
	rts
getmsg:	move.l	#MSG,d0
	rts
reply:	cmp.l	#MSG,a1
	bne.s	wrong
	addq.l	#1,REPLY.w
	rts
alloc:	lea	$3000.w,a0
	move.l	a0,d0
	clr.l	(a0)+
	clr.l	(a0)+
	clr.l	(a0)+
	clr.l	(a0)
	rts
typ:	cmp.l	#1,NEST.w		; the look at the list and the entry: under one Forbid
	bne	wrong
	moveq	#0,d0
	rts
openl:	move.l	a6,d0
	rts
addm:	cmp.l	#1,NEST.w
	bne	wrong
	addq.l	#1,ADDED.w
	cmp.l	#$600000,d0
	bne	wrong
	cmp.l	#$200000,a0
	bne	wrong
	rts
ccl:	cpusha	bc
	rts
puts:	move.l	d1,TEXT.w
	rts
wblit:	tst.w	$DFF002
.w:	btst	#6,$DFF002
	bne.s	.w
	rts
