; Zero Tolerance (Jaguar) - GPU program for the 3D view (loaded in place of gpu.s in 3D mode).
;
; Commands (G_CMD / G_ARG, local RAM longs at fixed addresses, see mem.inc):
;   1  OLP := G_ARG (word-swapped)        3  render the 3D view, parameter block at G_ARG
;   9  stop (the GPU clears its own GO bit, rule 4)
; After a frame: G_DONE := its frame buffer; if G_QARG holds a queued parameter block, that frame
; starts at once (see g3_fend).
;
; 3D view: the face lists recorded by r3d.s (world corners, texture, shade) are projected with
; the camera, clipped (near plane, 90 degree frustum); each screen column keeps its nearest
; solid face and its nearest see-through face (pass 1). The background (ceiling and floor
; colours) is filled by the blitter. Pass 2 draws the walls, two screen columns at a time when
; they show the same face (long writes), then the see-through faces over them; pass 3 the sprites.
; A texture column is first expanded into local RAM (g3_buf: one long per texel, its colour
; twice), so that the row loops read no main RAM. Pixel 0 is transparent: the sky is another
; object of the display list, under this frame (r3d.s sky_op).
;
; Fixed point: world units = 1/256 cell. iz = 2^22/depth. u = texture column * 16 (0..2048).

	.gpu
	.org	$F03000

; parameter block (longs, r3d.s Q3_*)
Q_FB	equ	0			; frame (16 bpp, 320 x 200)
Q_FACES	equ	1
Q_NF	equ	2
Q_CAMX	equ	3
Q_CAMY	equ	4
Q_COS	equ	5			; direction vector, 256 = 1
Q_SIN	equ	6
Q_CAMH	equ	7			; height of the eye * 16 (signed; r3d.s)
Q_TEX	equ	8			; texture cache: slot*4096 + column*64 + row, palette index
Q_COLS	equ	11			; column buffer (32 bytes per column)
Q_PAL	equ	12			; 32 longs: 16 colours + 16 shaded colours (RGB16 twice; 0: transparent)
Q_FACES2 equ	13			; second face list (previous view)
Q_NF2	equ	14
Q_BG	equ	15			; background: runs of rows (colour twice, rows <= 100), 0 rows: end
Q_SPR	equ	20			; sprites (16 bytes each, far to near)
Q_NSPR	equ	21

NEAR	equ	24
SCR_W	equ	320
SCR_H	equ	200
PAIR_H	equ	72			; walls this high: two columns drawn as one even if their texture
					; columns differ (by 2 at most)

; wait for the blitter (r19 = B_CMD). Uses r0.
	.macro	BWAIT
.\~:	load	(r19),r0
	btst	#0,r0
	jr	eq,.\~
	nop
	.endm

g3_entry:
	moveq	#0,r0
	movei	#G_DIVCTRL,r1
	store	r0,(r1)				; 32/32 unsigned division
g3_idle:
	movei	#G_CMD,r14
.wt:	load	(r14),r0
	cmpq	#0,r0
	jr	eq,.wt
	nop
	cmpq	#1,r0
	jr	ne,.n1
	nop
	load	(r14+1),r1
	movei	#OLP,r2
	store	r1,(r2)
	movei	#g3_done,r0
	jump	t,(r0)
	nop
.n1:	cmpq	#9,r0
	jr	ne,.n9
	nop
	moveq	#0,r0
	store	r0,(r14)			; command done
	movei	#G_CTRL,r1
	store	r0,(r1)				; GO = 0: the GPU stops itself
	nop
	nop
.n9:	cmpq	#3,r0
	jr	ne,g3_done
	nop
	movei	#r3d_frame,r0
	jump	t,(r0)
	nop
g3_done:
	moveq	#0,r0
	movei	#G_CMD,r14
	movei	#g3_idle,r1
	jump	t,(r1)
	store	r0,(r14)

; end of a 3D frame: publish it (G_DONE, shown at the next VBlank),
; then start the queued frame at once if the 68000 posted one (G_QARG), else go idle. With three
; frame buffers the GPU no longer waits for a VBlank between frames (triple buffering).
g3_fend:
	.if	ZT_DIAG				; diagnostic build: G_BUSY += time of this frame
	movei	#g3_ts,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	movefa	r31,r1
	sub	r1,r0
	jr	pl,.dt
	nop
	moveq	#0,r0				; (VBlank count wrapped: sample lost)
.dt:	load	(r15+3),r2			; G_BUSY
	add	r0,r2
	store	r2,(r15+3)
	.endif
	movei	#G_ARG,r14
	load	(r14),r14
	nop
	load	(r14+Q_FB),r0
	movei	#G_DONE,r1
	store	r0,(r1)
	movei	#G_QARG,r1
	load	(r1),r2
	movei	#g3_done,r0
	cmpq	#0,r2
	jump	eq,(r0)
	nop
	moveq	#0,r0
	store	r0,(r1)				; taken
	movei	#G_ARG,r1
	store	r2,(r1)
	movei	#G_CMD,r14			; (G_CMD stays 3: busy)
	movei	#r3d_frame,r0
	jump	t,(r0)
	nop

	.if	ZT_DIAG
; diagnostic build: r0 = time in half-lines = G_VBL * G_HLV + half-lines since the VBlank line
; (VC - G_VIL, modulo G_HLV). The VBlank count is taken modulo 65536 (16 x 16 mult): only
; differences are used. Uses r1-r3, r15 (= G_HLV). Return (r30).
g3_ts:
	movei	#G_HLV,r15
	movei	#VC,r1
	load	(r15+2),r0			; G_VBL
	load	(r15),r2
	loadw	(r1),r3
	shlq	#16,r0
	load	(r15+1),r1			; G_VIL
	shrq	#16,r0
	shlq	#32-11,r3
	mult	r2,r0				; VBlank count * half-lines per frame
	shrq	#32-11,r3
	sub	r1,r3				; half-lines since the VBlank line
	jr	pl,.pos
	nop
	add	r2,r3
.pos:	add	r3,r0
	jump	t,(r30)
	nop
	.endif

;--------------------------------------------------------------------------------------------
r3d_frame:
	.if	ZT_DIAG				; diagnostic build: start time of the frame
	movei	#g3_ts,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	moveta	r0,r31				; r31'
	.endif
	load	(r14+1),r14			; parameter block
	load	(r14+Q_PAL),r1
	movei	#g3_pal,r2
	movei	#32,r3
.pal:	load	(r1),r0
	addqt	#4,r1
	subq	#1,r3
	store	r0,(r2)
	jr	ne,.pal
	addqt	#4,r2
	; the blitter: column buffer := 0 (iz = 0 in both layers: nothing), then the background
	movei	#B_CMD,r19
	BWAIT
	load	(r14+Q_COLS),r1
	load	(r14+Q_FB),r2
	load	(r14+Q_BG),r5
	movei	#A1_BASE,r15
	store	r1,(r15)
	movei	#PIXEL16|XADDPHR|WID320,r1
	store	r1,(r15+1)			; A1_FLAGS
	moveq	#0,r1
	store	r1,(r15+2)			; A1_CLIP
	store	r1,(r15+3)			; A1_PIXEL
	store	r1,(r15+4)			; A1_STEP
	store	r1,(r15+26)			; B_PATD
	store	r1,(r15+27)
	movei	#$10000|(SCR_W*16),r1		; 32 bytes per column
	store	r1,(r15+15)			; B_COUNT
	moveq	#1,r8
	shlq	#16,r8				; PATDSEL
	store	r8,(r19)
	BWAIT
	store	r2,(r15)
	moveq	#0,r3				; y
	movei	#.run,r9
	moveq	#SCR_W/64,r10
	movei	#.bgend,r11
	shlq	#6,r10
.run:	load	(r5),r2				; colour
	addqt	#4,r5
	load	(r5),r4				; rows
	addqt	#4,r5
	cmpq	#0,r4
	jump	eq,(r11)
	nop
	BWAIT
	store	r2,(r15+26)
	store	r2,(r15+27)
	move	r3,r0
	shlq	#16,r0
	store	r0,(r15+3)
	add	r4,r3
	mult	r10,r4				; one line of rows * 320 pixels
	bset	#16,r4
	store	r4,(r15+15)
	store	r8,(r19)
	jump	t,(r9)
	nop
.bgend:						; (the last run goes on during pass 1)

;---------------------------------------------------------------- pass 1: faces -> columns
	load	(r14+Q_CAMX),r16
	load	(r14+Q_CAMY),r17
	load	(r14+Q_COS),r18
	load	(r14+Q_SIN),r19
	load	(r14+Q_COLS),r20
	moveq	#0,r1
	moveta	r1,r1				; r1': list 0 (current view) first
	load	(r14+Q_FACES),r15
	load	(r14+Q_NF),r21
list_start:
	cmpq	#0,r21
	movei	#list_end,r0
	jump	eq,(r0)
	nop
face:
	; corner 1
	loadw	(r15),r1
	addqt	#2,r15
	sub	r16,r1				; dx
	loadw	(r15),r2
	addqt	#2,r15
	sub	r17,r2				; dy
	movei	#cam,r0
	move	pc,r31
	jump	t,(r0)
	addq	#6,r31
	move	r3,r22				; D1
	move	r4,r23				; L1
	moveq	#0,r24				; u1
	; corner 2
	loadw	(r15),r1
	addqt	#2,r15
	sub	r16,r1
	loadw	(r15),r2
	addqt	#2,r15
	sub	r17,r2				; (r0: still cam)
	move	pc,r31
	jump	t,(r0)
	addq	#6,r31
	move	r3,r25				; D2
	move	r4,r26				; L2
	moveq	#1,r27				; u2 = 128 * 16
	shlq	#11,r27
	; texture (the record's copy of the descriptor: 8 strip numbers at +16), slope, layer
	move	r15,r28
	addqt	#8,r28				; descriptor address
	loadw	(r15),r0			; slope
	addqt	#2,r15
	cmpq	#0,r0
	jr	eq,.nosh
	nop
	bset	#0,r28				; bit 0: sloped (descriptor addresses are even)
.nosh:	loadw	(r15),r0			; flags
	addqt	#22,r15				; next face (records of 32 bytes)
	moveq	#1,r1
	and	r1,r0
	shlq	#4,r0				; layer offset in the column entry: 0 solid, 16 see-through
	moveta	r0,r0				; r0'
	; near plane
	movei	#clip,r8
	movei	#next_face,r12
	move	r22,r1
	move	r25,r2
	moveq	#NEAR,r0
	sub	r0,r1
	sub	r0,r2
	move	pc,r31
	jump	t,(r8)
	addq	#6,r31
	; left plane: D + L >= 0
	move	r22,r1
	add	r23,r1
	move	r25,r2
	add	r26,r2
	move	pc,r31
	jump	t,(r8)
	addq	#6,r31
	; right plane: D - L >= 0
	move	r22,r1
	sub	r23,r1
	move	r25,r2
	sub	r26,r2
	move	pc,r31
	jump	t,(r8)
	addq	#6,r31
	; project: sx = 160 + L*160/D (8.8), iz = 2^22/D, uz = u * iz
	movei	#sdiv,r9
	movei	#160*256,r13
	move	r23,r1
	movei	#160,r10
	imult	r10,r1
	shlq	#8,r1
	move	r22,r2
	move	pc,r30
	jump	t,(r9)
	addq	#6,r30
	add	r13,r1
	move	r1,r23				; sx1 (8.8)
	move	r26,r1
	imult	r10,r1
	shlq	#8,r1
	move	r25,r2
	move	pc,r30
	jump	t,(r9)
	addq	#6,r30
	add	r13,r1
	move	r1,r26				; sx2
	moveq	#1,r1
	shlq	#22,r1
	move	r1,r2
	div	r22,r1
	or	r1,r1				; (scoreboard: two divides)
	div	r25,r2
	move	r1,r22				; iz1
	or	r2,r2
	move	r2,r25				; iz2
	move	r22,r1
	move	r24,r2
	movei	#umul,r8
	move	pc,r30
	jump	t,(r8)
	addq	#6,r30
	move	r1,r24				; uz1
	move	r25,r1
	move	r27,r2
	move	pc,r30
	jump	t,(r8)
	addq	#6,r30
	move	r1,r27				; uz2
	; left to right
	cmp	r23,r26				; sx2 - sx1
	jr	pl,.ordered
	nop
	move	r22,r0
	move	r25,r22
	move	r0,r25
	move	r23,r0
	move	r26,r23
	move	r0,r26
	move	r24,r0
	move	r27,r24
	move	r0,r27
.ordered:
	; columns [xa, xb)
	moveq	#1,r0
	shlq	#7,r0
	move	r23,r10
	add	r0,r10
	sharq	#8,r10				; xa
	move	r26,r11
	add	r0,r11
	sharq	#8,r11				; xb
	cmpq	#0,r10
	jr	pl,.xa0
	nop
	moveq	#0,r10
.xa0:	moveq	#SCR_W/64,r0
	shlq	#6,r0
	cmp	r0,r11
	jr	mi,.xb0
	nop
	move	r0,r11
.xb0:	cmp	r10,r11				; xb - xa
	jump	mi,(r12)
	nop
	jump	eq,(r12)
	nop
	; per-column steps: diz = ((iz2-iz1)<<8) / w, duz = ((uz2-uz1)<<2) / (w>>6)
	move	r26,r12
	sub	r23,r12				; w (8.8) >= 0
	jr	ne,.wok
	nop
	moveq	#1,r12
.wok:	move	r25,r1
	sub	r22,r1
	shlq	#8,r1
	move	r12,r2
	move	pc,r30
	jump	t,(r9)
	addq	#6,r30
	move	r1,r6				; diz
	move	r27,r1
	sub	r24,r1
	shlq	#2,r1
	move	r12,r2
	shrq	#6,r2
	jr	ne,.w6
	nop
	moveq	#1,r2
.w6:	move	pc,r30
	jump	t,(r9)
	addq	#6,r30
	move	r1,r7				; duz
	; column loop
	move	r10,r1
	shlq	#5,r1
	add	r20,r1
	movefa	r0,r0
	add	r0,r1				; &cols[xa].layer
	move	r11,r9
	sub	r10,r9				; count
	move	r22,r2				; iz
	move	r24,r3				; uz
	movei	#.col,r8
.col:	load	(r1),r0				; current iz
	cmp	r0,r2				; iz - old
	jr	mi,.skip
	nop
	jr	eq,.skip
	nop
	store	r2,(r1)
	move	r1,r4
	addqt	#4,r4
	store	r3,(r4)
	addqt	#4,r4
	store	r28,(r4)
.skip:	add	r6,r2
	add	r7,r3
	addqt	#32,r1
	subq	#1,r9
	jump	ne,(r8)
	nop
next_face:
	subq	#1,r21
	movei	#face,r0
	jump	ne,(r0)
	nop
list_end:
	movefa	r1,r1
	cmpq	#0,r1
	movei	#pass2,r0
	jump	ne,(r0)
	moveq	#1,r1
	moveta	r1,r1				; list 1 (previous view)
	load	(r14+Q_FACES2),r15
	load	(r14+Q_NF2),r21
	movei	#list_start,r0
	jump	t,(r0)
	nop

;---------------------------------------------------------------- pass 2: draw the walls
; registers kept: r14 texture column buffer used last, r18 what it holds (r14' and r18', other bank:
; the other buffer), r16 texel bank, r19 pitch, r20 column pair in the frame, r21 pairs left (bit 16:
; its solid layer is drawn already), r22 its column entries, r28 expand's mask
pass2:
	movei	#B_CMD,r19
	BWAIT					; (the background is finished)
	load	(r14+Q_CAMH),r20
	load	(r14+Q_COLS),r22
	moveta	r20,r13				; r13'
	load	(r14+Q_TEX),r16
	load	(r14+Q_FB),r20
	moveq	#SCR_W/64,r19
	moveq	#SCR_W/64,r21
	shlq	#7,r19				; SCR_W * 2
	shlq	#5,r21				; SCR_W / 2
	movei	#g3_buf,r14
	movei	#$3C3C3C3C,r28
	movei	#g3_buf2,r0
	moveq	#1,r18
	neg	r18				; nothing
	moveta	r0,r14
	moveta	r18,r18
pair:
	move	r22,r15
	movei	#.solid,r0
	btst	#16,r21
	jump	ne,(r0)				; (drawn with the previous pair)
	bclr	#16,r21
	btst	#2,r20
	; Four columns at once (phrase writes): the same wall, high enough, not too slanted
	movei	#.two,r24
	jump	ne,(r24)
	nop
	load	(r15+2),r3
	load	(r15+10),r1
	load	(r15+18),r2
	load	(r15+26),r0
	cmp	r3,r1
	jump	ne,(r24)
	cmp	r3,r2
	jump	ne,(r24)
	cmp	r3,r0
	jump	ne,(r24)
	cmpq	#0,r3
	jump	eq,(r24)
	nop
	load	(r15),r1
	movei	#htex,r25
	move	pc,r30
	jump	t,(r25)
	addq	#6,r30
	move	r11,r9
	move	r2,r8
	addqt	#32,r15
	addqt	#32,r15
	load	(r15),r1
	move	pc,r30
	jump	t,(r25)
	addq	#6,r30
	movei	#PAIR_H,r1
	sub	r11,r9
	cmp	r1,r11
	jump	mi,(r24)
	abs	r9
	move	r11,r0
	shrq	#6,r0
	cmp	r9,r0				; heights: h/64 apart at most (two columns)
	jump	mi,(r24)
	move	r2,r0
	sub	r8,r0
	abs	r0
	cmpq	#5,r0				; texture columns: 4
	jump	pl,(r24)
	move	r2,r25				; draw: the right texture column
	move	r8,r2				; the left one
	move	r3,r8
	move	r20,r6
	moveq	#4,r10
	bset	#16,r21
	movei	#draw,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
	movei	#.solid,r0
	jump	t,(r0)
.two:	move	r22,r15				; (also in the jump's delay slot)
	nop
	load	(r15),r1			; iz, left and right
	load	(r15+8),r2
	moveq	#0,r26				; solid layer: opaque loops
	movei	#layer,r0
	move	pc,r31
	jump	t,(r0)
	addq	#6,r31
.solid:	; see-through layer, where it is nearer than the solid one
	move	r22,r15
	nop
	load	(r15),r3
	load	(r15+4),r1
	load	(r15+8),r4
	load	(r15+12),r2
	cmp	r1,r3				; solid - see-through
	jr	mi,.kl
	nop
	moveq	#0,r1
.kl:	cmp	r2,r4
	jr	mi,.kr
	nop
	moveq	#0,r2
.kr:	move	r1,r0
	or	r2,r0
	jr	eq,.next
	nop
	addqt	#16,r15				; (layer reads the entry at r15)
	moveq	#1,r26
	movei	#layer,r0
	move	pc,r31
	jump	t,(r0)
	addq	#6,r31
.next:	addqt	#32,r22
	addqt	#32,r22
	addqt	#4,r20
	subq	#1,r21
	movei	#pair,r0
	jump	ne,(r0)
	nop

;---------------------------------------------------------------- pass 3: sprites
; Sprite records (r3d.s, far to near): x, y, w, h (original 128 x 80 view), z (16384/depth),
; flags (bit 0 mirrored, bit 1 shaded), graphics: the smoothed x2 copy (r3d.s spr_get), 32 byte
; columns x 64 rows, two pixels per byte: 64 x 64 pixels, 0 transparent.
; The original view maps onto ours x 2.5 horizontally (its columns are 2 pixels wide), x 1.25
; vertically (rows 0-79 -> 50-149); its depth units x 256 are our iz.
; Per sprite: r8 first source row (16.16), r10 first row in the frame, r11 rows, r12 / r17 source
; steps (rows, columns), r15 palette, r16 graphics, r18 source column in g3_buf, r23 z, r24 column
; entry, r25 source column (16.16), r26 columns left, r27 x, r31 flags; r20 = nexts
	movei	#G_ARG,r15
	load	(r15),r15
	nop
	load	(r15+Q_NSPR),r21
	cmpq	#0,r21
	movei	#g3_fend,r0
	jump	eq,(r0)
	nop
	load	(r15),r0			; frame (Q_FB = 0)
	load	(r15+Q_COLS),r1
	load	(r15+Q_SPR),r22
	moveta	r0,r0				; r0'
	moveta	r1,r1				; r1'
	movei	#nexts,r20
sprite:
	loadw	(r22),r1			; x
	shlq	#16,r1
	sharq	#16,r1
	move	r1,r27
	shlq	#2,r27
	add	r1,r27
	sharq	#1,r27				; x0 = x * 2.5
	move	r22,r4
	addqt	#2,r4
	loadw	(r4),r3				; y
	shlq	#16,r3
	sharq	#16,r3
	move	r3,r7
	shlq	#2,r7
	add	r3,r7
	sharq	#2,r7
	addq	#SCR_H/8,r7
	addq	#SCR_H/8,r7			; y0 = 50 + y * 1.25
	addqt	#2,r4
	loadw	(r4),r5				; w (orig columns)
	addqt	#2,r4
	loadw	(r4),r6				; h (orig rows)
	addqt	#2,r4
	loadw	(r4),r23			; z
	addqt	#2,r4
	loadw	(r4),r31			; flags
	addqt	#2,r4
	load	(r4),r16			; graphics
	move	r5,r26
	shlq	#2,r26
	add	r5,r26
	shrq	#1,r26				; wp = w * 2.5 (pixels)
	jump	eq,(r20)
	nop
	move	r6,r11
	shlq	#2,r11
	add	r6,r11
	shrq	#2,r11				; hp = h * 1.25
	jump	eq,(r20)
	nop
	shlq	#8,r23				; z -> our iz units
	; source steps (16.16): column = 64 / wp, row = 64 / hp
	moveq	#1,r17
	shlq	#22,r17				; 64 << 16
	move	r17,r12
	div	r26,r17
	or	r17,r17
	div	r11,r12
	movei	#g3_pal,r15
	btst	#1,r31
	jr	eq,.np
	or	r12,r12
	addqt	#32,r15
	addqt	#32,r15
.np:	; rows [y0, y0 + hp) clipped to the view
	moveq	#0,r8
	cmpq	#0,r7
	jr	pl,.cy
	nop
	neg	r7
	sub	r7,r11				; rows cut at the top
	move	r12,r1
	move	r7,r2
	movei	#umul,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	move	r1,r8				; source row after the cut
	moveq	#0,r7
.cy:	movei	#SCR_H,r0
	sub	r7,r0
	cmp	r11,r0
	jr	pl,.ch
	nop
	move	r0,r11
.ch:	cmpq	#1,r11
	jump	mi,(r20)
	nop
	move	r7,r10
	mult	r19,r10
	sub	r19,r10				; (one row up: the loops add the pitch first)
	; columns [x0, x0 + wp) clipped
	moveq	#0,r25
	cmpq	#0,r27
	jr	pl,.cx
	nop
	neg	r27				; columns cut on the left
	sub	r27,r26
	move	r17,r1
	move	r27,r2
	movei	#umul,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	move	r1,r25				; source column after the cut
	moveq	#0,r27
.cx:	moveq	#SCR_W/64,r0
	shlq	#6,r0
	sub	r27,r0				; columns up to the right edge
	cmp	r26,r0
	jr	pl,.cw
	nop
	move	r0,r26
.cw:	cmpq	#1,r26
	jump	mi,(r20)
	nop
	movefa	r1,r24
	movefa	r0,r1
	move	r27,r0
	add	r1,r10
	shlq	#5,r0
	add	r0,r24
	moveq	#1,r18
	neg	r18
.scol:	load	(r24),r2			; wall in front?
	moveq	#1,r4				; one column
	cmp	r23,r2				; wall - sprite
	movei	#.adv,r0
	jump	pl,(r0)				; wall at least as near: hidden
	nop
	move	r25,r3				; source pixel column 0..63
	shrq	#16,r3
	btst	#0,r31
	jr	eq,.nmir
	nop
	movei	#63,r0
	sub	r3,r0
	move	r0,r3
.nmir:	cmp	r3,r18
	movei	#.have,r0
	jump	eq,(r0)
	nop
	move	r3,r18
	moveq	#1,r0				; even: high nibble, >> 2; odd: low nibble, << 2
	and	r3,r0
	shlq	#2,r0
	moveq	#2,r30
	sub	r0,r30
	shrq	#1,r3
	shlq	#6,r3
	move	r16,r1
	add	r3,r1
	move	r14,r2
	moveq	#16,r3
	movei	#expand,r0
	move	pc,r13
	jump	t,(r0)
	addq	#6,r13
.have:	; two columns at once? x even, both in the clip and visible, the sprite not much reduced
	moveq	#1,r4
	movei	#tcolw,r9
	movei	#.one,r5
	btst	#0,r27
	jump	ne,(r5)
	cmpq	#2,r26
	jump	mi,(r5)
	move	r24,r0
	movei	#$14000,r1
	addqt	#32,r0
	cmp	r1,r17
	jr	pl,.one
	nop					; (no load here: it could land after .one's move to r0)
	load	(r0),r0
	cmp	r23,r0
	jr	pl,.one
	nop
	moveq	#2,r4
	movei	#tcoll,r9
.one:	move	r27,r6
	move	r11,r7
	shlq	#1,r6
	move	r8,r13
	add	r10,r6
	move	r8,r0
	move	pc,r29
	jump	t,(r9)
	addq	#6,r29
.adv:	add	r4,r27				; r4 columns done
	add	r17,r25
	addqt	#32,r24
	cmpq	#1,r4
	jr	eq,.a1
	sub	r4,r26
	add	r17,r25
	addqt	#32,r24
	cmpq	#0,r26
.a1:	movei	#.scol,r0
	jump	ne,(r0)
	nop
nexts:	addqt	#16,r22
	subq	#1,r21
	movei	#sprite,r0
	jump	ne,(r0)
	nop
	movei	#g3_fend,r0
	jump	t,(r0)
	nop

; layer: a pair of columns of one layer. r1 / r2 = iz of the left / right one (0: nothing),
; r15 = the left entry, r26 = 0 opaque, 1 texel 0 transparent. Return (r31).
layer:
	movei	#.left,r0
	cmpq	#0,r1
	jump	ne,(r0)
	nop
	cmpq	#0,r2
	jump	eq,(r31)			; nothing at all
	nop
	addqt	#32,r15				; the right column alone
	move	r2,r1
	movei	#htex,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	load	(r15+2),r3
	move	r20,r6
	move	r26,r10
	addqt	#2,r6
	movei	#draw,r0
	jump	t,(r0)
	move	r31,r29				; (returns to our caller)
.left:	move	r2,r27
	movei	#htex,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	load	(r15+2),r3
	cmpq	#0,r27
	jr	ne,.both
	nop
	move	r20,r6				; the left one alone
	move	r26,r10
	movei	#draw,r0
	jump	t,(r0)
	move	r31,r29
.both:	move	r11,r9				; left: r9 height, r24 texture column, r25 descriptor
	move	r2,r24
	move	r3,r25
	addqt	#32,r15
	move	r27,r1
	movei	#htex,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	load	(r15+2),r8			; right: r27, r23, r8
	move	r11,r27
	move	r2,r23
	move	r20,r6
	move	r24,r2
	move	r25,r3
	movei	#.sep,r7
	cmp	r8,r25
	jump	ne,(r7)				; another face kind
	move	r9,r11
	sub	r9,r27
	move	r27,r0
	add	r9,r27
	abs	r0
	cmpq	#3,r0
	jump	pl,(r7)				; heights too different
	move	r23,r0
	sub	r24,r0
	jr	eq,.pair			; same texture column
	abs	r0
	movei	#PAIR_H,r1
	cmpq	#3,r0
	jr	pl,.sep
	cmp	r1,r9
	jr	mi,.sep				; far wall: every texture column
	nop
.pair:	move	r26,r10
	movei	#draw,r0
	addq	#2,r10				; long loops
	jump	t,(r0)
	move	r31,r29
.sep:	move	r26,r10
	movei	#draw,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
	move	r27,r11
	move	r23,r2
	move	r8,r3
	move	r20,r6
	move	r26,r10
	addqt	#2,r6
	movei	#draw,r0
	jump	t,(r0)
	move	r31,r29

; htex: r1 = iz (> 0), r15 = its entry -> r11 = height on screen (>= 1), r2 = texture column
; (0-255). h = 20480/depth = iz*5 >> 10 (original rows x 1.25: same scale as the 2-pixel-wide
; original columns x 2.5). Return (r30). Uses r0.
htex:
	load	(r15+1),r2			; u = uz / iz
	move	r1,r11
	shlq	#2,r11
	or	r2,r2
	add	r1,r11
	div	r1,r2
	shrq	#10,r11
	jr	ne,.hok
	nop
	moveq	#1,r11
.hok:	movei	#255,r0
	shrq	#3,r2
	cmp	r0,r2
	jr	mi,.u
	nop
	move	r0,r2
.u:	jump	t,(r30)
	nop

; draw: a wall column, centred on the view when the eye is halfway up (else h * H / 64 rows lower,
; H = the eye's height + the wall's own at this texture column if it is sloped): r11 = height h,
; r2 = texture column, r3 = descriptor | sloped (bit 0), r6 = its place in the first row of the frame, r10 = loop (0 word, 1 word
; transparent, 2 long, 3 long transparent, 4 phrase: r25 = texture column of its right half,
; r8 = r3).
; Return (r29). The height is made even: the loops draw two rows at a time. So are the parts
; cut at the top and at the bottom, one row out of the frame if needed (mem.inc FB3D_SIZE).
; Far walls: one texel of 2 or 4 is enough (r17: 1, 2).
; Uses r0-r7, r9-r13, r15, r17, r27, r30.
draw:
	addqt	#1,r11
	moveq	#1,r12				; v step (16.16: 128 texels)
	shlq	#23,r12
	moveq	#1,r0
	bclr	#0,r11
	moveq	#0,r17
	shlq	#6,r0
.far:	cmp	r11,r0
	jr	mi,.near
	nop
	shrq	#1,r12
	addq	#1,r17
	cmpq	#2,r17
	jr	ne,.far
	shrq	#1,r0
.near:	div	r11,r12
	movefa	r13,r5				; H * 16
	btst	#0,r3
	jr	eq,.flat
	move	r3,r4
	subq	#5,r4				; + e1 + (e2 - e1) * column / 256 (words before the
	load	(r4),r4				; descriptor)
	move	r4,r9
	shlq	#16,r9
	sharq	#12,r4
	sharq	#12,r9
	sub	r4,r9
	imult	r2,r9
	add	r4,r5
	sharq	#8,r9
	add	r9,r5
.flat:	move	r11,r0
	movei	#SCR_H/2,r7
	shrq	#1,r0
	imult	r11,r5
	sub	r0,r7
	sharq	#10,r5
	moveq	#0,r13				; v
	add	r5,r7				; top = 100 - h/2 + h * H / 64
	jr	pl,.top
	move	r7,r0
	neg	r0				; rows above the view (v step / 4 < 65536: h > 8)
	move	r12,r13
	bclr	#0,r0
	shrq	#2,r13
	add	r0,r7				; (0 or -1)
	mult	r0,r13
	sub	r0,r11
	shlq	#2,r13
.top:	movei	#SCR_H+1,r0			; rows = min(h, 200 - top, made even)
	sub	r7,r0
	bclr	#0,r0
	cmp	r0,r11
	jr	mi,.rows
	nop
	move	r0,r11
.rows:	cmpq	#1,r11
	jump	mi,(r29)			; none
	imult	r19,r7
	moveta	r13,r12				; r12'
	add	r7,r6
	sub	r19,r6				; (one row up: the loops add the pitch first)
.tex:	move	r3,r1
	move	r2,r0
	bclr	#0,r1
	shrq	#6,r0				; strip pair 0..3
	movei	#63,r5
	shlq	#2,r0
	and	r2,r5
	add	r0,r1
	shlq	#6,r5				; column in the strips * 64
	loadw	(r1),r0				; upper strip (its texture cache slot: r3d.s tex_get)
	addqt	#2,r1
	loadw	(r1),r1				; lower strip
	shlq	#12,r0
	shlq	#12,r1
	add	r5,r0
	add	r5,r1
	movei	#g3_exp,r9			; expand for this distance
	shlq	#2,r17
	add	r17,r9
	move	r1,r30				; the buffer's contents: distance, both columns
	shlq	#11,r17
	shrq	#5,r30
	or	r30,r17
	move	r0,r30
	shlq	#14,r30
	load	(r9),r9
	or	r30,r17
	cmp	r17,r18
	movei	#.have,r7
	jump	eq,(r7)
	movefa	r18,r30				; the other buffer: it holds this column, or its
	moveta	r18,r18				; contents are the older ones
	movefa	r14,r5
	moveta	r14,r14
	move	r30,r18
	cmp	r17,r18
	jump	eq,(r7)
	move	r5,r14
	move	r17,r18
	movei	#g3_pal,r15
	move	r1,r17
	move	r0,r1
	add	r16,r17
	add	r16,r1
	move	r14,r2
	moveq	#2,r30
	moveq	#16,r3
	neg	r30				; texel << 2
	move	pc,r13
	jump	t,(r9)
	addq	#6,r13
	move	r17,r1
	moveq	#16,r3
	move	pc,r13
	jump	t,(r9)
	addq	#6,r13
.have:	movei	#g3_loops,r1
	cmpq	#4,r10
	jr	mi,.place
	nop
	jr	ne,.right
	moveq	#5,r10
	move	r14,r27				; phrases: now the right half
	move	r25,r2
	move	r8,r3
	movei	#.tex,r7
	jump	t,(r7)
	moveq	#0,r17
.right:	move	r14,r15
	move	r27,r14
.place:	move	r11,r7
	movefa	r12,r13
	shlq	#2,r10
	add	r10,r1
	load	(r1),r9
	movei	#G_HIDATA,r4
	move	r12,r1
	shrq	#15,r1				; v step < half a texel: phrases twice (ocolp)
	jump	t,(r9)
	move	r13,r0

; Row loops: r7 rows (> 0) from the row below r6 (pitch r19), source r14 at v = r13 = r0 (16.16,
; += r12). r9 = the loop. Return (r29). Uses r0-r2, r6, r7, r13.
; ocol: opaque, an even number of rows; tcol: pixels 0 not drawn. w: one column (words), l: two
; (longs). ocolp: four (r14 left, r15 right, r4 = G_HIDATA; returns r14 = r15).
; A local load or store waits for the end of the previous store to main RAM (about 12 ticks):
; hence two loads, then two stores.
ocolw:	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	move	r13,r0
	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	load	(r14+r0),r2
	move	r13,r0
	storew	r1,(r6)
	add	r19,r6
	subq	#2,r7
	jump	ne,(r9)
	storew	r2,(r6)
	jump	t,(r29)
	nop
ocoll:	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	move	r13,r0
	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	load	(r14+r0),r2
	move	r13,r0
	store	r1,(r6)
	add	r19,r6
	subq	#2,r7
	jump	ne,(r9)
	store	r2,(r6)
	jump	t,(r29)
	nop
ocolp:	movei	#.once,r9
	jump	ne,(r9)				; (flags: draw's shrq)
	nop
	movei	#.twice,r9
	add	r12,r12
.twice:	shrq	#16,r0				; the same texels on two rows
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	load	(r15+r0),r2
	move	r13,r0
	store	r1,(r4)
	storep	r2,(r6)
	add	r19,r6
	subq	#2,r7
	jump	ne,(r9)
	storep	r2,(r6)
	jump	t,(r29)
	move	r15,r14
.once:	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	load	(r15+r0),r2
	move	r13,r0
	store	r1,(r4)
	subq	#1,r7
	jump	ne,(r9)
	storep	r2,(r6)
	jump	t,(r29)
	move	r15,r14
tcolw:	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	move	r13,r0
	cmpq	#0,r1
	jr	eq,.z
	subq	#1,r7
	storew	r1,(r6)
.z:	jump	ne,(r9)
	nop
	jump	t,(r29)
	nop
tcoll:	shrq	#16,r0
	add	r12,r13
	shlq	#2,r0
	add	r19,r6
	load	(r14+r0),r1
	move	r13,r0
	cmpq	#0,r1
	jr	eq,.z
	subq	#1,r7
	store	r1,(r6)
.z:	jump	ne,(r9)
	nop
	jump	t,(r29)
	nop

; expand: r3 longs (4 texels each) at r1 -> colours at r2 (local RAM). r30 = shift that brings
; the texels to bits 2-5 of their bytes, r28 = $3C3C3C3C, r15 = palette. Advances r1, r2.
; Return (r13). Uses r0, r4, r5, r7.
expand:	movei	#.ex,r7
.ex:	load	(r1),r0
	addqt	#4,r1
	sh	r30,r0
	and	r28,r0
	move	r0,r4
	shrq	#24,r4
	shlq	#8,r0
	load	(r15+r4),r4
	move	r0,r5
	shrq	#24,r5
	shlq	#8,r0
	store	r4,(r2)
	load	(r15+r5),r5
	addqt	#4,r2
	move	r0,r4
	shrq	#24,r4
	shlq	#8,r0
	store	r5,(r2)
	load	(r15+r4),r4
	addqt	#4,r2
	shrq	#24,r0
	store	r4,(r2)
	load	(r15+r0),r0
	addqt	#4,r2
	subq	#1,r3
	store	r0,(r2)
	jump	ne,(r7)
	addqt	#4,r2
	jump	t,(r13)
	nop
; same, one texel of 2
expand2:
	movei	#.ex,r7
.ex:	load	(r1),r0
	addqt	#4,r1
	sh	r30,r0
	and	r28,r0
	move	r0,r4
	shlq	#24,r0
	shlq	#8,r4
	shrq	#24,r0
	shrq	#24,r4
	load	(r15+r4),r4
	subq	#1,r3
	store	r4,(r2)
	load	(r15+r0),r0
	addqt	#4,r2
	nop
	store	r0,(r2)
	jump	ne,(r7)
	addqt	#4,r2
	jump	t,(r13)
	nop
; one texel of 4
expand4:
	movei	#.ex,r7
.ex:	load	(r1),r0
	addqt	#4,r1
	sh	r30,r0
	and	r28,r0
	shlq	#16,r0
	shrq	#24,r0
	load	(r15+r0),r0
	subq	#1,r3
	nop
	store	r0,(r2)
	jump	ne,(r7)
	addqt	#4,r2
	jump	t,(r13)
	nop

;--------------------------------------------------------------------------------------------
; cam: r1 = dx, r2 = dy (16-bit signed) -> r3 = depth = (dx*c + dy*s)>>8,
;      r4 = lateral = (dy*c - dx*s)>>8. Return (r31). Uses r5.
cam:
	move	r1,r3
	imult	r18,r3				; dx*c
	move	r2,r5
	imult	r19,r5				; dy*s
	add	r5,r3
	sharq	#8,r3
	move	r2,r4
	imult	r18,r4				; dy*c
	move	r1,r5
	imult	r19,r5				; dx*s
	sub	r5,r4
	sharq	#8,r4
	jump	t,(r31)
	nop

; clip: plane distances r1 (corner 1), r2 (corner 2). Moves the outside corner onto the
; plane (D r22/r25, L r23/r26, u r24/r27). A face entirely outside: to r12.
; Return (r31). Uses r0-r2, r5, r6, r29, r30.
clip:
	move	r1,r0
	and	r2,r0
	jr	pl,.some			; not both negative
	nop
	jump	t,(r12)
	nop
.some:	movei	#lerp,r5
	cmpq	#0,r1
	movei	#.c1ok,r0
	jump	pl,(r0)
	nop
	; corner 1 outside: P1 += (P2-P1) * r1/(r1-r2)
	move	r1,r6
	sub	r2,r6				; r1 - r2 (< 0)
	move	r1,r29				; a
	move	r25,r1
	move	r22,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r22
	move	r26,r1
	move	r23,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r23
	move	r27,r1
	move	r24,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r24
	jump	t,(r31)
	nop
.c1ok:	cmpq	#0,r2
	movei	#.in,r0
	jump	pl,(r0)
	nop
	; corner 2 outside: P2 += (P1-P2) * r2/(r2-r1)
	move	r2,r6
	sub	r1,r6
	move	r2,r29
	move	r22,r1
	move	r25,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r25
	move	r23,r1
	move	r26,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r26
	move	r24,r1
	move	r27,r2
	move	pc,r30
	jump	t,(r5)
	addq	#6,r30
	add	r1,r27
.in:	jump	t,(r31)
	nop

; lerp: r1 = (r1 - r2) * r29 / r6. Return (r30). Uses r0, r2.
lerp:
	sub	r2,r1
	imult	r29,r1
	move	r6,r2
; sdiv: r1 = r1 / r2 (signed 32/32). Return (r30). Uses r0.
sdiv:
	move	r1,r0
	xor	r2,r0				; sign of the quotient
	abs	r1
	abs	r2
	div	r2,r1
	or	r1,r1
	btst	#31,r0
	jr	eq,.pos
	nop
	neg	r1
.pos:	jump	t,(r30)
	nop

; umul: r1 = r1 * r2 (r1 < 2^31 unsigned, r2 < 2^16). Return (r30). Uses r0.
umul:
	move	r1,r0
	shrq	#16,r0
	mult	r2,r0				; high half * r2
	mult	r2,r1				; low half * r2
	shlq	#16,r0
	add	r0,r1
	jump	t,(r30)
	nop

	.long
g3_loops:	dc.l	ocolw,tcolw,ocoll,tcoll,0,ocolp
g3_exp:		dc.l	expand,expand2,expand4
g3_pal:		ds.l	32
g3_buf:		ds.l	128			; the last two texture columns drawn (draw, expand)
g3_buf2:	ds.l	128
g3_end:
	.if	g3_end>G_HLV
	.error	"GPU 3D program too big"
	.endif
