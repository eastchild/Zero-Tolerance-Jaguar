; overlay L3 of gpu.s (OVL_BASE): minority cells of a plane, sprites (called from L2, back to L2)
; lay_min: the minority cells of plane r14 (bitmap L_MIN) drawn by draw_tile, row by row, at
; each line's scroll. r20 frame, r22 lines, r23 width. Uses r0-r12, r16-r18, r21, r24-r27, r31.
; Return (r29).
lay_min:
	movei	#g2_mpl,r0			; plane (from L2's lay_step)
	load	(r0),r14
	load	(r15),r20
	load	(r15+P_LINES),r22
	load	(r15+P_WIDTH),r23
	movei	#B_CMD,r19
	movei	#lay_back,r29
	movei	#lay_spr,r1
	move	r14,r24
	move	r14,r0
	shrq	#16,r0				; a priority, not a plane: the sprites
	jump	eq,(r1)
	nop
	BWAIT					; the blitter done before the GPU draws
	movei	#g2_mg,r1			; geometry: W - 1, H - 1, log2(cells per row), vs,
	load	(r15+P_WMASK),r0		; hscroll entry of the plane, name table
	store	r0,(r1)
	load	(r15+P_HMASK),r0
	addqt	#4,r1
	store	r0,(r1)
	load	(r15+P_SHIFT),r0
	neg	r0
	subq	#1,r0
	addqt	#4,r1
	store	r0,(r1)
	load	(r14+L_SCR),r2
	load	(r15+P_VS),r0
	move	r2,r3
	shrq	#8,r3
	shlq	#1,r3
	add	r3,r0
	loadw	(r0),r0
	addqt	#4,r1
	store	r0,(r1)
	shlq	#24,r2
	shrq	#24,r2
	load	(r15+P_HS),r0
	add	r2,r0
	addqt	#4,r1
	store	r0,(r1)
	load	(r14+L_PAR),r0
	add	r15,r0
	load	(r0),r0
	addqt	#4,r1
	store	r0,(r1)
	load	(r15+P_WMASK),r0		; bitmap longs: cells / 32
	load	(r15+P_HMASK),r16
	addq	#1,r0
	addq	#1,r16
	mult	r0,r16
	shrq	#11,r16				; (W * H / 64 cells) / 32
	load	(r14+L_MIN),r10
	moveq	#0,r17				; cell of bit 0
.mw:	load	(r10),r11
	addqt	#4,r10
	movei	#32,r24
	cmpq	#0,r11
	movei	#.mn,r0
	jump	eq,(r0)
	nop
.mb:	btst	#0,r11
	movei	#.mc,r0
	jump	eq,(r0)
	nop
	movei	#g2_mg+20,r0			; entry
	load	(r0),r1
	move	r17,r0
	shlq	#1,r0
	add	r0,r1
	loadw	(r1),r18
	moveq	#0,r21				; row in the cell
.mr:	movei	#g2_mg,r1
	load	(r1),r5				; W - 1
	addqt	#4,r1
	load	(r1),r6				; H - 1
	addqt	#4,r1
	load	(r1),r7				; log2 pw
	addqt	#4,r1
	load	(r1),r8				; vs
	addqt	#4,r1
	load	(r1),r9				; hscroll entry
	move	r17,r0				; plane y = (cell >> lpw) * 8 + row
	sh	r7,r0
	shlq	#3,r0
	add	r21,r0
	sub	r8,r0
	and	r6,r0				; screen y
	cmp	r22,r0				; y - lines
	movei	#.mx,r1
	jump	pl,(r1)				; not on the screen
	nop
	move	r0,r3				; hscroll entry: line 0, (y & ~7), y
	load	(r15+P_HSM),r2
	cmpq	#0,r2
	jr	eq,.mh
	moveq	#0,r1
	move	r3,r1
	cmpq	#3,r2
	jr	eq,.mh
	nop
	shrq	#3,r1
	shlq	#3,r1
.mh:	shlq	#2,r1
	add	r9,r1
	loadw	(r1),r1
	move	r17,r12				; screen x = (cell x * 8 + hscroll) & (W - 1)
	shlq	#3,r12
	add	r1,r12
	and	r5,r12
	movei	#FB2D_W_G,r0			; destination line
	move	r3,r1
	mult	r0,r1
	load	(r15),r20
	add	r1,r20
	move	r5,r1				; across the plane's right edge (x > W - 8): also at
	subq	#7,r1				; x - W, on the left edge
	cmp	r1,r12
	movei	#.ml,r0
	jump	mi,(r0)
	nop
	movei	#g2_mx,r0
	store	r12,(r0)
	sub	r5,r12
	subq	#1,r12				; x - W
	move	r21,r4				; fine row (vflip)
	btst	#12,r18
	jr	eq,.mv0
	nop
	moveq	#7,r4
	sub	r21,r4
.mv0:	move	r18,r2
	moveq	#0,r6
	move	r23,r7
	movei	#draw_tile,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
	movei	#g2_mx,r0
	load	(r0),r12
.ml:	cmp	r23,r12				; x - width
	movei	#.mx,r1
	jump	pl,(r1)
	nop
	move	r21,r4				; fine row (vflip)
	btst	#12,r18
	jr	eq,.mv
	nop
	moveq	#7,r4
	sub	r21,r4
.mv:	move	r18,r2
	moveq	#0,r6
	move	r23,r7
	movei	#draw_tile,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
.mx:	addq	#1,r21
	btst	#3,r21
	movei	#.mr,r0
	jump	eq,(r0)
	nop
.mc:	shrq	#1,r11
	addq	#1,r17
	subq	#1,r24
	movei	#.mb,r0
	jump	ne,(r0)
	nop
	movei	#.mz,r0
	jump	t,(r0)
	nop
.mn:	addq	#32,r17				; empty long
.mz:	subq	#1,r16
	movei	#.mw,r0
	jump	ne,(r0)
	nop
lay_back:
	moveq	#OV_L2,r0			; back to the composition (lay_compose resumes)
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

; lay_spr: the sprites of priority r24 on every line (draw_sprites), once the blitter is done.
; Return (r29).
	.if	G2_SPRBLT
; The sprites of priority r24 (list order: last first), each from its SCACHE slot (drawn by L1,
; pitch 32) by the blitter, line by line, colour 0 not written (DCOMPEN with DSTEN). Clipped to
; the frame. r20 frame, r22 lines, r23 width. Return (r29).
lay_spr:
	BWAIT
	movei	#A1_BASE,r1
	store	r20,(r1)
	movei	#PIXEL8|XADDPHR|(ZT_SPRPIX*XADDPIX),r2
	movei	#$4200,r0			; WID320
	btst	#6,r23
	jr	ne,.wd
	nop
	movei	#$4000,r0			; WID256
.wd:	or	r0,r2
	movei	#A1_FLAGS,r1
	store	r2,(r1)
	moveq	#0,r0
	movei	#A1_CLIP,r1
	store	r0,(r1)
	movei	#A1_STEP,r1
	store	r0,(r1)
	movei	#A2_STEP,r1
	store	r0,(r1)
	movei	#B_PATD,r1
	store	r0,(r1)
	addqt	#4,r1
	store	r0,(r1)
	movei	#PIXEL8|XADDPHR|WID32|(ZT_SPRPIX*XADDPIX),r0	; (ZT_SPRPIX: pixel by pixel)
	movei	#A2_FLAGS,r1
	store	r0,(r1)
	load	(r15+P_NSPR),r10
	load	(r15+P_SPR),r11
	move	r10,r0
	shlq	#5,r0
	add	r0,r11				; end of the list
	movei	#SCACHE,r12
	move	r10,r0
	shlq	#10,r0
	add	r0,r12				; end of the slots
	movei	#.sn,r26
	movei	#.sy,r27
.sp:	subq	#32,r11
	movei	#1024,r0
	sub	r0,r12
	move	r11,r14
	load	(r14+4),r0			; priority
	cmp	r24,r0
	jump	ne,(r26)
	nop
	load	(r14),r3			; y0
	load	(r14+1),r4			; height
	load	(r14+2),r5			; x0
	load	(r14+3),r6
	shlq	#3,r6				; width (pixels)
	moveq	#0,r7				; source x
	cmpq	#0,r5
	jr	pl,.sx
	nop
	sub	r5,r7				; cut on the left
	add	r5,r6
	moveq	#0,r5
.sx:	move	r23,r0				; cut on the right: n <= width - x
	sub	r5,r0
	cmp	r0,r6				; n - (width - x)
	jr	mi,.sw
	nop
	move	r0,r6
.sw:	cmpq	#0,r6
	jump	mi,(r26)
	nop
	jump	eq,(r26)
	nop
	move	r3,r8				; lines [max(y0, 0), min(y0 + height, lines))
	add	r4,r8
	cmp	r22,r8
	jr	mi,.se
	nop
	move	r22,r8
.se:	move	r3,r9
	cmpq	#0,r9
	jr	pl,.ss
	nop
	moveq	#0,r9
.ss:	cmp	r8,r9				; y - end
	jump	pl,(r26)
	nop
	movei	#SRCEN|DSTEN|LFU_S|DCOMPEN,r25
	.if	1-ZT_SPRPIX
	moveq	#7,r0				; SRCENX (extra first source phrase) only when the
	move	r7,r1				; source pixel is further in its phrase than the
	and	r0,r1				; destination one: else the line is read one phrase
	and	r5,r0				; late (BigPEmu: sprites missing / black squares)
	cmp	r0,r1
	jr	mi,.nx
	nop
	jr	eq,.nx
	nop
	bset	#2,r25				; SRCENX
.nx:
	.endif
	BWAIT
	movei	#A2_BASE,r1
	store	r12,(r1)
	moveq	#1,r2
	shlq	#16,r2
	or	r6,r2				; B_COUNT
.sy:	BWAIT
	move	r9,r0
	shlq	#16,r0
	or	r5,r0
	movei	#A1_PIXEL,r1
	store	r0,(r1)
	move	r9,r0
	sub	r3,r0				; row in the sprite
	shlq	#16,r0
	or	r7,r0
	movei	#A2_PIXEL,r1
	store	r0,(r1)
	movei	#B_COUNT,r1
	store	r2,(r1)
	store	r25,(r19)
	addq	#1,r9
	cmp	r8,r9
	jump	mi,(r27)
	nop
.sn:	subq	#1,r10
	movei	#.sp,r0
	jump	ne,(r0)
	nop
	moveq	#1,r13				; the frame is not empty
	jump	t,(r29)
	nop
	.else
lay_spr:
	BWAIT
	movei	#g2_sret,r0
	store	r29,(r0)
	moveq	#0,r21
	load	(r15),r20
.ln:	movei	#.rt,r28
	movei	#draw_sprites,r0
	jump	t,(r0)
	nop
.rt:	movei	#FB2D_W_G,r0
	add	r0,r20
	addq	#1,r21
	cmp	r21,r22
	movei	#.ln,r0
	jump	ne,(r0)
	nop
	load	(r15),r20
	movei	#B_CMD,r19			; (draw_sprites uses r13-r19)
	moveq	#1,r13				; the frame is not empty
	movei	#g2_sret,r0
	load	(r0),r0
	jump	t,(r0)
	nop
	.endif
