; Chip8M -- give AmigaOS the chip RAM at $200000-$7FFFFF (OSD, System: Chip RAM 8.0 MB; plan/complete/chip8m.md).
; Kickstart looks for chip RAM below $200000 only.  Before the memory goes into exec's list:
;  - nothing of the list lies there yet (then it is there already, or a Zorro II board's);
;  - it is memory: the three blocks of 2 MB differ, and none is a mirror of the lowest one;
;  - the blitter reaches it.  An Agnus with 2 MB reads elsewhere, and a screen there would show rubbish.
;    The test reads the new range and writes the low one: the other way round it would hit the low one in such an Agnus.
; exec keeps the low 2 MB as the first entry, so programs get addresses there until they are used up.  A reset
; forgets the entry; ExecBase->MaxLocMem stays, or every reset would be a cold start.
; From the first look at the list to the entry in it no other program runs (Forbid), so two copies cannot add it twice.  The
; blitter is taken before that: OwnBlitter may wait, and a wait ends a Forbid.
; An icon on the Workbench may start it too: then it says nothing.
; Return code: 0 it is in the list, 5 nothing added (below 10, or a script would end), 20 not Kickstart 2.04 or later.

_LVOForbid	equ	-132
_LVOPermit	equ	-138
_LVOFindTask	equ	-294
_LVOGetMsg	equ	-372
_LVOReplyMsg	equ	-378
_LVOWaitPort	equ	-384
_LVODisable	equ	-120
_LVOEnable	equ	-126
_LVOAllocMem	equ	-198
_LVOFreeMem	equ	-210
_LVOCloseLibrary equ	-414
_LVOTypeOfMem	equ	-534
_LVOOpenLibrary	equ	-552
_LVOAddMemList	equ	-618
_LVOCacheClearU	equ	-636
_LVOPutStr	equ	-948		; dos
_LVOWaitBlit	equ	-228		; graphics
_LVOOwnBlitter	equ	-456
_LVODisownBlitter equ	-462

BASE		equ	$200000
TOP		equ	$800000
BUFSIZE		equ	16
MEMB_CHIP	equ	1
pr_MsgPort	equ	$5C
pr_CLI		equ	$AC
ATTR		equ	$0303		; Kickstart 3.1's own for chip RAM: public, chip, local, 24-bit DMA

	section	code,code
start:	moveq	#20,d7
	move.l	4.w,a6
	sub.l	a1,a1
	jsr	_LVOFindTask(a6)
	move.l	d0,a4
	sub.l	a2,a2			; a2: the Workbench's start message, 0 from the Shell
	tst.l	pr_CLI(a4)
	bne.s	.shell
	lea	pr_MsgPort(a4),a0
	jsr	_LVOWaitPort(a6)
	lea	pr_MsgPort(a4),a0
	jsr	_LVOGetMsg(a6)
	move.l	d0,a2
.shell:	lea	dosname(pc),a1
	moveq	#37,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,d6
	beq	.x
	lea	gfxname(pc),a1
	moveq	#37,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,a5
	tst.l	d0
	beq	.dos

	exg	a5,a6
	jsr	_LVOOwnBlitter(a6)
	exg	a5,a6
	jsr	_LVOForbid(a6)
	moveq	#0,d7
	lea	BASE+$10000,a1
	jsr	_LVOTypeOfMem(a6)
	lea	wastxt(pc),a4
	btst	#MEMB_CHIP,d0
	bne	.say
	moveq	#5,d7
	lea	fasttxt(pc),a4
	tst.l	d0
	bne	.say
	bsr	ismem
	lea	notxt(pc),a4
	tst.l	d0
	beq	.say
	moveq	#BUFSIZE,d0
	move.l	#$10003,d1		; public, chip, clear
	jsr	_LVOAllocMem(a6)
	lea	nobuf(pc),a4
	tst.l	d0
	beq	.say
	move.l	d0,a3
	bsr	blit
	tst.l	d0
	bne.s	.add
	move.l	a3,a1
	moveq	#BUFSIZE,d0
	jsr	_LVOFreeMem(a6)
	lea	agntxt(pc),a4
	bra.s	.say
.add:	lea	memname(pc),a0		; the buffer stays: it holds the entry's name
	move.l	a3,a1
.n:	move.b	(a0)+,(a1)+
	bne.s	.n
	move.l	#TOP-BASE,d0
	move.l	#ATTR,d1
	moveq	#-10,d2
	lea	BASE,a0
	move.l	a3,a1
	jsr	_LVOAddMemList(a6)
	moveq	#0,d7
	lea	oktxt(pc),a4

.say:	jsr	_LVOPermit(a6)
	exg	a5,a6
	jsr	_LVODisownBlitter(a6)
	exg	a5,a6
	move.l	a2,d0
	bne.s	.mute			; no output from the Workbench
	exg	d6,a6
	move.l	a4,d1
	jsr	_LVOPutStr(a6)
	exg	d6,a6
.mute:	move.l	a5,a1
	jsr	_LVOCloseLibrary(a6)
.dos:	move.l	d6,a1
	jsr	_LVOCloseLibrary(a6)
.x:	move.l	a2,d0
	beq.s	.end
	jsr	_LVOForbid(a6)		; the Workbench unloads this code after the reply: not before the task has ended
	move.l	a2,a1
	jsr	_LVOReplyMsg(a6)
.end:	move.l	d7,d0
	rts

; d0 = 1: $210000, $410000 and $610000 hold three different long words, and $010000 does not change with them.
; What was there is put back.
ismem:	movem.l	d2-d5/a2-a3,-(sp)
	lea	BASE+$10000,a2
	lea	$400000+$10000,a3
	lea	$600000+$10000,a1
	lea	$10000,a0
	jsr	_LVODisable(a6)		; keeps all registers
	move.l	(a0),d5
	move.l	(a2),d2
	move.l	(a3),d3
	move.l	(a1),d4
	move.l	#$C0DE2468,(a2)
	move.l	#$3FA15B97,(a3)
	move.l	#$915E0D73,(a1)
	nop
	moveq	#0,d0
	cmp.l	(a0),d5
	bne.s	.no
	cmp.l	#$C0DE2468,(a2)
	bne.s	.no
	cmp.l	#$3FA15B97,(a3)
	bne.s	.no
	cmp.l	#$915E0D73,(a1)
	bne.s	.no
	moveq	#1,d0
.no:	move.l	d4,(a1)
	move.l	d3,(a3)
	move.l	d2,(a2)
	nop
	jsr	_LVOEnable(a6)
	movem.l	(sp)+,d2-d5/a2-a3
	rts

; d0 = 1: the blitter, which is ours, copies the last 16 bytes of the 8 MB to a3
blit:	movem.l	d2-d5/a2,-(sp)
	exg	a5,a6
	jsr	_LVOWaitBlit(a6)
	exg	a5,a6
	lea	TOP-BUFSIZE,a2
	movem.l	(a2),d2-d5
	lea	pattern(pc),a0
	move.l	a2,a1
	moveq	#BUFSIZE/4-1,d0
.p:	move.l	(a0)+,(a1)+
	dbf	d0,.p
	jsr	_LVOCacheClearU(a6)
	lea	$DFF000,a0
	move.l	#$09F00000,$40(a0)	; BLTCON0, 1: D = A
	move.l	#$FFFFFFFF,$44(a0)	; BLTAFWM, BLTALWM
	move.l	#0,$64(a0)		; BLTAMOD, BLTDMOD
	move.l	a2,$50(a0)		; BLTAPT
	move.l	a3,$54(a0)		; BLTDPT
	move.w	#(1<<6)|(BUFSIZE/2),$58(a0)
	exg	a5,a6
	jsr	_LVOWaitBlit(a6)
	exg	a5,a6
	jsr	_LVOCacheClearU(a6)
	movem.l	d2-d5,(a2)
	lea	pattern(pc),a0
	move.l	a3,a1
	moveq	#BUFSIZE/4-1,d1
	moveq	#0,d0
.c:	cmpm.l	(a0)+,(a1)+
	bne.s	.no
	dbf	d1,.c
	moveq	#1,d0
.no:	movem.l	(sp)+,d2-d5/a2
	rts

	cnop	0,4
pattern:	dc.l	$8D31A6C2,$5E097BF4,$13C8E25A,$F06D941B
dosname:	dc.b	"dos.library",0
gfxname:	dc.b	"graphics.library",0
memname:	dc.b	"chip memory",0
oktxt:		dc.b	"8 MB of chip RAM: 6 MB added",10,0
wastxt:		dc.b	"The chip RAM above 2 MB is there already, nothing changed",10,0
fasttxt:	dc.b	"Fast RAM lies at $200000, not chip RAM. Nothing added",10,0
notxt:		dc.b	"There is no chip RAM above 2 MB. OSD menu, System: Chip RAM 8.0 MB and Fast RAM maximum, then a reset",10,0
agntxt:		dc.b	"The blitter of this core does not reach the chip RAM above 2 MB. Nothing added",10,0
nobuf:		dc.b	"No free chip RAM for the test. Nothing added",10,0
		dc.b	"$VER: Chip8M 1.1 (31.12.2026)",0
