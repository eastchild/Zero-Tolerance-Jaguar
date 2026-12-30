; Zero Tolerance (Jaguar) - GPU program for the 3D view (loaded in place of gpu.s in 3D mode).
;
; Commands (G_CMD / G_ARG, local RAM longs at fixed addresses, see mem.inc):
;   3  render the 3D view, parameter block at G_ARG
;   9  stop (the GPU clears its own GO bit, rule 4)
; After a frame: G_DONE := its frame buffer; if G_QARG holds a queued parameter block, that frame
; starts at once (see g3_fend).
;
; 3D view: the face lists recorded by r3d.s (world corners, texture, shade) are projected with
; the camera, clipped (near plane, 90 degree frustum); each screen column keeps its nearest
; solid face and its nearest opening (pass 1). The background (ceiling and floor colours) is
; filled by the blitter. Pass 2 draws the walls, each screen column at its own height (blitter),
; within the opening in front of them; pass 3 the sprites.
; Openings (entrances of stairs and lifts, the game's $D5CE) have no texture: they hide what is
; above and below them, with the background, or with colour 1 seen from inside (flags bit 3). The
; walls of stairs and lifts also have colour 1 above and below them (same bit). Those of a lift stay at
; the height of the player (bit 4: not the camera's, which slides between two steps of the game).
; A texture column is first expanded into local RAM (g3_buf: one long per texel, its colour
; twice), so that the row loops read no main RAM. Pixel 0 is transparent: the sky is another
; object of the display list, under this frame (r3d.s sky_op).
;
; Fixed point: world units = 1/256 cell. iz = 2^22/depth. u = texture column * 16 (0..2048).

	.gpu
	.org	$F03000

; parameter block (longs, r3d.s Q3_*)
Q_FB	equ	0			; frame (16 bpp, 320 x 224)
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
Q_DOORS	equ	25			; third face list: the doors (r3d.s r3d_doorf)
Q_ND	equ	26

NEAR	equ	24
SCR_W	equ	320
SCR_H	equ	224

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
	cmpq	#9,r0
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
	movei	#G_DONE,r15			; +1: G_QARG, +2: G_CMD, +3: G_ARG
	load	(r15+3),r14
	nop
	load	(r14+Q_FB),r0
	move	r15,r14
	store	r0,(r15)
	addqt	#8,r14				; G_CMD (stays 3: busy)
	load	(r15+1),r2
	movei	#g3_done,r0
	cmpq	#0,r2
	jump	eq,(r0)
	nop
	moveq	#0,r0
	store	r0,(r15+1)			; taken
	store	r2,(r15+3)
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
	; texture (the record's copy of the descriptor: 8 strip numbers at +16), flags, layer
	move	r15,r28
	addqt	#2,r15
	addqt	#8,r28				; descriptor address (a long)
	loadw	(r15),r0			; flags
	moveq	#3,r2
	move	r0,r1
	addqt	#22,r15				; next face (records of 32 bytes)
	shrq	#3,r1				; bits 3, 4 -> 0, 1 of the address
	and	r2,r1
	or	r1,r28
	moveq	#4,r24				; half of a door: 2 = first half of the texture (u2 = 1024),
	moveq	#2,r1				; 4 = second one (u1 = 1024)
	and	r0,r24
	and	r0,r1
	shlq	#8,r24				; u1
	shlq	#9,r1
	sub	r1,r27
	moveq	#1,r1
	and	r1,r0
	shlq	#4,r0				; layer offset in the column entry: 0 solid, 16 opening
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
	moveq	#SCR_W/64,r13
	moveq	#SCR_W/64,r10
	shlq	#13,r13				; 160 * 256
	move	r23,r1
	shlq	#5,r10				; 160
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
.xb0:	cmp	r11,r10				; xa - xb
	jump	pl,(r12)
	nop
	; per-column steps: diz = 32 * ((iz2-iz1)<<8) / w, duz = ((uz2-uz1)<<2) / (w>>6)
	move	r26,r12
	sub	r23,r12				; w (8.8) >= 0
	jr	ne,.wok
	nop
	moveq	#1,r12
.wok:	move	r25,r1
	sub	r22,r1
	shlq	#13,r1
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
	; iz, uz at the centre of the first column (r12 = 256ths of a column from the corner to it)
	shrq	#8,r12
	jr	eq,.thin			; (less than a column: the corner's)
	moveq	#0,r12
	move	r10,r12
	shlq	#8,r12
	addqt	#32,r12
	addqt	#32,r12
	addqt	#32,r12
	addqt	#32,r12
	sub	r23,r12
.thin:	move	r6,r2
	move	r7,r3
	sharq	#7,r2
	sharq	#13,r3
	imult	r12,r2
	imult	r12,r3
	sharq	#1,r2
	shlq	#5,r22
	shlq	#5,r3
	add	r22,r2				; iz * 32
	add	r24,r3				; uz
	movei	#.col,r8
.col:	load	(r1),r0				; current iz
	move	r2,r5
	shrq	#5,r5
	cmp	r5,r0				; old - iz
	jr	pl,.skip
	nop
	store	r5,(r1)
	move	r1,r4
	addqt	#4,r4
	store	r3,(r4)
	addqt	#4,r4
	store	r28,(r4)
.skip:	add	r6,r2
	add	r7,r3
	subq	#1,r9
	jump	ne,(r8)
	addqt	#32,r1
next_face:
	subq	#1,r21
	movei	#face,r0
	jump	ne,(r0)
	nop
list_end:
	movefa	r1,r1
	movei	#pass2,r0
	addq	#1,r1
	movei	#list_start,r2
	cmpq	#2,r1
	moveta	r1,r1
	jr	eq,.doors			; list 2: the doors
	nop
	jump	pl,(r0)
	nop
	load	(r14+Q_FACES2),r15		; list 1: the previous view
	load	(r14+Q_NF2),r21
	jump	t,(r2)
	nop
.doors:	load	(r14+Q_DOORS),r15
	load	(r14+Q_ND),r21
	jump	t,(r2)
	nop

;---------------------------------------------------------------- pass 2: draw the walls
; Column by column, each at its own height and place (1/1024 row): walls cut into wider strips show
; stairs. Two columns that cover the same rows go together (32 bits: half the bus time, which the
; 68000 needs). The blitter copies them (source A1 with a fractional step, destination A2, one row
; after the other) while the GPU works on the next ones.
; registers kept: r14 texture column buffer used last, r18, r25 what it holds (left, right pixel;
; r14', r18', r25', other bank: the other buffer; r15' = G_HIDATA), r16 texel bank, r19 B_CMD, r20 x, r21 columns
; left, r22 the column's entries, r24 the frame, r27 1: the next column is drawn already, r28
; expand's mask, r13' height of the eye, r8', r9' first row and end of the part of the column to draw
pass2:
	load	(r14+Q_CAMH),r20
	load	(r14+Q_COLS),r22
	moveta	r20,r13				; r13'
	load	(r14+Q_TEX),r16
	load	(r14+Q_FB),r24
	movei	#B_CMD,r19
	BWAIT					; (the background is finished)
	movei	#A1_BASE,r15
	store	r24,(r15+9)			; A2_BASE
	moveq	#0,r20				; x
	store	r20,(r15+2)			; A1_CLIP
	moveq	#1,r0
	shlq	#16,r0
	store	r0,(r15+13)			; A2_STEP: one row down
	movei	#g3_pal+4,r1
	moveq	#SCR_W/64,r21
	load	(r1),r1
	shlq	#6,r21
	movei	#g3_buf,r14
	store	r1,(r15+26)			; B_PATD: colour 1 (fill)
	store	r1,(r15+27)
	movei	#$3C3C3C3C,r28
	movei	#g3_buf2,r0
	moveq	#1,r18
	neg	r18				; nothing
	moveta	r0,r14
	moveta	r18,r18
	movei	#G_HIDATA,r0
	moveq	#0,r27
	moveta	r0,r15
column:
	move	r22,r15
	cmpq	#0,r27
	movei	#.next,r8
	jump	ne,(r8)
	moveq	#0,r27
	load	(r15),r3			; iz of the wall (0: nothing)
	load	(r15+4),r1			; of the opening
	moveq	#0,r26				; 1: there is one
	moveta	r26,r8
	moveq	#SCR_H/32,r0
	movei	#.wall,r7
	shlq	#5,r0
	cmpq	#0,r1
	jump	eq,(r7)
	moveta	r0,r9
	cmp	r1,r3				; wall - opening
	jump	pl,(r7)
	nop
	moveq	#1,r26
	movei	#geom,r9
	addqt	#16,r15
	move	pc,r29
	jump	t,(r9)
	addq	#6,r29
	btst	#0,r3
	jr	eq,.nof
	nop
	movei	#fill,r9
	move	pc,r29
	jump	t,(r9)
	addq	#6,r29
.nof:	movei	#.next,r8
	cmpq	#1,r6
	jump	mi,(r8)				; out of sight
	moveta	r10,r8
	add	r10,r6
	move	r22,r15
	moveta	r6,r9
.wall:	load	(r15),r1
	movei	#wall,r0
	cmpq	#0,r1
	jr	eq,.next
	nop
	move	pc,r31
	jump	t,(r0)
	addq	#6,r31
.next:	addqt	#32,r22
	addqt	#1,r20
	subq	#1,r21
	movei	#column,r0
	jump	ne,(r0)
	nop
	BWAIT					; (the sprites go over the walls)
	moveq	#SCR_W/64,r19
	shlq	#7,r19				; bytes per row

;---------------------------------------------------------------- pass 3: sprites
; Sprite records (r3d.s, far to near): x, y, w, h (pixels), z (16 * 16384/depth),
; flags (bit 0 mirrored, bit 1 shaded), graphics: the smoothed x2 copy (r3d.s spr_get), 32 byte
; columns x 64 rows, two pixels per byte: 64 x 64 pixels, 0 transparent.
; The original's depth units x 256 are our iz.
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
	loadw	(r22),r27			; x0
	shlq	#16,r27
	sharq	#16,r27
	move	r22,r4
	addqt	#2,r4
	loadw	(r4),r7				; y0
	shlq	#16,r7
	sharq	#16,r7
	addqt	#2,r4
	loadw	(r4),r26			; wp (never 0)
	addqt	#2,r4
	loadw	(r4),r11			; hp
	addqt	#2,r4
	loadw	(r4),r23			; z
	addqt	#2,r4
	loadw	(r4),r31			; flags
	addqt	#2,r4
	load	(r4),r16			; graphics
	shlq	#4,r23				; z -> our iz units
	; source steps (16.16): column = 64 / wp, row = 64 / hp
	moveq	#1,r17
	shlq	#22,r17				; 64 << 16
	move	r17,r12
	div	r26,r17
	or	r17,r17
	div	r11,r12
	btst	#0,r16				; raw graphics (r3d.s spr_get): 32 rows, not 64
	jr	eq,.sm
	or	r12,r12
	shrq	#1,r12
.sm:	movei	#g3_pal,r15
	btst	#1,r31
	jr	eq,.np
	nop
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
.cy:	moveq	#SCR_H/32,r0
	shlq	#5,r0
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
.nmir:	btst	#0,r16
	jr	eq,.nraw
	nop
	shrq	#1,r3				; raw: pixel column 0..31, 32 rows of it
.nraw:	cmp	r3,r18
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
	moveq	#16,r2				; longs of a column
	shlq	#6,r3
	move	r16,r1
	btst	#0,r1
	jr	eq,.smo
	nop
	bclr	#0,r1
	shrq	#1,r3
	shrq	#1,r2
.smo:	add	r3,r1
	move	r2,r3
	move	r14,r2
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
	moveq	#5,r1
	addqt	#32,r0
	shlq	#14,r1				; 1.25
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

; fill: colour 1 in column r20 above and below what geom found (r10, r6), from row r8' to r9'.
; Return (r29). Uses r0-r2, r4, r5, r7, r15.
fill:
	movei	#A1_BASE,r15
	movei	#PIXEL16|WID320|$60000,r5
	movefa	r8,r1				; first row
	moveq	#0,r4
	cmpq	#1,r6
	jr	pl,.part
	move	r10,r2
.low:	movefa	r9,r2				; second part (out of sight: all the rows)
	moveq	#1,r4
.part:	sub	r1,r2				; rows
	movei	#.no,r7
	jump	eq,(r7)
	nop
	BWAIT
	move	r1,r0
	store	r5,(r15+10)			; A2_FLAGS
	store	r5,(r15+1)			; A1_FLAGS too: left in phrase mode by the background, only one
	shlq	#16,r0				; row was filled
	bset	#16,r2
	or	r20,r0
	store	r2,(r15+15)			; B_COUNT
	store	r0,(r15+12)			; A2_PIXEL
	movei	#$10800,r0			; PATDSEL, to A2
	store	r0,(r19)
.no:	cmpq	#0,r4
	move	r10,r1
	jump	ne,(r29)
	add	r6,r1
	movei	#.low,r7
	jump	t,(r7)
	nop

; wall: column r20. r1 = iz (> 0), r15 = its entry, r26 = 1: an opening in front of it.
; None and x even: the next column with it if possible (r27 = 1).
; Return (r31). Uses r0-r13, r15, r17, r23, r29, r30, r2', r6', r10', r17'.
wall:
	moveq	#0,r12				; 1: the next column's rows are known
	movei	#.one,r9
	cmpq	#0,r26
	jump	ne,(r9)
	btst	#0,r20
	jump	ne,(r9)
	nop
	load	(r15+8),r0			; its iz (0: too far from ours)
	load	(r15+12),r7
	move	r1,r5
	cmpq	#0,r7				; an opening there
	jump	ne,(r9)
	movei	#1024/5,r7
	sub	r0,r5
	abs	r5
	cmp	r5,r7				; heights less than a row apart?
	jump	mi,(r9)
	moveta	r1,r2
	move	r0,r1
	addqt	#32,r15
	movei	#geom,r9
	move	pc,r29
	jump	t,(r9)
	addq	#6,r29
	subqt	#32,r15
	moveta	r6,r6
	moveta	r10,r10
	moveta	r17,r17
	btst	#0,r3
	jr	ne,.one				; (filled around: alone)
	movefa	r2,r1
	moveq	#1,r12
.one:	movei	#geom,r9
	move	pc,r29
	jump	t,(r9)
	addq	#6,r29
	btst	#0,r3
	jr	eq,.nof
	nop
	movei	#fill,r7
	move	pc,r29
	jump	t,(r7)
	addq	#6,r29
	moveq	#0,r12
.nof:	cmpq	#1,r6
	jump	mi,(r31)
	move	r17,r5				; right pixel: the same texture column
	cmpq	#0,r12
	movei	#.alone,r7
	jump	eq,(r7)
	movefa	r6,r0
	cmp	r0,r6
	jump	ne,(r7)
	movefa	r10,r0
	cmp	r0,r10
	jump	ne,(r7)
	movefa	r17,r4
	cmp	r4,r17
	move	r17,r0
	jr	eq,.pair
	or	r4,r0
	shlq	#17,r0
	shrq	#30,r0				; far walls: only if they show the same texels (expandm
	jump	ne,(r7)				; takes them all)
	nop
.pair:	moveq	#1,r27
	move	r4,r5
.alone:	; v step and start, 16.16, in pixels of the buffer (two per texel, 256 for the wall)
	moveq	#1,r12
	shrq	#3,r11
	shlq	#31,r12
	div	r11,r12
	sh	r9,r12
	move	r12,r23
	move	r12,r0
	shrq	#16,r0
	mult	r8,r23
	mult	r8,r0
	shlq	#16,r0
	add	r0,r23
	shrq	#6,r23
	; the texture columns
	movei	#.have,r7
	cmp	r17,r18
	jr	ne,.other
	cmp	r5,r25
	jump	eq,(r7)
.other:	movefa	r18,r0				; the other buffer: it holds them, or its contents are
	moveta	r18,r18				; the older ones (the blitter may still read the one
	move	r0,r18				; used last)
	movefa	r25,r0
	moveta	r25,r25
	move	r0,r25
	movefa	r14,r0
	moveta	r14,r14
	cmp	r17,r18
	jr	ne,.fill
	move	r0,r14
	cmp	r5,r25
	jump	eq,(r7)
.fill:	move	r17,r18
	move	r5,r25
	shlq	#2,r9
	movei	#g3_exp,r7			; expand for this distance
	add	r9,r7
	load	(r7),r7
	cmp	r5,r17
	jr	eq,.same
	nop
	movei	#expandm,r7
.same:	moveta	r7,r7
	move	r14,r2
	movei	#g3_pal,r15
	moveq	#2,r30
	neg	r30				; texel << 2
	move	r17,r1				; upper strips
	move	r5,r9
	shrq	#15,r1
	shrq	#15,r9
	shlq	#1,r1
	shlq	#1,r9
	moveq	#16,r3
	add	r16,r1
	add	r16,r9
	move	pc,r13
	jump	t,(r7)
	addq	#6,r13
	move	r18,r1				; lower strips
	move	r25,r9
	shlq	#19,r1
	shlq	#19,r9
	shrq	#14,r1
	shrq	#14,r9
	movefa	r7,r7
	moveq	#16,r3
	add	r16,r1
	add	r16,r9
	move	pc,r13
	jump	t,(r7)
	addq	#6,r13
.have:	BWAIT					; (r19)
	movei	#A1_BASE,r15
	move	r20,r7
	movei	#PIXEL16|WID320|$70000,r4
	movei	#PIXEL16|WID320|$60000,r5
	cmpq	#0,r27
	jr	eq,.px
	nop
	movei	#PIXEL32|WID320|$70000,r4
	movei	#PIXEL32|WID160|$60000,r5
	shrq	#1,r23
	shrq	#1,r12
	shrq	#1,r7
.px:	store	r4,(r15+1)			; A1_FLAGS
	store	r5,(r15+10)			; A2_FLAGS
	store	r14,(r15)
	move	r23,r0
	shrq	#16,r0
	store	r0,(r15+3)			; A1_PIXEL
	store	r23,(r15+6)			; A1_FPIXEL (its high word: y, the same everywhere)
	move	r12,r0
	shrq	#16,r0
	shlq	#16,r12
	store	r0,(r15+7)			; step
	shrq	#16,r12
	store	r12,(r15+8)			; its fraction
	shlq	#16,r10
	or	r7,r10
	store	r10,(r15+12)			; A2_PIXEL
	bset	#16,r6				; one line of rows pixels
	store	r6,(r15+15)			; B_COUNT
	movei	#$01800801,r0
	jump	t,(r31)
	store	r0,(r19)

; geom: rows and texture column of an entry r15, iz r1 (> 0).
; Height h = 20480/depth = iz*5 / 1024 (original rows x 1.25: same scale as the 2-pixel-wide original
; columns x 2.5), centred on the view when the eye is halfway up (else h * H / 64 rows lower, H = the
; eye's height + the wall's own at this texture column if it may have one: descriptor bit 0; the
; wall's own only: bit 1).
; A pixel shows the texel at its centre. Far walls: one texel of 2 or 4 is enough (r9: 1, 2).
; -> r6 rows (<= 0: none), r10 first row, r11 h * 1024, r8 from the top to the centre of the first
; row (x 64), r9, r17 the texels: upper strip column << 14, r9 << 13, lower strip column >> 5 (offsets
; in the bank). Return (r29). Uses r0-r7.
geom:
	load	(r15+1),r2			; u = uz / iz
	move	r1,r11
	shlq	#2,r11
	add	r1,r11				; h * 1024
	or	r2,r2
	div	r1,r2
	load	(r15+2),r3			; descriptor
	movei	#255,r0
	shrq	#3,r2				; texture column (0-255)
	cmp	r0,r2
	jr	mi,.u
	nop
	move	r0,r2
.u:	movefa	r13,r5				; H * 16
	btst	#1,r3
	jr	eq,.cam
	move	r3,r4
	moveq	#0,r5
.cam:	btst	#0,r3
	jr	eq,.flat
	shrq	#2,r4
	subq	#1,r4				; + e1 + (e2 - e1) * column / 256 (words before the
	shlq	#2,r4				; descriptor)
	load	(r4),r4
	move	r4,r9
	shlq	#16,r9
	sharq	#16,r4
	sharq	#12,r9
	shlq	#4,r4				; (not sharq #12: it would keep bits of e2)
	sub	r4,r9
	imult	r2,r9
	add	r4,r5
	sharq	#8,r9
	add	r9,r5
.flat:	; rows (x 1024): top r7 = 112 - h/2 + h * H / 64, bottom r6
	move	r11,r7
	shrq	#5,r7
	imult	r5,r7
	moveq	#SCR_H/32,r0
	sharq	#5,r7
	shlq	#14,r0				; SCR_H/2 * 1024
	add	r0,r7
	move	r11,r0
	shrq	#1,r0
	sub	r0,r7
	move	r7,r6
	add	r11,r6
	movei	#511,r0
	add	r0,r7
	add	r0,r6
	move	r7,r10
	sharq	#10,r6				; the row after the last one
	sharq	#10,r10				; the first row whose centre is in the wall
	movefa	r8,r0
	cmp	r0,r10
	jr	pl,.top
	nop
	move	r0,r10
.top:	movefa	r9,r0
	cmp	r0,r6
	jr	mi,.bot
	nop
	move	r0,r6
.bot:	sub	r10,r6				; rows
	move	r10,r8
	shlq	#10,r8
	sub	r7,r8
	movei	#1023,r0
	add	r0,r8				; from the top to the centre of the first row
	shrq	#4,r8				; (x 64)
	moveq	#2,r9
	move	r11,r0
	shrq	#15,r0				; h / 32
	sub	r0,r9
	jr	pl,.far
	nop
	moveq	#0,r9
.far:	move	r3,r1
	move	r2,r0
	bclr	#0,r1
	shrq	#6,r0				; strip pair 0..3
	bclr	#1,r1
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
	shlq	#14,r0
	shrq	#5,r1
	move	r9,r17
	or	r1,r0
	shlq	#13,r17
	jump	t,(r29)
	or	r0,r17

; Row loops: r7 rows (> 0) from the row below r6 (pitch r19), source r14 at v = r13 = r0 (16.16,
; += r12). r9 = the loop. Return (r29). Uses r0, r1, r6, r7, r13.
; Pixels 0 not drawn. w: one column (words), l: two (longs).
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

; expandm: same as expand below, for two columns, r1 and r9 (advanced too): left and right pixels.
; Uses r8, r11, r11', r12' too
expandm:
	movei	#$FFFF,r11
	movei	#.ex,r7
.ex:	btst	#0,r3
	movefa	r11,r0				; second longs of the phrases
	jr	ne,.lo
	movefa	r12,r5
	movefa	r15,r29
	loadp	(r1),r4
	addqt	#8,r1
	moveta	r4,r11				; (r4 loaded)
	load	(r29),r0
	or	r0,r0
	loadp	(r9),r4
	addqt	#8,r9
	moveta	r4,r12
	load	(r29),r5
.lo:	sh	r30,r0
	sh	r30,r5
	and	r28,r0
	and	r28,r5
	moveq	#4,r8
.tx:	move	r0,r4
	move	r5,r29
	shrq	#24,r4
	shrq	#24,r29
	load	(r15+r4),r4
	load	(r15+r29),r29
	shrq	#16,r4
	and	r11,r29
	shlq	#16,r4
	shlq	#8,r0
	or	r29,r4
	shlq	#8,r5
	store	r4,(r2)
	subq	#1,r8
	jr	ne,.tx
	addqt	#4,r2
	subq	#1,r3
	jump	ne,(r7)
	nop
	jump	t,(r13)				; (delay slot: the next instruction, no matter)
; expand: r3 longs (4 texels each) at r1 -> colours at r2 (local RAM). r30 = shift that brings
; the texels to bits 2-5 of their bytes, r28 = $3C3C3C3C, r15 = palette. Advances r1, r2.
; r1 on a phrase, r3 even; r15' = G_HIDATA. Return (r13). Uses r0, r4, r5, r7, r9, r29.
expand:	movefa	r15,r29
	movei	#.ex,r7
.ex:	btst	#0,r3
	jr	ne,.lo				; second long of the phrase
	move	r9,r0
	loadp	(r1),r9				; (one bus access for two longs: it waits ~60 cycles)
	addqt	#8,r1
	or	r9,r9				; loaded: its first long is in G_HIDATA
	load	(r29),r0
.lo:	sh	r30,r0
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
	jump	t,(r13)				; (delay slot: the next instruction, no matter)
; same, one texel of 2
expand2:
	movefa	r15,r29
	movei	#.ex,r7
.ex:	btst	#0,r3
	jr	ne,.lo				; second long of the phrase
	move	r9,r0
	loadp	(r1),r9				; (one bus access for two longs: it waits ~60 cycles)
	addqt	#8,r1
	or	r9,r9				; loaded: its first long is in G_HIDATA
	load	(r29),r0
.lo:	sh	r30,r0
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
	jump	t,(r13)				; (delay slot: the next instruction, no matter)
; one texel of 4
expand4:
	movefa	r15,r29
	movei	#.ex,r7
.ex:	btst	#0,r3
	jr	ne,.lo				; second long of the phrase
	move	r9,r0
	loadp	(r1),r9				; (one bus access for two longs: it waits ~60 cycles)
	addqt	#8,r1
	or	r9,r9				; loaded: its first long is in G_HIDATA
	load	(r29),r0
.lo:	sh	r30,r0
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
	jump	t,(r31)
	sharq	#8,r4

; clip: plane distances r1 (corner 1), r2 (corner 2). Moves the outside corner onto the
; plane (D r22/r25, L r23/r26, u r24/r27). A face entirely outside: to r12.
; Return (r31). Uses r0-r2, r5, r6, r29, r30.
clip:
	move	r1,r0
	and	r2,r0
	jump	mi,(r12)			; both negative
	nop
	movei	#lerp,r5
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
	jump	pl,(r31)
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
	jump	t,(r31)
	add	r1,r27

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
	jump	t,(r30)
	add	r0,r1

	.long
g3_exp:		dc.l	expand,expand2,expand4
g3_pal:		ds.l	32
	.phrase
g3_buf:		ds.l	128			; the last two texture columns drawn (draw, expand)
g3_buf2:	ds.l	128
g3_end:
	.if	g3_end>G_HLV
	.error	"GPU 3D program too big"
	.endif
