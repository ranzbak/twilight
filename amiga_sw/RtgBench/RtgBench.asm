; RtgBench -- how fast the RTG card fills, scrolls and blits (README.md).
;
;   RtgBench [MODEID=<hex>] [DEPTH=<n>] [SECS=<n>] [ACCEL] [SOFT] [OLDPUSH]
;
; Opens a 640 x 480 screen on the RTG board (Picasso96's best 640x480 mode of
; DEPTH bits, default 8, or MODEID) and times each test for SECS seconds
; (default 1) with timer.device's E clock, through graphics.library as any
; program draws: RectFill 16x16, 64x64, 256x256 and 640x480; ScrollRaster of
; the whole screen by one line and by 8 pixels; BltBitMap 256x256 within the
; screen.  Then the CPU alone writes and reads the whole screen (inside
; p96LockBitMap), the memory's own rate.
;
; minimig.card 0.3 and later keep counters and a switch (CARD_BLTSTATS in
; minimig.card.asm): the tests run once with the engine and once with every
; hook sent to Picasso96's own routine, and each line shows how many calls
; reached the engine, why the others did not, the waits and the cache pushes.
; ACCEL or SOFT runs one of the two; OLDPUSH runs the engine pass with the
; card's push rule of 0.2.  An older card: one pass, as installed.
;
; -DVAMOS=1 (test_rtgbench.sh): no screen, no timer; each test reports a
; synthetic count, so the arithmetic and the output can be checked on a PC.

	machine	68040

	include	exec/types.i
	include	exec/libraries.i
	include	exec/io.i
	include	devices/timer.i
	include	graphics/rastport.i
	include	intuition/screens.i
	include	lvo/exec_lib.i
	include	lvo/dos_lib.i
	include	lvo/graphics_lib.i
	include	lvo/intuition_lib.i
	include	lvo/timer_lib.i

; Picasso96API.library (Picasso96Develop/Include: lvo_p96.i, Picasso96.i)
_LVOp96GetBitMapAttr	equ	-$2A
_LVOp96LockBitMap	equ	-$30
_LVOp96UnlockBitMap	equ	-$36
_LVOp96BestModeIDTagList equ	-$3C
P96BIDTAG_FormatsAllowed equ	TAG_USER+96+1
P96BIDTAG_NominalWidth	equ	TAG_USER+96+3
P96BIDTAG_NominalHeight	equ	TAG_USER+96+4
P96BIDTAG_Depth		equ	TAG_USER+96+5
P96BMA_BYTESPERPIXEL	equ	5
P96BMA_ISP96		equ	8
P96BMA_ISONBOARD	equ	9
RGBFF_CLUT		equ	2

; minimig.card's block (minimig.card.asm, BltStats)
CARD_BLTSTATS	equ	$38		; CARD_SIZEOF: the long after the card base
BS_MAGIC	equ	0		; 'RTGB'
BS_HOOKED	equ	6		; word: 1 = the engine hooks are installed
BS_CTL		equ	8		; bit 0 SOFT, bit 1 OLDPUSH
BS_CNT		equ	16
NCNT		equ	18
CTL_SOFT	equ	1
CTL_OLDPUSH	equ	2

SCRW		equ	640
SCRH		equ	480
MAXBATCH	equ	4096
SIGBREAKF_CTRL_C equ	1<<12

	section	code,code
start:	movem.l	d2-d7/a2-a6,-(sp)
	move.l	4.w,a6
	move.l	a6,sysbase
	moveq	#10,d0
	move.l	d0,rc
	lea	dosname(pc),a1
	moveq	#37,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,dosbase
	beq	.exit
	move.l	d0,a6
	lea	template(pc),a0
	move.l	a0,d1
	move.l	#argv,d2
	moveq	#0,d3
	jsr	_LVOReadArgs(a6)
	move.l	d0,rdargs
	bne.s	.args
	lea	msg_usage(pc),a0
	bsr	puts
	bra.s	.close
.args:	bsr	parse
	bne.s	.close
	bsr	setup
	bne.s	.free
	bsr	header
	bsr	passes
	bne.s	.free
	clr.l	rc
.free:	bsr	cleanup
.close:	move.l	dosbase,a6
	move.l	rdargs,d1
	beq.s	.nofa
	jsr	_LVOFreeArgs(a6)
.nofa:	move.l	sysbase,a6
	move.l	dosbase,a1
	jsr	_LVOCloseLibrary(a6)
.exit:	move.l	rc,d0
	movem.l	(sp)+,d2-d7/a2-a6
	rts

;---------------------------------------------------------------- arguments
; -> d0 = 0 (Z set) when the options are good, else prints why
parse:	move.l	#INVALID_ID,modeid
	move.l	argv,d0			; MODEID: hex, "$" or "0x" allowed
	beq.s	.dp
	move.l	d0,a0
	bsr	hexnum
	bne	.badmode
	move.l	d0,modeid
.dp:	moveq	#8,d0
	move.l	argv+4,d1
	beq.s	.dv
	move.l	d1,a0
	move.l	(a0),d0
.dv:	lea	depths(pc),a0
.dl:	move.w	(a0)+,d1
	beq	.baddepth
	cmp.w	d1,d0
	bne.s	.dl
	move.l	d0,depth
	moveq	#1,d0
	move.l	argv+8,d1
	beq.s	.sv
	move.l	d1,a0
	move.l	(a0),d0
.sv:	tst.l	d0
	beq.s	.badsecs
	cmp.l	#60,d0
	bhi.s	.badsecs
	move.l	d0,secs
	tst.l	argv+12
	sne	only_accel
	tst.l	argv+16
	sne	only_soft
	tst.l	argv+20
	sne	oldpush
	moveq	#0,d0
	rts
.badmode:
	lea	msg_badmode(pc),a0
	bra.s	.bad
.baddepth:
	lea	msg_baddepth(pc),a0
	bra.s	.bad
.badsecs:
	lea	msg_badsecs(pc),a0
.bad:	bsr	puts
	moveq	#-1,d0
	rts

; a0 = string -> d0 value, Z set when it was a hex number
hexnum:	moveq	#0,d0
	moveq	#0,d1			; digits seen
	cmp.b	#'$',(a0)
	bne.s	.0x
	addq.l	#1,a0
	bra.s	.l
.0x:	cmp.b	#'0',(a0)
	bne.s	.l
	move.b	1(a0),d2
	or.b	#$20,d2
	cmp.b	#'x',d2
	bne.s	.l
	addq.l	#2,a0
.l:	move.b	(a0)+,d2
	beq.s	.end
	or.b	#$20,d2			; (digits stay digits)
	sub.b	#'0',d2
	cmp.b	#9,d2
	bls.s	.dig
	sub.b	#'a'-'0'-10,d2
	cmp.b	#10,d2
	blo.s	.bad
	cmp.b	#15,d2
	bhi.s	.bad
.dig:	cmp.l	#8,d1
	beq.s	.bad
	lsl.l	#4,d0
	or.b	d2,d0
	addq.l	#1,d1
	bra.s	.l
.end:	tst.l	d1
	beq.s	.bad
	cmp.b	d0,d0			; Z
	rts
.bad:	moveq	#-1,d1			; not Z
	rts

;---------------------------------------------------------------- setup
; -> d0 = 0 (Z set) when the screen is open
setup:	movem.l	d2/a2/a6,-(sp)
	move.l	sysbase,a6
	ifd	VAMOS			; (vamos refuses a library named .card)
	lea	fakestats,a0
	move.l	a0,stats
	move.l	#709379,efreq
	moveq	#1,d0
	move.l	d0,bpp
	move.l	d0,onboard
	cmp.l	#INVALID_ID,modeid
	bne.s	.vm
	move.l	#$50021000,modeid
.vm:	moveq	#0,d0
	bra	.x
	else
	lea	cardname(pc),a1		; the card, when it is loaded (by rtg.library)
	moveq	#0,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,cardbase
	beq.s	.nocard
	move.l	d0,a0
	cmp.w	#CARD_BLTSTATS+4,LIB_POSSIZE(a0)
	blo.s	.nocard
	move.l	CARD_BLTSTATS(a0),d0
	beq.s	.nocard
	move.l	d0,a1
	cmp.l	#'RTGB',BS_MAGIC(a1)
	bne.s	.nocard
	move.l	d0,stats
.nocard:
	lea	gfxname(pc),a1
	moveq	#39,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,gfxbase
	beq	.nolib
	lea	intname(pc),a1
	moveq	#39,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,intbase
	beq	.nolib
	lea	p96name(pc),a1
	moveq	#2,d0
	jsr	_LVOOpenLibrary(a6)
	move.l	d0,p96base
	beq	.nop96
	lea	timername(pc),a0
	moveq	#UNIT_MICROHZ,d0
	lea	ioreq,a1
	moveq	#0,d1
	jsr	_LVOOpenDevice(a6)
	tst.l	d0
	bne	.notimer
	move.l	ioreq+IO_DEVICE,timerbase
	lea	ev0,a0
	bsr	eclock
	move.l	d0,efreq

	move.l	modeid,d0		; the mode
	cmp.l	#INVALID_ID,d0
	bne.s	.open
	move.l	depth,bidtags+20
	lea	bidtags,a0
	cmp.l	#8,depth
	beq.s	.bid
	clr.l	bidtags+24		; any pixel format above 8 bits
.bid:	move.l	p96base,a6
	jsr	_LVOp96BestModeIDTagList(a6)
	move.l	d0,modeid
	cmp.l	#INVALID_ID,d0
	beq	.nomode
.open:	move.l	d0,scrtags+4
	move.l	depth,scrtags+28
	move.l	intbase,a6
	sub.l	a0,a0
	lea	scrtags,a1
	jsr	_LVOOpenScreenTagList(a6)
	move.l	d0,screen
	beq	.noscreen
	move.l	d0,a0
	lea	sc_RastPort(a0),a0
	move.l	a0,rp
	move.l	rp_BitMap(a0),a2
	move.l	a2,bm
	move.l	p96base,a6
	move.l	a2,a0
	moveq	#P96BMA_ISP96,d0
	jsr	_LVOp96GetBitMapAttr(a6)
	tst.l	d0
	beq	.notrtg
	move.l	a2,a0
	moveq	#P96BMA_ISONBOARD,d0
	jsr	_LVOp96GetBitMapAttr(a6)
	move.l	d0,onboard
	move.l	a2,a0
	moveq	#P96BMA_BYTESPERPIXEL,d0
	jsr	_LVOp96GetBitMapAttr(a6)
	move.l	d0,bpp
	moveq	#0,d0
	bra.s	.x
.nolib:	lea	msg_nolib(pc),a0
	bra.s	.fail
.nop96:	lea	msg_nop96(pc),a0
	bra.s	.fail
.notimer:
	clr.l	timerbase
	lea	msg_notimer(pc),a0
	bra.s	.fail
.nomode:
	lea	msg_nomode(pc),a0
	bra.s	.fail
.noscreen:
	lea	msg_noscreen(pc),a0
	bra.s	.fail
.notrtg:
	lea	msg_notrtg(pc),a0
	endc
.fail:	lea	modeid,a1
	bsr	printf
	moveq	#-1,d0
.x:	movem.l	(sp)+,d2/a2/a6
	rts

; puts the switch back (always), closes what setup opened
cleanup:
	movem.l	a6,-(sp)
	move.l	stats,d0
	beq.s	.nos
	move.l	d0,a0
	clr.l	BS_CTL(a0)
.nos:	move.l	sysbase,a6
	move.l	cardbase,d0
	beq.s	.nc
	move.l	d0,a1
	jsr	_LVOCloseLibrary(a6)
.nc:	move.l	screen,d0
	beq.s	.nscr
	move.l	intbase,a6
	move.l	d0,a0
	jsr	_LVOCloseScreen(a6)
	move.l	sysbase,a6
.nscr:	tst.l	timerbase
	beq.s	.nt
	lea	ioreq,a1
	jsr	_LVOCloseDevice(a6)
.nt:	lea	p96base,a0
	bsr.s	closelib
	lea	intbase,a0
	bsr.s	closelib
	lea	gfxbase,a0
	bsr.s	closelib
	movem.l	(sp)+,a6
	rts
closelib:
	move.l	(a0),d0
	beq.s	.x
	move.l	d0,a1
	jsr	_LVOCloseLibrary(a6)
.x:	rts

;---------------------------------------------------------------- report
header:	lea	args,a1
	move.l	modeid,(a1)
	move.l	#SCRW,4(a1)
	move.l	#SCRH,8(a1)
	move.l	bpp,12(a1)
	lea	s_yes(pc),a0
	tst.l	onboard
	bne.s	.ob
	lea	s_no(pc),a0
.ob:	move.l	a0,16(a1)
	move.l	efreq,20(a1)
	move.l	secs,24(a1)
	lea	fmt_hdr(pc),a0
	bsr	printf
	move.l	cardbase,d0
	beq.s	.nocard
	move.l	d0,a0
	move.l	LIB_IDSTRING(a0),(a1)
	lea	fmt_card(pc),a0
	bsr	printf
	move.l	stats,d0
	beq.s	.old
	move.l	d0,a0
	tst.w	BS_HOOKED(a0)
	lea	msg_hooked(pc),a0
	bne.s	.p
	lea	msg_nohooks(pc),a0
	bra.s	.p
.old:	lea	msg_oldcard(pc),a0
	bra.s	.p
.nocard:
	lea	msg_nocard(pc),a0
.p:	bra	puts

;---------------------------------------------------------------- the passes
; -> d0 = 0 (Z set) when every test ran (not broken off with CTRL-C)
passes:	movem.l	d2/a2,-(sp)
	move.l	stats,d0
	bne.s	.ab
	lea	msg_pass_inst(pc),a0	; no switch: the card as installed
	bsr	puts
	lea	tests_gfx(pc),a2
	bsr	runtable
	bne.s	.x
	bra.s	.cpu
.ab:	tst.b	only_soft
	beq.s	.acc
	tst.b	only_accel
	beq.s	.soft
.acc:	moveq	#0,d2
	lea	msg_pass_eng(pc),a0
	tst.b	oldpush
	beq.s	.a1
	moveq	#CTL_OLDPUSH,d2
	lea	msg_pass_old(pc),a0
.a1:	bsr	puts
	bsr	setctl
	lea	tests_gfx(pc),a2
	bsr	runtable
	bne.s	.x
	tst.b	only_accel
	beq.s	.soft
	tst.b	only_soft
	beq.s	.cpu
.soft:	moveq	#CTL_SOFT,d2
	bsr	setctl
	lea	msg_pass_soft(pc),a0
	bsr	puts
	lea	tests_gfx(pc),a2
	bsr	runtable
	bne.s	.x
.cpu:	moveq	#0,d2
	bsr	setctl
	lea	msg_pass_cpu(pc),a0
	bsr	puts
	lea	tests_cpu(pc),a2
	bsr	runtable
.x:	movem.l	(sp)+,d2/a2
	rts

setctl:	move.l	stats,d0		; d2 = the switch bits
	beq.s	.x
	move.l	d0,a0
	move.l	d2,BS_CTL(a0)
.x:	rts

; a2 = table -> d0 = 0 (Z set), or -1 for CTRL-C
runtable:
	movem.l	a4/a6,-(sp)
	move.l	a2,a4
.l:	tst.l	(a4)
	beq.s	.done
	move.l	sysbase,a6
	moveq	#0,d0
	move.l	#SIGBREAKF_CTRL_C,d1
	jsr	_LVOSetSignal(a6)
	and.l	#SIGBREAKF_CTRL_C,d0
	bne.s	.brk
	bsr	runtest
	add.w	#T_SIZE,a4
	bra.s	.l
.brk:	lea	msg_break(pc),a0
	bsr	puts
	moveq	#-1,d0
	bra.s	.x
.done:	moveq	#0,d0
.x:	movem.l	(sp)+,a4/a6
	rts

;---------------------------------------------------------------- one test
; a4 = the table entry: T_NAME, T_OP, four word parameters, T_PIX pixels an op
T_NAME	equ	0
T_OP	equ	4
T_P	equ	8
T_PIX	equ	16
T_SIZE	equ	20

runtest:
	movem.l	d2-d7/a2-a6,-(sp)
	lea	cnt0,a0
	bsr	snap
	ifd	VAMOS
	addq.l	#1,vseq			; synthetic: ops, ticks and counters
	move.l	vseq,d0
	mulu.w	#37,d0
	add.l	#1000,d0
	move.l	d0,d6
	move.l	vseq,d0
	mulu.w	#1234,d0
	add.l	#709379,d0
	move.l	d0,ticks
	lea	fakestats+BS_CNT,a0
	moveq	#NCNT-1,d1
	moveq	#0,d2
.vf:	move.l	vseq,d0
	mulu.w	#100,d0
	add.l	d2,d0
	add.l	d0,(a0)+
	addq.l	#1,d2
	dbf	d1,.vf
	else
	clr.l	iter
	move.l	secs,d0
	mulu.l	efreq,d0
	move.l	d0,target
	lea	ev0,a0
	bsr	eclock
	moveq	#1,d5			; ops a batch: doubles while short
	moveq	#0,d6			; ops
.batch:	move.l	d5,d4
	subq.l	#1,d4
.op:	move.l	T_OP(a4),a0
	jsr	(a0)
	addq.l	#1,iter
	dbf	d4,.op
	add.l	d5,d6
	bsr	elapsed
	cmp.l	target,d0
	bhs.s	.done
	move.l	target,d1
	lsr.l	#3,d1
	cmp.l	d1,d0			; past an eighth: keep the batch
	bhs.s	.batch
	cmp.l	#MAXBATCH,d5
	bhs.s	.batch
	add.l	d5,d5
	bra.s	.batch
.done:	move.l	gfxbase,a6		; the last blit done: Picasso96 waits for
	move.l	rp,a1			; the engine before the CPU reads the board
	moveq	#0,d0
	moveq	#0,d1
	jsr	_LVOReadPixel(a6)
	bsr	elapsed
	move.l	d0,ticks
	endc
	move.l	d6,ops
	lea	cnt1,a0
	bsr	snap
	bsr	report
	movem.l	(sp)+,d2-d7/a2-a6
	rts

; a0 = EClockVal -> d0 the E clock rate
eclock:	move.l	a6,-(sp)
	move.l	timerbase,a6
	jsr	_LVOReadEClock(a6)
	move.l	(sp)+,a6
	rts

; -> d0 = E clock ticks since ev0
elapsed:
	lea	ev1,a0
	bsr.s	eclock
	move.l	ev1+EV_LO,d0
	sub.l	ev0+EV_LO,d0
	rts

; a0 = NCNT longs: the card's counters now (zeros without them)
snap:	move.l	stats,d0
	moveq	#NCNT-1,d1
	tst.l	d0
	beq.s	.z
	move.l	d0,a1
	add.w	#BS_CNT,a1
.c:	move.l	(a1)+,(a0)+
	dbf	d1,.c
	rts
.z:	clr.l	(a0)+
	dbf	d1,.z
	rts

; one line for the test in a4: ops, ticks, cnt0, cnt1
report:	movem.l	d2-d3/a2,-(sp)
	move.l	T_NAME(a4),args
	lea	args+4,a1
	move.l	efreq,d2		; ops x 100 x E / ticks: ops a second x 100
	mulu.l	#100,d2
	move.l	ops,d0
	mulu.l	d2,d1:d0
	move.l	ticks,d2
	bne.s	.t
	moveq	#1,d2
.t:	divu.l	d2,d1:d0
	move.l	d0,d3
	bsr	hund
	move.l	T_PIX(a4),d0		; x bytes an op / 10^6: MB/s x 100
	mulu.l	bpp,d0
	mulu.l	d3,d1:d0
	divu.l	#1000000,d1:d0
	bsr	hund
	move.l	ops,(a1)+
	move.l	ticks,d0		; seconds x 100
	mulu.l	#100,d1:d0
	divu.l	efreq,d1:d0
	bsr	hund
	lea	args,a1
	lea	fmt_line(pc),a0
	bsr	printf
	tst.l	stats
	beq.s	.x
	lea	cnt0,a0			; the counters' differences
	lea	cnt1,a2
	lea	args,a1
	moveq	#NCNT-1,d1
.d:	move.l	(a2)+,d0
	sub.l	(a0)+,d0
	move.l	d0,(a1)+
	dbf	d1,.d
	lea	args,a1
	lea	fmt_cnt1(pc),a0
	bsr	printf
	lea	args+4*10,a1
	lea	fmt_cnt2(pc),a0
	bsr	printf
.x:	movem.l	(sp)+,d2-d3/a2
	rts
; d0 = value x 100 -> (a1)+ whole, (a1)+ hundredths
hund:	divul.l	#100,d1:d0
	move.l	d0,(a1)+
	move.l	d1,(a1)+
	rts

;---------------------------------------------------------------- the ops
; Each: a4 = the table entry, iter = the op's number; keeps d2-d7/a2-a5.
op_fill:
	movem.l	d2-d3/a6,-(sp)
	move.l	gfxbase,a6
	move.l	rp,a1
	move.l	iter,d0
	and.l	#255,d0			; a new pen each time
	jsr	_LVOSetAPen(a6)
	move.l	rp,a1
	movem.w	T_P(a4),d0-d3		; x, y, width, height
	add.l	d0,d2
	subq.l	#1,d2
	add.l	d1,d3
	subq.l	#1,d3
	jsr	_LVORectFill(a6)
	movem.l	(sp)+,d2-d3/a6
	rts

op_scroll:
	movem.l	d2-d5/a6,-(sp)
	move.l	gfxbase,a6
	move.l	rp,a1
	movem.w	T_P(a4),d0-d1		; dx, dy
	moveq	#0,d2
	moveq	#0,d3
	move.l	#SCRW-1,d4
	move.l	#SCRH-1,d5
	jsr	_LVOScrollRaster(a6)
	movem.l	(sp)+,d2-d5/a6
	rts

op_blit:
	movem.l	d2-d7/a2/a6,-(sp)
	move.l	gfxbase,a6
	move.l	bm,a0
	move.l	a0,a1
	movem.w	T_P(a4),d0-d3		; source x, y, destination x, y
	move.l	#256,d4
	move.l	d4,d5
	move.l	#$c0,d6			; copy
	moveq	#-1,d7			; every plane
	sub.l	a2,a2
	jsr	_LVOBltBitMap(a6)
	movem.l	(sp)+,d2-d7/a2/a6
	rts

; the CPU over the whole screen, longwords, four a loop: T_P = 0 write, 1 read
op_cpu:	movem.l	d2-d5/a2/a6,-(sp)
	move.l	p96base,a6
	clr.l	ri
	move.l	bm,a0
	lea	ri,a1
	moveq	#12,d0			; struct RenderInfo
	jsr	_LVOp96LockBitMap(a6)
	move.l	d0,d5
	beq.s	.x			; (no lock: nothing done)
	move.l	ri,d0
	beq.s	.unl
	move.l	d0,a0
	moveq	#0,d4
	move.w	ri+4,d4			; BytesPerRow
	move.l	bpp,d3
	mulu.w	#SCRW/16,d3		; loops a row: 640 x bpp / 16 bytes
	subq.l	#1,d3
	move.l	#SCRH-1,d2
	move.l	iter,d0
	tst.w	T_P(a4)
	bne.s	.rd
.wr:	move.l	a0,a2
	move.l	d3,d1
.w:	move.l	d0,(a2)+
	move.l	d0,(a2)+
	move.l	d0,(a2)+
	move.l	d0,(a2)+
	dbf	d1,.w
	add.l	d4,a0
	dbf	d2,.wr
	bra.s	.unl
.rd:	move.l	a0,a2
	move.l	d3,d1
.r:	add.l	(a2)+,d0
	add.l	(a2)+,d0
	add.l	(a2)+,d0
	add.l	(a2)+,d0
	dbf	d1,.r
	add.l	d4,a0
	dbf	d2,.rd
.unl:	move.l	bm,a0
	move.l	d5,d0
	jsr	_LVOp96UnlockBitMap(a6)
.x:	movem.l	(sp)+,d2-d5/a2/a6
	rts

;---------------------------------------------------------------- output
; a0 = format, a1 = arguments; keeps every register
printf:	movem.l	d0-d2/a0-a1/a6,-(sp)
	move.l	dosbase,a6
	move.l	a0,d1
	move.l	a1,d2
	jsr	_LVOVPrintf(a6)
	movem.l	(sp)+,d0-d2/a0-a1/a6
	rts
puts:	move.l	a1,-(sp)
	lea	args,a1
	bsr.s	printf
	move.l	(sp)+,a1
	rts

;---------------------------------------------------------------- data
	cnop	0,4
tests_gfx:
	dc.l	n_f16,op_fill
	dc.w	1,1,16,16
	dc.l	16*16
	dc.l	n_f64,op_fill
	dc.w	1,1,64,64
	dc.l	64*64
	dc.l	n_f256,op_fill
	dc.w	1,1,256,256
	dc.l	256*256
	dc.l	n_ffull,op_fill
	dc.w	0,0,SCRW,SCRH
	dc.l	SCRW*SCRH
	dc.l	n_sy,op_scroll
	dc.w	0,1,0,0
	dc.l	SCRW*SCRH
	dc.l	n_sx,op_scroll
	dc.w	8,0,0,0
	dc.l	SCRW*SCRH
	dc.l	n_blit,op_blit
	dc.w	0,0,321,201
	dc.l	256*256
	dc.l	0
tests_cpu:
	dc.l	n_cwr,op_cpu
	dc.w	0,0,0,0
	dc.l	SCRW*SCRH
	dc.l	n_crd,op_cpu
	dc.w	1,0,0,0
	dc.l	SCRW*SCRH
	dc.l	0

depths:	dc.w	8,15,16,24,32,0

dosname: dc.b	"dos.library",0
gfxname: dc.b	"graphics.library",0
intname: dc.b	"intuition.library",0
p96name: dc.b	"Picasso96API.library",0
timername: dc.b	"timer.device",0
cardname: dc.b	"minimig.card",0
template: dc.b	"MODEID/K,DEPTH/K/N,SECS/K/N,ACCEL/S,SOFT/S,OLDPUSH/S",0
n_f16:	dc.b	"RectFill 16x16",0
n_f64:	dc.b	"RectFill 64x64",0
n_f256:	dc.b	"RectFill 256x256",0
n_ffull: dc.b	"RectFill 640x480",0
n_sy:	dc.b	"ScrollRaster 640x480 dy=1",0
n_sx:	dc.b	"ScrollRaster 640x480 dx=8",0
n_blit:	dc.b	"BltBitMap 256x256",0
n_cwr:	dc.b	"CPU write 640x480",0
n_crd:	dc.b	"CPU read 640x480",0
s_yes:	dc.b	"yes",0
s_no:	dc.b	"NO",0
fmt_hdr: dc.b	"RtgBench: mode $%08lx %ldx%ld, %ld byte(s) a pixel, bitmap on the board: %s,"
	dc.b	" E clock %ld Hz, %ld s a test",10,0
fmt_card: dc.b	"card: %s",10,0
fmt_line: dc.b	"%-26s %6ld.%02ld ops/s %4ld.%02ld MB/s  (%ld ops in %ld.%02ld s)",10,0
fmt_cnt1: dc.b	"   calls/engine: FillRect %ld/%ld InvertRect %ld/%ld BlitRect %ld/%ld"
	dc.b	" NoMask %ld/%ld; WaitBlitter %ld, busy polls %ld",10,0
fmt_cnt2: dc.b	"   push: CPUSHA %ld, CPUSHL lines %ld; software because of: switch %ld"
	dc.b	" mask %ld format %ld small %ld wide %ld vram %ld",10,0
msg_hooked: dc.b "card counters: yes, engine hooks installed",10,0
msg_nohooks: dc.b "card counters: yes, but the engine hooks are NOT installed (no engine"
	dc.b	" in this core, or the video memory is not the SDRAM Z3 board)",10,0
msg_oldcard: dc.b "card counters: none (minimig.card before 0.3): one pass, the card as installed",10,0
msg_nocard: dc.b "card: minimig.card not loaded: one pass, no counters",10,0
msg_pass_inst: dc.b "-- as installed",10,0
msg_pass_eng: dc.b "-- engine",10,0
msg_pass_old: dc.b "-- engine, push rule of 0.2 (OLDPUSH)",10,0
msg_pass_soft: dc.b "-- software (every hook to Picasso96's own routine)",10,0
msg_pass_cpu: dc.b "-- CPU alone, inside p96LockBitMap",10,0
msg_break: dc.b	"*** Break",10,0
msg_usage: dc.b	"Usage: RtgBench [MODEID=<hex>] [DEPTH=8|15|16|24|32] [SECS=1..60]"
	dc.b	" [ACCEL] [SOFT] [OLDPUSH]",10,0
msg_badmode: dc.b "RtgBench: MODEID must be a hex number ($50021000, 0x50021000)",10,0
msg_baddepth: dc.b "RtgBench: DEPTH must be 8, 15, 16, 24 or 32",10,0
msg_badsecs: dc.b "RtgBench: SECS must be 1..60",10,0
msg_nolib: dc.b	"RtgBench: needs graphics.library and intuition.library V39",10,0
msg_nop96: dc.b	"RtgBench: no Picasso96API.library",10,0
msg_notimer: dc.b "RtgBench: no timer.device",10,0
msg_nomode: dc.b "RtgBench: no 640x480 mode of that depth (give MODEID)",10,0
msg_noscreen: dc.b "RtgBench: cannot open a screen in mode $%08lx",10,0
msg_notrtg: dc.b "RtgBench: mode $%08lx is not an RTG mode",10,0
	even

	section	data,data
bidtags: dc.l	P96BIDTAG_NominalWidth,SCRW
	dc.l	P96BIDTAG_NominalHeight,SCRH
	dc.l	P96BIDTAG_Depth,8
	dc.l	P96BIDTAG_FormatsAllowed,RGBFF_CLUT
	dc.l	TAG_DONE
scrtags: dc.l	SA_DisplayID,0
	dc.l	SA_Width,SCRW
	dc.l	SA_Height,SCRH
	dc.l	SA_Depth,8
	dc.l	SA_Quiet,1
	dc.l	SA_ShowTitle,0
	dc.l	SA_Type,CUSTOMSCREEN
	dc.l	TAG_DONE
	ifd	VAMOS
fakestats:
	dc.l	'RTGB'
	dc.w	1,1
	dc.l	0,NCNT
	dcb.l	NCNT,0
vseq:	dc.l	0
	endc

	section	bss,bss
sysbase: ds.l	1
dosbase: ds.l	1
gfxbase: ds.l	1
intbase: ds.l	1
p96base: ds.l	1
timerbase: ds.l	1
cardbase: ds.l	1
stats:	ds.l	1
rdargs:	ds.l	1
argv:	ds.l	6
rc:	ds.l	1
modeid:	ds.l	1
depth:	ds.l	1
secs:	ds.l	1
efreq:	ds.l	1
target:	ds.l	1
screen:	ds.l	1
rp:	ds.l	1
bm:	ds.l	1
bpp:	ds.l	1
onboard: ds.l	1
iter:	ds.l	1
ops:	ds.l	1
ticks:	ds.l	1
ev0:	ds.l	2
ev1:	ds.l	2
ri:	ds.l	4
cnt0:	ds.l	NCNT
cnt1:	ds.l	NCNT
args:	ds.l	32
ioreq:	ds.b	IOTV_SIZE
only_accel: ds.b 1
only_soft: ds.b	1
oldpush: ds.b	1
	even
