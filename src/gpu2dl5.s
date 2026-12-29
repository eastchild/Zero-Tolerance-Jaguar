; overlay L5 of gpu.s (OVL_BASE): an object list instead of a frame, for the screens that scroll line
; by line (the title): nothing is copied, the object processor reads the layers and the sprite cache.
;--------------------------------------------------------------------------------------------
; From L2, when both planes have low priority cells only (every sprite is then above them). The list
; takes the frame's place (P_FB), shown by main.s op_refresh (display mode 3, G_DONE = 1):
;   + n * 16	binary tree on VC (n = 1-255): "VC < middle: child 2n", "always: child 2n + 1"; its
;		last level (n = 128-255) picks one of two lines. The levels above never change: kept
;		(+ 8: OPL_OK, no pixel of a frame has these values; gpuctl.s gpu_load clears it)
;   OPL_SPR	strips hiding what is out of the 320 columns, then the sprites (drawn from the last
;		one); how many at + 0
;   OPL_SHD	copy of those: the OP changes HEIGHT and DATA, op_refresh writes them back
;   OPL_LINE	each line's objects: plane B, plane A (two each when the row wraps), then the sprites.
;		HEIGHT 1023 and DWIDTH 0: good for 1023 fields without being written back
OPL_SPR	equ	$1000
OPL_BG	equ	$17C0
OPL_SHD	equ	$1800
OPL_LINE equ	$2000
OPL_END	equ	OP_LIST+32		; a stop object (main.s OBJ_STOP)
OPL_OK	equ	$F0E1D2C3
O8	equ	(3<<12)|(1<<15)		; phrase 1: 8 bpp, PITCH 1

	.macro	OPOBJ
	movei	#op_obj,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	.endm

lay_op:
	movei	#B_CMD,r19			; vdp_prepare's copy of the hscroll table done
	BWAIT
	load	(r15),r20			; the list
	load	(r15+P_XO),r22			; XPOS of column 0
	load	(r15+P_VY),r23			; VC of line 0
	load	(r15+P_BG),r0
	movei	#OPL_BG,r4
	add	r20,r4
	move	r4,r1
	moveq	#6,r2
.bg:	store	r0,(r1)
	subq	#1,r2
	jr	ne,.bg
	addqt	#4,r1
	; strips: right, then left (r4 = data, unchanged by op_obj)
	load	(r15+P_OEND),r5
	movei	#OPL_SPR,r3
	add	r20,r3
	move	r23,r6
	movei	#224,r7
	movei	#320,r8
	add	r22,r8
	moveq	#3,r9
	movei	#O8,r10
	moveq	#0,r11
	OPOBJ
	move	r22,r8
	subq	#16,r8
	moveq	#2,r9
	OPOBJ
	; sprites: the first of the list drawn last
	bset	#15,r11				; TRANS
	movei	#O8|(4<<18),r10			; pitch 32
	load	(r15+P_NSPR),r12
	load	(r15+P_SPR),r14
	movei	#SCACHE,r13
	movei	#.sn,r16
	movei	#.sd,r0
	cmpq	#0,r12
	jump	eq,(r0)
	nop
.sp:	load	(r14),r6			; y0
	load	(r14+1),r7			; height
	load	(r14+2),r8			; x0
	load	(r14+3),r9			; width (cells = phrases)
	move	r13,r4
	cmpq	#0,r6
	jr	pl,.sy
	nop
	add	r6,r7				; cut at the top
	neg	r6
	shlq	#5,r6
	add	r6,r4
	moveq	#0,r6
.sy:	subq	#1,r7
	jump	mi,(r16)			; above the screen
	addqt	#1,r7
	movei	#224,r0
	cmp	r0,r6
	jump	pl,(r16)			; below
	nop
	movei	#320,r0
	cmp	r0,r8
	jump	pl,(r16)
	move	r9,r0
	shlq	#3,r0
	add	r8,r0
	subq	#1,r0
	jump	mi,(r16)
	nop
	shlq	#1,r6
	add	r23,r6
	add	r22,r8
	OPOBJ
.sn:	addqt	#32,r14
	movei	#1024,r0
	add	r0,r13
	subq	#1,r12
	movei	#.sp,r0
	jump	ne,(r0)
	nop
.sd:	move	r5,r21				; first of them
	movei	#OPL_SPR,r1
	add	r20,r1
	move	r3,r2
	sub	r1,r2
	shrq	#4,r2
	store	r2,(r20)			; count, then the copy
	movei	#OPL_SHD-OPL_SPR,r2
	add	r1,r2
.sh:	load	(r1),r0
	addqt	#4,r1
	cmp	r3,r1
	store	r0,(r2)
	jr	ne,.sh
	addqt	#4,r2
	; the lines
	movei	#OPL_LINE,r3
	add	r20,r3
	movei	#$800,r13			; last level of the tree, a phrase per line
	add	r20,r13
	movei	#1023,r7
	movei	#O8,r10
	load	(r15+P_HS),r16
	load	(r15+P_SHIFT),r17		; -log2(W / 256) (row bytes: W / 4)
	addq	#6,r17
	load	(r15+P_WMASK),r24
	load	(r15+P_HMASK),r25
	load	(r15+P_VS),r0
	loadw	(r0),r26			; vscroll of A, B
	addqt	#2,r0
	loadw	(r0),r31
	moveq	#0,r12				; line
	move	r23,r6				; its VC
.ln:	move	r21,r5
	movei	#lay_st,r14			; A, then B (each links to the one built before)
	load	(r16),r23			; their hscrolls (A << 16 | B)
	addqt	#4,r16
	move	r26,r19
	moveq	#2,r18
	rorq	#16,r23
.pl:	add	r12,r19
	and	r25,r19				; row
	move	r19,r0				; none of its cells visible? (L_ROWS)
	shrq	#3,r0
	sh	r17,r0
	move	r0,r1
	shrq	#5,r1
	addq	#L_ROWS,r1
	shlq	#2,r1
	add	r14,r1
	load	(r1),r1
	ror	r0,r1
	btst	#0,r1
	movei	#.pn,r0
	jump	eq,(r0)
	move	r23,r27
	neg	r27
	and	r24,r27				; column of screen x 0
	move	r24,r0
	addq	#1,r0				; W
	move	r0,r29
	mult	r0,r19
	load	(r14+L_BASE),r0
	add	r0,r19				; the row
	move	r27,r0
	shrq	#3,r0
	shrq	#3,r29
	sub	r0,r29				; phrases to its end
	shlq	#3,r0
	move	r19,r4
	add	r0,r4
	sub	r0,r27				; pixels cut on the left
	move	r22,r8
	sub	r27,r8
	moveq	#20,r30				; phrases needed: 40, 41 when some are cut
	shlq	#1,r30
	cmpq	#0,r27
	jr	eq,.n40
	nop
	addq	#1,r30
.n40:	move	r30,r9
	cmp	r30,r29
	movei	#.one,r0
	jump	pl,(r0)
	nop
	move	r29,r9				; wraps: to the end of the row, then from its start
	OPOBJ
	move	r29,r0
	shlq	#3,r0
	add	r0,r8
	move	r30,r9
	sub	r29,r9
	move	r19,r4
.one:	OPOBJ
.pn:	rorq	#16,r23
	move	r31,r19
	addqt	#32,r14
	addqt	#32,r14
	subq	#1,r18
	movei	#.pl,r0
	jump	ne,(r0)
	nop
	movei	#$7FF,r0			; tree: even line "VC < next line's", odd "always"
	btst	#0,r12
	jr	ne,.od
	nop
	move	r6,r0
	addq	#2,r0
.od:	movei	#op_br,r1
	move	pc,r28
	jump	t,(r1)
	addq	#6,r28
	addq	#2,r6
	addq	#1,r12
	movei	#224,r0
	cmp	r0,r12
	movei	#.ln,r1
	jump	ne,(r1)
	nop
	moveq	#2,r12				; below the last line: stop
.ls:	movei	#OPL_END,r5
	movei	#$7FF,r0
	movei	#op_br,r1
	move	pc,r28
	jump	t,(r1)
	addq	#6,r28
	subq	#1,r12
	jr	ne,.ls
	nop
	addqt	#8,r20
	movei	#OPL_OK,r1
	load	(r20),r0
	movei	#.done,r2
	cmp	r0,r1
	jump	eq,(r2)
	store	r1,(r20)
	subqt	#8,r20
	load	(r15+P_VY),r23
	; the tree above: n = 1-127, level by level (r7 = half of a node's lines, r8 = nodes)
	move	r20,r13
	addq	#16,r13
	move	r20,r12				; first child
	addqt	#32,r12
	moveq	#8,r7
	shlq	#4,r7
	moveq	#1,r8
.lv:	move	r7,r6				; VC of the middle
	shlq	#1,r6
	add	r23,r6
	move	r8,r9
.nd:	move	r6,r0
	move	r12,r5
	movei	#op_br,r1
	move	pc,r28
	jump	t,(r1)
	addq	#6,r28
	addqt	#16,r12
	movei	#$7FF,r0
	move	r12,r5
	movei	#op_br,r1
	move	pc,r28
	jump	t,(r1)
	addq	#6,r28
	addqt	#16,r12
	move	r7,r0
	shlq	#2,r0
	subq	#1,r9
	movei	#.nd,r1
	jump	ne,(r1)
	add	r0,r6
	shlq	#1,r8
	shrq	#1,r7
	cmpq	#1,r7
	movei	#.lv,r1
	jump	ne,(r1)
	nop
.done:	moveq	#1,r0				; the list is what to show
	movei	#G_DONE,r1
	store	r0,(r1)
	movei	#gpu_done,r1
	jump	t,(r1)
	nop

; op_obj: bitmap object at r3 (then + 16): data r4, link r5 (then this object), YPOS r6, HEIGHT r7,
; XPOS r8, IWIDTH r9, phrase 1's constant bits r10 (low long), r11 (high). Uses r0-r2. Return (r28).
op_obj:
	move	r5,r0
	shrq	#3,r0
	move	r0,r1
	shrq	#8,r1				; LINK, high bits
	shlq	#24,r0
	move	r7,r2
	shlq	#14,r2
	or	r2,r0
	move	r6,r2
	shlq	#3,r2
	or	r2,r0
	move	r4,r2
	shrq	#3,r2
	shlq	#11,r2
	or	r2,r1
	move	r3,r5
	store	r1,(r3)
	addqt	#4,r3
	store	r0,(r3)
	addqt	#4,r3
	move	r9,r0
	shrq	#4,r0
	or	r11,r0
	store	r0,(r3)
	addqt	#4,r3
	move	r9,r0
	shlq	#28,r0
	or	r10,r0
	move	r8,r1
	shlq	#20,r1
	shrq	#20,r1
	or	r1,r0
	store	r0,(r3)
	jump	t,(r28)
	addqt	#4,r3

; op_br: branch object at r13 (then + 8): to r5 when VC < r0. Uses r0, r1. Return (r28).
op_br:
	shlq	#3,r0
	bset	#14,r0				; CC: VC < YPOS
	addq	#3,r0				; TYPE
	move	r5,r1
	shrq	#3,r1
	shlq	#24,r1
	or	r1,r0
	move	r5,r1
	shrq	#11,r1
	store	r1,(r13)
	addqt	#4,r13
	store	r0,(r13)
	jump	t,(r28)
	addqt	#4,r13
