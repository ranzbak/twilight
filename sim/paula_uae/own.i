; own.i - the start of our own programs: everything off, a4 = custom registers
	org	$70000
	lea	$DFF000,a4
	move.w	#$7FFF,d0
	move.w	d0,$9A(a4)
	move.w	d0,$96(a4)
	move.w	d0,$9C(a4)
	move.w	d0,$9E(a4)
	move.b	#$7F,$BFED01
	move.b	#$7F,$BFDD00
