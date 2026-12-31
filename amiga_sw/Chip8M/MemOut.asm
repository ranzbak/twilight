; MemOut -- for test.sh only: take $200000-$7FFFFF out of exec's memory list, as Kickstart leaves the core.
; An entry that begins there goes; one that begins below $200000 (UAE makes Kickstart's own 8 MB large) ends at
; $200000 from now on, if nothing above it is in use.  Return code 0: done, 20: cannot.
	section	code,code
	move.l	4.w,a6
	moveq	#20,d7
	jsr	-132(a6)		; Forbid
	lea	322(a6),a0		; MemList
	move.l	(a0),a1
.l:	move.l	(a1),d0			; ln_Succ
	beq.s	.out
	move.l	20(a1),d1		; mh_Lower
	move.l	24(a1),d2		; mh_Upper
	cmp.l	#$800000,d1
	bcc.s	.next
	cmp.l	#$200000,d2
	bls.s	.next
	cmp.l	#$200000,d1
	bcs.s	.cut
	move.l	a1,a0
	jsr	-252(a6)		; Remove
	moveq	#0,d7
	bra.s	.out
.next:	move.l	d0,a1
	bra.s	.l
.cut:	lea	16(a1),a0		; mh_First: the last free piece
.f:	move.l	(a0),d0
	beq.s	.last
	move.l	d0,a0
	bra.s	.f
.last:	move.l	a0,d0
	cmp.l	#$200000,d0		; it must begin below and go to the end
	bcc.s	.out
	add.l	4(a0),d0
	cmp.l	d2,d0
	bne.s	.out
	sub.l	#$200000,d2
	sub.l	d2,4(a0)
	sub.l	d2,28(a1)		; mh_Free
	move.l	#$200000,24(a1)
	moveq	#0,d7
.out:	jsr	-138(a6)		; Permit
	move.l	d7,d0
	rts
