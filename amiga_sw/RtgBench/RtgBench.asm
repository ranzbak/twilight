; RtgBench -- how fast the RTG card fills, scrolls and blits (README.md).
;
;   RtgBench [MODEID=<hex>] [DEPTH=<n>] [SECS=<n>] [ACCEL] [SOFT] [OLDPUSH]
;
; Opens a 640 x 480 screen on the RTG board (Picasso96's best 640x480 mode of
; DEPTH bits, default 8, or MODEID) and times each test for SECS seconds
; (default 1) with timer.device's E clock, through graphics.library as any
; program draws: RectFill 16x16, 64x64, 256x256 and 640x480; ScrollRaster of
; the whole screen by one line and by 8 pixels; BltBitMap 256x256 within the
; screen; Text of 80 characters, a 400-pixel line (Draw), RectFill 256x256
; with a 16-row area pattern, BltBitMap of a planar 256x128 bitmap to the
; screen (minimig.card 0.6's BlitTemplate, DrawLine, BlitPattern,
; BlitPlanar2Chunky).  Then the CPU alone writes and reads the whole screen
; (inside p96LockBitMap), the memory's own rate.
;
; minimig.card 0.3 and later keep counters and a switch (CARD_BLTSTATS in
; minimig.card.asm): the tests run once with the engine and once with every
; hook sent to Picasso96's own routine, and each line shows how many calls
; reached the engine, why the others did not, the waits and the cache pushes.
; ACCEL or SOFT runs one of the two; OLDPUSH runs the engine pass with the
; card's push rule of 0.2.  An older card: one pass, as installed.
; minimig.card 0.5 and later (layout 2: tunables after the counters) also get
; the A/B passes of PASSTAB (0.4's register path, CPUSHA or CPUSHL for every
; blit, no size limit), the raw cost of one access, and a table of the time
; an op takes in each pass.  minimig.card 0.6 (30 counters): a fourth
; counter line, and a pass with its new hooks off (as 0.5).  minimig.card
; 0.8 (32 counters): a fifth line (deferred pushes, blits in them), and the
; passes with the cache push before each start (0.7) and right after it.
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
BS_VER		equ	4		; word: layout (2: the tunables follow the counters)
BS_HOOKED	equ	6		; word: 1 = the engine hooks are installed
BS_CTL		equ	8		; the switch bits below
BS_NCNT		equ	12		; counters that follow
BS_CNT		equ	16
NCNT		equ	18		; every card's counters (0.3 on): two lines a test
NCNT2		equ	22		; layout 2: + BlitPattern calls/engine, register writes,
					; status reads skipped (a third line)
NCNT3		equ	30		; 0.6: + Template, Planar2Chunky, DrawLine calls/engine,
					; BlitPattern's engine pattern, line convention (a fourth)
NCNT4		equ	32		; 0.8: + deferred pushes done, blits put in them (a fifth)
NTUN		equ	3		; layout 2: MinFill, MinCopy (bytes), PushMax (lines)
CTL_SOFT	equ	1
CTL_OLDPUSH	equ	2
CTL_ALLREGS	equ	4		; 0.5: every register at every start (as 0.4)
CTL_ALWAYSPOLL	equ	8		; 0.5: the status read even when no blit runs (as 0.4)
CTL_NO06	equ	$f0		; 0.6: BlitTemplate, BlitPattern, P2C, DrawLine hooks off
CTL_PUSHFIRST	equ	$100		; 0.8: the cache push before each start (as 0.7)
CTL_PUSHAFTER	equ	$200		; 0.8: the push right after each start, not batched
BLT_REGS	equ	$B801C0		; the engine's window: a read is the status,
BLT_NOREG	equ	$B801D6		; a write here goes nowhere (no register at +$16)

SCRW		equ	640
SCRH		equ	480
MAXBATCH	equ	4096
NGFX		equ	15		; tests in tests_gfx
NPASS		equ	9		; passes in passtab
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
	bsr	statsinit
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
	bsr	statsinit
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
	move.l	gfxbase,a6		; op_p2c's planar bitmap (none: the test does nothing)
	move.l	#256,d0
	move.l	#128,d1
	move.l	depth,d2
	cmp.l	#8,d2
	bls.s	.pd
	moveq	#8,d2
.pd:	moveq	#BMF_CLEAR,d3
	sub.l	a0,a0
	jsr	_LVOAllocBitMap(a6)
	move.l	d0,pbm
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
	lea	deftun(pc),a0		; the card's own tunables
	bsr	settun
.nos:	move.l	sysbase,a6
	move.l	cardbase,d0
	beq.s	.nc
	move.l	d0,a1
	jsr	_LVOCloseLibrary(a6)
.nc:	move.l	pbm,d0
	beq.s	.npb
	move.l	gfxbase,a6
	jsr	_LVOWaitBlit(a6)
	move.l	pbm,a0
	jsr	_LVOFreeBitMap(a6)
	move.l	sysbase,a6
.npb:	move.l	screen,d0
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

; stats set (or 0): ncopy = the counters to read; layout 2 also tun = the
; card's tunables, and tun0 = their values now (put back at the end)
statsinit:
	moveq	#NCNT,d0
	move.l	d0,ncopy
	move.l	stats,d0
	beq.s	.x
	move.l	d0,a0
	cmp.w	#2,BS_VER(a0)
	blo.s	.x
	move.l	BS_NCNT(a0),d0
	cmp.l	#NCNT2,d0
	blo.s	.x
	lsl.l	#2,d0
	lea	BS_CNT(a0,d0.l),a1
	cmp.l	#NTUN,(a1)+
	blo.s	.x
	move.l	a1,tun
	moveq	#NCNT2,d0
	cmp.l	#NCNT3,BS_NCNT(a0)
	blo.s	.n2
	moveq	#NCNT3,d0
	cmp.l	#NCNT4,BS_NCNT(a0)
	blo.s	.n2
	moveq	#NCNT4,d0
.n2:	move.l	d0,ncopy
	lea	tun0,a0
	moveq	#NTUN-1,d0
.c:	move.l	(a1)+,(a0)+
	dbf	d0,.c
.x:	rts

; a0 = NTUN longs, -1 = the card's own (tun0) -> the card's tunables
settun:	move.l	a2,-(sp)
	move.l	tun,d0
	beq.s	.x
	move.l	d0,a1
	lea	tun0,a2
	moveq	#NTUN-1,d1
.l:	move.l	(a0)+,d0
	cmp.l	#-1,d0
	bne.s	.s
	move.l	(a2),d0
.s:	move.l	d0,(a1)+
	addq.l	#4,a2
	dbf	d1,.l
.x:	move.l	(sp)+,a2
	rts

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
.p:	bsr	puts
	tst.l	tun			; a 0.5 card: its tunables
	beq.s	.r
	lea	tun0,a1
	lea	fmt_tun(pc),a0
	bra	printf
.r:	rts

;---------------------------------------------------------------- the passes
; -> d0 = 0 (Z set) when every test ran (not broken off with CTRL-C)
; With counters: each pass of passtab that the options and the card allow
; (ACCEL: the engine ones, SOFT: the software one; PF_V2 only with a 0.5
; card), then the CPU tests; with a 0.5 card the raw costs and the summary.
passes:	movem.l	d2-d3/a2-a3,-(sp)
	move.l	stats,d0
	bne.s	.ab
	lea	msg_pass_inst(pc),a0	; no switch: the card as installed
	bsr	puts
	lea	tests_gfx(pc),a2
	bsr	runtable
	bne	.x
	bra	.cpu
.ab:	lea	passtab(pc),a3
	moveq	#0,d3			; the pass's number
.pl:	tst.l	P_MSG(a3)
	beq	.cpu
	move.l	P_FL(a3),d0
	btst	#PFB_V2,d0
	beq.s	.v
	tst.l	tun
	beq	.next
.v:	btst	#PFB_V3,d0
	beq.s	.v3
	cmp.l	#NCNT3,ncopy
	blo	.next
.v3:	btst	#PFB_V4,d0
	beq.s	.v4
	cmp.l	#NCNT4,ncopy
	blo	.next
.v4:	btst	#PFB_ENG,d0
	beq.s	.e
	tst.b	only_soft
	beq.s	.e
	tst.b	only_accel
	beq.s	.next
.e:	btst	#PFB_SOFT,d0
	beq.s	.go
	tst.b	only_accel
	beq.s	.go
	tst.b	only_soft
	beq.s	.next
.go:	move.l	P_CTL(a3),d2
	move.l	P_MSG(a3),a0
	move.l	P_SHORT(a3),d0
	tst.l	d3
	bne.s	.msg
	tst.b	oldpush
	beq.s	.msg
	moveq	#CTL_OLDPUSH,d2
	lea	msg_pass_old(pc),a0
	lea	sh_old(pc),a1
	move.l	a1,d0
.msg:	lea	colname,a1		; the summary's column
	move.l	d0,(a1,d3.l*4)
	bsr	puts
	bsr	setctl
	lea	P_TUN(a3),a0
	bsr	settun
	move.l	d3,d0			; this pass's row of us/op
	mulu.w	#NGFX*4,d0
	add.l	#usop,d0
	move.l	d0,resptr
	lea	tests_gfx(pc),a2
	bsr	runtable
	clr.l	resptr
	tst.l	d0
	bne.s	.x
.next:	addq.l	#1,d3
	lea	P_SIZE(a3),a3
	bra	.pl
.cpu:	moveq	#0,d2
	bsr	setctl
	lea	deftun(pc),a0
	bsr	settun
	lea	msg_pass_cpu(pc),a0
	bsr	puts
	lea	tests_cpu(pc),a2
	bsr	runtable
	bne.s	.x
	tst.l	tun
	beq.s	.x
	bsr	raw
	bsr	summary
	moveq	#0,d0
.x:	movem.l	(sp)+,d2-d3/a2-a3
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
	tst.l	resptr
	beq.s	.n
	addq.l	#4,resptr
.n:	add.w	#T_SIZE,a4
	bra.s	.l
.brk:	lea	msg_break(pc),a0
	bsr	puts
	moveq	#-1,d0
	bra.s	.x
.done:	moveq	#0,d0
.x:	movem.l	(sp)+,a4/a6
	rts

;---------------------------------------------------------------- one test
; a4 = the table entry: T_NAME, T_OP, four word parameters, two more (a
; BltBitMap's size), T_PIX pixels an op
T_NAME	equ	0
T_OP	equ	4
T_P	equ	8
T_P2	equ	16
T_PIX	equ	20
T_SIZE	equ	24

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
	move.l	ncopy,d1
	subq.l	#1,d1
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

; a0 = ncopy longs: the card's counters now (zeros without them)
snap:	move.l	stats,d0
	move.l	ncopy,d1
	subq.l	#1,d1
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
	move.l	resptr,d0		; us an op x 100, for the summary
	beq.s	.nr
	move.l	d0,a2
	move.l	ticks,d0
	mulu.l	#1000000,d1:d0
	divu.l	efreq,d1:d0		; us
	mulu.l	#100,d1:d0
	move.l	ops,d2
	bne.s	.o
	moveq	#1,d2
.o:	divu.l	d2,d1:d0
	bvc.s	.st
	move.l	#99999999,d0
.st:	move.l	d0,(a2)
.nr:	tst.l	stats
	beq	.x
	lea	cnt0,a0			; the counters' differences
	lea	cnt1,a2
	lea	args,a1
	move.l	ncopy,d1
	subq.l	#1,d1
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
	cmp.l	#NCNT2,ncopy
	blo.s	.x
	lea	args+4*18,a1
	lea	fmt_cnt3(pc),a0
	bsr	printf
	cmp.l	#NCNT3,ncopy
	blo.s	.x
	lea	args+4*22,a1
	lea	fmt_cnt4(pc),a0
	bsr	printf
	cmp.l	#NCNT4,ncopy
	blo.s	.x
	lea	args+4*30,a1
	lea	fmt_cnt5(pc),a0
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
	movem.w	T_P2(a4),d4-d5		; width, height
	move.l	#$c0,d6			; copy
	moveq	#-1,d7			; every plane
	sub.l	a2,a2
	jsr	_LVOBltBitMap(a6)
	movem.l	(sp)+,d2-d7/a2/a6
	rts

; Text: T_P x, y (the baseline), 80 characters in the screen's font
op_text:
	movem.l	d2/a6,-(sp)
	move.l	gfxbase,a6
	move.l	rp,a1
	move.l	iter,d0
	and.l	#255,d0
	jsr	_LVOSetAPen(a6)
	move.l	rp,a1
	movem.w	T_P(a4),d0-d1
	jsr	_LVOMove(a6)
	move.l	rp,a1
	lea	textstr(pc),a0
	moveq	#80,d0
	jsr	_LVOText(a6)
	movem.l	(sp)+,d2/a6
	rts

; a line: T_P x0, y0, x1, y1 (Picasso96: DrawLine, not horizontal or vertical)
op_line:
	movem.l	d2/a6,-(sp)
	move.l	gfxbase,a6
	move.l	rp,a1
	move.l	iter,d0
	and.l	#255,d0
	jsr	_LVOSetAPen(a6)
	move.l	rp,a1
	movem.w	T_P(a4),d0-d1
	jsr	_LVOMove(a6)
	move.l	rp,a1
	movem.w	T_P+4(a4),d0-d1
	jsr	_LVODraw(a6)
	movem.l	(sp)+,d2/a6
	rts

; RectFill with a one-colour area pattern of 16 rows (Picasso96: BlitPattern)
op_patfill:
	move.l	rp,a0
	move.l	#areapat,rp_AreaPtrn(a0)
	move.b	#4,rp_AreaPtSz(a0)
	bsr	op_fill
	move.l	rp,a0
	clr.l	rp_AreaPtrn(a0)
	clr.b	rp_AreaPtSz(a0)
	rts

; BltBitMap from a planar bitmap of the screen's depth (Picasso96 on an 8-bit
; screen: BlitPlanar2Chunky; else BlitPlanar2Direct, software): T_P2 the size
op_p2c:
	movem.l	d2-d7/a2/a6,-(sp)
	move.l	pbm,d0
	beq.s	.x
	move.l	gfxbase,a6
	move.l	d0,a0
	move.l	bm,a1
	movem.w	T_P(a4),d0-d3
	movem.w	T_P2(a4),d4-d5
	move.l	#$c0,d6
	moveq	#-1,d7
	sub.l	a2,a2
	jsr	_LVOBltBitMap(a6)
.x:	movem.l	(sp)+,d2-d7/a2/a6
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

;---------------------------------------------------------------- raw costs
; One access timed over many, under Forbid (interrupts still run): a write
; to the engine's window where no register is (the same bus cycle as a
; register's, and nothing changes), a status read, CPUSHL of a line of the
; screen, CPUSHA (the cache clean after the first), and a Supervisor() call
; (the card makes one per blit for its push).  Inside p96LockBitMap, so no
; blit runs meanwhile.
RAW_N	equ	0			; entry: accesses, the routine, its name
RAW_R	equ	4
RAW_NM	equ	8
RAW_SZ	equ	12
NRAW	equ	5
raw:	movem.l	d2-d7/a2-a6,-(sp)
	lea	msg_raw(pc),a0
	bsr	puts
	ifnd	VAMOS
	move.l	p96base,a6
	clr.l	ri
	move.l	bm,a0
	lea	ri,a1
	moveq	#12,d0
	jsr	_LVOp96LockBitMap(a6)
	move.l	d0,d5			; the lock (0: none, no CPUSHL line)
	move.l	sysbase,a6
	jsr	_LVOForbid(a6)
	endc
	lea	rawtab(pc),a3
	lea	rawticks,a4
	moveq	#NRAW-1,d7
.t:	ifd	VAMOS
	addq.l	#1,vseq			; synthetic, as runtest
	move.l	vseq,d0
	mulu.w	#1234,d0
	add.l	#709379,d0
	move.l	d0,(a4)+
	else
	lea	ev0,a0
	bsr	eclock
	move.l	RAW_N(a3),d1
	subq.l	#1,d1
	move.l	RAW_R(a3),a0
	jsr	(a0)
	bsr	elapsed
	move.l	d0,(a4)+
	endc
	lea	RAW_SZ(a3),a3
	dbf	d7,.t
	ifnd	VAMOS
	jsr	_LVOPermit(a6)
	tst.l	d5
	beq.s	.nl
	move.l	p96base,a6
	move.l	bm,a0
	move.l	d5,d0
	jsr	_LVOp96UnlockBitMap(a6)
.nl:
	endc
	lea	rawtab(pc),a3		; ns an access = ticks x 10^9 / E / N
	lea	rawticks,a4
	moveq	#NRAW-1,d7
.p:	lea	args,a1
	move.l	RAW_NM(a3),(a1)
	move.l	(a4)+,d0
	move.l	d0,12(a1)
	mulu.l	#1000000000,d1:d0
	divu.l	efreq,d1:d0
	move.l	RAW_N(a3),d2
	move.l	d2,8(a1)
	divul.l	d2,d1:d0
	move.l	d0,4(a1)
	lea	fmt_raw(pc),a0
	bsr	printf
	lea	RAW_SZ(a3),a3
	dbf	d7,.p
	movem.l	(sp)+,d2-d7/a2-a6
	rts

; the timed loops: d1 = accesses - 1, a6 = exec; may change d0-d1/a0-a1/a5
raw_wr:	lea	BLT_NOREG,a0
	moveq	#0,d0
.l:	move.w	d0,(a0)
	dbf	d1,.l
	rts
raw_rd:	lea	BLT_REGS,a0
.l:	move.w	(a0),d0
	dbf	d1,.l
	rts
raw_cpushl:
	move.l	ri,d0			; the screen's first lines
	beq.s	.x
	move.l	d0,a0
	lea	sup_cpushl(pc),a5
	jmp	_LVOSupervisor(a6)
.x:	rts
raw_cpusha:
	lea	sup_cpusha(pc),a5
	jmp	_LVOSupervisor(a6)
raw_super:
	move.l	d2,-(sp)
	move.l	d1,d2			; (a register Supervisor() keeps)
	lea	sup_nop(pc),a5
.l:	jsr	_LVOSupervisor(a6)
	dbf	d2,.l
	move.l	(sp)+,d2
	rts
sup_cpushl:
	cpushl	dc,(a0)
	lea	16(a0),a0
	dbf	d1,sup_cpushl
	rte
sup_cpusha:
	cpusha	dc
	dbf	d1,sup_cpusha
	rte
sup_nop:
	rte

;---------------------------------------------------------------- summary
; us an op of each gfx test (rows) in each pass that ran (columns)
summary:
	movem.l	d2-d3/a2-a3,-(sp)
	lea	msg_sum(pc),a0
	bsr	puts
	lea	args,a1
	lea	s_test(pc),a0
	move.l	a0,(a1)
	lea	fmt_name(pc),a0
	bsr	printf
	moveq	#0,d3
.h:	lea	colname,a0
	move.l	(a0,d3.l*4),d0
	beq.s	.hn
	move.l	d0,(a1)
	lea	fmt_col(pc),a0
	bsr	printf
.hn:	addq.l	#1,d3
	cmp.l	#NPASS,d3
	blo.s	.h
	lea	s_nl(pc),a0
	bsr	puts
	lea	tests_gfx(pc),a2
	moveq	#0,d2			; the test's number
.r:	lea	args,a1
	move.l	T_NAME(a2),(a1)
	lea	fmt_name(pc),a0
	bsr	printf
	moveq	#0,d3
.c:	lea	colname,a0
	tst.l	(a0,d3.l*4)
	beq.s	.cn
	move.l	d3,d0
	mulu.w	#NGFX,d0
	add.l	d2,d0
	lea	usop,a0
	move.l	(a0,d0.l*4),d0
	lea	args,a1
	bsr	hund
	lea	args,a1
	lea	fmt_val(pc),a0
	bsr	printf
.cn:	addq.l	#1,d3
	cmp.l	#NPASS,d3
	blo.s	.c
	lea	s_nl(pc),a0
	bsr	puts
	addq.l	#1,d2
	lea	T_SIZE(a2),a2
	tst.l	(a2)
	bne.s	.r
	movem.l	(sp)+,d2-d3/a2-a3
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
tests_gfx:				; NGFX tests
	dc.l	n_f16,op_fill
	dc.w	1,1,16,16,0,0
	dc.l	16*16
	dc.l	n_f32,op_fill
	dc.w	1,1,32,32,0,0
	dc.l	32*32
	dc.l	n_f64,op_fill
	dc.w	1,1,64,64,0,0
	dc.l	64*64
	dc.l	n_f256,op_fill
	dc.w	1,1,256,256,0,0
	dc.l	256*256
	dc.l	n_ffull,op_fill
	dc.w	0,0,SCRW,SCRH,0,0
	dc.l	SCRW*SCRH
	dc.l	n_sy,op_scroll
	dc.w	0,1,0,0,0,0
	dc.l	SCRW*SCRH
	dc.l	n_sx,op_scroll
	dc.w	8,0,0,0,0,0
	dc.l	SCRW*SCRH
	dc.l	n_b16,op_blit
	dc.w	0,0,321,201,16,16
	dc.l	16*16
	dc.l	n_b32,op_blit
	dc.w	0,0,321,201,32,32
	dc.l	32*32
	dc.l	n_b64,op_blit
	dc.w	0,0,321,201,64,64
	dc.l	64*64
	dc.l	n_blit,op_blit
	dc.w	0,0,321,201,256,256
	dc.l	256*256
	dc.l	n_text,op_text
	dc.w	0,300,0,0,0,0
	dc.l	80*8*8
	dc.l	n_line,op_line
	dc.w	10,20,410,220,0,0
	dc.l	401
	dc.l	n_patf,op_patfill
	dc.w	1,1,256,256,0,0
	dc.l	256*256
	dc.l	n_p2c,op_p2c
	dc.w	0,0,321,201,256,128
	dc.l	256*128
	dc.l	0
tests_cpu:
	dc.l	n_cwr,op_cpu
	dc.w	0,0,0,0,0,0
	dc.l	SCRW*SCRH
	dc.l	n_crd,op_cpu
	dc.w	1,0,0,0,0,0
	dc.l	SCRW*SCRH
	dc.l	0

; the passes: P_MSG its line, P_SHORT the summary's column, P_CTL BltCtl,
; P_TUN MinFill, MinCopy, PushMax (-1: the card's own), P_FL flags
P_MSG	equ	0
P_SHORT	equ	4
P_CTL	equ	8
P_TUN	equ	12
P_FL	equ	24
P_SIZE	equ	28
PFB_ENG	equ	0			; an engine pass (not with SOFT alone)
PFB_SOFT equ	1			; the software pass (not with ACCEL alone)
PFB_V2	equ	2			; only with a 0.5 card (layout 2)
PFB_V3	equ	3			; only with a 0.6 card (30 counters)
PFB_V4	equ	4			; only with a 0.8 card (32 counters)
passtab:				; NPASS passes
	dc.l	msg_pass_eng,sh_eng,0,-1,-1,-1,1<<PFB_ENG
	dc.l	msg_pass_soft,sh_soft,CTL_SOFT,-1,-1,-1,1<<PFB_SOFT
	dc.l	msg_pass_regs,sh_regs,CTL_ALLREGS|CTL_ALWAYSPOLL,-1,-1,-1,1<<PFB_ENG|1<<PFB_V2
	dc.l	msg_pass_pusha,sh_pusha,0,-1,-1,0,1<<PFB_ENG|1<<PFB_V2
	dc.l	msg_pass_pushl,sh_pushl,0,-1,-1,$7fffffff,1<<PFB_ENG|1<<PFB_V2
	dc.l	msg_pass_nomin,sh_nomin,0,0,0,-1,1<<PFB_ENG|1<<PFB_V2
	dc.l	msg_pass_no06,sh_no06,CTL_NO06,-1,-1,-1,1<<PFB_ENG|1<<PFB_V2|1<<PFB_V3
	dc.l	msg_pass_pf,sh_pf,CTL_PUSHFIRST,-1,-1,-1,1<<PFB_ENG|1<<PFB_V2|1<<PFB_V4
	dc.l	msg_pass_pa,sh_pa,CTL_PUSHAFTER,-1,-1,-1,1<<PFB_ENG|1<<PFB_V2|1<<PFB_V4
	dc.l	0
deftun:	dc.l	-1,-1,-1
rawtab:					; NRAW: accesses, routine, name
	dc.l	20000,raw_wr,n_rwr
	dc.l	20000,raw_rd,n_rrd
	dc.l	8192,raw_cpushl,n_rpl
	dc.l	1024,raw_cpusha,n_rpa
	dc.l	4096,raw_super,n_rsu

depths:	dc.w	8,15,16,24,32,0

dosname: dc.b	"dos.library",0
gfxname: dc.b	"graphics.library",0
intname: dc.b	"intuition.library",0
p96name: dc.b	"Picasso96API.library",0
timername: dc.b	"timer.device",0
cardname: dc.b	"minimig.card",0
template: dc.b	"MODEID/K,DEPTH/K/N,SECS/K/N,ACCEL/S,SOFT/S,OLDPUSH/S",0
n_f16:	dc.b	"RectFill 16x16",0
n_f32:	dc.b	"RectFill 32x32",0
n_f64:	dc.b	"RectFill 64x64",0
n_f256:	dc.b	"RectFill 256x256",0
n_ffull: dc.b	"RectFill 640x480",0
n_sy:	dc.b	"ScrollRaster 640x480 dy=1",0
n_sx:	dc.b	"ScrollRaster 640x480 dx=8",0
n_b16:	dc.b	"BltBitMap 16x16",0
n_b32:	dc.b	"BltBitMap 32x32",0
n_b64:	dc.b	"BltBitMap 64x64",0
n_blit:	dc.b	"BltBitMap 256x256",0
n_text:	dc.b	"Text 80 chars",0
n_line:	dc.b	"Draw 400 pixels",0
n_patf:	dc.b	"RectFill 256x256 pattern",0
n_p2c:	dc.b	"BltBitMap planar 256x128",0
textstr: dc.b	"RtgBench: the quick brown fox jumps over the lazy dog 0123456789 ()[]{}<>+-*/=!?",0
n_rwr:	dc.b	"blitter register write",0
n_rrd:	dc.b	"blitter status read",0
n_rpl:	dc.b	"CPUSHL dc, one line",0
n_rpa:	dc.b	"CPUSHA dc, clean cache",0
n_rsu:	dc.b	"Supervisor() call",0
s_test:	dc.b	"test (us an op)",0
s_nl:	dc.b	10,0
sh_eng:	dc.b	"engine",0
sh_old:	dc.b	"oldpush",0
sh_soft: dc.b	"software",0
sh_regs: dc.b	"0.4regs",0
sh_pusha: dc.b	"CPUSHA",0
sh_pushl: dc.b	"CPUSHL",0
sh_nomin: dc.b	"nomin",0
sh_no06: dc.b	"0.5hooks",0
sh_pf:	dc.b	"pushfirst",0
sh_pa:	dc.b	"pushafter",0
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
fmt_cnt3: dc.b	"   BlitPattern %ld/%ld; blitter register writes %ld, status reads skipped %ld",10,0
fmt_cnt4: dc.b	"   Template %ld/%ld Planar2Chunky %ld/%ld DrawLine %ld/%ld; engine patterns %ld,"
	dc.b	" lines in another convention %ld",10,0
fmt_cnt5: dc.b	"   deferred pushes %ld, blits in them %ld",10,0
fmt_tun: dc.b	"card tunables: MINFILL %ld MINCOPY %ld (bytes), PUSHMAX %ld (lines)",10,0
fmt_raw: dc.b	"%-26s %8ld ns  (%ld in %ld E ticks)",10,0
fmt_name: dc.b	"%-26s",0
fmt_col: dc.b	" %9s",0
fmt_val: dc.b	" %6ld.%02ld",0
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
msg_pass_regs: dc.b "-- engine, 0.4's register path (every register written, the status always read)",10,0
msg_pass_pusha: dc.b "-- engine, CPUSHA for every blit (PUSHMAX 0)",10,0
msg_pass_pushl: dc.b "-- engine, CPUSHL for every blit (PUSHMAX unlimited)",10,0
msg_pass_nomin: dc.b "-- engine, no size limit (MINFILL 0, MINCOPY 0)",10,0
msg_pass_no06: dc.b "-- engine, 0.6's hooks off (BlitTemplate, BlitPattern, BlitPlanar2Chunky, DrawLine as 0.5)",10,0
msg_pass_pf: dc.b "-- engine, cache push before each start (PUSHFIRST, as 0.7)",10,0
msg_pass_pa: dc.b "-- engine, cache push right after each start (PUSHAFTER, not batched)",10,0
msg_raw: dc.b	"-- one access, timed over many under Forbid",10,0
msg_sum: dc.b	"-- summary: us an op in each pass above",10,0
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
areapat: dc.w	$ffff,$8001,$8001,$8001,$8181,$8241,$8421,$8811
	dc.w	$8811,$8421,$8241,$8181,$8001,$8001,$8001,$ffff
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
fakestats:				; minimig.card 0.8 (FAKEV3: 0.6, FAKEV2: 0.5, FAKEV1: 0.4, layout 1)
	dc.l	'RTGB'
	ifd	FAKEV1
	dc.w	1,1
	dc.l	0,20
	dcb.l	20,0
	else
	ifd	FAKEV2				; 0.5
	dc.w	2,1
	dc.l	0,NCNT2
	dcb.l	NCNT2,0
	dc.l	NTUN,768,256,192
	else
	ifd	FAKEV3				; 0.6
	dc.w	2,1
	dc.l	0,NCNT3
	dcb.l	NCNT3,0
	dc.l	5,768,256,192,128,16
	else					; 0.8
	dc.w	2,1
	dc.l	0,NCNT4
	dcb.l	NCNT4,0
	dc.l	5,768,256,192,128,32
	endc
	endc
	endc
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
cnt0:	ds.l	NCNT4
cnt1:	ds.l	NCNT4
ncopy:	ds.l	1			; counters read: NCNT, NCNT2 with a 0.5 card, NCNT3 0.6, NCNT4 0.8
pbm:	ds.l	1			; op_p2c's planar bitmap
tun:	ds.l	1			; 0.5 card: its tunables (MinFill, MinCopy, PushMax)
tun0:	ds.l	NTUN			; their values before RtgBench
resptr:	ds.l	1			; a gfx pass: where the next test's us/op goes
usop:	ds.l	NPASS*NGFX		; us an op x 100, a row of NGFX a pass
colname: ds.l	NPASS			; the passes that ran: their column's name
rawticks: ds.l	NRAW
args:	ds.l	32
ioreq:	ds.b	IOTV_SIZE
only_accel: ds.b 1
only_soft: ds.b	1
oldpush: ds.b	1
	even
