| The head of the ROM of maggie.c: reset vectors, PARAM (kick.cpp), caches off and all vectors to unexp until run() says otherwise
	.text
	.globl	_start, unexp
_start:	.long	0x4000, start
PARAM:	.long	1
start:	move.w	#0x2700,%sr
	lea	0xdff000,%a4
	move.w	#0x7fff,0x9a(%a4)
	move.w	#0x7fff,0x9c(%a4)
	move.w	#0x7fff,0x96(%a4)
	move.b	#3,0xbfe201		| the ROM overlay off
	move.b	#2,0xbfe001
	cinva	%bc
	moveq	#0,%d0
	movec	%d0,%vbr
	movec	%d0,%dtt0
	movec	%d0,%dtt1
	movec	%d0,%itt0
	movec	%d0,%itt1
	lea	8,%a0
	move.w	#253,%d1
1:	move.l	#unexp,(%a0)+
	dbra	%d1,1b
	move.l	#0x80008000,%d0
	movec	%d0,%cacr
	jsr	run
	move.w	#0x0f0,0xdff180
2:	bra.s	2b
unexp:	move.l	2(%sp),0x410		| PC, format and vector
	clr.l	0x408
	clr.l	0x40c
	move.w	6(%sp),0x40e
	move.w	#0xf00,0xdff180
3:	bra.s	3b
