; overlay L2 of gpu.s (OVL_BASE): the frame composed from the layers
;--------------------------------------------------------------------------------------------
; lay_compose: the frame from the layers if they can give it, else vdp_tiles.
lay_compose:
	movei	#g2_res,r2			; back from L3: carry on where lay_step left
	load	(r2),r3
	cmpq	#0,r3
	jr	eq,.new
	moveq	#0,r0
	store	r0,(r2)
	load	(r15),r20
	load	(r15+P_LINES),r22
	load	(r15+P_WIDTH),r23
	movei	#B_CMD,r19
	moveq	#0,r21
	moveq	#1,r13
	jump	t,(r3)
	nop
.new:	load	(r15+P_DISP),r0
	movei	#lay_tiles,r1
	cmpq	#0,r0
	jump	eq,(r1)				; display off
	nop
	load	(r15+P_VSM),r0
	cmpq	#0,r0
	jump	ne,(r1)				; column vscroll
	nop
	load	(r15+P_WX0),r0
	load	(r15+P_WX1),r2
	cmp	r2,r0				; wx0 - wx1
	jump	mi,(r1)				; window columns
	nop
	load	(r15+P_WY0),r0
	load	(r15+P_WY1),r2
	cmp	r2,r0
	jump	mi,(r1)				; window lines
	nop
	load	(r15+P_WMASK),r0
	load	(r15+P_WIDTH),r2
	addq	#1,r0
	cmp	r2,r0				; W - width
	jump	mi,(r1)				; plane narrower than the screen (repeats on a line)
	nop
	; plane codes (state longs 10, 11): 0 empty / 1 layer low / 2 layer high, minority cells
	; (the other priority, drawn by draw_tile); too many of them: tiles
	movei	#lay_st,r14
	moveq	#2,r12
	moveq	#0,r16				; not 0: something of high priority
	movei	#.pc,r6
.pc:	load	(r14+L_NVIS),r2
	load	(r14+L_NHI),r3
	moveq	#0,r4
	moveq	#0,r5
	cmpq	#0,r2
	jr	eq,.pc1
	nop
	moveq	#1,r4
	move	r3,r5				; low layer: the high cells are the minority
	load	(r14+L_MAJ),r0
	cmpq	#0,r0
	jr	eq,.pc1
	nop
	moveq	#2,r4
	move	r2,r5
	sub	r3,r5				; high layer: the low cells
.pc1:	movei	#LAY_MAXMIN,r0
	cmp	r0,r5				; minority - max
	jump	pl,(r1)
	nop
	store	r4,(r14+10)
	store	r5,(r14+11)
	or	r5,r16
	shrq	#1,r4
	or	r4,r16
	addqt	#32,r14
	addqt	#32,r14
	subq	#1,r12
	jump	ne,(r6)
	nop
	.if	G2_SPRBLT*(1-ZT_TEST)
	movei	#.fbf,r1				; scroll per line, 320 columns, low planes: an object
	load	(r15+P_HSM),r0			; list, no copy (L5)
	cmpq	#3,r0
	jump	ne,(r1)
	cmpq	#0,r16
	jump	ne,(r1)
	load	(r15+P_WIDTH),r0
	btst	#6,r0				; (256 has it clear)
	jump	eq,(r1)
	moveq	#OV_L5,r0
	movei	#ovl_run,r1
	jump	t,(r1)
	nop
.fbf:
	.endif
	load	(r15),r20			; P_FB
	load	(r15+P_LINES),r22
	load	(r15+P_WIDTH),r23
	movei	#B_CMD,r19
	; background: filled, unless the first thing drawn is a low layer copied opaque (index 0)
	moveq	#0,r13				; 1: something is on the frame already
	moveq	#0,r21				; 1: B then A, both low, cover the frame (lay_blit)
	movei	#lay_st+(L_SZ*4),r14		; B, then A
	movei	#.fill,r7
	movei	#.nofill,r8
	load	(r15+P_BG),r0
	cmpq	#0,r0
	.if	ZT_FILLALL
	jump	t,(r7)
	.else
	jump	ne,(r7)
	.endif
	nop
	load	(r14+10),r0
	cmpq	#1,r0
	jump	eq,(r8)				; B low layer first
	nop
	cmpq	#0,r0
	jr	eq,.fa				; B empty: A decides
	nop
	load	(r14+11),r0
	cmpq	#0,r0
	jump	ne,(r7)			; B low minority cells first
	nop
.fa:	movei	#lay_st+40,r0			; A's code (long 10)
	load	(r0),r1
	cmpq	#1,r1
	jump	eq,(r8)			; A low layer first
	nop
	cmpq	#2,r1
	jr	ne,.fb
	nop
	movei	#lay_st+44,r0
	load	(r0),r0
	cmpq	#0,r0
	jump	ne,(r7)				; A low minority cells first
	nop
.fb:	movei	#g2_nsl,r0			; low sprites first?
	load	(r0),r0
	cmpq	#0,r0
	jump	ne,(r7)
	nop
	load	(r14+10),r0			; nothing low: the first high layer copied opaque
	cmpq	#2,r0
	jump	eq,(r8)
	nop
	cmpq	#2,r1
	jump	eq,(r8)
	nop
.fill:	movei	#lay_fill,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	moveq	#1,r13
.nofill:
	.if	1-ZT_NODCOMP
	movei	#lay_st+((L_SZ+10)*4),r0
	movei	#lay_st+40,r1
	load	(r0),r0
	load	(r1),r1
	and	r1,r0
	cmpq	#1,r0				; both codes 1
	jr	ne,.npr
	cmpq	#0,r13
	jr	ne,.npr
	nop
	moveq	#1,r21
.npr:
	.endif
	moveq	#1,r24				; B low, A low
	movei	#lay_st+(L_SZ*4),r14
	movei	#lay_step,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	moveq	#1,r24
	movei	#lay_st,r14
	movei	#lay_step,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
.sl1:	movei	#g2_nsl,r0			; low sprites (on the screen)
	load	(r0),r0
	moveq	#0,r24
	movei	#.bh,r1
	cmpq	#0,r0
	jump	eq,(r1)
	move	r1,r30
	movei	#lay_l3,r0			; (L3 has room for them: lay_spr)
	jump	t,(r0)
	nop
.bh:	moveq	#2,r24				; B high, A high
	movei	#lay_st+(L_SZ*4),r14
	movei	#lay_step,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	moveq	#2,r24
	movei	#lay_st,r14
	movei	#lay_step,r0
	move	pc,r30
	jump	t,(r0)
	addq	#6,r30
	movei	#g2_nsh,r0			; high sprites
	load	(r0),r0
	movei	#$8000,r24
	movei	#.end,r1
	cmpq	#0,r0
	jump	eq,(r1)
	move	r1,r30
	movei	#lay_l3,r0
	jump	t,(r0)
	nop
.end:	load	(r19),r0			; blitter done
	btst	#0,r0
	jr	eq,.end
	nop
	.if	ZT_TEST
	load	(r15),r0			; test build: the frame again by vdp_tiles (T) into
	movei	#g2_fbsv,r1			; G2T_ZONE, then lay_tcmp (in T) compares (g2_fbsv:
	store	r0,(r1)				; P_FB, not 0 while T draws the reference)
	moveq	#OV_T,r0
	movei	#ovl_run,r1
	.else
	movei	#gpu_done,r1
	.endif
	jump	t,(r1)
	nop

; lay_step: plane r14 at the step of priority level r24 (1 low, 2 high): its layer if it is of
; that level, else its minority cells if any. Return (r30).
lay_step:
	load	(r14+10),r0
	cmp	r24,r0
	jr	ne,.st1
	nop
	movei	#lay_blit,r0
	move	pc,r28
	jump	t,(r0)
	addq	#6,r28
	moveq	#1,r13
	jump	t,(r30)
	nop
.st1:	cmpq	#0,r0
	jr	eq,.st9				; empty plane
	nop
	load	(r14+11),r0
	cmpq	#0,r0
	jr	ne,.st2
	nop
.st9:	jump	t,(r30)
	nop
.st2:	move	r14,r24				; minority cells
lay_l3:	movei	#g2_res,r0			; r24 for L3 (lay_min, lay_spr), then this overlay
	store	r30,(r0)			; again, resumed at the return address
	movei	#g2_mpl,r0
	store	r24,(r0)
	moveq	#OV_L3,r0
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

; wait for the blitter (r19 = B_CMD). Uses r0.
	.macro	BWAIT
.\~:	load	(r19),r0
	btst	#0,r0
	jr	eq,.\~
	nop
	.endm

; lay_fill: every line := background (blitter pattern). r20 frame, r22 lines, r23 width.
; Uses r0-r3. Return (r28).
lay_fill:
	BWAIT
	movei	#A1_BASE,r1
	store	r20,(r1)
	movei	#PIXEL8|XADDPHR,r2
	movei	#$4200,r0			; WID320
	btst	#6,r23				; 320 has bit 6, 256 not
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
	load	(r15+P_BG),r0
	movei	#B_PATD,r1
	store	r0,(r1)
	addqt	#4,r1
	store	r0,(r1)
	moveq	#0,r3				; y
	movei	#.ln,r2
.ln:	BWAIT
	move	r3,r0
	shlq	#16,r0
	movei	#A1_PIXEL,r1
	store	r0,(r1)
	moveq	#1,r0
	shlq	#16,r0
	or	r23,r0
	movei	#B_COUNT,r1
	store	r0,(r1)
	movei	#PATDSEL,r0
	store	r0,(r19)
	addq	#1,r3
	cmp	r3,r22
	jump	ne,(r2)
	nop
	jump	t,(r28)
	nop

; lay_blit: layer r14 onto every line at its scroll; opaque copy if r13 = 0 (the first thing on
; the frame, background index 0), else colour 0 not written (DCOMPEN). r20 frame, r22 lines,
; r23 width. Rows without a visible cell are skipped; r21 = 1 (B, then A, opaque first): where B has
; none, its line is left to A, copied opaque. Uses r0-r12, r16, r17, r25-r27, r31. Return (r28).
lay_blit:
	BWAIT
	movei	#A1_BASE,r1
	store	r20,(r1)
	movei	#PIXEL8|XADDPHR,r2
	movei	#$4200,r0
	btst	#6,r23
	jr	ne,.wd
	nop
	movei	#$4000,r0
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
	load	(r14+L_BASE),r0
	movei	#A2_BASE,r1
	store	r0,(r1)
	load	(r15+P_WMASK),r4
	addq	#1,r4				; W: 256 / 512 / 1024 -> WID256 / 512 / 1024
	movei	#$4000,r0
	btst	#9,r4
	jr	eq,.w1
	nop
	movei	#$4800,r0
.w1:	btst	#10,r4
	jr	eq,.w2
	nop
	movei	#$5000,r0
.w2:	movei	#PIXEL8|XADDPHR,r2
	or	r0,r2
	movei	#A2_FLAGS,r1
	store	r2,(r1)
	movei	#SRCEN|SRCENX|DSTEN|LFU_S|DCOMPEN,r5	; (DSTEN: the skipped pixels kept)
	moveq	#0,r18				; r18 = -1: lines at their y (A1 = frame)
	not	r18
	cmpq	#0,r13
	jr	ne,.tr
	nop
	movei	#SRCEN|SRCENX|LFU_S,r5		; opaque
	.if	ZT_NODCOMP
	movei	#.tr2,r0
	jump	t,(r0)
	nop
.tr:	movei	#SRCEN|SRCENX|LFU_S,r5		; test build without DCOMPEN: each line copied
	movei	#LTMP,r0			; opaque to LTMP (line 0), then merged by the GPU
	movei	#A1_BASE,r1			; (colour 0 not written)
	store	r0,(r1)
	moveq	#0,r18
.tr2:
	.else
.tr:
	.endif
	load	(r15+P_WMASK),r6
	load	(r15+P_HMASK),r7
	load	(r14+L_SCR),r8
	load	(r15+P_VS),r0			; vscroll (full screen): VSRAM[index]
	move	r8,r1
	shrq	#8,r1
	shlq	#1,r1
	add	r1,r0
	loadw	(r0),r9				; vs
	shlq	#24,r8
	shrq	#24,r8				; hscroll word offset
	load	(r15+P_HS),r0
	add	r0,r8				; + table
	load	(r15+P_HSM),r10			; 0 full, 2 cell, 3 line
	load	(r15+P_SHIFT),r17		; -log2(W / 256), for row_used (row bytes: W / 4)
	addq	#6,r17
	load	(r15+P_VS),r27			; B's vscroll
	addqt	#2,r27
	loadw	(r27),r27
	moveq	#0,r3				; y
.ln:	move	r3,r0				; hscroll entry: line 0, (y & ~7), y
	cmpq	#0,r10
	jr	eq,.hs
	moveq	#0,r0
	move	r3,r0
	cmpq	#3,r10
	jr	eq,.hs
	nop
	shrq	#3,r0
	shlq	#3,r0
.hs:	shlq	#2,r0
	add	r8,r0
	loadw	(r0),r11
	neg	r11
	and	r6,r11				; column of screen x 0
	move	r3,r12
	add	r9,r12
	and	r7,r12				; row
	move	r5,r26				; the line's command
	move	r12,r0
	move	r14,r1
	movei	#row_used,r25
	move	pc,r31
	jump	t,(r25)
	addq	#6,r31
	moveq	#0,r16
	jr	ne,.r1
	nop
	moveq	#1,r16				; empty row
.r1:	cmpq	#0,r21
	movei	#.r3,r0
	movei	#.r4,r1
	jump	eq,(r0)
	cmpq	#0,r13
	jump	eq,(r1)				; B: left to A if empty
	move	r3,r0
	add	r27,r0				; A: B's row empty?
	movei	#lay_st+(L_SZ*4),r1
	and	r7,r0
	move	pc,r31
	jump	t,(r25)
	addq	#6,r31
	jr	ne,.r4
	nop
	movei	#SRCEN|SRCENX|LFU_S,r26		; opaque
	jr	t,.g2
	nop
.r3:	jr	eq,.g2				; opaque alone: every line
	nop
.r4:	cmpq	#0,r16
	movei	#.nx,r0
	jump	ne,(r0)
	nop
.g2:	shlq	#16,r12
	move	r4,r1				; first part: W - column pixels, at most the width
	sub	r11,r1
	cmp	r23,r1				; n1 - width
	jr	mi,.pt
	nop
	move	r23,r1
.pt:	BWAIT
	move	r3,r0
	and	r18,r0				; (0: the line buffer)
	shlq	#16,r0
	movei	#A1_PIXEL,r2
	store	r0,(r2)
	move	r12,r0
	or	r11,r0
	movei	#A2_PIXEL,r2
	store	r0,(r2)
	moveq	#1,r0
	shlq	#16,r0
	or	r1,r0
	movei	#B_COUNT,r2
	store	r0,(r2)
	moveq	#7,r0				; SRCENX only if the source starts inside a phrase (the
	move	r26,r2				; destination does not): else the line comes 8 pixels
	and	r11,r0				; too far left (console, BigPEmu; not MAME)
	jr	ne,.go
	nop
	bclr	#2,r2
.go:	store	r2,(r19)
	cmp	r23,r1				; wrapped: the rest from column 0
	movei	#.nx,r0
	jump	eq,(r0)
	nop
	BWAIT
	move	r3,r0
	and	r18,r0
	shlq	#16,r0
	or	r1,r0
	movei	#A1_PIXEL,r2
	store	r0,(r2)
	movei	#A2_PIXEL,r2
	store	r12,(r2)
	move	r23,r0
	sub	r1,r0
	moveq	#1,r2
	shlq	#16,r2
	or	r2,r0
	movei	#B_COUNT,r2
	store	r0,(r2)
	move	r26,r2				; no SRCENX: the source (column 0) is never further in
	bclr	#2,r2				; its phrase than the destination (BigPEmu: the right of
	store	r2,(r19)			; the line cut / shifted)
.nx:
	.if	ZT_NODCOMP
	cmpq	#0,r18				; line buffer -> frame line, colour 0 not written:
	movei	#.mz,r0				; (x + $7F7F7F7F) & $80808080 marks the bytes not 0
	jump	ne,(r0)
	nop
	BWAIT
	movei	#FB2D_W_G,r0
	move	r3,r24
	mult	r0,r24
	add	r20,r24
	movei	#LTMP,r25
	move	r23,r26
	shrq	#2,r26
	movei	#$7F7F7F7F,r27
	movei	#$80808080,r21
	movei	#.mg,r17
	movei	#.mg2,r16
.mg:	load	(r25),r0
	addqt	#4,r25
	cmpq	#0,r0
	jump	eq,(r16)
	nop
	move	r0,r1
	add	r27,r1
	and	r21,r1
	shrq	#7,r1
	move	r1,r2
	shlq	#8,r2
	sub	r1,r2				; $FF where not 0
	not	r2
	cmpq	#0,r2
	jr	eq,.mg1
	nop
	load	(r24),r1
	and	r2,r1
	or	r1,r0
.mg1:	store	r0,(r24)
.mg2:	subq	#1,r26
	jump	ne,(r17)
	addqt	#4,r24
.mz:
	.endif
	addq	#1,r3
	cmp	r3,r22
	movei	#.ln,r0
	jump	ne,(r0)
	nop
	jump	t,(r28)
	nop

; row_used: pixel row r0 of plane r1 (state): Z set if none of its cells is visible (L_ROWS). r17 =
; -log2(W / 256). Uses r0-r2. Return (r31).
row_used:
	shrq	#3,r0
	sh	r17,r0
	move	r0,r2
	shrq	#5,r2
	addq	#L_ROWS,r2
	shlq	#2,r2
	add	r2,r1
	load	(r1),r1
	ror	r0,r1
	jump	t,(r31)
	btst	#0,r1

; frames the layers cannot give: tile by tile
lay_tiles:
	moveq	#OV_T,r0
	movei	#ovl_run,r1
	jump	t,(r1)
	nop
