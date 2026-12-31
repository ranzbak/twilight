; restart.s - the Copper switches the DMA of each audio channel off and on again every frame, with different pauses.  The sample's words are numbered
; ($0101, $0202 ...), so that the log (S lines) tells which word a channel begins with.   run.sh takes restart.adf from own.sh
	include	"own.i"
	lea	samples(pc),a0		; 256 numbered words
	moveq	#0,d0
.fill	move.b	d0,(a0)+
	move.b	d0,(a0)+
	addq.b	#1,d0
	bne.s	.fill
	lea	samples(pc),a0
	lea	$A0(a4),a1
	moveq	#4-1,d1
.chan	move.l	a0,(a1)
	move.w	#256,4(a1)
	move.w	#PERIOD,6(a1)
	move.w	#64,8(a1)
	lea	$10(a1),a1
	dbf	d1,.chan
	lea	copper(pc),a0
	move.l	a0,$80(a4)
	move.w	d0,$88(a4)
	move.w	#$828F,$96(a4)
stay:	bra.s	stay
OFFON	macro				; channel bit, line off, line on, colour clock
	dc.w	(\2<<8)|\4|1,$FFFE,$096,\1
	dc.w	(\3<<8)|\4|1,$FFFE,$096,$8000|\1
	endm
copper:	OFFON	1,$40,$50,$40		; a pause of 16 lines
	OFFON	2,$60,$62,$40		; 2 lines
	OFFON	4,$70,$71,$40		; 1 line
	OFFON	8,$80,$80,$40		; at once
	OFFON	1,$A0,$A0,$08		; the same around the DMA slots
	OFFON	2,$B0,$B1,$08
	OFFON	4,$C0,$C2,$08
	OFFON	8,$D0,$E0,$08
	dc.w	$FFFF,$FFFE
samples:
