; Zero Tolerance (Jaguar) - GPU control and frame management (68000 side).
; Every access to GPU local RAM / registers is a move.l (rule 1).
;
; Two GPU programs share the local RAM: gpu.s (Mega Drive VDP picture, 2D mode) and gpu3d.s
; (3D view). Switching: the running program is asked to stop itself (command 9, rule 4), the
; other one is copied in and started.

	.68000

; copy the 2D program into the GPU local RAM (GPU not running: reset, or stopped by itself)
gpu_load:
	lea	gpu_image,a0
	move.l	12(a0),d0			; its resident part (longs, gpu.s header): the overlays
	lsl.l	#2,d0				; stay in DRAM, the GPU copies them when needed
	clr.w	gpu_prog
	clr.l	FB2D_0+8			; no tree of an object list there (gpu2dl5.s OPL_OK)
	clr.l	FB2D_1+8
	bsr.s	und_init			; (the layers are all drawn again)
	bra.s	gpu_copy
gpu_load3d:
	bsr	und_init			; (the HUD's own: hud_mix)
	lea	gpu3d_image,a0
	move.l	#gpu3d_image_end-gpu3d_image+3,d0
	move.w	#1,gpu_prog
gpu_copy:
	lea	$F03000,a1
	lsr.l	#2,d0
.cp:	move.l	(a0)+,(a1)+
	subq.l	#1,d0
	bne.s	.cp
	moveq	#0,d0
	move.l	d0,G_CMD
	move.l	d0,G_DONE
	move.l	d0,G_QARG
	rts

; no mixed colour yet (mem.inc UND_TAB). Uses a1.
und_init:
	move.l	d1,-(a7)
	lea	UND_TAB,a1
	move.w	#($400/4),d1			; (and the count of UND_LIST, after it)
.cl:	clr.l	(a1)+
	dbf	d1,.cl
	move.l	(a7)+,d1
	rts
; the mixed colours of the CLUT from the 64 colours a0 (RGB16). Uses d0-d3, a1-a2.
und_clut:
	lea	CLUT+(64*2),a1
	lea	UND_LIST,a2
	move.l	(a2)+,d0
	bra.s	.nx
.lp:	move.w	(a2)+,d1
	move.w	(a0,d1.w),d1
	move.w	(a2)+,d2
	move.w	(a0,d2.w),d2
	move.w	d1,d3				; mean of each field: common bits + half of the others
	and.w	d2,d3
	eor.w	d1,d2
	andi.w	#$F7BE,d2
	lsr.w	#1,d2
	add.w	d3,d2
	move.w	d2,(a1)+
.nx:	dbf	d0,.lp
	rts

gpu_start:
	move.l	#$F03000,G_PC			; both programs start at the base of the local RAM
	move.l	#RISCGO,G_CTRL
	rts

; d0 = command, d1 = argument; waits until the GPU is idle, then posts the command
gpu_post:
	move.l	d2,-(a7)
.wt:	move.w	#0,INT2				; in the VBlank interrupt: the GPU gets the bus back
	move.l	G_CMD,d2			; (in the loop: a nested one may have taken it again)
	bne.s	.wt
	move.l	d1,G_ARG
	move.l	d0,G_CMD
	move.l	(a7)+,d2
	rts

gpu_wait:
	move.l	d2,-(a7)
.wt:	move.w	#0,INT2				; (as in gpu_post)
	move.l	G_CMD,d2
	bne.s	.wt
	move.l	(a7)+,d2
	rts

; GPU idle: ask it to stop itself, wait for GO = 0
gpu_stop:
	movem.l	d0-d1,-(a7)
	moveq	#9,d0
	moveq	#0,d1
	bsr	gpu_post
.wt:	move.l	G_CTRL,d0
	btst	#0,d0
	bne.s	.wt
	movem.l	(a7)+,d0-d1
	rts

; boot: GPU program loaded but not running yet -> start it, then set OLP
gpu_set_olp_boot:
	move.l	d0,-(a7)
	bsr	gpu_start
	move.l	(a7)+,d0
; d0 = object list address (OLP is written word-swapped, by the GPU: rule 7)
gpu_set_olp:
	movem.l	d0-d1,-(a7)
	move.l	d0,d1
	swap	d1
	moveq	#1,d0
	bsr	gpu_post
	bsr	gpu_wait
	movem.l	(a7)+,d0-d1
	rts

;---------------------------------------------------------------------------- frames
; 2D: the VDP picture (8 bpp) and its palette snapshot, drawn into the frame not shown, shown at
; the VBlank after it is finished.
; 3D: the view (16 bpp), triple buffered: at each VBlank the last frame the GPU finished (G_DONE)
; is shown, and a frame is started (GPU idle) or queued (G_QARG: the GPU starts it as soon as
; the current one is done) into a buffer neither shown nor being drawn (r3d.s r3d_frame3d).

; VBlank, first: show the frame the GPU finished
frame_flip:
	tst.w	gpu_prog
	bne	frame_flip3d
	tst.w	gpu_busy
	beq.s	.done
	move.l	G_CMD,d0
	bne.s	.done				; still drawing
	clr.w	gpu_busy
	addq.w	#1,frames_done
	.if	ZT_DIAG
	moveq	#3,d0				; stage 3 (green): a 2D frame shown
	jsr	diag_stage
	.endif
	move.l	fb_drawing,fb_shown
	move.l	G_DONE,d0
	beq.s	.fb
	moveq	#3,d0				; an object list (gpu2dl5.s)
.fb:	move.w	d0,disp_mode
	lea	clut_next,a0
	lea	CLUT,a1
	moveq	#64/2-1,d0
.cl:	move.l	(a0)+,(a1)+			; CLUT is 16-bit Tom space: longs are fine (two entries)
	dbf	d0,.cl
	lea	clut_next,a0
	bsr	und_clut
	move.w	bg_next,BG
.done:	rts

; VBlank, 3D program loaded: show the last frame finished; follow the frames in flight (the queued
; one becomes the one drawn once the GPU takes it; none when the GPU is idle)
frame_flip3d:
	; the interrupt comes late (the game's handler was still running, main.s .game): the new list takes
	; 23 lines to build, it would miss the top of the view. All this waits for the next VBlank, as when
	; the GPU finishes just after it; op_refresh copies the list again
	move.w	VC,d0				; half-lines
	andi.w	#$7FF,d0
	sub.w	a_vde,d0			; (a new field already: < 0, so high)
	cmpi.w	#20,d0
	shi	vbl_behind
	bhi	.busy
	move.l	G_DONE,d0
	beq.s	.nd
	cmp.l	fb_shown,d0
	beq.s	.nd
	move.l	d0,fb_shown
	tst.w	r3d_alive			; 3D over (vdp.s r3d_off): not shown again
	beq.s	.over
	move.w	#1,disp_mode
.over:
	st	op_inval
	addq.w	#1,frames_done
	.if	ZT_DIAG
	moveq	#5,d0				; stage 5 (white): a 3D frame shown
	jsr	diag_stage
	.endif
.nd:	tst.w	r3d_qd
	beq.s	.nq
	move.l	G_QARG,d0
	bne.s	.nq				; queued, not started yet
	clr.w	r3d_qd				; started: it is the frame drawn now
	move.l	fb_queued,fb_drawing
	move.w	r3d_gq0,r3d_gu0
	move.w	r3d_gq1,r3d_gu1
	move.w	#-1,r3d_gq0
	move.w	#-1,r3d_gq1
.nq:	move.l	G_CMD,d0
	bne.s	.busy
	move.w	#-1,r3d_gu0			; idle: no frame drawn reads view slots
	move.w	#-1,r3d_gu1
	tst.w	r3d_qd
	bne.s	.busy				; a queued frame the GPU missed: r3d_frame3d starts it
	clr.w	gpu_busy
.busy:	rts

; VBlank, after the flip: program switch, then the next frame
frame_start:
	; 3D while views keep coming (r3d_end sets r3d_alive)
	moveq	#0,d1
	tst.w	r3d_alive
	beq.s	.m
	moveq	#1,d1
	tst.b	r3d_hold
	bne.s	.m
	subq.w	#1,r3d_alive
.m:	tst.w	gpu_busy
	beq.s	.idle
	tst.w	gpu_prog			; GPU busy: the 3D program may get a frame queued
	beq	.done
	tst.w	d1
	bne	r3d_frame3d
	bra	r3d_drain			; leaving 3D: no new frame, drop a missed queued one
.idle:	cmp.w	gpu_prog,d1
	beq.s	.same
	bsr	gpu_stop
	tst.w	d1
	bne.s	.to3d
	move.w	#2,disp_mode			; back to 2D: the 3D frame shown is where the layers
	move.w	#0,BG				; are drawn: nothing shown until the first 2D frame
	clr.w	r3d_vblk			; the view area is blanked again by the next view
	bsr	gpu_load
	bra.s	.go
.to3d:	cmpi.w	#3,disp_mode			; the 3D frames overwrite the layers shown
	bne.s	.lk
	move.w	#2,disp_mode
.lk:	bsr	gpu_load3d
	st	cram_chg			; the CLUT and the HUD panels: 2D mode did not follow them
	st	r3d_palchg
	st	hud_inval
.go:	bsr	gpu_start
.same:	tst.w	gpu_prog
	bne	r3d_frame3d			; 3D: interpolated view (r3d.s)
	move.l	#FB2D_0,d0
	cmp.l	fb_shown,d0
	bne.s	.bk
	move.l	#FB2D_1,d0
.bk:	move.l	d0,fb_drawing
	bsr	vdp_prepare			; parameter block + sprite list + palette snapshot
	move.l	#vdp_par,d1
	moveq	#2,d0
	moveq	#0,d3
	move.l	d3,G_DONE
	move.l	d1,G_ARG
	move.l	d0,G_CMD
	move.w	#1,gpu_busy
	.if	ZT_TEST
	bsr	gpu_wait			; test build (fbcmp): the game waits, so the VRAM does
	.endif					; not change while the frame is drawn
.done:	rts
