; Zero Tolerance (Jaguar) - 2D renderer, tile by tile (overlay T of gpu.s, loaded at OVL_BASE):
; the frame drawn line by line from the name tables (frames the layers cannot give, test builds).

vdp_tiles:					; the frame drawn tile by tile
	.if	ZT_TEST*G2_LAYERS		; layer test (L2 set g2_fbsv): the reference into
	movei	#g2_fbsv,r1			; G2T_ZONE, then lay_tcmp
	load	(r1),r0
	cmpq	#0,r0
	jr	eq,.nt
	nop
	movei	#G2T_ZONE,r0
	store	r0,(r15)
	movei	#lay_tcmp,r0
	movei	#g2_tret,r1
	store	r0,(r1)
.nt:
	.endif
	; ---- the frame
	load	(r15),r20			; P_FB
	moveq	#0,r21
	load	(r15+P_LINES),r22
	load	(r15+P_WIDTH),r23
	.if	ZT_REFTILE				; test build: each line drawn twice, reference first
	moveq	#1,r0
	movei	#g2_ref,r1
	store	r0,(r1)
	.endif
.line:
	; background
	load	(r15+P_BG),r0
	move	r20,r1
	move	r23,r2
	shrq	#4,r2				; 4 longs per iteration (320 / 256 pixels)
	move	r20,r3
	addqt	#4,r3				; two pointers: no store waits for its address
.bg:	store	r0,(r1)
	store	r0,(r3)
	addqt	#8,r1
	addqt	#8,r3
	store	r0,(r1)
	subq	#1,r2
	store	r0,(r3)
	addqt	#8,r1
	jr	ne,.bg
	addqt	#8,r3
	load	(r15+P_DISP),r0
	cmpq	#0,r0
	movei	#.next,r1
	jump	eq,(r1)
	nop
	; two priority passes. Pass 0 draws the low priority tiles of the planes and lists the high
	; ones (draw_plane / draw_window, in drawing order); pass 1 draws that list (draw_hlist), not
	; the planes again. Sprites in both passes.
	moveq	#0,r24				; pri 0
	movei	#g2_hn,r0
	store	r24,(r0)			; empty list
.pass:
	movei	#.p0,r1
	cmpq	#0,r24
	jump	eq,(r1)
	nop
	.if	ZT_REFTILE				; test build, reference render: the planes again
	movei	#g2_ref,r0
	load	(r0),r0
	cmpq	#0,r0
	jump	ne,(r1)
	nop
	.endif
	movei	#.retw,r28
	movei	#draw_hlist,r0
	jump	t,(r0)
	nop
.p0:	; ---- plane B
	load	(r15+P_PB),r1
	moveq	#2,r9				; hscroll word offset (B)
	moveq	#1,r10				; VSRAM index (B)
	moveq	#0,r6
	move	r23,r7				; clip [0,width)
	movei	#.retb,r28
	movei	#draw_plane,r0
	jump	t,(r0)
	nop
.retb:
	; ---- plane A / window
	load	(r15+P_WY0),r0
	load	(r15+P_WY1),r1
	cmp	r0,r21				; y - wy0
	jr	mi,.nowinline
	nop
	cmp	r1,r21				; y - wy1
	movei	#.winline,r0
	jump	mi,(r0)
	nop
.nowinline:
	; plane A left of the window range, then right of it
	load	(r15+P_PA),r1
	moveq	#0,r9
	moveq	#0,r10
	moveq	#0,r6
	load	(r15+P_WX0),r7
	movei	#.reta1,r28
	movei	#draw_plane,r0
	jump	t,(r0)
	nop
.reta1:
	load	(r15+P_PA),r1
	moveq	#0,r9
	moveq	#0,r10
	load	(r15+P_WX1),r6
	move	r23,r7
	movei	#.reta2,r28
	movei	#draw_plane,r0
	jump	t,(r0)
	nop
.reta2:
	load	(r15+P_WX0),r6
	load	(r15+P_WX1),r7
	movei	#.retw,r28
	movei	#draw_window,r0
	jump	t,(r0)
	nop
.winline:
	moveq	#0,r6
	move	r23,r7
	movei	#.retw,r28
	movei	#draw_window,r0
	jump	t,(r0)
	nop
.retw:
	; ---- sprites
	movei	#.rets,r28
	movei	#draw_sprites,r0
	jump	t,(r0)
	nop
.rets:
	cmpq	#0,r24
	jr	ne,.next
	nop
	movei	#$8000,r24
	movei	#.pass,r0
	jump	t,(r0)
	nop
.next:
	.if	ZT_REFTILE
	; test build: the reference line is kept (G2T_SCR), the line drawn again with the fast paths,
	; then both compared (G2T_LINES / G2T_BAD, read by tools/fbcmp.py --2d)
	movei	#g2_ref,r2
	load	(r2),r1
	.if	ZT_REFREF
	movei	#g2_phase,r3			; control run: the phase is kept apart
	load	(r3),r1
	moveq	#1,r0
	sub	r1,r0
	store	r0,(r3)
	.endif
	movei	#G2T_SCR,r3
	move	r20,r4
	movei	#FB2D_W_G/4,r5			; longs per line
	cmpq	#0,r1
	jr	eq,.tcmp
	nop
.tcp:	load	(r4),r0				; keep the reference line
	addqt	#4,r4
	subq	#1,r5
	store	r0,(r3)
	jr	ne,.tcp
	addqt	#4,r3
	moveq	#0,r1
	.if	ZT_REFREF			; (control run: the reference against itself)
	moveq	#1,r1
	.endif
	store	r1,(r2)
	movei	#.line,r0
	jump	t,(r0)
	nop
.tcmp:	moveq	#0,r1				; differences
	moveq	#0,r6				; first / last differing long (counted down)
	moveq	#0,r7
.tc:	load	(r4),r0
	load	(r3),r2
	addqt	#4,r4
	addqt	#4,r3
	cmp	r0,r2
	jr	eq,.tc1
	nop
	moveq	#1,r1
	move	r5,r7
	cmpq	#0,r6
	jr	ne,.tc1
	nop
	move	r5,r6
.tc1:	subq	#1,r5
	jr	ne,.tc
	nop
	; log of the differing lines (G2T_LOG, 256 entries: frame, y, first long, last long)
	movei	#.tln,r0
	cmpq	#0,r1
	jump	eq,(r0)
	nop
	movei	#G2T_LOG-4,r8
	load	(r8),r9
	move	r9,r10
	addq	#1,r10
	store	r10,(r8)
	movei	#255,r0
	and	r0,r9
	shlq	#4,r9
	movei	#G2T_LOG,r10
	add	r9,r10
	movei	#g2_frm,r0				; frame << 16 | y
	load	(r0),r0
	shlq	#16,r0
	or	r21,r0
	store	r0,(r10)
	addqt	#4,r10
	movei	#FB2D_W_G/4,r0				; first << 8 | last
	sub	r6,r0
	shlq	#8,r0
	movei	#FB2D_W_G/4,r8
	sub	r7,r8
	or	r8,r0
	store	r0,(r10)
	addqt	#4,r10
	store	r20,(r10)				; destination line
	addqt	#4,r10
	movei	#G2T_SCR,r8				; OR of the reference line
	movei	#FB2D_W_G/4,r9
	moveq	#0,r0
.tz:	load	(r8),r11
	addqt	#4,r8
	subq	#1,r9
	or	r11,r0
	jr	ne,.tz
	nop
	store	r0,(r10)
	movei	#G2T_SCR,r3			; (as before the log)
.tln:
	movei	#G2T_LINES,r2
	load	(r2),r0
	addq	#1,r0
	store	r0,(r2)
	movei	#G2T_BAD,r2
	load	(r2),r0
	movei	#.tc3,r4
	cmpq	#0,r1
	jump	eq,(r4)
	nop
	; last difference: the line drawn by the fast paths at G2T_SCR + 320, the reference one
	; at G2T_SCR + 640, y in G2T_Y
	movei	#G2T_Y,r3
	store	r21,(r3)
	movei	#G2T_SCR+FB2D_W_G,r3
	move	r20,r4
	movei	#G2T_SCR,r6
	movei	#G2T_SCR+2*FB2D_W_G,r7
	movei	#FB2D_W_G/4,r5
.tc2:	load	(r4),r2
	addqt	#4,r4
	store	r2,(r3)
	addqt	#4,r3
	load	(r6),r2
	addqt	#4,r6
	subq	#1,r5
	store	r2,(r7)
	jr	ne,.tc2
	addqt	#4,r7
	movei	#G2T_BAD,r2
.tc3:	add	r1,r0
	store	r0,(r2)
	moveq	#1,r0				; next line: reference first
	movei	#g2_ref,r2
	store	r0,(r2)
	.endif
	movei	#FB2D_W_G,r0
	add	r0,r20
	addq	#1,r21
	cmp	r21,r22
	movei	#.line,r0
	jump	ne,(r0)
	nop
	movei	#g2_tret,r0			; gpu_done (test build: back to the comparison with
	load	(r0),r0				; the frame drawn from the layers)
	jump	t,(r0)
	nop



;--------------------------------------------------------------------------------------------
; draw_plane: one line of a scrolled plane, tiles of priority r24, clipped to [r6,r7)
; in: r1 name table, r9 hscroll word offset (0 A, 2 B), r10 VSRAM index (0 A, 1 B)
; return: jump (r28)
draw_plane:
	cmp	r6,r7				; r7 - r6
	movei	#.ret,r0
	jump	eq,(r0)
	nop
	jump	mi,(r0)
	nop
	; hscroll value
	load	(r15+P_HSM),r0
	load	(r15+P_HS),r2
	cmpq	#0,r0
	jr	eq,.hs_ok			; full: line 0 entry
	move	r21,r3
	cmpq	#3,r0
	jr	eq,.hs_line
	nop
	movei	#$FFFFFFF8,r4
	and	r4,r3				; per cell: line & ~7
.hs_line:
	shlq	#2,r3
	add	r3,r2
.hs_ok:
	add	r9,r2
	loadw	(r2),r3
	neg	r3
	load	(r15+P_WMASK),r5
	and	r5,r3				; r3 = plane x at screen x 0
	; vscroll (full screen value; column mode handled per tile below)
	load	(r15+P_VS),r2
	move	r10,r4
	shlq	#1,r4
	add	r4,r2
	loadw	(r2),r4				; vs
	move	r21,r11
	add	r4,r11
	load	(r15+P_HMASK),r4
	and	r4,r11				; r11 = plane y
	; tile loop: r12 = screen x of tile, r13 = column, r16 = cells mask
	move	r3,r12
	moveq	#7,r0
	and	r0,r12
	neg	r12				; first tile starts at -(px & 7)
	move	r3,r13
	shrq	#3,r13
	move	r5,r16
	shrq	#3,r16				; cells mask
	; row base for full-screen vscroll
	load	(r15+P_SHIFT),r17
	move	r11,r18
	shrq	#3,r18
	sh	r17,r18				; row * row bytes
	add	r1,r18				; r18 = row base
	move	r11,r19
	moveq	#7,r0
	and	r0,r19				; r19 = fine y
	load	(r15+P_VSM),r30			; vscroll mode, once (draw_tile leaves r30 alone)
	movei	#g2_empty,r31			; (draw_tile and hl_tile leave r31 alone)
	; fast loop (full-screen vscroll): no clip test per tile, the next entry read while the
	; current one is tested. Column vscroll (and the test build's reference): .tile below.
	cmpq	#0,r30
	movei	#.tile,r0
	jump	ne,(r0)
	nop
	.if	ZT_REFTILE
	movei	#g2_ref,r2
	load	(r2),r2
	cmpq	#0,r2
	jump	ne,(r0)
	nop
	.endif
	move	r6,r0				; tiles entirely left of clip0: skipped
	sub	r12,r0
	sharq	#3,r0
	jr	mi,.f0
	nop
	jr	eq,.f0
	nop
	add	r0,r13
	and	r16,r13
	shlq	#3,r0
	add	r0,r12
.f0:	move	r7,r10				; tiles: (clip1 - x + 7) / 8
	sub	r12,r10
	addq	#7,r10
	sharq	#3,r10
	movei	#.ret,r0
	jump	mi,(r0)
	nop
	jump	eq,(r0)
	nop
	move	r13,r0
	shlq	#1,r0
	add	r18,r0
	loadw	(r0),r2				; first entry
	movei	#$FC,r14
	movei	#.ft,r17
	movei	#.fn,r29			; draw_tile / hl_tile return to .fn
	; two interleaved chains: address of the next entry (r13, r3), empty bit of this one (r0)
.ft:	addq	#1,r13				; r2 = entry of the tile at r12
	move	r2,r0
	and	r16,r13
	shrq	#3,r0
	move	r13,r3
	and	r14,r0				; (tile >> 5) * 4
	shlq	#1,r3
	add	r31,r0
	add	r18,r3
	load	(r0),r0
	loadw	(r3),r11			; next entry (its latency hidden by the test)
	ror	r2,r0				; (rotation: the 5 low bits = tile & 31)
	btst	#0,r0
	jr	eq,.fd				; not empty: drawn / listed
	nop
.fn:	subq	#1,r10
	addqt	#8,r12				; (flags of the subq kept)
	jump	ne,(r17)
	move	r11,r2				; (delay slot) next entry
	jump	t,(r28)
	nop
.fd:	move	r19,r4				; fine y (vflip)
	btst	#12,r2
	jr	eq,.fv
	nop
	moveq	#7,r0
	sub	r4,r0
	move	r0,r4
.fv:	movei	#draw_tile,r0
	btst	#15,r2
	jump	eq,(r0)				; low priority: drawn now
	nop
	movei	#hl_tile,r0			; high: listed for pass 1
	jump	t,(r0)
	nop
.tile:
	cmp	r7,r12				; x - clip1
	movei	#.ret,r0
	jump	pl,(r0)
	nop
	move	r12,r0
	addq	#8,r0
	cmp	r6,r0				; x+8 - clip0
	movei	#.nexttile,r0
	jump	mi,(r0)
	nop
	jump	eq,(r0)
	nop
	; column vscroll
	cmpq	#0,r30
	jr	eq,.rowok
	nop
	movei	#.colvs,r0
	jump	t,(r0)
	nop
.rowok:
	move	r13,r2
	shlq	#1,r2
	add	r18,r2
	loadw	(r2),r2				; name table entry
	; empty tile (g2_empty): nothing to draw nor to list
	.if	ZT_REFTILE				; (test build, reference render: no skip)
	movei	#g2_ref,r0
	load	(r0),r0
	cmpq	#0,r0
	movei	#.use,r3
	jump	ne,(r3)
	nop
	.endif
	move	r2,r0
	shlq	#21,r0
	shrq	#26,r0				; tile >> 5
	shlq	#2,r0
	add	r31,r0
	load	(r0),r0
	moveq	#31,r3
	and	r2,r3
	sh	r3,r0				; bit tile & 31 -> bit 0
	btst	#0,r0
	movei	#.nexttile,r3
	jump	ne,(r3)
	nop
.use:	move	r19,r4				; fine y
	btst	#12,r2
	jr	eq,.novf
	nop
	moveq	#7,r0
	sub	r4,r0
	move	r0,r4
.novf:
	movei	#hl_tile,r0			; drawn (low priority) or listed (high)
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29				; return after the delay slot + this jump
.nexttile:
	addq	#8,r12
	addq	#1,r13
	movei	#.tile,r0
	jump	t,(r0)
	and	r16,r13
.ret:
	jump	t,(r28)
	nop

; column vscroll: vs from VSRAM[2*(x/16) + plane], recompute row base for this tile
.colvs:
	move	r12,r0
	addq	#4,r0				; use the tile centre
	sharq	#4,r0
	jr	pl,.cv1
	nop
	moveq	#0,r0
.cv1:
	shlq	#1,r0
	add	r10,r0
	shlq	#1,r0
	load	(r15+P_VS),r2
	add	r0,r2
	loadw	(r2),r4
	move	r21,r11
	add	r4,r11
	load	(r15+P_HMASK),r4
	and	r4,r11
	move	r11,r18
	shrq	#3,r18
	sh	r17,r18
	add	r1,r18
	move	r11,r19
	moveq	#7,r0
	and	r0,r19
	movei	#.rowok,r0
	jump	t,(r0)
	nop

;--------------------------------------------------------------------------------------------
; draw_window: window plane (no scroll) on [r6,r7) for priority r24
draw_window:
	cmp	r6,r7
	movei	#.ret,r0
	jump	eq,(r0)
	nop
	jump	mi,(r0)
	nop
	load	(r15+P_WSH),r17
	move	r21,r18
	shrq	#3,r18
	sh	r17,r18
	load	(r15+P_WIN),r0
	add	r0,r18				; row base
	move	r21,r19
	moveq	#7,r0
	and	r0,r19				; fine y
	move	r6,r12
	movei	#$FFFFFFF8,r0
	and	r0,r12				; first tile x
	move	r12,r13
	shrq	#3,r13				; column
	movei	#g2_empty,r31
.tile:
	cmp	r7,r12
	movei	#.ret,r0
	jump	pl,(r0)
	nop
	move	r13,r2
	shlq	#1,r2
	add	r18,r2
	loadw	(r2),r2
	.if	ZT_REFTILE				; empty tile: skipped (as in draw_plane)
	movei	#g2_ref,r0
	load	(r0),r0
	cmpq	#0,r0
	movei	#.use,r3
	jump	ne,(r3)
	nop
	.endif
	move	r2,r0
	shlq	#21,r0
	shrq	#26,r0
	shlq	#2,r0
	add	r31,r0
	load	(r0),r0
	moveq	#31,r3
	and	r2,r3
	sh	r3,r0
	btst	#0,r0
	movei	#.next,r3
	jump	ne,(r3)
	nop
.use:	move	r19,r4
	btst	#12,r2
	jr	eq,.novf
	nop
	moveq	#7,r0
	sub	r4,r0
	move	r0,r4
.novf:
	movei	#hl_tile,r0			; drawn (low priority) or listed (high)
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
.next:
	addq	#8,r12
	movei	#.tile,r0
	jump	t,(r0)
	addq	#1,r13
.ret:
	jump	t,(r28)
	nop

;--------------------------------------------------------------------------------------------
; hl_tile: tile entry r2 of a plane (fine row r4, screen x r12, clip [r6,r7)). Pass 0: a low
; priority tile is drawn now, a high priority one listed for pass 1 (P_HLIST, g2_hn). Test build,
; reference render: only the tiles of priority r24 are drawn (both passes go over the planes).
; Return (r29). Uses r0, r2-r5, r8, r9, r25-r27.
hl_tile:
	.if	ZT_REFTILE
	movei	#g2_ref,r0
	load	(r0),r0
	cmpq	#0,r0
	jr	eq,.new
	nop
	movei	#$8000,r0
	and	r2,r0
	cmp	r24,r0
	movei	#draw_tile,r0
	jump	eq,(r0)				; (draw_tile returns to our caller)
	nop
	jump	t,(r29)
	nop
.new:
	.endif
	btst	#15,r2
	movei	#draw_tile,r0
	jump	eq,(r0)				; low priority: drawn now (returns to our caller)
	nop
	movei	#g2_hn,r3			; high priority: listed
	load	(r3),r5
	load	(r15+P_HLIST),r8
	move	r5,r0
	shlq	#4,r0
	add	r0,r8
	addq	#1,r5
	store	r5,(r3)
	move	r4,r0
	shlq	#16,r0
	or	r2,r0
	store	r0,(r8)				; row << 16 | entry
	addqt	#4,r8
	store	r12,(r8)			; x
	addqt	#4,r8
	store	r6,(r8)				; clip
	addqt	#4,r8
	store	r7,(r8)
	jump	t,(r29)
	nop

; draw_hlist: pass 1, the high priority tiles listed by pass 0, in their order. Return (r28).
; Uses r0, r2-r12, r25-r27.
draw_hlist:
	movei	#g2_hn,r0
	load	(r0),r10
	cmpq	#0,r10
	jr	ne,.go
	nop
	jump	t,(r28)
	nop
.go:	load	(r15+P_HLIST),r11
.h:	load	(r11),r2
	addqt	#4,r11
	load	(r11),r12
	addqt	#4,r11
	load	(r11),r6
	addqt	#4,r11
	load	(r11),r7
	addqt	#4,r11
	move	r2,r4
	shrq	#16,r4				; fine row
	shlq	#16,r2
	shrq	#16,r2				; entry
	movei	#draw_tile,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
	subq	#1,r10
	movei	#.h,r0
	jump	ne,(r0)
	nop
	jump	t,(r28)
	nop


	.if	ZT_TEST*G2_LAYERS		; (layer test: lay_tcmp)
; test build: the same frame drawn by vdp_tiles into G2T_ZONE, compared line by line with the
; one from the layers (G2T_LINES / G2T_BAD / G2T_Y: last differing line).
lay_tcmp:
	movei	#gpu_done,r0
	movei	#g2_tret,r1
	store	r0,(r1)
	movei	#g2_fbsv,r1
	load	(r1),r20
	moveq	#0,r0
	store	r0,(r1)				; (the next frame by T is not a reference)
	store	r20,(r15)
	movei	#G2T_ZONE,r3
	load	(r15+P_LINES),r22
	moveq	#0,r21
.ln:	load	(r15+P_WIDTH),r5		; longs drawn per line
	shrq	#2,r5
	movei	#FB2D_W_G,r6
	add	r20,r6				; next line (frame), r6 + r3 - r20 for the reference
	moveq	#0,r1
.cm:	load	(r20),r0
	load	(r3),r2
	addqt	#4,r20
	addqt	#4,r3
	cmp	r0,r2
	jr	eq,.c1
	nop
	moveq	#1,r1
.c1:	subq	#1,r5
	jr	ne,.cm
	nop
	sub	r20,r3				; both to the next line
	add	r6,r3
	move	r6,r20
	movei	#G2T_LINES,r2
	load	(r2),r0
	addq	#1,r0
	store	r0,(r2)
	cmpq	#0,r1
	jr	eq,.c2
	nop
	movei	#G2T_BAD,r2
	load	(r2),r0
	addq	#1,r0
	store	r0,(r2)
	movei	#G2T_Y,r2
	store	r21,(r2)
.c2:	addq	#1,r21
	cmp	r21,r22
	movei	#.ln,r0
	jump	ne,(r0)
	nop
	movei	#gpu_done,r0
	jump	t,(r0)
	nop
	.endif
