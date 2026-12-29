; overlay L4 of gpu.s (OVL_BASE): the sprite cache, between L1 and L2
;--------------------------------------------------------------------------------------------
; Each sprite of the list drawn into its SCACHE slot (pitch 32), unless the slot holds it already:
; same template | first tile and size (SKEY), none of its tiles written (g2_chg). L2 blits them.
; From L1, r15 = parameter block.
lay_scache:
	load	(r15+P_NSPR),r10		; (first: tools/ovlprof.py tells L4 by it)
	load	(r15+P_HSM),r0			; scroll per line: the copy made with the frame's start (the
	load	(r15+P_HSC),r2			; game writes the next one meanwhile)
	cmpq	#3,r0
	jr	ne,.nh
	nop
	store	r2,(r15+P_HS)
.nh:
	movei	#$00FF00FF,r16			; spr_cell's constants
	movei	#$0F0F0F0F,r17
	movei	#$10101010,r18
	movei	#$FC,r20
	movei	#g2_chg,r22
	movei	#.sd,r0
	cmpq	#0,r10
	jump	eq,(r0)
	nop
	load	(r15+P_SPR),r14
	movei	#SKEY,r6
	movei	#SCACHE,r19
	moveq	#0,r4
	bset	#5,r4				; pitch 32
.sc:	load	(r14+5),r1			; template (palette, flips)
	load	(r14+7),r2
	or	r2,r1				; key 0
	load	(r14+3),r24			; width (cells)
	load	(r14+6),r25			; height (cells)
	move	r24,r2
	shlq	#8,r2
	or	r25,r2				; key 1
	movei	#.sdr,r5
	load	(r6),r0
	cmp	r1,r0
	jump	ne,(r5)
	addqt	#4,r6				; (r6: key 1 from here)
	load	(r6),r0
	cmp	r2,r0
	jump	ne,(r5)
	nop
	move	r24,r11				; its tiles written?
	mult	r25,r11
	move	r1,r21
	movei	#$7FF,r0
	and	r0,r21
.st:	move	r21,r0
	shrq	#3,r0
	and	r20,r0				; (tile >> 5) * 4
	add	r22,r0
	load	(r0),r0
	ror	r21,r0
	btst	#0,r0
	jump	ne,(r5)
	nop
	addq	#1,r21
	subq	#1,r11
	jr	ne,.st
	nop
	movei	#.snx,r0
	jump	t,(r0)
	nop
.sdr:	store	r2,(r6)				; keys, then the cells
	subqt	#4,r6
	store	r1,(r6)
	addqt	#4,r6
	moveq	#0,r11				; cell column
.scx:	moveq	#0,r21				; cell row
.scy:	move	r11,r0				; source tile: first + column * height + row, the column
	btst	#11,r1				; and the row mirrored when flipped
	jr	eq,.c1
	nop
	move	r24,r0
	subq	#1,r0
	sub	r11,r0
.c1:	mult	r25,r0
	move	r21,r13
	btst	#12,r1
	jr	eq,.c2
	nop
	move	r25,r13
	subq	#1,r13
	sub	r21,r13
.c2:	add	r13,r0
	movei	#$7FF,r13
	move	r1,r7
	and	r13,r7				; first tile
	add	r0,r7
	and	r13,r7
	move	r1,r0
	shrq	#11,r0
	shlq	#11,r0				; palette, flips
	or	r0,r7				; entry of the cell
	move	r21,r3				; destination: slot + row * 256 + column * 8
	shlq	#8,r3
	move	r11,r0
	shlq	#3,r0
	add	r0,r3
	add	r19,r3
	movei	#spr_cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addq	#1,r21
	cmp	r25,r21
	movei	#.scy,r0
	jump	ne,(r0)
	nop
	addq	#1,r11
	cmp	r24,r11
	movei	#.scx,r0
	jump	ne,(r0)
	nop
.snx:	addqt	#4,r6				; next slot (r6 was on key 1)
	movei	#1024,r0
	add	r0,r19
	addqt	#32,r14
	subq	#1,r10
	movei	#.sc,r0
	jump	ne,(r0)
	nop
.sd:	moveq	#OV_L2,r0
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

; spr_cell: L1's draw_cell (the same code: the overlays do not share code). The 8 rows of entry r7
; (tile, palette, flips) at r3, pitch r4. Constants r16-r18. Uses r0, r8, r9, r12, r13, r23, r26,
; r27, r29-r31. Return (r28).
spr_cell:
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
.nh:	move	r29,r30				; nibbles -> bytes: A (r29) from the high half, B (r30)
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
	move	r29,r0				; palette where opaque (see draw_cell)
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
	jump	t,(r28)
	nop
