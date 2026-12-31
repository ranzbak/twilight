; loader.s - a 512 KB ROM that does for a test program what Kickstart's strap does with a boot block: chip RAM on, the chipset as Graphics leaves it for an
; empty screen, a vertical blank interrupt, a few bytes of exec and graphics.library that StingRay's start-up code calls, the program from the ROM to $70000,
; and a jump there with A5 = $70000 and A6 = ExecBase.  UAE and the simulation run the same image.  mkrom.py puts the program at $F81000.
; Not as under Kickstart: supervisor mode (it can do more than user mode, never less), caches off, no tasks, no other interrupts.
	org	$F80000
CUSTOM	equ	$DFF000
STACK	equ	$5000
BASE	equ	$5800			; ExecBase; its jump table is below it
GFX	equ	$6000
VIEW	equ	$6100			; the empty Copper list
	dc.l	STACK,start
	dcb.b	$D0-(*-$F80000),0
start:	move	#$2700,sr
	lea	CUSTOM,a4
	move.b	#3,$BFE201		; the ROM away from address 0
	move.b	#2,$BFE001
	move.w	#$7FFF,d0
	move.w	d0,$9A(a4)
	move.w	d0,$96(a4)
	move.w	d0,$9C(a4)
	move.b	#$7F,$BFED01		; no CIA interrupts
	move.b	#$7F,$BFDD00
	lea	8.w,a0			; every vector to an RTE, the level 3 one acknowledges
	lea	ignore(pc),a1
	moveq	#64-2-1,d1
.vec	move.l	a1,(a0)+
	dbf	d1,.vec
	lea	level3(pc),a1
	move.l	a1,$6C.w
; exec and graphics.library: every function returns at once
	lea	BASE-600,a0
	move.w	#600/6-1,d1
.lib	move.w	#$4EF9,(a0)+		; JMP
	move.l	#nothing,(a0)+
	dbf	d1,.lib
	move.l	#open,BASE-552+2
	lea	GFX-300,a0
	move.w	#300/6-1,d1
.gfx	move.w	#$4EF9,(a0)+
	move.l	#nothing,(a0)+
	dbf	d1,.gfx
	move.l	#tof,GFX-270+2
	move.l	#BASE,4.w
	move.l	#VIEW,GFX+$26		; copinit
	move.l	#VIEW,GFX+$32		; LOFlist
; the program
	lea	$F81000,a0
	move.l	-4(a0),d1		; its length
	lea	$70000,a1
	bra.s	.next			; (the simulation has it in place already and puts 0 here, sim/kick/kick.cpp)
.copy	movem.l	(a0)+,d2-d7/a2-a3
	movem.l	d2-d7/a2-a3,(a1)
	lea	32(a1),a1
	sub.l	#32,d1
.next	tst.l	d1
	bgt.s	.copy
; the chipset
	lea	VIEW,a0
	move.l	#$01000200,(a0)+	; BPLCON0
	moveq	#8-1,d1			; the sprite pointers at eight empty bytes, each frame
	move.w	#$120,d2
.spr	move.w	d2,(a0)+
	clr.w	(a0)+
	addq.w	#2,d2
	move.w	d2,(a0)+
	move.w	#VIEW-$20,(a0)+
	addq.w	#2,d2
	dbf	d1,.spr
	move.l	#$FFFFFFFE,(a0)+
	lea	regs(pc),a0
.reg	move.w	(a0)+,d1
	bmi.s	.set
	move.w	(a0)+,0(a4,d1.w)
	bra.s	.reg
.set	move.l	#VIEW,$80(a4)
	move.w	#$8000,$2A(a4)		; VPOSW: long frames
	move.w	d0,$88(a4)
.end	move.l	$004(a4),d1		; start at the end of a frame, so that both sides count alike
	and.l	#$1FF00,d1
	cmp.l	#$12B00,d1
	bne.s	.end
	move.w	#$83F0,$96(a4)
	move.w	#$C020,$9A(a4)
	move.w	#$2000,sr
; the program starts
	lea	$70000,a5
	move.l	4.w,a6
	lea	VIEW-$80,a1		; the IORequest
	jsr	(a5)
stay:	bra.s	stay

level3:	move.w	#$0070,CUSTOM+$9C
ignore:	rte
nothing: moveq	#0,d0
	rts
open:	move.l	#GFX,d0
	rts
tof:	btst	#0,CUSTOM+$05		; WaitTOF(): by the beam, the program may have the interrupts off
	bne.s	tof
.hi	btst	#0,CUSTOM+$05
	beq.s	.hi
	rts
regs:	dc.w	$02E,0,$08E,$2C81,$090,$2CC1,$092,$0038,$094,$00D0,$102,0,$104,$0024,$106,$0C00,$108,0,$10A,0,$1DC,$0020,$1FC,0
	dc.w	$180,0,-1
	dcb.b	$FFC-(*-$F80000),0
	dc.l	0			; mkrom.py: the length
