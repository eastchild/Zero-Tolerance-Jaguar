; overlay L6 of gpu.s (OVL_BASE): the cells L1 listed (g2_dn) drawn into their layer
;--------------------------------------------------------------------------------------------
; From L1, r15 = parameter block. Then L4 (sprite cache), L2.
lay_draw:
	movei	#$00FF00FF,r16			; draw_cell's constants
	movei	#$0F0F0F0F,r17
	movei	#$10101010,r18
	movei	#lay_st,r14
	movei	#g2_dn,r1
	movei	#CELL_MAX,r2
	load	(r1),r6
	moveq	#0,r0
	store	r0,(r1)
	cmp	r2,r6
	movei	#.all,r0
	jump	eq,(r0)
	nop
	load	(r14+L_SIZE),r21		; W: pitch of A, B
	load	(r14+(L_SZ+L_SIZE)),r22
	shrq	#16,r21
	shrq	#16,r22
	addq	#1,r21
	addq	#1,r22
	movei	#CELL_LIST,r20
.lc:	load	(r20),r3
	addqt	#4,r20
	load	(r20),r2
	addqt	#4,r20
	move	r21,r4
	btst	#19,r3				; LAYER_B
	jr	eq,.la
	nop
	move	r22,r4
.la:	movei	#.cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	subq	#1,r6
	movei	#.lc,r0
	jump	ne,(r0)
	nop
	movei	#.done,r0
	jump	t,(r0)
	nop
	; every cell of both planes
.all:	moveq	#2,r6
.plane:	load	(r14+L_SIZE),r4
	move	r4,r20
	shrq	#16,r4
	addq	#1,r4				; W: pitch
	shlq	#16,r20
	shrq	#16,r20
	addq	#1,r20
	shrq	#3,r20				; cell rows
	load	(r14+L_CACHE),r2
	load	(r14+L_BASE),r3
	move	r4,r21
	shlq	#3,r21
	sub	r4,r21				; 7 W
	move	r4,r25
	shrq	#3,r25				; cells per row
.row:	move	r25,r24
.scan:	movei	#.cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addqt	#4,r2
	subq	#1,r24
	jr	ne,.scan
	addqt	#8,r3
	subq	#1,r20
	movei	#.row,r0
	jump	ne,(r0)
	add	r21,r3
	addqt	#32,r14				; next plane (L_SZ longs)
	addqt	#32,r14
	subq	#1,r6
	movei	#.plane,r0
	jump	ne,(r0)
	nop
.done:
	.if	G2_SPRBLT
	moveq	#OV_L4,r0			; sprite cache (L4), then L2
	.else
	moveq	#OV_L2,r0
	.endif
	movei	#ovl_run,r1
	jump	t,(r1)
	nop
; the cell of cache address r2, if it is in its layer (visible, not of the minority)
.cell:	load	(r2),r7
	btst	#16,r7
	jump	eq,(r28)
	btst	#18,r7
	jump	ne,(r28)
	nop
	movei	#draw_cell,r0
	movei	#g2_ub,r19
	jump	t,(r0)
	nop

; draw_cell: the 8 rows of entry r7 (tile, palette, flips) at r3, pitch r4; r19 = g2_ub. Constants
; r16-r18. Uses r0, r1, r5, r8, r9, r12, r13, r19, r23, r26, r27, r29-r31. Return (r28).
draw_cell:
	move	r7,r9				; source: VRAM + tile * 32 (+ 28, step -4 when vflipped)
	movei	#$7FF,r0
	and	r0,r9
	shlq	#5,r9
	movei	#VRAM_G,r0
	add	r0,r9
	moveq	#4,r12
	btst	#12,r7
	jr	eq,.vf
	nop
	addq	#28,r9
	moveq	#0,r12
	subq	#4,r12
.vf:	move	r7,r13				; palette p: r13 = -(p & 1), r26 = -(p >> 1 & 1)
	shrq	#13,r13
	move	r13,r26
	moveq	#1,r0
	and	r0,r13
	shrq	#1,r26
	and	r0,r26
	neg	r13
	neg	r26
	move	r3,r23				; destination
	moveq	#8,r27				; rows
	movei	#.row,r8
.row:	load	(r9),r29			; 8 pixels, 4 bpp
	add	r12,r9
	btst	#11,r7
	jr	eq,.nh
	nop
	rorq	#16,r29				; hflip: the nibbles in reverse order
	move	r29,r0
	and	r16,r0
	shlq	#8,r0
	shrq	#8,r29
	and	r16,r29
	or	r0,r29
	move	r29,r0
	and	r17,r0
	shlq	#4,r0
	shrq	#4,r29
	and	r17,r29
	or	r0,r29
.nh:	store	r29,(r19)
	addqt	#4,r19
	move	r29,r30				; nibbles -> bytes: A (r29) from the high half, B (r30)
	shrq	#16,r29
	shlq	#16,r30
	move	r29,r0
	shrq	#16,r30
	shlq	#8,r0
	move	r30,r31
	or	r0,r29
	shlq	#8,r31
	and	r16,r29
	or	r31,r30
	move	r29,r0
	and	r16,r30
	shlq	#4,r0
	move	r30,r31
	or	r0,r29
	shlq	#4,r31
	and	r17,r29
	or	r31,r30
	and	r17,r30
	; palette where opaque: (x + $0F0F0F0F) & $10101010 = $10 per opaque pixel, then p * $10 =
	; (t & r13) | (t << 1 & r26)
	move	r29,r0
	add	r17,r0
	and	r18,r0
	move	r0,r31
	shlq	#1,r31
	and	r13,r0
	and	r26,r31
	or	r0,r29
	or	r31,r29
	move	r30,r0
	add	r17,r0
	and	r18,r0
	move	r0,r31
	shlq	#1,r31
	and	r13,r0
	and	r26,r31
	or	r0,r30
	or	r31,r30
	store	r29,(r23)
	addqt	#4,r23
	store	r30,(r23)
	subqt	#4,r23
	subq	#1,r27
	jump	ne,(r8)
	add	r4,r23
	.if	ZT_TEST				; (compared with the tile renderer: as they are)
	jump	t,(r28)
	nop
	.else
	; ---- checkerboards of two colours (the original's dithering): both replaced by their mean.
	; c = the 2 x 2 blocks [a b / b a] of rows j, j + 1: bit 0 of nibble x (0 on the left) = its
	; left column. A block counts if another one touches it, beside, above or below.
	movei	#g2_ub,r9
	movei	#g2_uc,r12
	movei	#$11111111,r26
	movei	#.pair,r23
	moveq	#7,r27
	moveq	#0,r31				; any block?
	load	(r9),r8				; row j
.pair:	addqt	#4,r9
	move	r8,r0
	load	(r9),r13			; row j + 1
	move	r8,r30
	shlq	#4,r30				; j, one pixel to the right
	xor	r30,r0				; 0: a = b
	xor	r13,r30				; 0: b = b
	move	r13,r29
	shlq	#4,r29
	xor	r8,r29				; 0: a = a
	or	r29,r30
	move	r30,r29				; nibble not 0 -> its bit 0
	shrq	#1,r29
	or	r29,r30
	move	r30,r29
	shrq	#2,r29
	or	r29,r30
	move	r0,r29
	shrq	#1,r29
	or	r29,r0
	move	r0,r29
	shrq	#2,r29
	or	r29,r0
	not	r30
	and	r26,r0
	and	r30,r0
	bclr	#0,r0				; (not the last column)
	store	r0,(r12)
	addqt	#4,r12
	or	r0,r31
	subq	#1,r27
	jump	ne,(r23)
	move	r13,r8
	cmpq	#0,r31
	jump	eq,(r28)			; none: most tiles
	nop
	; rows: S(j) = c(j) if it counts; the pixels of S(j) and S(j - 1)
	move	r3,r23				; destination
	movei	#g2_ub,r9
	movei	#g2_uc,r12
	moveq	#0,r27				; S(j - 1)
	moveq	#0,r26				; c(j - 1)
	move	r7,r8				; palette line * 256
	shrq	#13,r8
	shlq	#30,r8
	shrq	#22,r8
	movei	#UND_TAB,r0
	add	r0,r8				; its table
.ur:	load	(r12),r13			; c(j)
	addqt	#4,r12
	load	(r12),r0			; c(j + 1)
	or	r26,r0
	move	r13,r26
	move	r13,r29
	shlq	#4,r29
	or	r29,r0
	move	r13,r29
	shrq	#4,r29
	or	r29,r0
	and	r13,r0				; S(j)
	move	r0,r13
	or	r27,r0				; blocks over this row
	move	r13,r27
	move	r0,r13
	load	(r9),r29			; the row
	addqt	#4,r9
	movei	#.un,r31
	cmpq	#0,r0
	jump	eq,(r31)
	nop
	shlq	#4,r0				; F: every bit of their left column
	sub	r13,r0
	move	r13,r31
	shrq	#4,r31
	or	r31,r13				; pixels to change
	move	r29,r30				; the other colour: on the right where F, else on the left
	shlq	#4,r30
	and	r0,r30
	not	r0
	move	r29,r31
	shrq	#4,r31
	and	r0,r31
	or	r31,r30
	movei	#g2_us,r0			; (the row loop's registers)
	store	r23,(r0)
	addqt	#4,r0
	store	r27,(r0)
	addqt	#4,r0
	store	r26,(r0)
.px:	btst	#28,r13
	movei	#.nx,r31
	jump	eq,(r31)
	move	r29,r26
	shrq	#28,r26				; a
	move	r30,r27
	jump	eq,(r31)			; transparent: not known here
	shrq	#28,r27				; b
	cmpq	#0,r27
	jump	eq,(r31)
	shlq	#4,r26
	or	r27,r26
	add	r8,r26
	loadb	(r26),r0
	cmpq	#0,r0
	movei	#.put,r27
	jump	ne,(r27)
	nop
	; a new pair: the next free colour (64 -), its two colours for the 68000 (gpuctl.s und_clut)
	movei	#UND_LIST,r31
	load	(r31),r27			; pairs
	movei	#UND_MAX,r0
	cmp	r0,r27
	movei	#.nx,r31
	jump	eq,(r31)			; too many: left as it is
	nop
	movei	#UND_LIST,r31
	addq	#1,r27
	store	r27,(r31)
	move	r27,r0
	shlq	#2,r0
	add	r0,r31				; entry (from + 4)
	movei	#UND_TAB,r0
	move	r26,r5
	sub	r0,r5				; line * 256 + a * 16 + b
	move	r5,r0
	shrq	#4,r0				; line * 16 + a
	shlq	#17,r0				; (* 2: words)
	move	r5,r1
	shrq	#8,r1
	shlq	#4,r1				; line * 16
	shlq	#28,r5
	shrq	#28,r5				; b
	or	r5,r1
	shlq	#1,r1
	or	r1,r0
	store	r0,(r31)
	move	r27,r0
	addq	#32,r0
	addq	#31,r0				; 64 + its number
	storeb	r0,(r26)
	move	r26,r31				; and for b, a
	move	r29,r1
	shrq	#28,r1
	shlq	#28,r31
	shrq	#24,r31				; b * 16
	or	r31,r1
	add	r8,r1
	storeb	r0,(r1)
.put:	storeb	r0,(r23)
.nx:	shlq	#4,r29
	shlq	#4,r30
	movei	#.px,r31
	addqt	#1,r23
	shlq	#4,r13				; (no pixel left: done)
	jump	ne,(r31)
	nop
	movei	#g2_us,r0
	load	(r0),r23
	addqt	#4,r0
	load	(r0),r27
	addqt	#4,r0
	load	(r0),r26
.un:	movei	#g2_uce,r0
	movei	#.ur,r31
	cmp	r12,r0				; 8 rows
	jump	ne,(r31)
	add	r4,r23
	jump	t,(r28)
	nop
	.endif
	.long
g2_ub:	ds.l	8				; the rows, as drawn
g2_uc:	dc.l	0,0,0,0,0,0,0			; c(0) - c(6)
	dc.l	0				; c(7), c(8): none
g2_uce:	dc.l	0
g2_us:	dc.l	0,0,0
