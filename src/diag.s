; Zero Tolerance (Jaguar) - diagnostic build (ZT_DIAG=1): what testers with a console report.
;
; 1. Boot stages (SKILL.md "Real hardware"): the background colour (borders around the picture)
;    tells how far the program got; the VBlank ISR makes it blink (black 4 frames out of 32):
;    steady = interrupts stopped.
;       red     video on (program running)          yellow  the game runs (its VBlank chained)
;       green   first 2D frame shown (GPU 2D)        cyan    3D mode (first view of the game)
;       white   first 3D frame shown (GPU 3D)
;    Purple: the program crashed (diag_fatal); the line below shows E (fatal_code: vector number, or 1:
;    unknown jump target), fatal_pc and fatal_info, in hexadecimal, over the last picture.
; 2. Measurement line over the picture (3D view and 2D screens), updated every second (SKILL.md
;    "Performance on the real console"):  F frames shown per second (2D frames too: on the title
;                screen, the speed of the layer renderer, blitter included)
;                G game iterations per second (3D)
;                C % of the time the 68000 waits (stop in r3d_pace, VBlank ISR included)
;                P % of the time the GPU draws 3D frames (timed by the GPU itself, g3_ts)
;    Times in half-lines: VBlank count * half-lines per frame + half-lines since the VBlank line.

	.68000

DIAG_W		equ	104			; measurement line: 104 x 8 pixels, shown x2
DIAG_FG		equ	253			; CLUT entries (the HUD uses 0-63, r3d_sky_op 255)
DIAG_BG		equ	254

; init (hal_init, after video_init)
diag_init:
	movem.l	d0-d1/a0,-(a7)
	move.w	#525,d0
	move.w	#60,d1
	tst.b	is_ntsc
	bne.s	.n
	move.w	#625,d0
	move.w	#50,d1
.n:	move.w	d0,diag_hl
	move.w	d1,diag_hz
	move.l	jag_vbl,diag_t1
	moveq	#0,d1
	move.w	d0,d1
	move.l	d1,G_HLV			; GPU local RAM: long moves only
	move.w	a_vde,d1
	ori.w	#1,d1				; = VI
	andi.l	#$7FF,d1
	move.w	d1,diag_vi
	move.l	d1,G_VIL
	moveq	#0,d1
	move.l	d1,G_BUSY
	move.l	d1,G_VBL
	move.w	#$FFFF,CLUT+(DIAG_FG*2)		; white text on black (CLUT: 16-bit Tom space)
	move.w	#$0000,CLUT+(DIAG_BG*2)
	lea	DIAG_BUF,a0
	move.l	#$FEFEFEFE,d0
	move.w	#(DIAG_W*8/4)-1,d1
.cl:	move.l	d0,(a0)+
	dbf	d1,.cl
	movem.l	(a7)+,d0-d1/a0
	rts

; d0.w = stage 1-5: raised only
diag_stage:
	cmp.w	diag_st,d0
	bls.s	.r
	move.w	d0,diag_st
.r:	rts

; VBlank ISR (after the flip): VBlank count for the GPU, blinking stage colour, once a second the
; measurement line
diag_vbl:
	movem.l	d0-d4/a0-a2,-(a7)
	move.l	jag_vbl,d0
	move.l	d0,G_VBL
	moveq	#0,d1
	move.w	diag_st,d1
	add.w	d1,d1
	lea	diag_cols,a0
	move.w	(a0,d1.w),d1
	andi.w	#31,d0
	cmpi.w	#4,d0
	bcc.s	.bg
	moveq	#0,d1				; blink
.bg:	cmpi.w	#3,disp_mode		; the scrolling title: BG shows through the planes, the game's colour stays
	beq.s	.cnt
	move.w	d1,BG
.cnt:
	; a second by the VBlank count: this part is skipped when the VBlank before it lasts more than a field
	moveq	#0,d1
	move.w	diag_hz,d1
	move.l	jag_vbl,d0
	sub.l	diag_t1,d0
	sub.l	d1,d0
	bcs	.ret
	add.l	d1,diag_t1
	cmp.l	d1,d0				; more than one behind (interrupts masked): from now on
	bcs.s	.sec
	move.l	jag_vbl,diag_t1
.sec:
	; frames shown, game iterations
	move.w	frames_done,d0
	move.w	d0,d1
	sub.w	diag_lfd,d0
	move.w	d1,diag_lfd
	move.w	d0,diag_f
	move.w	r3d_views,d0
	move.w	d0,d1
	sub.w	diag_lv,d0
	move.w	d1,diag_lv
	move.w	d0,diag_g
	; % of one second (diag_hz frames of diag_hl half-lines)
	move.w	diag_hl,d2
	mulu	diag_hz,d2			; half-lines per second
	move.l	diag_idle,d0
	move.l	d0,d1
	sub.l	diag_li,d0
	move.l	d1,diag_li
	bsr	diag_pct
	move.w	d0,diag_c
	move.l	G_BUSY,d0
	move.l	d0,d1
	sub.l	diag_lb,d0
	move.l	d1,diag_lb
	bsr	diag_pct
	move.w	d0,diag_p
	; sound: I2S samples in the second / 100 (dsp.s i2s_count; 219 expected)
	move.l	D_RAM+$5C,d0
	move.l	d0,d1
	sub.l	diag_la,d0
	move.l	d1,diag_la
	cmpi.l	#99999,d0
	bls.s	.sa
	move.l	#99900,d0
.sa:	divu	#100,d0
	move.w	d0,diag_a
	bsr	diag_text
.ret:	movem.l	(a7)+,d0-d4/a0-a2
	rts

; d0.l = half-lines, d2.w = half-lines per second -> d0.w = % (0-999)
diag_pct:
	cmpi.l	#$10000,d0			; (more than two seconds: a measuring error)
	bcs.s	.ok
	move.w	#999,d0
	rts
.ok:	mulu	#100,d0
	divu	d2,d0
	rts

; 68000 timestamp: d0.l = jag_vbl * diag_hl + half-lines since the VBlank line (VBlank count modulo
; 65536: differences only). Uses d1.
diag_ts:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	move.l	jag_vbl,d0
	move.w	VC,d1
	andi.w	#$7FF,d1
	sub.w	diag_vi,d1
	bpl.s	.pos
	add.w	diag_hl,d1
.pos:	mulu	diag_hl,d0
	andi.l	#$FFFF,d1
	add.l	d1,d0
	move.w	(a7)+,sr
	rts

;---------------------------------------------------------------------------- measurement line
; "F27 G12 C45 P80" in DIAG_BUF (3 x 5 glyphs in 4 x 6 cells, one pixel from the top)
diag_text:
	lea	DIAG_BUF,a0
	move.l	#$FEFEFEFE,d0
	move.w	#(DIAG_W*8/4)-1,d1
.cl:	move.l	d0,(a0)+
	dbf	d1,.cl
	moveq	#1,d3				; x
	moveq	#10,d0				; F
	bsr	diag_chr
	move.w	diag_f,d0
	bsr	diag_num
	addq.w	#4,d3
	moveq	#11,d0				; G
	bsr	diag_chr
	move.w	diag_g,d0
	bsr	diag_num
	addq.w	#4,d3
	moveq	#12,d0				; C
	bsr	diag_chr
	move.w	diag_c,d0
	bsr	diag_num
	addq.w	#4,d3
	moveq	#13,d0				; P
	bsr	diag_chr
	move.w	diag_p,d0
	bsr	diag_num
	addq.w	#4,d3
	moveq	#14,d0				; A
	bsr	diag_chr
	move.w	diag_a,d0
	bra	diag_num			; (diag_num, diag_chr: d0-d2, a1-a2; d3 = x)

; the program crashed (hal_fatal, interrupts masked): the last picture stays, with the report
diag_fatal:
	lea	STACK_TOP,a7
	cmpi.w	#2,disp_mode			; nothing shown (main.s op_refresh): the 2D frame then
	bne.s	.m
	clr.w	disp_mode
.m:	lea	DIAG_BUF,a0
	move.l	#$FEFEFEFE,d0
	move.w	#(DIAG_W*8/4)-1,d1
.cl:	move.l	d0,(a0)+
	dbf	d1,.cl
	moveq	#1,d3				; x
	moveq	#15,d0				; E
	bsr	diag_chr
	move.l	fatal_code,d4
	moveq	#2,d5
	bsr.s	diag_hex
	move.l	fatal_pc,d4
	moveq	#6,d5
	bsr.s	diag_hex
	move.l	fatal_info,d4
	moveq	#6,d5
	bsr.s	diag_hex
.lp:	move.w	#$FFC0,BG
.w1:	move.w	VC,d0				; once per field, below the picture: the object list again
	andi.w	#$7FF,d0
	cmp.w	a_vde,d0
	bcs.s	.w1
	jsr	op_refresh
.w2:	move.w	VC,d0
	andi.w	#$7FF,d0
	cmp.w	a_vde,d0
	bcc.s	.w2
	bra.s	.lp

; the low d5 hexadecimal digits of d4 at x d3, then a space. Uses d0-d2, d4-d5, a1-a2.
diag_hex:
	moveq	#8,d0
	sub.w	d5,d0
	lsl.w	#2,d0
	rol.l	d0,d4
	subq.w	#1,d5
.dg:	rol.l	#4,d4
	moveq	#15,d0
	and.w	d4,d0
	move.b	diag_hexg(pc,d0.w),d0
	bsr.s	diag_chr
	dbf	d5,.dg
	addq.w	#4,d3
	rts
diag_hexg:	dc.b	0,1,2,3,4,5,6,7,8,9,14,16,12,17,15,10	; glyphs of 0-9, A-F

; d0.w = 0-999 at x d3 (no leading zeros). Uses d0-d2.
diag_num:
	movem.l	d4-d5,-(a7)
	cmpi.w	#999,d0
	bls.s	.ok
	move.w	#999,d0
.ok:	andi.l	#$FFFF,d0
	divu	#100,d0
	move.l	d0,d4				; hundreds, rest in the high word
	moveq	#0,d5				; a digit written
	tst.w	d4
	beq.s	.t
	move.w	d4,d0
	bsr	diag_chr
	moveq	#1,d5
.t:	swap	d4
	andi.l	#$FFFF,d4
	divu	#10,d4				; tens, units in the high word
	tst.w	d4
	bne.s	.t1
	tst.w	d5
	beq.s	.u
.t1:	move.w	d4,d0
	bsr	diag_chr
.u:	swap	d4
	move.w	d4,d0
	bsr	diag_chr
	movem.l	(a7)+,d4-d5
	rts

; glyph d0.w (0-17: 0-9 F G C P A E B D) at x d3, then x += 4. Uses d0-d2, a1-a2.
diag_chr:
	andi.w	#31,d0
	mulu	#5,d0
	lea	diag_font,a1
	adda.w	d0,a1
	lea	DIAG_BUF+DIAG_W,a2		; row 1
	adda.w	d3,a2
	moveq	#5-1,d1
.row:	move.b	(a1)+,d0
	moveq	#3-1,d2
.px:	add.b	d0,d0				; bit 3 first (left)
	btst	#3,d0
	beq.s	.n
	move.b	#DIAG_FG,(a2)
.n:	addq.l	#1,a2
	dbf	d2,.px
	lea	DIAG_W-3(a2),a2
	dbf	d1,.row
	addq.w	#4,d3
	rts

; OP object of the measurement line (3D and 2D modes), linked before d1; returns d1 = it. Uses
; d0-d7, a0, a2.
diag_op:
	movem.l	d2-d3,-(a7)
	lea	OP_PERF+OP_SHAD,a0
	move.l	#DIAG_BUF,d0
	addq.w	#4,d2				; view x 4
	addi.w	#2*(HUD_Y+4),d3			; under the top of the HUD (half-lines)
	cmpi.w	#1,disp_mode
	bne.s	.top
	addi.w	#2*40,d3			; 3D view: under the inventory, which would hide it
.top:
	moveq	#8,d4
	moveq	#DIAG_W/8,d5
	moveq	#64,d6				; x2
	moveq	#0,d7
	move.l	#O_DEPTH8,a2
	jsr	op_bmp
	bsr.s	diag_opc
	move.l	#OP_PERF,d1
	movem.l	(a7)+,d2-d3
	rts
; its copy into the list (every VBlank: the OP changes it). Uses d0-d5, a0.
diag_opc:
	movem.l	OP_PERF+OP_SHAD,d0-d5
	movem.l	d0-d5,OP_PERF
	rts

	.even
diag_cols:	dc.w	$0000,$F800,$F83F,$003F,$07FF,$FFFF
; 3 x 5 glyphs, bits 2-0 = left to right: 0-9, F, G, C, P, A, E, B, D
diag_font:
	dc.b	7,5,5,5,7, 2,6,2,2,7, 7,1,7,4,7, 7,1,3,1,7, 5,5,7,1,1
	dc.b	7,4,7,1,7, 7,4,7,5,7, 7,1,1,2,2, 7,5,7,5,7, 7,5,7,1,7
	dc.b	7,4,6,4,4, 7,4,5,5,7, 7,4,4,4,7, 7,5,7,4,4, 7,5,7,5,5
	dc.b	7,4,6,4,7, 6,5,6,5,6, 6,5,5,5,6
	.even
