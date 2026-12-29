; overlay L1 of gpu.s (OVL_BASE): the layers brought up to date
;--------------------------------------------------------------------------------------------
; Layers up to date (both planes), then the frame. From vdp_render, r15 = parameter block.
lay_frame:
	movei	#$00FF00FF,r16			; render_cell's constants
	movei	#$0F0F0F0F,r17
	movei	#$10101010,r18
	movei	#g2_empty,r19
	movei	#$FC,r20
	movei	#g2_chg,r22
	movei	#lay_st,r14
	moveq	#2,r0
	movei	#g2_lk,r1
	store	r0,(r1)
lay_plane:
	load	(r14+L_PAR),r0
	add	r15,r0
	load	(r0),r1				; name table (absolute)
	load	(r15+P_WMASK),r4
	load	(r15+P_HMASK),r0
	move	r4,r6
	shlq	#16,r6
	or	r0,r6				; size
	addq	#1,r4				; W: layer pitch
	addq	#1,r0
	shrq	#3,r0				; cell rows
	load	(r14+L_NT),r8
	load	(r14+L_SIZE),r7
	load	(r14+L_NVIS),r10
	load	(r14+L_NHI),r11
	load	(r14+L_CACHE),r2
	load	(r14+L_BASE),r3
	move	r4,r25
	shrq	#3,r25				; pw: cells per row
	mult	r25,r0				; cells (<= 4096)
	movei	#g2_ln,r9
	store	r0,(r9)
	move	r4,r21
	shlq	#3,r21
	sub	r4,r21				; 7 W: end of a cell row -> next one
	cmp	r1,r8
	movei	#.full,r9
	jump	ne,(r9)
	nop
	cmp	r6,r7
	movei	#.inc,r9
	jump	eq,(r9)
	nop
	; ---- new name table or plane size: every cell drawn, nothing valid before
.full:	store	r1,(r14+L_NT)
	store	r6,(r14+L_SIZE)
	moveq	#0,r10
	moveq	#0,r11
	move	r2,r9				; cache := 0
	move	r0,r6
	moveq	#0,r7
	store	r7,(r14+L_ROWS)
	store	r7,(r14+L_ROWS+1)
	store	r7,(r14+L_ROWS+2)
	store	r7,(r14+L_ROWS+3)
.fz:	store	r7,(r9)
	subq	#1,r6
	jr	ne,.fz
	addqt	#4,r9
	load	(r14+L_MIN),r9			; no minority cell
	move	r0,r6
	shrq	#5,r6
.fm:	store	r7,(r9)
	subq	#1,r6
	jr	ne,.fm
	addqt	#4,r9
	load	(r14+L_MIN),r9			; no tile used
	movei	#LUSE_OFF,r6
	add	r6,r9
	moveq	#16,r6
	shlq	#2,r6				; 64 longs
.fu:	store	r7,(r9)
	subq	#1,r6
	jr	ne,.fu
	addqt	#4,r9
	move	r0,r6				; cells
	moveq	#1,r5				; drawn whatever the cache says
	move	r25,r24				; cells left in this row
.fl:	movei	#render_cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addqt	#2,r1
	addqt	#4,r2
	addqt	#8,r3
	subq	#1,r24
	jr	ne,.fl1
	nop
	add	r21,r3				; next cell row
	move	r25,r24
.fl1:	subq	#1,r6
	movei	#.fl,r0
	jump	ne,(r0)
	nop
	movei	#.done,r0
	jump	t,(r0)
	nop
	; ---- same plane: the cells of the name table blocks written (list first, then drawn)
.inc:	moveq	#0,r5
	movei	#VRAM_G,r0
	move	r1,r7
	sub	r0,r7
	shrq	#8,r7				; first block >> 5 = its long in g2_chg, * 4
	shrq	#2,r7
	shlq	#2,r7
	add	r22,r7				; g2_chg long of the first block
	load	(r15+P_SHIFT),r0		; -log2(row bytes): log2(pw) = -P_SHIFT - 1
	neg	r0
	subq	#1,r0
	movei	#g2_lpw,r9
	store	r0,(r9)
	movei	#g2_ln,r9
	load	(r9),r6
	shrq	#9,r6				; g2_chg longs of the name table (cells / 16 / 32)
	movei	#LAY_LIST,r8
	moveq	#0,r9				; block number (from the first)
	moveq	#0,r12				; list length
.ib:	load	(r7),r13			; 32 blocks
	addqt	#4,r7
	cmpq	#0,r13
	jr	ne,.ib1
	nop
	addq	#32,r9
	subq	#1,r6
	movei	#.ib,r0
	jump	ne,(r0)
	nop
	movei	#.ibe,r0
	jump	t,(r0)
	nop
.ib1:	movei	#32,r26				; its bits, low first
.ib2:	btst	#0,r13
	jr	eq,.ib3
	shrq	#1,r13
	store	r9,(r8)				; listed
	addqt	#4,r8
	addq	#1,r12
.ib3:	subq	#1,r26
	jr	ne,.ib2
	addq	#1,r9
	subq	#1,r6
	movei	#.ib,r0
	jump	ne,(r0)
	nop
.ibe:	; draw the listed blocks' cells (r24 = list pointer, r25 = blocks left)
	move	r1,r27				; name table, cache, layer of the plane
	move	r2,r29
	move	r3,r30
	movei	#g2_pl,r0
	store	r27,(r0)
	addqt	#4,r0
	store	r29,(r0)
	addqt	#4,r0
	store	r30,(r0)
	movei	#LAY_LIST,r24
	move	r12,r25
	cmpq	#0,r25
	movei	#.tch,r0
	jump	eq,(r0)
	nop
.bl:	load	(r24),r9			; block: cells r9 * 16 ... + 15
	addqt	#4,r24
	shlq	#4,r9				; first cell i
	movei	#g2_pl,r0
	load	(r0),r1
	addqt	#4,r0
	load	(r0),r2
	addqt	#4,r0
	load	(r0),r3
	move	r9,r0
	shlq	#1,r0
	add	r0,r1				; entry
	shlq	#1,r0
	add	r0,r2				; cache
	movei	#g2_lpw,r0
	load	(r0),r0
	move	r9,r7
	sh	r0,r7				; (positive: right) cell row
	addq	#6,r0
	neg	r0
	sh	r0,r7				; * 8 rows * W = row << (log2(pw) + 6)
	add	r7,r3
	move	r25,r7				; (keep the count) pw - 1
	movei	#g2_lpw,r0
	load	(r0),r0
	moveq	#1,r8
	neg	r0
	sh	r0,r8
	subq	#1,r8				; pw - 1
	and	r9,r8
	shlq	#3,r8
	add	r8,r3				; + column * 8
	moveq	#16,r6
.bc:	movei	#render_cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addqt	#2,r1
	addqt	#4,r2
	subq	#1,r6
	jr	ne,.bc
	addqt	#8,r3
	subq	#1,r25
	movei	#.bl,r0
	jump	ne,(r0)
	nop
	; ---- tile data written: every cell whose tile changed, unless none of the tiles the plane
	; uses did (LUSE: a bit per tile set by render_cell, cleared by the full path)
.tch:	movei	#g2_tchg,r0
	load	(r0),r0
	movei	#.done,r21
	cmpq	#0,r0
	jump	eq,(r21)
	nop
	load	(r14+L_MIN),r9
	movei	#LUSE_OFF,r0
	add	r0,r9
	move	r22,r8
	moveq	#16,r6
	shlq	#2,r6				; 64 longs
	moveq	#0,r12
.tu:	load	(r9),r0				; used & written
	load	(r8),r13
	addqt	#4,r9
	and	r13,r0
	addqt	#4,r8
	subq	#1,r6
	jr	ne,.tu
	or	r0,r12
	cmpq	#0,r12
	jump	eq,(r21)
	nop
	movei	#g2_pl,r0
	load	(r0),r1
	movei	#g2_ln,r0
	load	(r0),r6
	shrq	#1,r6				; pairs of cells (rows are even)
	move	r4,r25
	shrq	#3,r25				; cells per row
	moveq	#1,r5
	movei	#.ts,r24
	movei	#.hit,r21
	jump	t,(r24)
	nop
.hit:	subqt	#4,r1				; both cells of the pair drawn again: cache and layer
	movei	#g2_pl,r0			; addresses of cell i = (entry - name table) / 2
	load	(r0),r9
	addqt	#4,r0
	move	r1,r8
	load	(r0),r2
	sub	r9,r8				; 2 i
	addqt	#4,r0
	add	r8,r2
	load	(r0),r3
	add	r8,r2				; cache + 4 i
	shrq	#1,r8
	move	r25,r9
	subq	#1,r9
	and	r8,r9				; column
	sub	r9,r8				; row * pw
	shlq	#6,r8				; * 64 = row * 8 * W
	shlq	#3,r9
	add	r8,r3
	add	r9,r3
	movei	#render_cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addqt	#2,r1
	addqt	#4,r2
	addqt	#8,r3
	movei	#render_cell,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	addqt	#2,r1
	cmpq	#0,r6
	jump	ne,(r24)
	nop
	movei	#.done,r0
	jump	t,(r0)
	nop
.ts:	load	(r1),r7				; two entries: their tiles written? (g2_chg bits)
	addqt	#4,r1
	move	r7,r0
	move	r7,r8
	shrq	#3,r0
	shrq	#19,r8
	and	r20,r0
	and	r20,r8
	add	r22,r0
	add	r22,r8
	load	(r0),r0
	load	(r8),r8
	move	r7,r9
	ror	r7,r0				; second entry (low half)
	shrq	#16,r9
	ror	r9,r8				; first entry
	or	r8,r0
	btst	#0,r0
	jump	ne,(r21)
	subq	#1,r6				; (counted either way)
	jump	ne,(r24)
	nop
.done:	store	r10,(r14+L_NVIS)
	store	r11,(r14+L_NHI)
	; the layer holds the majority priority: high if more than half the visible cells are
	; high. When that changes, the whole plane is drawn again.
	moveq	#0,r1
	move	r11,r0
	shlq	#1,r0
	cmp	r10,r0				; 2 * high - visible
	jr	mi,.mj
	nop
	jr	eq,.mj
	nop
	movei	#$8000,r1
.mj:	load	(r14+L_MAJ),r0
	cmp	r1,r0
	jr	eq,.mk
	nop
	store	r1,(r14+L_MAJ)
	moveq	#0,r0
	store	r0,(r14+L_NT)			; (invalid: the full path)
	movei	#lay_plane,r0
	jump	t,(r0)
	nop
.mk:	movei	#g2_lk,r1
	load	(r1),r0
	addqt	#32,r14				; next plane (L_SZ longs)
	addqt	#32,r14
	subq	#1,r0
	store	r0,(r1)
	movei	#lay_plane,r1
	jump	ne,(r1)
	nop
	.if	G2_SPRBLT
	moveq	#OV_L4,r0			; sprite cache (L4), then L2
	.else
	moveq	#OV_L2,r0
	.endif
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

;--------------------------------------------------------------------------------------------
; render_cell: cell of entry address r1, cache r2, layer r3 (pitch r4): drawn again if its entry
; differs from the cache or r5 <> 0; L_NVIS / L_NHI counts in r10 / r11. Constants: r16 $00FF00FF,
; r17 $0F0F0F0F, r18 $10101010, r19 g2_empty, r20 $FC. Uses r0, r7-r9, r12, r13, r23, r26, r27,
; r29-r31. Return (r28).
render_cell:
	loadw	(r1),r7				; entry
	load	(r2),r8				; entry | visible << 16 | 1 << 17
	move	r7,r0
	bset	#17,r0
	move	r8,r9
	bclr	#16,r9
	bclr	#18,r9
	cmp	r0,r9
	movei	#.do,r9
	jump	ne,(r9)
	nop
	cmpq	#0,r5
	jr	ne,.chk
	nop
	jump	t,(r28)
	nop
.chk:	btst	#16,r8				; same entry, drawn again anyway (its tile written): nothing
	jr	ne,.do				; to do if it was empty and still is (zeros in the layer)
	move	r7,r9
	shrq	#3,r9
	and	r20,r9
	add	r19,r9
	load	(r9),r9
	ror	r7,r9
	btst	#0,r9
	jr	eq,.do
	nop
	jump	t,(r28)
	nop
.do:	move	r7,r9				; visible: the tile is not empty
	shrq	#3,r9
	and	r20,r9				; (tile >> 5) * 4
	load	(r14+L_MIN),r12			; the tile marked used by the plane (LUSE)
	movei	#LUSE_OFF,r0
	add	r9,r12
	add	r0,r12
	load	(r12),r13
	ror	r7,r13
	move	r7,r0
	bset	#0,r13
	neg	r0
	ror	r0,r13
	store	r13,(r12)
	add	r19,r9
	load	(r9),r9
	ror	r7,r9
	moveq	#1,r12
	and	r12,r9
	xor	r12,r9				; 1: visible
	btst	#17,r8				; counts: the old cell out
	jr	eq,.ou
	nop
	btst	#16,r8
	jr	eq,.ou
	nop
	subq	#1,r10
	btst	#15,r8
	jr	eq,.ou
	nop
	subq	#1,r11
.ou:	cmpq	#0,r9				; the new one in
	jr	eq,.in
	nop
	addq	#1,r10
	btst	#15,r7
	jr	eq,.in
	nop
	addq	#1,r11
.in:	cmpq	#0,r9				; its row is used (L_ROWS)
	jr	eq,.rk
	move	r3,r0
	load	(r14+L_BASE),r13
	sub	r13,r0
	shrq	#11,r0
	move	r0,r13
	shrq	#5,r13
	addq	#L_ROWS,r13
	shlq	#2,r13
	load	(r14+r13),r12
	ror	r0,r12
	neg	r0
	bset	#0,r12
	ror	r0,r12
	store	r12,(r14+r13)
.rk:	moveq	#0,r12				; minority: visible, not of the layer's priority
	cmpq	#0,r9
	jr	eq,.mi
	nop
	load	(r14+L_MAJ),r0
	move	r7,r13
	shrq	#15,r13
	shlq	#15,r13
	cmp	r0,r13
	jr	eq,.mi
	nop
	moveq	#1,r12
.mi:	move	r9,r0				; cache: entry | visible << 16 | 1 << 17 | minority << 18
	shlq	#16,r0
	or	r7,r0
	bset	#17,r0
	move	r12,r13
	shlq	#18,r13
	or	r13,r0
	store	r0,(r2)
	move	r8,r13				; minority bitmap: toggled when the flag changes
	shrq	#18,r13
	moveq	#1,r0
	and	r0,r13
	cmp	r12,r13
	movei	#.mb,r0
	jump	eq,(r0)
	nop
	load	(r14+L_CACHE),r13
	move	r2,r0
	sub	r13,r0
	shrq	#2,r0				; cell
	move	r0,r13
	shrq	#5,r13
	shlq	#2,r13
	load	(r14+L_MIN),r29
	add	r29,r13
	load	(r13),r29
	moveq	#31,r30
	and	r30,r0
	moveq	#1,r30
	neg	r0
	sh	r0,r30				; 1 << (cell & 31)
	xor	r30,r29
	store	r29,(r13)
.mb:	cmpq	#0,r12
	jr	ne,.nd				; minority: not in the layer
	nop
	cmpq	#0,r9
	movei	#draw_cell,r0
	jump	ne,(r0)
	nop
.nd:	btst	#17,r8				; not drawn: zeros, unless already there (drawn and,
	jr	eq,.zr				; then, not in the layer)
	nop
	btst	#16,r8
	jr	eq,.sk
	nop
	btst	#18,r8
	jr	eq,.zr
	nop
.sk:	jump	t,(r28)
	nop
.zr:	moveq	#0,r0
	move	r3,r9
	moveq	#8,r12
.zl:	store	r0,(r9)
	addqt	#4,r9
	store	r0,(r9)
	subqt	#4,r9
	subq	#1,r12
	jr	ne,.zl
	add	r4,r9
	jump	t,(r28)
	nop
; draw_cell: the 8 rows of entry r7 (tile, palette, flips) at r3, pitch r4. Constants r16-r18.
; Uses r0, r8, r9, r12, r13, r23, r26, r27, r29-r31. Return (r28).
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
	jump	t,(r28)
	nop

