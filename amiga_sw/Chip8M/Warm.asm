; Warm -- for test.sh only: the first time a reset, the second time (after it) say whether exec kept its base.
; CoolCapture carries the mark: exec calls it at a warm start and forgets it at a cold one.
MARK	equ	$100			; user vectors: 'rts' for exec to call
	section	code,code
	move.l	4.w,a6
	cmp.l	#MARK,46(a6)		; CoolCapture
	beq.s	.warm
	jsr	-120(a6)		; Disable
	move.w	#$4E75,MARK
	move.l	#MARK,46(a6)
	lea	34(a6),a0		; SoftVer to ChkSum
	moveq	#(82-34)/2-1,d1
	moveq	#0,d0
.s:	add.w	(a0)+,d0
	dbf	d1,.s
	not.w	d0
	move.w	d0,82(a6)
	jsr	-726(a6)		; ColdReboot
.warm:	lea	dosname(pc),a1
	moveq	#37,d0
	jsr	-552(a6)		; OpenLibrary
	move.l	d0,a6
	lea	text(pc),a0
	move.l	a0,d1
	jsr	-948(a6)		; PutStr
	moveq	#0,d0
	rts
dosname: dc.b	"dos.library",0
text:	dc.b	"after a warm start",10,0
