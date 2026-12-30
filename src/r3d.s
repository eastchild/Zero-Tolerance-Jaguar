; Zero Tolerance (Jaguar) - 3D view, 68000 side.
; The original engine ($B9A6) still casts its 65 rays and selects the visible wall faces; its
; rasteriser is replaced by r3d_face, which records each face (world corners, texture, shade)
; for the GPU renderer (gpu3d.s).
;
; Pacing: the game logic is held to one iteration every R3D_TICK VBlanks (r3d_pace, before its
; main loop); the GPU draws a frame every VBlank it can, with the camera interpolated between
; the last two views and the faces of both (no holes at the screen edges while turning).
;
; Doors: kept apart from the faces, moved smoothly between two views (r3d_door, r3d_doorf).
;
; Height of the eye: H = -$71E6 (jump > 0, crouch < 0, hits, stairs: -$6E92 taken off). A wall h
; rows high is drawn h * H / 64 rows lower, as the game does ($D202); the sprites come with it.
; Face record (32 bytes): x1,y1,x2,y2 (world 8.8; texture u=0 at corner 1), slope (-$6E8E: not 0
; if its ends are at other heights, stairs and lifts), flags (bit 0 opening, 1 and 2 half of a door, 3
; colour 1 above and below it, 4 wall of a lift: its heights are not added to H), heights
; to add to H at corners 1 and 2 (the two signed bytes of the slope), the descriptor's 8 strip
; numbers as they were for this view (the game animates some descriptors: blinking lamps; the
; GPU must not read them live while the game changes them), turned into texture cache slots.
;
; The GPU draws the walls and the sprites, the blitter the ceiling and floor colours; the sky is an
; object of its own under the frame (r3d_sky_op), whose pixels 0 are transparent.
; Check: tools/r3dcheck.py draws the same frames in Python and compares them.

	.68000

R3D_MAXF	equ	256
R3D_FREC	equ	32			; face record size
R3D_TICK	equ	5			; VBlanks per game iteration (12 Hz NTSC; MD ~11 Hz)
A6B		equ	ZRAM+$8000		; the game's a6
R3D_MAXS	equ	48			; sprites per view
R3D_MAXD	equ	24			; doors per view
; view slot: header (count, x, y, angle, cos, sin, sprite count, spare) + faces + sprites
SLOT_FACES	equ	16
SLOT_SPRS	equ	16+(R3D_FREC*R3D_MAXF)
; doors of a view (r3d_dv): count, spare word, the 8 strips of their texture, doors: x, y (corner of the
; cell), plane (0: x = its middle, 1: y), opening (0 closed - $80 open)
DV_TEX		equ	4
DV_REC		equ	20
DV_SIZE		equ	DV_REC+(8*R3D_MAXD)
SLOT_DOORS	equ	SLOT_SPRS+(16*R3D_MAXS)
SLOT_SIZE	equ	SLOT_DOORS+DV_SIZE
R3D_NSLOT	equ	6			; current, previous, those of the frames drawn / queued

;---------------------------------------------------------------------------- recording
; start of a view ($B9D2): camera is the (adjusted) player position
r3d_begin:
	clr.w	r3d_nf
	clr.w	r3d_ns
	clr.w	r3d_dv
	move.l	#ray_sl,ray_sp
	move.w	A6B-$7214,r3d_camx
	move.w	A6B-$7212,r3d_camy
	move.w	A6B-$71FC,r3d_cama
	move.w	A6B-$7200,r3d_camc
	move.w	A6B-$71FE,r3d_cams
	move.w	A6B-$71E6,r3d_camh
	; how far the rays go (cells each way), by the light of the place: 12, 16, 24 for the game's 5, 12, 16.
	; (It darkens the walls down to black at 5 cells; here they would pop up.) They also wake the
	; enemies up. Objects show as far (1.5 times that for $D7C0's distance; the game: 12 cells)
	move.w	A6B-$714C,d1
	moveq	#12,d0
	cmpi.w	#12,d1
	bcs.s	.far
	moveq	#16,d0
	cmpi.w	#16,d1
	bcs.s	.far
	moveq	#24,d0
.far:	move.w	d0,ray_far
	mulu	#$180,d0
	move.w	d0,spr_far
	rts

; jump target replacing $CD06 (inside $CCB6, after clipping and the early exits)
r3d_face:
	moveq	#0,d6
	move.w	A6B-$6E8E,d5			; stairs, lift
	beq.s	.flat
	moveq	#8,d6
	sub.b	A6B-$6E91,d5			; lift: twice $6E92 (its low byte) | 1, so that its walls follow
	subq.b	#1,d5				; the player ($9862)
	bne.s	.flat
	moveq	#8+16,d6
.flat:	bsr	r3d_rec
	; what $CCB6 does for the ray loop: rightmost column covered
	move.w	A6B-$7198,d5
	sub.w	A6B-$719C,d5
	addq.w	#1,d5
	ble.s	.ret
	move.w	A6B-$7198,A6B-$718A
	move.w	A6B-$7198,d5			; (a corner: two faces)
	cmp.w	ray_end,d5
	ble.s	.ret
	move.w	d5,ray_end
.ret:	rts

; jump target replacing $D60A (entrance of stairs or of a lift): what is above and below the opening is
; the background if the player is outside (-$6E66 not 0), else colour 1. (After the rays: $9D72)
r3d_face_see:
	clr.w	A6B-$6E8E			; (left by the last ray)
	moveq	#1,d6
	tst.w	A6B-$6E66
	bne	r3d_rec
	moveq	#9,d6
	bra	r3d_rec

; jump targets replacing $AD90, $AE2E (door in the plane x = middle of its cell), $AF62, $B000 (y = middle),
; closed or moving: recorded once per view. The game moves a door by a quarter of a cell per step: its two
; halves are placed for each frame, between two views (r3d_doorf). a0 = cell, d0, d1 = its column and row
; from the player's. Returns d3 = 0: the ray goes through. Uses a3.
r3d_door_x:
	moveq	#0,d3
	bra.s	r3d_door
r3d_door_y:
	moveq	#1,d3
r3d_door:
	movem.l	d0-d2/d5/a4,-(a7)		; (d5: the ray's, tex_slots uses it)
	lea	r3d_dcell,a3
	move.w	r3d_dv,d2
	bra.s	.n
.lp:	cmpa.l	(a3)+,a0
	beq	.ret				; recorded by another ray
.n:	dbf	d2,.lp
	move.w	r3d_dv,d2
	cmpi.w	#R3D_MAXD,d2
	bcc.s	.ret
	move.l	a0,(a3)
	addq.w	#1,r3d_dv
	lea	r3d_dv+DV_REC,a4
	lsl.w	#3,d2
	adda.w	d2,a4
	add.w	A6B-$71FA,d0
	lsl.w	#8,d0
	move.w	d0,(a4)+
	add.w	A6B-$71F8,d1
	lsl.w	#8,d1
	move.w	d1,(a4)+
	move.w	d3,(a4)+
	clr.w	(a4)				; opening: from the game's list of moving doors
	lea	A6B-$713A,a3
.m:	cmpa.l	A6B-$713E,a3
	bcc.s	.closed
	cmpa.l	(a3),a0
	beq.s	.moves
	lea	14(a3),a3
	bra.s	.m
.moves:	move.w	4(a3),(a4)
.closed:
	tst.w	d2				; first door: the texture (one for all)
	bne.s	.ret
	lea	r3d_dv+DV_TEX,a4
	move.l	A6B-$1B1A,(a4)
	move.l	A6B-$1B16,4(a4)
	move.l	A6B-$1B12,8(a4)
	move.l	A6B-$1B0E,12(a4)
	bsr	tex_slots
.ret:	movem.l	(a7)+,d0-d2/d5/a4
	moveq	#0,d3
	rts

; background fill ($7F92): nothing to do
r3d_skip:
	rts

; position and depth of an object (enemies: $132EE, items: $11386), 16 times finer than the game's: small
; far away, it kept a few steps of size. d4 = distance ahead, d6 = to the right (world units << 8) ->
; d5 = depth (wall height * 16), d6 = column * 16 (64 * 16: the middle), d4 = 0 (behind or too near) or 2.
; The drawing routines are linear: their sizes and offsets are * 16 too (r3d_sprite).
SPR_ZMAX	equ	600*16
spr_xz:
	asr.l	#7,d4				; (1 unit = 1/128 of a cell: 32 cells + a diagonal fit)
	ble.s	.no
	lsl.l	#3,d6
	divs.w	d4,d6
	bvs.s	.no				; far outside the screen
	addi.w	#64*16,d6
	bvs.s	.no
	move.l	#$80000,d5
	divu.w	d4,d5
	bvs.s	.max
	cmpi.w	#SPR_ZMAX,d5
	bls.s	.ok
.max:	move.w	#SPR_ZMAX,d5
.ok:	moveq	#2,d4
	rts
.no:	moveq	#0,d4
	rts

; jump target replacing $EDA0 (object sprite). In the original 128 x 80 view, * 16 (spr_xz): d1 = left
; column, d2 = top row (its $28, the middle, is not * 16), d4 = width (columns), d0 = height (rows);
; a1 = graphics (16 columns of 32 bytes), -$6F6C = depth (* 16), -$6F78 = mirrored,
; -$6F6A = shade table ($ED50: none).
; The original view maps onto ours x 2.5 horizontally (its columns are 2 pixels wide), x 1.25
; vertically (rows 0-79 -> 62-161).
; Record (16 bytes): x, y, w, h (pixels of our view), z (* 16), flags (bit 0 mirrored, bit 1 shaded),
; graphics (+ 1: raw, spr_get).
r3d_sprite:
	add.w	d1,d4				; right edge, bottom: the parts of an object join
	muls	#5,d1
	asr.l	#5,d1				; x0
	muls	#5,d4
	asr.l	#5,d4
	ble.s	.ret				; off the screen
	cmpi.w	#320,d1
	bge.s	.ret
	sub.w	d1,d4				; w
	ble.s	.ret
	addi.w	#(40*16)-$28,d2
	add.w	d2,d0
	muls	#5,d2
	asr.l	#6,d2				; y0
	muls	#5,d0
	asr.l	#6,d0
	sub.w	d2,d0				; h
	ble.s	.ret
	addi.w	#FB3D_Y,d2
	movem.l	d5/a5,-(a7)
	move.w	r3d_ns,d5
	cmpi.w	#R3D_MAXS,d5
	bcc.s	.full
	addq.w	#1,r3d_ns
	lsl.w	#4,d5
	lea	r3d_sprs,a5
	adda.w	d5,a5
	move.w	d1,(a5)+
	move.w	d2,(a5)+
	move.w	d4,(a5)+
	move.w	d0,(a5)+
	move.w	A6B-$6F6C,(a5)+
	moveq	#0,d5
	tst.w	A6B-$6F78
	beq.s	.nm
	moveq	#1,d5
.nm:	cmpi.l	#$ED50,A6B-$6F6A
	beq.s	.ns
	ori.w	#2,d5
.ns:	move.w	d5,(a5)+
	.if	ZT_TEST				; test build: no smoothed copy (SPR_CACHE is
	move.l	a1,(a5)+			; G2T_ZONE there)
	.else
	move.l	a1,-(a7)
	bsr	spr_get				; its copy, smoothed if it is ready
	move.l	a1,(a5)+
	movea.l	(a7)+,a1
	.endif
.full:	movem.l	(a7)+,d5/a5
.ret:	rts

; record the current face, d6 = flags. Uses d5/a5 (free at both hook points).
r3d_rec:
	move.w	r3d_nf,d5
	cmpi.w	#R3D_MAXF,d5
	bcc	.full
	addq.w	#1,r3d_nf
	lsl.w	#5,d5				; * R3D_FREC
	lea	r3d_faces,a5
	adda.w	d5,a5
	move.w	r3d_c1x,(a5)+
	move.w	r3d_c1y,(a5)+
	move.w	r3d_c2x,(a5)+
	move.w	r3d_c2y,(a5)+
	move.w	A6B-$6E8E,(a5)+
	move.w	d6,(a5)+
	move.b	A6B-$6E8E,d5
	ext.w	d5
	btst	#4,d6
	beq.s	.e1
	add.w	A6B-$71E6,d5			; (both corners at the same height)
	move.w	d5,(a5)+
	bra.s	.e2
.e1:	move.w	d5,(a5)+
	move.b	A6B-$6E8D,d5
	ext.w	d5
.e2:	move.w	d5,(a5)+
	move.w	A6B-$71E6,r3d_camh		; (in the stairs, changed after r3d_begin)
	btst	#0,d6				; an opening has no texture
	bne.s	.full
	move.l	a4,-(a7)
	movea.l	A6B-$7190,a4			; texture descriptor (Jaguar address): its strips now
	move.l	(a4)+,(a5)+
	move.l	(a4)+,(a5)+
	move.l	(a4)+,(a5)+
	move.l	(a4)+,(a5)+
	lea	-16(a5),a4
	bsr.s	tex_slots
	movea.l	(a7)+,a4
.full:	rts

; the 8 strips at a4 -> texture cache slots (loaded: tex_get). Uses d5, a4.
tex_slots:
	movem.l	d0-d1/a0-a1,-(a7)
	lea	tex_map,a0
	lea	tex_stamp,a1
	moveq	#8-1,d5
.ts:	move.w	(a4),d0
	andi.w	#$FF,d0
	moveq	#0,d1
	move.b	(a0,d0.w),d1
	beq.s	.tl
	subq.w	#1,d1
	add.w	d1,d1
	move.w	r3d_views,(a1,d1.w)		; used now
	lsr.w	#1,d1
	move.w	d1,(a4)+
	dbf	d5,.ts
	bra.s	.te
.tl:	bsr	tex_get
	move.w	d0,(a4)+
	dbf	d5,.ts
.te:	movem.l	(a7)+,d0-d1/a0-a1
	rts

; end of a view (rts of $B9A6): store it in the free slot, it becomes the current view
r3d_end:
	movem.l	d0-d3/a0-a2,-(a7)
	move.w	sr,-(a7)
	move.w	#$2700,sr			; the VBlank reads the slots
	; free slot: neither current nor previous, nor read by a GPU frame in flight (the one drawn,
	; the one queued: they can span several views when the GPU is slow, as on the console)
	moveq	#0,d0
.f:	cmp.w	r3d_cur,d0
	beq.s	.nx
	cmp.w	r3d_prev,d0
	beq.s	.nx
	cmp.w	r3d_gu0,d0
	beq.s	.nx
	cmp.w	r3d_gu1,d0
	beq.s	.nx
	cmp.w	r3d_gq0,d0
	beq.s	.nx
	cmp.w	r3d_gq1,d0
	bne.s	.got
.nx:	addq.w	#1,d0
	cmpi.w	#R3D_NSLOT,d0
	blt.s	.f
	bra	.drop				; none (the GPU stuck for 4 views): this view is dropped
.got:	move.w	d0,d2
	mulu	#SLOT_SIZE,d0
	lea	r3d_slots,a1
	adda.l	d0,a1
	move.w	r3d_nf,(a1)+
	move.w	r3d_camx,(a1)+
	move.w	r3d_camy,(a1)+
	move.w	r3d_cama,(a1)+
	move.w	r3d_camc,(a1)+
	move.w	r3d_cams,(a1)+
	move.w	r3d_ns,(a1)+
	move.w	r3d_camh,(a1)+
	tst.w	tex_nz				; a wall with holes in this view? (the sky behind it)
	beq.s	.nz
	lea	tex_zero,a0
	lea	tex_stamp,a2
	move.w	r3d_views,d0
	moveq	#(TEX_NSLOT/4)-1,d1
.z:	tst.l	(a0)+				; (few slots have some: four at a time)
	bne.s	.z4
	addq.l	#8,a2
	dbf	d1,.z
	bra.s	.nz
.z4:	subq.l	#4,a0
	moveq	#4-1,d3
.z1:	tst.b	(a0)+
	beq.s	.zn
	cmp.w	(a2),d0
	beq.s	.zy
.zn:	addq.l	#2,a2
	dbf	d3,.z1
	dbf	d1,.z
	bra.s	.nz
.zy:	addq.w	#1,d0				; (this view's number, below)
	move.w	d0,r3d_zview
.nz:
	; sprites (they go after the face area)
	movem.l	a1,-(a7)
	lea	SLOT_SPRS-SLOT_FACES(a1),a1
	lea	r3d_sprs,a0
	move.w	r3d_ns,d0
	beq.s	.nos
	subq.w	#1,d0
.cs:	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	dbf	d0,.cs
.nos:	movea.l	(a7),a1
	lea	SLOT_DOORS-SLOT_FACES(a1),a1
	lea	r3d_dv,a0
	move.w	(a0),d0
	addq.w	#1,d0				; DV_REC + 8 bytes per door
	move.l	(a0)+,(a1)+
.cd:	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	dbf	d0,.cd
	movem.l	(a7)+,a1
	lea	r3d_faces,a0
	move.w	r3d_nf,d0
	beq.s	.nof
	subq.w	#1,d0
.cf:	move.l	(a0)+,(a1)+			; R3D_FREC = 32 bytes
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	move.l	(a0)+,(a1)+
	dbf	d0,.cf
.nof:	tst.w	r3d_alive			; back from a 2D screen: the last view may be of another place,
	bne.s	.al				; the camera must not come from it
	move.w	#-1,r3d_cur
	; the doors of the view that becomes the previous one: where they are now (r3d_dopen)
.al:	bsr	r3d_doort
	move.w	r3d_cur,d0
	bmi.s	.nd
	move.w	r3d_prev,d1
	bmi.s	.nd
	tst.b	r3d_same
	beq.s	.nd
	movem.l	d2/a5-a6,-(a7)
	mulu	#SLOT_SIZE,d0
	mulu	#SLOT_SIZE,d1
	lea	r3d_slots+SLOT_DOORS,a6
	lea	(a6,d1.l),a5
	adda.l	d0,a6
	move.w	(a6),d3
	lea	DV_REC(a6),a6
	bra.s	.dn
.dl:	bsr	r3d_dopen
	move.w	d2,6(a6)
	addq.l	#8,a6
.dn:	dbf	d3,.dl
	movem.l	(a7)+,d2/a5-a6
.nd:	move.w	r3d_cur,r3d_prev
	move.w	d2,r3d_cur
	move.l	jag_vbl,d0
	move.l	d0,d1
	sub.l	r3d_tcur,d1
	cmpi.l	#1,d1
	bge.s	.p1
	moveq	#1,d1
.p1:	cmpi.l	#30,d1
	ble.s	.p2
	moveq	#30,d1
.p2:	move.w	d1,r3d_period
	move.l	d0,r3d_tcur
	addq.w	#1,r3d_views
	.if	ZT_DIAG
	moveq	#4,d0				; stage 4 (cyan): 3D mode
	bsr	diag_stage
	.endif
	; sky panorama to (re)build: entering 3D mode (a new level) or another sky map
	tst.w	r3d_alive
	beq.s	.sky
	move.l	A6B-$58E2,d0
	cmp.l	r3d_skymap,d0
	beq.s	.nsky
.sky:	move.w	#1,r3d_skyreq			; built by r3d_pace (not here: interrupts are masked)
	clr.w	r3d_vblk			; VRAM view area: blanked by the next view DMA (vdp.s)
.nsky:	move.w	#30,r3d_alive			; stay in 3D mode while views keep coming
.drop:	move.w	(a7)+,sr
	movem.l	(a7)+,d0-d3/a0-a2
	rts

; before the first view of a level: 3D from it to the game loop (r3d_pace ends the hold). The game
; clears the palette just after this view: done now, or the view would flash before its fade in.
r3d_enter:
	movem.l	d0/a0,-(a7)
	st	r3d_hold
	lea	cram,a0
	moveq	#(2*64/2)-1,d0			; (and clut_cur, just after)
.c:	clr.l	(a0)+
	dbf	d0,.c
	st	cram_chg
	movem.l	(a7)+,d0/a0
	rts

; before each iteration of the game loop ($1442): one iteration every R3D_TICK VBlanks.
; The waiting time is used for the HUD, the sky and the sprites (at least one sky column and one piece of
; sprite per iteration, more while there is time); then the wait is a stop (no RAM polling: less bus contention), with
; interrupts masked while testing so that a VBlank between the test and the stop is taken at once.
r3d_pace:
	move.l	d0,-(a7)
	move.w	sr,-(a7)
	tst.w	r3d_alive
	beq.s	.wt
	st	r3d_hold			; (our own work: up to 25 VBlanks for a whole HUD)
	bsr	sky_ask
.sk:	tst.w	r3d_skycnt
	beq.s	.hud
	bsr	sky_col
.hud:	bsr	hud_build
	bsr	spr_step
	sf	r3d_hold
.wt:	ori.w	#$0700,sr
	move.l	jag_vbl,d0
	sub.l	r3d_tick,d0
	cmpi.l	#R3D_TICK,d0
	bcc.s	.go
	tst.w	r3d_skycnt
	beq.s	.spr
	move.w	(a7),sr				; time left: one more sky column
	bsr	sky_col
	bra.s	.wt
.spr:	move.w	r3d_views,d0
	cmp.w	spr_idle,d0
	beq.s	.stop
	move.w	(a7),sr				; or a piece of a sprite
	bsr	spr_step
	bra.s	.wt
.stop:
	.if	ZT_DIAG				; diagnostic build: time spent waiting
	bsr	diag_ts
	move.l	d0,diag_t0
	.endif
	stop	#$2000				; until the next interrupt
	.if	ZT_DIAG
	bsr	diag_ts
	sub.l	diag_t0,d0
	bpl.s	.dpos
	moveq	#0,d0				; (VBlank count wrapped: sample lost)
.dpos:	add.l	d0,diag_idle
	.endif
	bra.s	.wt
.go:	move.l	jag_vbl,r3d_tick
	move.w	(a7)+,sr
	move.l	(a7)+,d0
	rts

; the fade in of a level ($1C76) waits for the next VBlank, some 30 times: time to build the sky. Uses d0.
r3d_fade:
	bsr	sky_ask
	move.w	A6B-$8000,d0
.wt:	tst.w	r3d_skycnt
	beq.s	.nx
	bsr	sky_col
.nx:	cmp.w	A6B-$8000,d0
	beq.s	.wt
	rts

; in the game loop's waits for a VBlank ("until the count is no longer d0"): no wait in the 3D view,
; whose frames read the scroll values once per VBlank anyway (r3d_kick). Saves almost one VBlank per
; iteration. The game's own transfers have their own flag (-$7FFE), tested where it matters.
r3d_nowait:
	tst.w	r3d_alive
	beq.s	.ret
	not.w	d0
.ret:	rts

; game loop, $146A: "2 transfers of the view buffer to do" (-$7FFE). In the 3D view they copy nothing
; (vdp.s vdp_dma_68k) once its area is blank: not asked for, so neither done by the VBlank nor waited
; for, unless a flash is fading ($1072: done with them).
r3d_vdma:
	move.w	#2,A6B-$7FFE
	tst.w	r3d_alive
	beq.s	.ret
	cmpi.w	#3,r3d_vblk
	bne.s	.ret
	tst.w	A6B-$6F8E
	bne.s	.ret
	clr.w	A6B-$7FFE
.ret:	rts

;---------------------------------------------------------------------------- GPU frame
; VBlank (frame_start), 3D program loaded and idle: draw the current view.

r3d_kick:
	movem.l	d0-d7/a0-a3,-(a7)
	move.w	r3d_cur,d0
	bmi	.done
	mulu	#SLOT_SIZE,d0
	lea	r3d_slots,a0
	adda.l	d0,a0				; current view
	movea.l	a0,a1
	move.w	r3d_prev,d0
	bmi.s	.noprev
	mulu	#SLOT_SIZE,d0
	lea	r3d_slots,a1
	adda.l	d0,a1				; previous view
.noprev:
	move.l	a0,r3d_va
	move.l	a1,r3d_vb
	; interpolation factor f (0..256) = time since the current view / view period
	move.l	jag_vbl,d7
	sub.l	r3d_tcur,d7
	lsl.l	#8,d7
	divu	r3d_period,d7
	cmpi.w	#256,d7
	bls.s	.f1
	move.w	#256,d7
.f1:	bsr	r3d_doort
	; camera = prev + (cur - prev) * f
	lea	r3d_par+(Q3_CAMX*4),a2
	moveq	#2-1,d6				; x, y (words at +2, +4 of the slots)
	moveq	#2,d5
.lx:	move.w	(a1,d5.w),d0
	ext.l	d0
	move.w	(a0,d5.w),d1
	ext.l	d1
	sub.l	d0,d1
	muls	d7,d1
	asr.l	#8,d1
	add.l	d1,d0
	move.l	d0,(a2)+
	addq.w	#2,d5
	dbf	d6,.lx
	moveq	#8,d5				; cos, sin (+8, +10)
	moveq	#2-1,d6
.lc:	move.w	(a1,d5.w),d0
	ext.l	d0
	move.w	(a0,d5.w),d1
	ext.l	d1
	sub.l	d0,d1
	muls	d7,d1
	asr.l	#8,d1
	add.l	d1,d0
	move.l	d0,(a2)+
	addq.w	#2,d5
	dbf	d6,.lc
	; height of the eye, in 1/16; another floor (stairs: jumps by 128): no way from one to the other
	move.w	14(a1),d0
	move.w	14(a0),d1
	sub.w	d0,d1
	move.w	d1,d2
	addi.w	#32,d2
	cmpi.w	#64,d2
	sls	d3
	bls.s	.hi
	add.w	d1,d0
	moveq	#0,d1
.hi:	muls	d7,d1
	asr.l	#4,d1
	ext.l	d0
	lsl.l	#4,d0
	add.l	d1,d0
	move.l	d0,r3d_par+(Q3_CAMH*4)
	move.w	14(a0),d1
	lsl.w	#4,d1
	sub.w	d1,d0
	move.w	d0,r3d_sdh			; what the sprites (drawn for this view) lack
	move.b	d3,r3d_same
	; angle (wrap at 512) for the sky
	move.w	6(a1),d0
	move.w	6(a0),d1
	sub.w	d0,d1
	lsl.w	#7,d1
	asr.w	#7,d1				; -256..255
	muls	d7,d1
	asr.l	#8,d1
	add.w	d1,d0
	andi.l	#511,d0
	lsl.l	#1,d0				; sky column (1024 per turn) at the left edge:
	addi.l	#16,d0				; 2 * angle + 16, as the game's plane A scroll
	andi.w	#SKY_W-1,d0
	move.w	d0,r3d_skyxy
	; sky row at the top of the view: original view top (40) + plane A vertical scroll, as on
	; the Mega Drive (the map cuts the planet at the top of that window). At 0.8 row per view
	; row the sky is a little higher above the horizon than there, but keeps its proportions.
	; (40 for a view of 200 rows: less for the rows above it)
	move.w	vsram,d0
	addi.w	#40-(HUD_Y*4/5),d0
	andi.w	#SKY_H-1,d0
	cmpi.w	#SKY_H-16,d0			; just above the panorama (lowest floors): its first row
	bcs.s	.skt
	moveq	#0,d0
.skt:	move.w	r3d_skyrows,d1			; its height: the rows where the background is sky, or
	move.w	r3d_views,d2			; all with a wall with holes in one of the two views
	sub.w	r3d_zview,d2
	cmpi.w	#2,d2
	bcc.s	.skh
	move.w	#FB3D_H,d1
.skh:	lsl.w	#2,d1				; view rows -> panorama rows (0.8, rounded up)
	addq.w	#4,d1
	ext.l	d1
	divu	#5,d1
	lsl.w	#8,d1
	or.w	d1,d0				; rows << 8 | first row
	move.w	d0,r3d_skyxy+2
	; face lists
	lea	16(a0),a2
	move.l	a2,r3d_par+(Q3_FACES*4)
	moveq	#0,d0
	move.w	(a0),d0
	move.l	d0,r3d_par+(Q3_NF*4)
	lea	16(a1),a2
	move.l	a2,r3d_par+(Q3_FACES2*4)
	moveq	#0,d0
	cmpa.l	a0,a1
	beq.s	.n2
	tst.b	r3d_same
	beq.s	.n2
	move.w	(a1),d0
.n2:	move.l	d0,r3d_par+(Q3_NF2*4)
	; palettes and background: built again only if the game changed them
	tst.b	r3d_palchg
	bne.s	.pb
	lea	A6B-$1DDA,a0
	lea	r3d_bgkey,a1
	moveq	#(80/4)-1,d1
.bk:	cmpm.l	(a0)+,(a1)+
	dbne	d1,.bk
	beq.s	.pbok
.pb:	bsr	r3d_palbg
	bra.s	.draw
.pbok:	; the camera has reached the current view and a frame shows it already: not the same picture again
	; (the GPU and the blitter would only slow the game down)
	cmpi.w	#256,d7
	bne.s	.draw
	tst.b	r3d_dmove
	bne.s	.draw
	move.w	r3d_views,d0
	move.l	r3d_skyxy,d1
	cmp.w	r3d_full,d0
	bne.s	.new
	cmp.l	r3d_fullsky,d1
	beq	.done
.new:	move.w	d0,r3d_full
	move.l	d1,r3d_fullsky
.draw:	lea	r3d_par,a0
	move.l	#TEX_BASE,Q3_TEX*4(a0)
	move.l	#r3d_cols,Q3_COLS*4(a0)
	; sprites of the current view, far to near (insertion sort into r3d_gspr)
	move.w	r3d_cur,d0
	mulu	#SLOT_SIZE,d0
	lea	r3d_slots,a1
	adda.l	d0,a1
	moveq	#0,d2
	move.w	12(a1),d2			; sprite count
	move.l	d2,Q3_NSPR*4(a0)
	lea	SLOT_SPRS(a1),a1
	lea	r3d_gspr,a2
	moveq	#0,d3				; sorted so far
	move.w	r3d_sdh,d6
	bra.s	.snext
.sins:	; insert the sprite at a1 (z = 8(a1)): shift the nearer ones (bigger z) up
	move.w	d3,d4
	lsl.w	#4,d4
	lea	(a2,d4.w),a3			; end of the sorted part
.sh:	cmpa.l	a2,a3
	beq.s	.put
	move.w	8-16(a3),d5
	cmp.w	8(a1),d5
	ble.s	.put				; that one is farther: stop
	move.l	-16(a3),(a3)
	move.l	-12(a3),4(a3)
	move.l	-8(a3),8(a3)
	move.l	-4(a3),12(a3)
	lea	-16(a3),a3
	bra.s	.sh
.put:	move.l	(a1)+,d4			; x, y
	move.w	8-4(a1),d5
	muls	d6,d5				; z * height / 64 rows, x 1.25 (both are * 16)
	move.l	d5,d1
	lsl.l	#2,d5
	add.l	d1,d5
	swap	d5
	add.w	d5,d4
	move.l	d4,(a3)+
	move.l	(a1)+,(a3)+
	move.l	(a1)+,(a3)+
	move.l	(a1)+,(a3)+
	addq.w	#1,d3
.snext:	cmp.w	d2,d3
	bcs.s	.sins
	bsr	r3d_post
.done:	movem.l	(a7)+,d0-d7/a0-a3
	rts

; Palette line 0 -> 16 colours + 16 shaded colours, and the background: the original 80-row column
; pattern (-$1DDA) -> runs of rows (gpu3d.s Q_BG). Into the set the last frame sent does not use
; (the GPU reads them when it starts a frame, and only one frame can be waiting). Colours: RGB16
; twice, 0 = transparent (black is 1). Uses d0-d7/a0-a3.
r3d_palbg:
	clr.w	r3d_skyrows
	lea	r3d_pbs,a1
	eori.w	#1,r3d_pb
	beq.s	.p0
	lea	R3D_PB(a1),a1
.p0:	movea.l	r3d_par+(Q3_PAL*4),a0		; (the set used so far)
	move.l	a1,r3d_par+(Q3_PAL*4)
	lea	128(a1),a3
	move.l	a3,r3d_par+(Q3_BG*4)
	tst.b	r3d_palchg
	sf	r3d_palchg			; (flags kept)
	bne.s	.newp
	moveq	#32-1,d1			; the same colours
.cpp:	move.l	(a0)+,(a1)+
	dbf	d1,.cpp
	lea	-128(a1),a2
	bra.s	.bgr
.newp:	lea	cram,a0
	lea	md2rgb,a2
	moveq	#16-1,d1
.pal:	move.w	(a0)+,d0
	bsr	md_rgb16
	bsr	.twice
	move.l	d0,(a1)
	lsr.w	#1,d0
	andi.w	#$7BDF,d0			; half brightness (R5 B5 G6)
	bsr	.twice
	move.l	d0,16*4(a1)
	addq.l	#4,a1
	dbf	d1,.pal
	clr.l	(a1)				; index 0: transparent
	lea	-16*4(a1),a2
	clr.l	(a2)
.bgr:	; Same scale as the columns (x 1.25 for a 2-pixel-wide original column): original row =
	; (y - 62) * 0.8, so the 80 rows fill view rows 62-161 and the rows above / below repeat its
	; first / last row
	lea	A6B-$1DDA,a0
	lea	r3d_bgkey,a1
	moveq	#(80/4)-1,d1
.key:	move.l	(a0)+,(a1)+
	dbf	d1,.key
	; (a source row fills one view row, two every fourth row, 62 more for the first and the last)
	lea	r3d_bgkey,a0
	moveq	#0,d1				; view row
	moveq	#0,d3				; colour
	moveq	#0,d5				; source row, its byte (d3 = the colour of byte 0)
	moveq	#0,d6				; rows and colour of the run
	moveq	#0,d7
	moveq	#0,d4				; byte d3 was made from
.bg:	move.b	(a0)+,d0
	cmp.b	d4,d0
	bne.s	.conv
.col:	moveq	#1,d2				; view rows
	move.w	d5,d0
	beq.s	.edge
	cmpi.w	#79,d0
	beq.s	.edge
	andi.w	#3,d0
	bne.s	.n
.two:	moveq	#2,d2
.n:	add.w	d2,d1
	tst.l	d3
	bne.s	.nsky
	move.w	d1,r3d_skyrows			; the last row of sky so far
.nsky:	cmp.l	d7,d3
	bne.s	.new
	add.w	d2,d6
	cmpi.w	#100,d6				; (the blitter's pixel count: 16 bits)
	ble.s	.next
	sub.w	d2,d6
.new:	tst.w	d6
	beq.s	.first
	move.l	d7,(a3)+
	move.l	d6,(a3)+
.first:	move.l	d3,d7
	move.w	d2,d6
.next:	addq.w	#1,d5
	cmpi.w	#80,d5
	blt.s	.bg
	move.l	d7,(a3)+
	move.l	d6,(a3)+
	clr.l	(a3)+				; end
	clr.l	(a3)
	rts
.edge:	moveq	#FB3D_Y+2,d2			; first row: 62 + 2, last one: 62 + 1
	tst.w	d5
	beq.s	.n
	moveq	#FB3D_Y+1,d2
	bra.s	.n
.conv:	move.b	d0,d4				; the two pixels of an original column (left: high
	move.w	d4,-(a7)			; nibble): the Mega Drive dithers its gradients with
	andi.w	#$F0,d0				; them (23 / 32 on alternate rows), blended here
	lsr.w	#2,d0
	andi.w	#15,d4
	lsl.w	#2,d4
	move.l	(a2,d0.w),d3			; (left pixel 0: transparent, the sky)
	tst.w	d0
	beq.s	.st
	tst.w	d4
	beq.s	.st				; right pixel 0 (sky): the left colour alone
	cmp.w	d0,d4
	beq.s	.st
	move.l	(a2,d4.w),d0
	lsr.w	#1,d3
	lsr.w	#1,d0
	andi.w	#$7BDF,d3			; half of each (R5 B5 G6)
	andi.w	#$7BDF,d0
	add.w	d3,d0
	bsr	.twice
	move.l	d0,d3
.st:	move.w	(a7)+,d4
	bra	.col
.twice:	tst.w	d0				; d0.w (0 -> 1) in both halves
	bne.s	.nz
	moveq	#1,d0
.nz:	move.w	d0,d2
	swap	d0
	move.w	d2,d0
	rts
R3D_PB		equ	128+(8*202)		; palettes, runs (200 at most) and their end

;---------------------------------------------------------------------------- frame posting
; Scratch set built by r3d_kick: r3d_par (parameter block), r3d_gspr. The GPU reads some of it while it draws, and two frames can be in flight
; (the one drawn, the one queued): r3d_post copies the set into the block the frame in flight does
; not use (they alternate) and sends that one.
R3D_BLKSPR	equ	128			; block: par (32 longs), sprites (R3D_MAXS x 16 bytes)
R3D_BLKDOOR	equ	R3D_BLKSPR+(16*R3D_MAXS)	; faces of the doors: two each
R3D_BLK		equ	R3D_BLKDOOR+(2*R3D_FREC*R3D_MAXD)

; r3d_now = 1: GPU idle, start the frame; 0: queue it (G_QARG). Its frame buffer: not shown and,
; when queued, not the one being drawn. Saves everything.
r3d_post:
	movem.l	d0-d2/a0-a2,-(a7)
	lea	r3d_fbs,a0
	moveq	#3-1,d1
.fbl:	move.l	(a0)+,d0
	cmp.l	fb_shown,d0
	beq.s	.fbn
	tst.w	r3d_now
	bne.s	.fbok
	cmp.l	fb_drawing,d0
	bne.s	.fbok
.fbn:	dbf	d1,.fbl				; (never falls through: 3 buffers, 2 excluded at most)
.fbok:	move.l	d0,r3d_par+(Q3_FB*4)
	suba.l	#r3d_fbs+4,a0
	lea	r3d_fbsky,a1			; the sky that goes with this frame (r3d_sky_op)
	move.l	r3d_skyxy,(a1,a0.l)
	; the block not used by the frame in flight
	move.w	r3d_blk,d1
	eori.w	#1,d1
	move.w	d1,r3d_blk
	mulu	#R3D_BLK,d1
	lea	r3d_blocks,a1
	adda.l	d1,a1
	lea	r3d_par,a0			; par
	movea.l	a1,a2
	moveq	#(R3D_BLKSPR/4)-1,d1
.cp:	move.l	(a0)+,(a2)+
	dbf	d1,.cp
	lea	r3d_gspr,a0			; sprites
	move.l	Q3_NSPR*4(a1),d1
	lsl.w	#2,d1				; longs
	bra.s	.cpe
.cpp:	move.l	(a0)+,(a2)+
.cpe:	dbf	d1,.cpp
	lea	R3D_BLKSPR(a1),a0		; the block's own sprites
	move.l	a0,Q3_SPR*4(a1)
	bsr	r3d_doorf
	move.l	a1,r3d_lastblk
	tst.w	r3d_now
	beq.s	.queue
	move.l	d0,fb_drawing			; start now
	move.w	r3d_cur,r3d_gu0			; view slots it reads
	move.w	r3d_prev,r3d_gu1
	move.l	a1,G_ARG
	moveq	#3,d1
	move.l	d1,G_CMD
	bra.s	.sent
.queue:	move.l	d0,fb_queued			; the GPU starts it after the current one
	move.w	r3d_cur,r3d_gq0
	move.w	r3d_prev,r3d_gq1
	move.w	#1,r3d_qd
	move.l	a1,G_QARG
.sent:	move.w	#1,gpu_busy
	movem.l	(a7)+,d0-d2/a0-a2
	rts

	.long
r3d_fbs:	dc.l	FB3D_0,FB3D_1,FB3D_2

; faces of the doors for the frame of block a1: those of the current view, then those only the previous
; view has. Each half shows its own half of
; the texture (flags 2: u 0-1024, 4: 1024-2048).
r3d_doorf:
	movem.l	d0-d7/a0-a6,-(a7)
	lea	R3D_BLKDOOR(a1),a2
	move.l	a2,Q3_DOORS*4(a1)
	moveq	#R3D_MAXD,d7			; room left
	sf	r3d_dmove
	movea.l	#SLOT_DOORS,a0
	movea.l	a0,a3
	adda.l	r3d_va,a0
	adda.l	r3d_vb,a3
	tst.b	r3d_same			; (another floor: r3d_kick does not use the previous view)
	bne.s	.cur
	movea.l	a0,a3
.cur:	movea.l	a0,a4
	movea.l	a3,a5
	bsr.s	.list
	cmpa.l	a0,a3
	beq.s	.end
	movea.l	a3,a4
	movea.l	a0,a5
	bsr.s	.list
.end:	moveq	#R3D_MAXD,d0
	sub.w	d7,d0
	add.w	d0,d0
	move.l	d0,Q3_ND*4(a1)
	movem.l	(a7)+,d0-d7/a0-a6
	rts

.list:	move.w	(a4),d6				; doors of a4; a5 = the other view
	lea	DV_REC(a4),a6
	bra	.next
.door:	bsr	r3d_dopen
	bne.s	.put
	cmpa.l	a3,a4				; in the two views: done with the current one
	bne.s	.put
	cmpa.l	a0,a3
	bne	.skip
.put:	cmpi.w	#$80,d2				; open: both halves are inside the walls
	bcc.s	.skip
	subq.w	#1,d7
	bmi.s	.full
	; the coordinate that varies: half 1 = d3, d3 + d4, half 2 = d3 + d4 + d5, + d4 (the game's order of
	; the corners: the texture is the right way round from both sides). d0 = the other one
	movem.w	(a6),d0/d3
	move.w	Q3_CAMX*4+2(a1),d1
	tst.w	4(a6)
	beq.s	.ax
	exg	d0,d3
	move.w	Q3_CAMY*4+2(a1),d1
.ax:	addi.w	#$80,d0
	cmp.w	d0,d1
	scs	d1				; seen from the lower side
	move.w	#$80,d4
	move.w	d2,d5
	add.w	d5,d5
	tst.w	4(a6)
	beq.s	.xs
	not.b	d1
.xs:	tst.b	d1
	beq.s	.back
	sub.w	d2,d3
	bra.s	.h1
.back:	addi.w	#$100,d3
	add.w	d2,d3
	neg.w	d4
	neg.w	d5
.h1:	moveq	#2,d2				; flags of the first half
.half:	moveq	#0,d1
	bsr.s	.point
	add.w	d4,d3
	bsr.s	.point
	add.w	d5,d3
	move.w	d2,d1				; slope 0, flags
	move.l	d1,(a2)+
	clr.l	(a2)+
	move.l	DV_TEX(a4),(a2)+
	move.l	DV_TEX+4(a4),(a2)+
	move.l	DV_TEX+8(a4),(a2)+
	move.l	DV_TEX+12(a4),(a2)+
	addq.w	#2,d2
	cmpi.w	#4,d2
	beq.s	.half
.skip:	addq.l	#8,a6
.next:	dbf	d6,.door
	rts
.full:	moveq	#0,d7
	rts
.point:	tst.w	4(a6)
	bne.s	.py
	move.w	d0,(a2)+
	move.w	d3,(a2)+
	rts
.py:	move.w	d3,(a2)+
	move.w	d0,(a2)+
	rts

; r3d_dt = VBlanks since the current view, 64 at most. Uses d0.
r3d_doort:
	move.l	jag_vbl,d0
	sub.l	r3d_tcur,d0
	cmpi.l	#64,d0
	bls.s	.ok
	moveq	#64,d0
.ok:	move.w	d0,r3d_dt
	rts

; opening of door a6 (of a view) at the time r3d_dt -> d2: from the one it has among the doors a5 of the
; other view to its own, at a constant speed (the game's steps last 4 to 8 VBlanks: following them, the door
; slid by jerks). Z clear if a5 does not have it: its own. Uses d0, d1.
DOOR_V		equ	5			; per VBlank: $80 in 26 (the game: 4 steps of 5 VBlanks at best)
r3d_dopen:
	move.l	a5,-(a7)
	move.w	6(a6),d2
	move.l	(a6),d1
	move.w	(a5),d0
	lea	DV_REC(a5),a5
	bra.s	.dn
.df:	cmp.l	(a5),d1
	beq.s	.both
	addq.l	#8,a5
.dn:	dbf	d0,.df
	bra.s	.ret
.both:	move.w	r3d_dt,d1
	mulu	#DOOR_V,d1
	move.w	6(a5),d0
	sub.w	d0,d2				; way to go
	bpl.s	.open
	neg.w	d1
	cmp.w	d1,d2
	bge.s	.there
	bra.s	.part
.open:	cmp.w	d1,d2
	ble.s	.there
.part:	move.w	d1,d2
	st	r3d_dmove
.there:	add.w	d0,d2
	moveq	#0,d0
.ret:	movea.l	(a7)+,a5
	tst.w	d0
	rts

; VBlank, 3D program loaded (frame_start): a frame now if the GPU is idle (first one the GPU
; missed, if any), else queued if none is
r3d_frame3d:
	move.l	G_CMD,d0
	bne.s	.busy
	tst.w	r3d_qd
	beq.s	.now
	move.l	G_QARG,d1
	beq.s	.ret				; done already, since frame_flip3d looked: it notes that at the
						; next VBlank (a frame started with block 0 wrote anywhere)
	; queued too late (the GPU had checked): start it now
	moveq	#0,d0
	move.l	d0,G_QARG
	move.l	d1,G_ARG
	clr.w	r3d_qd
	move.l	fb_queued,fb_drawing
	move.w	r3d_gq0,r3d_gu0
	move.w	r3d_gq1,r3d_gu1
	move.w	#-1,r3d_gq0
	move.w	#-1,r3d_gq1
	moveq	#3,d0
	move.l	d0,G_CMD
	move.w	#1,gpu_busy
	rts
.now:	move.w	#1,r3d_now
	bra	r3d_kick
.busy:	tst.w	r3d_qd
	bne.s	.ret
	clr.w	r3d_now
	bra	r3d_kick
.ret:	rts

; VBlank, leaving 3D mode with the GPU busy: no new frame; a queued frame the GPU missed is dropped
r3d_drain:
	move.l	G_CMD,d0
	bne.s	.ret
	tst.w	r3d_qd
	beq.s	.ret
	moveq	#0,d0
	move.l	d0,G_QARG
	clr.w	r3d_qd
	move.w	#-1,r3d_gq0
	move.w	#-1,r3d_gq1
	clr.w	gpu_busy
.ret:	rts

; d0.w = MD colour (0000 BBB0 GGG0 RRR0) -> d0.l = RGB16. Uses d2-d3, a2 = md2rgb.
md_rgb16:
	move.w	d0,d2
	lsr.w	#1,d2
	andi.w	#7,d2
	move.w	d0,d3
	lsr.w	#2,d3
	andi.w	#$38,d3
	or.w	d3,d2
	move.w	d0,d3
	lsr.w	#3,d3
	andi.w	#$1C0,d3
	or.w	d3,d2
	add.w	d2,d2
	moveq	#0,d0
	move.w	(a2,d2.w),d0
	rts

;---------------------------------------------------------------------------- sky
; The original sky (docking bay: stars, planet) is a 128 x 16 cell panorama (name table words,
; rows of $100 bytes, pointer -$58E2) that the game streams into plane A as the view turns, with
; hscroll = (-2 * angle & $3FF) + 16: its 1024 pixels make one turn. Rebuilt here from that map
; and the tiles in VRAM: 4 bits per pixel (index in line r3d_skyline), SKY_BPR bytes per row: the
; 1024 columns and the first 272 again (a view starting near the end reads on without wrapping).
; Rows from SKY_H - 1 on: index 0, the backdrop colour (the Mega Drive's 80-row window never
; reaches them). Once per level (r3d_end asks), one cell column at a time (sky_col) in the free
; time of r3d_pace, starting with the columns in front of the player.

; start a rebuild if one is asked
sky_ask:
	tst.w	r3d_skyreq
	beq.s	sky_ret
	clr.w	r3d_skyreq
	addq.w	#1,r3d_nsky			; statistics
sky_start:
	movem.l	d0-d1/a1,-(a7)
	clr.w	r3d_skycnt
	move.l	A6B-$58E2,d0
	move.l	d0,r3d_skymap
	bne.s	.map
	bsr	sky_clear			; no sky map: the backdrop colour
	bra.s	.done
.map:	bsr	md_to_jag
	move.l	a1,r3d_skysrc
	move.w	#-1,r3d_skyline
	move.w	A6B-$71FC,d0			; angle: 2 * angle + 16 = panorama column at the left edge
	add.w	d0,d0
	addi.w	#16,d0
	lsr.w	#3,d0
	andi.w	#(SKY_W/8)-1,d0
	move.w	d0,r3d_skycx
	move.w	#SKY_W/8,r3d_skycnt
.done:	movem.l	(a7)+,d0-d1/a1
sky_ret:
	rts

SKY_DUP		equ	SKY_W/2			; where a row's first columns are repeated
; build cell column r3d_skycx. Saves everything.
sky_col:
	movem.l	d0-d7/a0-a3,-(a7)
	moveq	#0,d7
	move.w	r3d_skycx,d7			; cell column
	movea.l	r3d_skysrc,a0			; map
	adda.w	d7,a0
	adda.w	d7,a0
	lea	SKY_BASE,a3
	move.w	d7,d0
	lsl.w	#2,d0
	adda.w	d0,a3				; destination
	move.l	#$0F0F0F0F,d3
	moveq	#(SKY_H/8)-1,d6			; cell rows
.cy:	move.w	(a0),d5				; cell (hflip bit 11, vflip bit 12, line bits 13-14)
	lea	$100(a0),a0
	move.w	d5,d0
	andi.l	#$7FF,d0
	beq.s	.ln
	tst.w	r3d_skyline			; palette line: the first cell with a tile
	bpl.s	.ln
	move.w	d5,d1
	rol.w	#3,d1
	andi.w	#3,d1
	move.w	d1,r3d_skyline
.ln:	lsl.l	#5,d0
	lea	VRAM,a2
	adda.l	d0,a2				; tile
	moveq	#0,d2
	btst	#12,d5
	beq.s	.nv
	lea	28(a2),a2			; from its last row up
	moveq	#-8,d2
.nv:	moveq	#8-1,d4
.ty:	move.l	(a2)+,d1			; 8 pixels, high nibble first (left)
	adda.w	d2,a2
	btst	#11,d5
	beq.s	.nf
	ror.w	#8,d1				; flipped: the 8 nibbles the other way round
	swap	d1
	ror.w	#8,d1
	move.l	d1,d0
	lsr.l	#4,d0
	and.l	d3,d0
	and.l	d3,d1
	lsl.l	#4,d1
	or.l	d0,d1
.nf:	move.l	d1,(a3)
	cmpi.w	#(SKY_BPR/4)-(SKY_W/8),d7
	bcc.s	.once
	move.l	d1,SKY_DUP(a3)
.once:	lea	SKY_BPR(a3),a3
	dbf	d4,.ty
	dbf	d6,.cy
	clr.l	-SKY_BPR(a3)			; last row: the backdrop
	cmpi.w	#(SKY_BPR/4)-(SKY_W/8),d7
	bcc.s	.end
	clr.l	SKY_DUP-SKY_BPR(a3)
.end:
	addq.w	#1,d7
	andi.w	#(SKY_W/8)-1,d7
	move.w	d7,r3d_skycx
	subq.w	#1,r3d_skycnt
	bne.s	.done
	tst.w	r3d_skyline			; finished
	bpl.s	.done
	clr.w	r3d_skyline
.done:	movem.l	(a7)+,d0-d7/a0-a3
	rts

; sky := index 0 (the backdrop colour). Uses d0-d1, a0.
sky_clear:
	lea	SKY_BASE,a0
	move.w	#(SKY_BPR*SKY_ROWS/16)-1,d1
	moveq	#0,d0
.cl:	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	dbf	d1,.cl
	clr.w	r3d_skyline
	rts

; 3D mode, object list to rebuild (main.s op_refresh): the sky of the frame shown, then two black
; strips over what it shows past the sides of the view. d2 = view XPOS, d3 = view YPOS. Written
; into the copy (OP_SHAD). Returns d0 = first object (main.s op_first). Uses d0-d7/a0-a2.
r3d_sky_op:
	move.w	bg_next,CLUT+(255*2)		; the colour around the view
	lea	OP_MSKR+OP_SHAD,a0
	move.l	#OP_FRM,d1
	move.w	#FB3D_W,d5
	bsr	.strip
	lea	OP_MSKL+OP_SHAD,a0
	move.l	#OP_MSKR,d1
	move.w	#-24,d5
	bsr	.strip
	; backdrop colour: index 0 of the sky's line (transparent on the Mega Drive)
	moveq	#0,d0
	move.b	vdp_regs+7,d0
	andi.w	#63,d0
	add.w	d0,d0
	lea	cram,a2
	move.w	(a2,d0.w),d0
	move.l	d2,-(a7)
	move.l	d3,-(a7)
	lea	md2rgb,a2
	bsr	md_rgb16			; (uses d2-d3)
	move.l	(a7)+,d3
	move.l	(a7)+,d2
	move.w	r3d_skyline,d7
	bpl.s	.ln
	moveq	#0,d7				; (being built)
.ln:	andi.l	#3,d7
	move.w	d7,d1
	lsl.w	#5,d1
	lea	CLUT,a0
	move.w	d0,(a0,d1.w)
	moveq	#9,d1
	lsl.l	d1,d7				; INDEX = line * 8 (phrase 1, bits 38-44)
	lea	r3d_fbs,a0			; its position when the frame shown was drawn
	lea	r3d_fbsky,a1
	move.l	fb_shown,d0
.f:	move.l	(a1)+,d1
	cmp.l	(a0)+,d0
	bne.s	.f				; (fb_shown is one of the three)
	move.w	d1,d5				; row
	andi.w	#$FF,d5
	move.w	d1,d6
	lsr.w	#8,d6				; rows
	beq	.none
	swap	d1				; column
	move.w	d5,d0
	mulu	#SKY_BPR,d0
	addi.l	#SKY_BASE,d0
	move.w	d1,d4
	lsr.w	#4,d4				; phrase (16 pixels)
	lsl.w	#3,d4
	ext.l	d4
	add.l	d4,d0
	andi.w	#15,d1				; the rest: moved left, x 1.25
	move.w	d1,d4
	lsl.w	#2,d1
	add.w	d4,d1
	lsr.w	#2,d1
	sub.w	d1,d2
	ext.l	d2
	moveq	#0,d4
	move.w	d6,d4
	sub.w	#SKY_ROWS,d5
	neg.w	d5
	cmp.w	d5,d4
	ble.s	.h
	move.w	d5,d4
.h:	moveq	#17,d5				; 272 pixels
	move.l	#O_DEPTH4,a2
	moveq	#40,d6				; 1.25
	move.l	#OP_MSKL,d1
	lea	OP_SKY+OP_SHAD,a0
	bsr	op_bmp
	move.l	12(a0),d0			; DWIDTH: the panorama's rows
	andi.l	#$F003FFFF,d0
	ori.l	#(SKY_BPR/8)<<18,d0
	move.l	d0,12(a0)
	move.l	#OP_SKY,d0			; the first object
	rts
.none:	move.l	#OP_FRM,d0			; no sky to see: the frame alone
	rts
; a strip 24 pixels wide at view column d5, object a0 linked to d1: the same phrase everywhere
.strip:	movem.l	d2-d3,-(a7)
	add.w	d5,d2
	ext.l	d2
	move.l	#op_ones,d0
	move.w	#FB3D_H,d4
	moveq	#3,d5
	moveq	#0,d6
	moveq	#0,d7
	move.l	#O_DEPTH8,a2
	bsr	op_bmp
	andi.l	#$F0007FFF,12(a0)		; DWIDTH = PITCH = 0
	movem.l	(a7)+,d2-d3
	rts

;---------------------------------------------------------------------------- texture cache
; The wall strips, smoothed x2 (64 x 64 texels, 4 KB), stay in the cartridge (CART_TEX); the faces
; use at most a few dozen per level, loaded into TEX_NSLOT slots of DRAM (TEX_BASE) when a face
; first needs them. Face records carry slot numbers for the GPU.
tex_init:
	lea	tex_owner,a0
	moveq	#TEX_NSLOT-1,d0
.o:	move.w	#-1,(a0)+
	dbf	d0,.o
	lea	tex_map,a0
	moveq	#256/4-1,d0
.m:	clr.l	(a0)+
	dbf	d0,.m
	lea	tex_zero,a0
	moveq	#TEX_NSLOT/4-1,d0
.z:	clr.l	(a0)+
	dbf	d0,.z
	clr.w	tex_nz
	rts

; d0.w = strip (low 8 bits) -> d0.w = its slot, loaded if needed: into a free slot, else the
; one used longest ago (a view at least 8 views old is in no frame in flight: R3D_NSLOT views).
; Saves everything else.
tex_get:
	movem.l	d1-d7/a0-a6,-(a7)
	andi.w	#$FF,d0
	lea	tex_map,a1
	moveq	#0,d1
	move.b	(a1,d0.w),d1
	beq.s	.load
	subq.w	#1,d1
.use:	lea	tex_stamp,a2
	add.w	d1,d1
	move.w	r3d_views,(a2,d1.w)
	lsr.w	#1,d1
	move.w	d1,d0
	movem.l	(a7)+,d1-d7/a0-a6
	rts
.load:	lea	tex_owner,a2
	lea	tex_stamp,a3
	moveq	#0,d1				; slot * 2
	moveq	#0,d2				; oldest so far (slot 0 if all are used by this view)
	moveq	#0,d3				; its age
	move.w	r3d_views,d4
.sl:	move.w	(a2,d1.w),d5
	bmi.s	.got				; free
	move.w	d4,d6
	sub.w	(a3,d1.w),d6			; age (views, unsigned)
	cmp.w	d3,d6
	bls.s	.sn
	move.w	d6,d3
	move.w	d1,d2
.sn:	addq.w	#2,d1
	cmpi.w	#TEX_NSLOT*2,d1
	blt.s	.sl
	move.w	d2,d1				; the oldest one: forget its strip
	move.w	(a2,d1.w),d5
	clr.b	(a1,d5.w)
.got:	move.w	d0,(a2,d1.w)			; owner
	lsr.w	#1,d1				; slot number
	move.b	d1,d5
	addq.b	#1,d5
	move.b	d5,(a1,d0.w)
	addq.w	#1,tex_nload
	moveq	#0,d5				; strip -> cartridge, slot -> DRAM
	move.w	d0,d5
	lsl.l	#3,d5
	movea.l	d5,a0
	adda.l	#CART_TEXF,a0
	moveq	#0,d6
	move.w	d1,d6
	move.l	(a0)+,d7			; has it holes (texels 0)?
	or.l	(a0)+,d7
	sne	d7
	lea	tex_zero,a4
	move.b	(a4,d6.w),d0
	ext.w	d0
	add.w	d0,tex_nz			; (the strip that was there: -1 if it had)
	move.b	d7,(a4,d6.w)
	ext.w	d7
	sub.w	d7,tex_nz
	lsl.l	#3,d6
	lsl.l	#3,d5
	lsl.l	#6,d5				; strip * 4096
	movea.l	d5,a0
	adda.l	#CART_TEX,a0
	lsl.l	#3,d6
	lsl.l	#6,d6
	movea.l	d6,a4
	adda.l	#TEX_BASE,a4
	move.w	#4096/32-1,d7
.cp:	movem.l	(a0)+,d0/d2-d6/a5-a6		; 8 longs
	movem.l	d0/d2-d6/a5-a6,(a4)
	lea	32(a4),a4
	dbf	d7,.cp
	bra	.use

;---------------------------------------------------------------------------- sprite cache
; Object sprites (enemies, items: 32 x 32, 16 byte columns of 32 rows, two pixels per byte, in
; the cartridge's MD ROM) are drawn from a copy smoothed x2 by Scale2x (32 byte columns of 64
; rows, same format), kept in SPR_NSLOT slots of 2 KB (SPR_CACHE; the one used longest ago is
; replaced). Smoothing takes 3-4 VBlanks: a new graphic is shown as it is first (raw copy, in a slot
; of its own) and smoothed piece by piece in the waiting time (spr_step), so that the game never stops
; for it, for instance when a door opens on an enemy.
; Owner of a slot (spr_src): graphics address, + 1 raw copy, 0 free, SPR_BUSY being made.
SPR_BUSY	equ	2
spr_init:
	lea	spr_src,a0
	moveq	#SPR_NSLOT-1,d0
.c:	clr.l	(a0)+
	dbf	d0,.c
	clr.w	spr_wcol
	rts

; a1 = graphics -> a1 = its copy, + 1 if it is the raw one (the GPU looks at it). Saves everything else.
spr_get:
	movem.l	d0-d6/a0/a2-a4,-(a7)
	move.l	a1,d0
	bsr.s	spr_find
	beq.s	.hit
	addq.l	#1,d0
	bsr.s	spr_find
	beq.s	.hit
	bsr.s	spr_new
	movem.l	d0/d2,-(a7)
	moveq	#512/32-1,d0
.cp:	movem.l	(a1)+,d1-d6/a2-a3
	movem.l	d1-d6/a2-a3,(a4)
	lea	32(a4),a4
	dbf	d0,.cp
	movem.l	(a7)+,d0/d2
.hit:	bsr.s	spr_slot
	andi.w	#1,d0
	lea	(a4,d0.w),a1
	movem.l	(a7)+,d0-d6/a0/a2-a4
	rts

; slot of owner d0 -> d2, Z clear if there is none. Uses a0.
spr_find:
	lea	spr_src,a0
	moveq	#SPR_NSLOT-1,d2
.f:	cmp.l	(a0)+,d0
	dbeq	d2,.f
	bne.s	.ret
	neg.w	d2
	addi.w	#SPR_NSLOT-1,d2
	cmp.w	d2,d2
.ret:	rts

; slot d2 is used now -> a4 = its address. Uses d5.
spr_slot:
	move.w	d2,d5
	add.w	d5,d5
	lea	spr_stamp,a4
	move.w	r3d_views,(a4,d5.w)
	moveq	#0,d5
	move.w	d2,d5
	lsl.l	#8,d5
	lsl.l	#3,d5
	movea.l	d5,a4
	adda.l	#SPR_CACHE,a4
	rts

; a slot for owner d0: a free one, else the one used longest ago -> d2, a4 (spr_slot). Uses d1, d3-d6, a0, a2.
spr_new:
	lea	spr_src,a0
	lea	spr_stamp,a2
	moveq	#0,d1				; slot
	moveq	#0,d2				; oldest so far
	moveq	#0,d3				; its age
	move.w	r3d_views,d4
.sl:	move.w	d1,d5
	lsl.w	#2,d5
	tst.l	(a0,d5.w)
	beq.s	.free
	lsr.w	#1,d5
	move.w	d4,d6
	sub.w	(a2,d5.w),d6			; age (views, unsigned)
	cmp.w	d3,d6
	bls.s	.sn
	move.w	d6,d3
	move.w	d1,d2
.sn:	addq.w	#1,d1
	cmpi.w	#SPR_NSLOT,d1
	blt.s	.sl
	bra.s	.got
.free:	move.w	d1,d2
.got:	move.w	d2,d5
	lsl.w	#2,d5
	move.l	d0,(a0,d5.w)
	bra.s	spr_slot

; one piece (less than a VBlank) of the smoothing of a graphic that the last view showed raw.
; (spr_idle: nothing more to do until there is another view)
spr_step:
	movem.l	d0-d7/a0-a4,-(a7)
	move.w	spr_wcol,d7
	bne.s	.cols
	lea	spr_src,a1
	lea	spr_stamp,a3
	move.w	r3d_views,d4
	subq.w	#1,d4
	moveq	#0,d1				; slot
.ss:	move.l	(a1)+,d0
	cmp.w	(a3)+,d4
	bne.s	.no
	bclr	#0,d0
	beq.s	.no
	bsr	spr_find			; (done since)
	bne.s	.raw
.no:	addq.w	#1,d1
	cmpi.w	#SPR_NSLOT,d1
	bne.s	.ss
	move.w	r3d_views,spr_idle
	bra.s	.ret
.raw:	move.l	d0,spr_wkey
	move.w	d1,d2
	bsr	spr_slot
	movea.l	a4,a1
	moveq	#SPR_BUSY,d0
	bsr	spr_new
	move.w	d2,spr_wslot
	bsr.s	spr_unpack
	move.w	#32,spr_wcol
	bra.s	.ret
.cols:	move.w	spr_wslot,d2
	bsr	spr_slot
	moveq	#32,d0
	sub.w	d7,d0				; column
	lea	spr_grid+35,a2
	move.w	d0,d1
	mulu	#34,d1
	adda.w	d1,a2
	lsl.w	#6,d0
	adda.w	d0,a4
	moveq	#8-1,d7
	bsr	spr_s2x
	subq.w	#8,spr_wcol
	bne.s	.ret
	lea	spr_src,a0			; done
	move.w	spr_wslot,d2
	lsl.w	#2,d2
	move.l	spr_wkey,(a0,d2.w)
	addq.w	#1,spr_nconv			; statistics
.ret:	movem.l	(a7)+,d0-d7/a0-a4
	rts

; Scale2x, in two parts: spr_unpack, then spr_s2x (d7 + 1 columns, a2 = in the grid, a4 = output).
; Pixel p, neighbours a (up), b (right), c (left), d (down):
; if a = d or b = c the 4 pixels are p; else top-left = a if c = a, top-right = b if a = b,
; bottom-left = c if d = c, bottom-right = d if b = d (p otherwise): the rule of Scale2x once
; a <> d and b <> c are known. The sprite is unpacked first into spr_grid: 34 columns of 34 bytes (the
; border repeated), a pixel in both halves of its byte. Output byte (column x, row 2y / 2y + 1) = the two
; pixels from source pixel (x, y). Use d0-d7, a1-a4.
spr_unpack:					; a1 = sprite
	lea	spr_grid+35,a2
	moveq	#16-1,d7			; byte columns
.uc:	moveq	#32-1,d6			; rows
.ur:	move.b	(a1)+,d0
	beq.s	.zero
	move.b	d0,d1
	lsr.b	#4,d1
	move.b	d0,d2
	andi.b	#$F0,d2
	or.b	d2,d1
	move.b	d1,(a2)+
	eor.b	d2,d0
	move.b	d0,d1
	lsl.b	#4,d1
	or.b	d1,d0
	move.b	d0,33(a2)
	dbf	d6,.ur
	bra.s	.un
.zero:	move.b	d0,(a2)+
	move.b	d0,33(a2)
	dbf	d6,.ur
.un:	lea	34*2-32(a2),a2
	dbf	d7,.uc
	lea	spr_grid,a2			; border: columns 0 and 33, then rows 0 and 33
	moveq	#34-1,d7
.bc:	move.b	34(a2),(a2)
	move.b	34*32(a2),34*33(a2)
	addq.l	#1,a2
	dbf	d7,.bc
	lea	spr_grid,a2
	moveq	#34-1,d7
.br:	move.b	1(a2),(a2)
	move.b	32(a2),33(a2)
	lea	34(a2),a2
	dbf	d7,.br
	rts

spr_s2x:					; output byte column x = source column x
.xc:	lea	-1(a2),a3
	move.b	(a3)+,d1			; a
	move.b	(a3)+,d0			; p
	moveq	#32-1,d6
.y:	move.b	(a3)+,d4			; d
	cmp.b	d1,d4
	beq.s	.same
	move.b	-34-2(a3),d3			; c
	move.b	34-2(a3),d2			; b
	cmp.b	d2,d3
	beq.s	.same
	moveq	#$0F,d5				; top: (c = a ? a : p) high | (a = b ? b : p) low
	cmp.b	d1,d2
	beq.s	.t1
	and.b	d0,d5
	bra.s	.t2
.t1:	and.b	d2,d5
.t2:	cmp.b	d1,d3
	beq.s	.t3
	move.b	d0,d1
.t3:	andi.b	#$F0,d1
	or.b	d1,d5
	move.b	d5,(a4)+
	moveq	#$0F,d5				; bottom: (d = c ? c : p) high | (b = d ? d : p) low
	cmp.b	d2,d4
	beq.s	.t4
	and.b	d0,d5
	bra.s	.t5
.t4:	and.b	d4,d5
.t5:	cmp.b	d4,d3
	beq.s	.t6
	move.b	d0,d3
.t6:	andi.b	#$F0,d3
	or.b	d3,d5
	move.b	d5,(a4)+
	move.b	d0,d1
	move.b	d4,d0
	dbf	d6,.y
	bra.s	.nx
.same:	move.b	d0,(a4)+			; the 4 pixels: p
	move.b	d0,(a4)+
	move.b	d0,d1
	move.b	d4,d0
	dbf	d6,.y
.nx:	lea	34(a2),a2
	dbf	d7,.xc
	rts

r3d_init:
	bsr	spr_init
	bsr	tex_init
	bsr	sky_clear
	move.w	#-1,r3d_cur
	move.w	#-1,r3d_prev
	move.w	#-1,r3d_gu0
	move.w	#-1,r3d_gu1
	move.w	#-1,r3d_gq0
	move.w	#-1,r3d_gq1
	bra	hud_init

; GPU parameter block (gpu3d.s Q_*)
Q3_FB		equ	0
Q3_FACES	equ	1
Q3_NF		equ	2
Q3_CAMX		equ	3
Q3_CAMY		equ	4
Q3_COS		equ	5
Q3_SIN		equ	6
Q3_CAMH		equ	7
Q3_TEX		equ	8
Q3_COLS		equ	11
Q3_PAL		equ	12
Q3_FACES2	equ	13
Q3_NF2		equ	14
Q3_BG		equ	15
Q3_SPR		equ	20
Q3_NSPR		equ	21
Q3_DOORS	equ	25
Q3_ND		equ	26
