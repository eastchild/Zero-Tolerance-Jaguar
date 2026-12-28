; overlay L3 of gpu.s (OVL_BASE): minority cells of a plane (called from L2, back to L2)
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
	moveq	#OV_L2,r0			; back to the composition (lay_compose resumes)
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

