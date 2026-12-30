; Zero Tolerance (Jaguar) - main program: boot, video, VBlank, HAL, translated game code.
; Linked at PROG_BASE ($020000); the cartridge boot stub copies it there and jumps to it.

	.include "JAGUAR.INC"
	.include "mem.inc"
	.if	^^defined ZT_TEST		; -dZT_TEST=1 (env ZT_TEST): test build (r3d.s, fbcmp.py)
	.else
ZT_TEST	equ	0
	.endif
	.if	^^defined ZT_DIAG		; -dZT_DIAG=1 (env ZT_DIAG): diagnostic build (diag.s)
	.else
ZT_DIAG	equ	0
	.endif
	.if	^^defined ZT_SNDLOG		; -dZT_SNDLOG=1 (env ZT_SNDLOG): YM / PSG writes logged
	.else					; with the VBlank number (snd.s, SNDLOG)
ZT_SNDLOG	equ	0
	.endif
	.if	^^defined ZT_SAVETEST		; -dZT_SAVETEST=1 (env ZT_SAVETEST): * + # + Option saves
	.else					; "TESTPASS9" (save.s test under MAME)
ZT_SAVETEST	equ	0
	.endif
	.if	^^defined ZT_AUTOPLAY		; -dZT_AUTOPLAY=1 (env ZT_AUTOPLAY): Start pressed by the
	.else					; program itself (hal.s pad_read), for other emulators
ZT_AUTOPLAY	equ	0
	.endif
	.if	^^defined ZT_NOSND		; -dZT_NOSND=1 (env ZT_NOSND): the DSP synthesizer not
	.else					; started (its cost, comparisons)
ZT_NOSND	equ	0
	.endif

	.68000
	.text

prog_start:
	bra.w	boot

;---------------------------------------------------------------------------- boot
boot:
	move.w	#$2700,sr
	lea	STACK_TOP,a7
	move.l	#$00070007,G_END		; big-endian I/O, pixels, instructions
	move.l	#$00070007,D_END
	move.w	#$100,JOYSTICK			; audio on

	; 1. OP onto our own stop object before anything else is written in low RAM (rule 7)
	lea	OP_STOP0,a0
	moveq	#0,d0
	move.l	d0,(a0)+
	move.l	#STOPOBJ,(a0)
	bsr	gpu_load			; GPU program into its local RAM (GPU idle)
	move.l	#OP_STOP0,d0
	bsr	gpu_set_olp_boot		; starts the GPU loop, then OLP := stop object

	; 2. clear MD work RAM and our variables
	lea	ZRAM,a0
	move.w	#$10000/16-1,d1
	moveq	#0,d0
.clr:	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	dbf	d1,.clr
	lea	bss_start,a0
	move.l	#bss_end,d1
	sub.l	a0,d1
	lsr.l	#2,d1
.clrb:	move.l	d0,(a0)+
	subq.l	#1,d1
	bne.s	.clrb

	bsr	video_init
	bsr	hal_init
	bsr	snd_boot
	move.l	#FB2D_0,fb_shown
	bsr	op_build
	move.l	#OP_LIST,d0
	bsr	gpu_set_olp
	move.w	#$6C7,VMODE			; RGB16, CSYNC, BGEN, pixel width 4, video on
	.if	ZT_DIAG
	jsr	diag_init
	moveq	#1,d0				; stage 1 (red): video on
	jsr	diag_stage
	.endif
	.if	ZT_TEST				; test build: 2D line comparison counters (gpu.s)
	moveq	#0,d0
	move.l	d0,G_HLV
	move.l	d0,G_VIL
	.endif

	.if	!ZT_NOSND
	bsr	snd_dsp_go			; the sound synthesizer (snd.s, dsp.s)
	.endif
	move.l	#vbl_isr,LEVEL0
	move.w	#C_VIDENA,INT1

	; 3. enter the game at its init ($000690): stack, a6, Z80/VDP setup, main loop
	move.w	#$2700,sr
	jmp	zt_000690

;---------------------------------------------------------------------------- video
; Atari's startup formula (JAGUAR.INC constants), NTSC or PAL from CONFIG
video_init:
	move.w	CONFIG,d0
	andi.w	#VIDTYPE,d0
	beq.s	.pal
	move.w	#NTSC_WIDTH,d1
	move.w	#NTSC_HMID,d2
	move.w	#NTSC_HEIGHT,d4
	move.w	#NTSC_VMID,d6
	st	is_ntsc
	bra.s	.set
.pal:	move.w	#PAL_WIDTH,d1
	move.w	#PAL_HMID,d2
	move.w	#PAL_HEIGHT,d4
	move.w	#PAL_VMID,d6
	sf	is_ntsc
.set:	move.w	d1,scr_width
	move.w	d1,d0
	lsr.w	#1,d0				; width/2
	sub.w	d0,d2
	addq.w	#4,d2				; HDB = mid - width/2 + 4
	subq.w	#1,d0
	ori.w	#$400,d0			; HDE = (width/2 - 1) | $400
	move.w	d2,HDB1
	move.w	d2,HDB2
	move.w	d0,HDE
	move.w	d6,d5
	sub.w	d4,d5				; a_vdb
	add.w	d4,d6				; a_vde
	move.w	d5,VDB
	move.w	#$FFFF,VDE			; the OP must run on every line (hardware bug)
	; what the list shows, and the interrupt right after it: more time to refresh the list (an
	; interrupt delayed too much shows the next picture shifted down)
	move.w	d5,d0
	add.w	d6,d0
	lsr.w	#1,d0
	subi.w	#FB2D_H,d0			; (the higher of the two modes; a pixel = two half-lines)
	move.w	d0,a_vdb
	addi.w	#2*FB2D_H,d0
	move.w	d0,a_vde
	ori.w	#1,d0
	move.w	d0,VI
	moveq	#0,d0
	move.w	d0,BG
	rts

;---------------------------------------------------------------------------- object list
; op_list (32-byte aligned):
;   +0  branch VC > a_vde -> stop      +8 branch VC < a_vdb -> stop
;   +16 bitmap (frame, 16-byte aligned, not scaled) -> stop
;   +32 stop
OBJ_BMP	equ	OP_LIST+16
OBJ_STOP equ	OP_LIST+32
OPL_SPR	equ	$1000			; list built by the GPU (gpu2dl5.s, same names)
OPL_SHD	equ	$1800

op_build:
	lea	OP_LIST,a0
	; branch objects: high long = LINK>>11 ; low = ((LINK>>3)&$ff)<<24 | CC<<14 | YPOS<<3 | 3
	move.l	#OBJ_STOP,d0
	move.l	d0,d1
	lsr.l	#8,d1
	lsr.l	#3,d1				; link >> 11
	lsr.l	#3,d0
	andi.l	#$FF,d0
	ror.l	#8,d0				; (link>>3)&$ff -> bits 31-24
	move.l	d0,d2
	move.w	a_vde,d3
	andi.l	#$7FF,d3
	lsl.l	#3,d3
	or.l	d3,d0
	ori.l	#(2<<14)|BRANCHOBJ,d0		; CC=2: VC > YPOS
	move.l	d1,(a0)+
	move.l	d0,(a0)+
	move.w	a_vdb,d3
	andi.l	#$7FF,d3
	lsl.l	#3,d3
	or.l	d3,d2
	ori.l	#(1<<14)|BRANCHOBJ,d2		; CC=1: VC < YPOS
	move.l	d1,(a0)+
	move.l	d2,(a0)+
	moveq	#0,d0
	; +32 stop first (the list must be valid at every step)
	lea	OBJ_STOP,a1
	move.l	d0,(a1)+
	move.l	#STOPOBJ,(a1)
	; +16 bitmap: built by op_refresh (it is rewritten every VBlank anyway)
	bsr	op_refresh
	rts

; Rewrite the bitmap object (the OP modifies phrase 0 while displaying it), and in 3D mode the
; HUD objects after it (hud.s). Uses disp_mode: 0 = 2D (8 bpp, 320x224), 1 = 3D (16 bpp, 320x224),
; 2 = nothing (background colour) until the first 2D frame after the 3D: the frame shown last
; is in the memory the 2D layers are drawn into (gpu2dl.s), 3 = 2D, the object list at fb_shown
; (gpu2dl5.s).
op_refresh:
	movem.l	d0-d7/a0-a2,-(a7)
	cmpi.w	#1,disp_mode
	bne.s	.build
	bsr	hud_clut
	bclr	#0,vbl_behind			; no time to build it (gpuctl.s frame_flip3d)
	bne.s	.copy
	bclr	#0,op_inval			; 3D, nothing new to show: the copy again
	bne.s	.build
.copy:	bsr	op_copy
	movem.l	(a7)+,d0-d7/a0-a2
	rts
.build:	tst.w	disp_mode
	beq	.m2d
	cmpi.w	#3,disp_mode
	beq.s	.list
	cmpi.w	#2,disp_mode
	bne	.m3d
	move.w	#FB2D_H,d4			; nothing shown: the object below the display (YPOS max)
	moveq	#FB2D_W/8,d5
	move.l	#O_DEPTH8,a2
	moveq	#0,d2
	move.l	#$7FE,d3
	move.l	#OBJ_STOP,d1
	move.l	#FB2D_0,d0
	lea	OBJ_BMP,a0
	moveq	#0,d6
	moveq	#0,d7
	bsr	op_bmp
	movem.l	(a7)+,d0-d7/a0-a2
	rts
.list:	movea.l	fb_shown,a0
	moveq	#0,d0
	cmpa.l	op_last,a0			; shown already: its strips and sprites, changed by the OP
	bne.s	.l0
	move.l	(a0),d0
.l0:	move.l	a0,op_last
	lea	OPL_SPR(a0),a1
	lea	OPL_SHD(a0),a2
	bra.s	.lc
.l1:	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
.lc:	dbf	d0,.l1
	.if	ZT_DIAG
	bsr	op_xo
	moveq	#0,d3
	move.w	a_vdb,d3
	move.l	#OBJ_STOP,d1
	jsr	diag_op
	.endif
	move.l	fb_shown,d0			; branch, always taken, to the top of its tree
	addi.l	#16,d0
	lsr.l	#3,d0
	move.l	d0,d1
	lsr.l	#8,d1
	ror.l	#8,d0
	andi.l	#$FF000000,d0
	ori.l	#($7FF<<3)|(1<<14)|BRANCHOBJ,d0
	move.l	d1,OBJ_BMP
	move.l	d0,OBJ_BMP+4
	movem.l	(a7)+,d0-d7/a0-a2
	rts
.m2d:
	move.w	#FB2D_H,d4
	moveq	#FB2D_W/8,d5			; phrases per line (8 bpp)
	move.l	#O_DEPTH8,a2
	bra.s	.go
.m3d:	move.w	#FB3D_H,d4
	moveq	#FB3D_W/4,d5			; 16 bpp
	move.l	#O_DEPTH16,a2
.go:	bsr	op_xo
	ext.l	d2
	moveq	#0,d3				; centre vertically: (vdb+vde)/2 - height (half-lines)
	move.w	a_vde,d3
	add.w	a_vdb,d3
	lsr.w	#1,d3
	sub.w	d4,d3
	andi.l	#$7FE,d3
	move.l	#OBJ_STOP,d1
	tst.w	disp_mode
	beq.s	.d2d
	movem.l	d2-d5/a2,-(a7)
	bsr	hud_op				; -> d1 = first HUD object
	.if	ZT_DIAG
	jsr	diag_op				; the measurement line before it
	.endif
	movem.l	(a7)+,d2-d5/a2
	move.l	fb_shown,d0
	lea	OP_FRM+OP_SHAD,a0
	moveq	#0,d6
	move.l	#1<<15,d7			; TRANS: the sky under it
	bsr	op_bmp
	bsr	r3d_sky_op			; the sky (r3d.s)
	lsr.l	#3,d0
	move.l	d0,d1
	lsr.l	#8,d1				; branch, always taken (YPOS = $7FF), to the first object
	andi.l	#$FF,d0
	ror.l	#8,d0
	ori.l	#($7FF<<3)|BRANCHOBJ,d0
	move.l	d1,op_first
	move.l	d0,op_first+4
	bsr	op_copy
	movem.l	(a7)+,d0-d7/a0-a2
	rts
.d2d:
	.if	ZT_DIAG
	movem.l	d2-d5/a2,-(a7)
	jsr	diag_op				; 2D too: F = 2D frames shown per second
	movem.l	(a7)+,d2-d5/a2
	.endif
.frame:	move.l	fb_shown,d0
	lea	OBJ_BMP,a0
	moveq	#0,d6
	moveq	#0,d7
	bsr	op_bmp
	movem.l	(a7)+,d0-d7/a0-a2
	rts

; d2.w = XPOS of the picture's column 0 (320 pixels, centred)
op_xo:	move.w	scr_width,d2
	lsr.w	#2,d2				; clocks / 4 (pixel width 4)
	sub.w	#320,d2
	asr.w	#1,d2
	bpl.s	.ok
	moveq	#0,d2
.ok:	rts

; 3D mode: the objects (sky, strips, frame, HUD) from their copy into the list; the 2D frame's place
; holds a branch to the first one (op_first). Uses d0-d7/a0-a2.
op_copy:
	lea	OP_SKY+OP_SHAD,a0
	lea	OP_SKY,a1
	movem.l	(a0)+,d0-d7
	movem.l	d0-d7,(a1)
	movem.l	(a0)+,d0-d7
	movem.l	d0-d7,32(a1)
	movem.l	(a0)+,d0-d3
	movem.l	d0-d3,64(a1)
	move.l	op_first,OBJ_BMP
	move.l	op_first+4,OBJ_BMP+4
	lea	OP_HUD+OP_SHAD,a0
	lea	OP_HUD,a1
	moveq	#HUD_NP-1,d7
.cp:	movem.l	(a0)+,d0-d6/a2
	movem.l	d0-d6/a2,(a1)
	lea	32(a1),a1
	dbf	d7,.cp
	.if	ZT_DIAG
	jmp	diag_opc
	.endif
	rts

; Write a bitmap object at a0: d0 = data, d1 = link, d2 = XPOS, d3 = YPOS (half-lines),
; d4 = height, d5 = phrases per line, d6 = scale (3.5 fixed point, 0 = not scaled: 2 phrases,
; else 3), d7 = phrase 1 high long flags (TRANS...), a2 = DEPTH (phrase 1 low long).
; Order (list valid at every step): phrase 2, phrase 1, phrase 0 high long, then low long.
op_bmp:
	movem.l	d0-d7/a1,-(a7)
	suba.l	a1,a1				; TYPE 0
	tst.w	d6
	beq.s	.p1
	andi.l	#$FF,d6				; phrase 2: REMAINDER = VSCALE = HSCALE
	move.l	d6,a1
	lsl.l	#8,d6
	add.l	a1,d6
	lsl.l	#8,d6
	add.l	a1,d6
	clr.l	16(a0)
	move.l	d6,20(a0)
	subq.w	#1,d4				; scaled: HEIGHT = lines - 1
	movea.w	#SCBITOBJ,a1
.p1:	; phrase 1: XPOS 0-11, DEPTH 12-14, PITCH 15-17, DWIDTH 18-27, IWIDTH 28-37, flags
	move.l	d5,d6
	lsr.l	#4,d6				; IWIDTH bits 4-9 -> high long bits 0-5
	or.l	d7,d6
	move.l	d6,8(a0)
	move.l	d5,d6
	lsl.l	#8,d6
	lsl.l	#8,d6
	lsl.l	#2,d6				; DWIDTH << 18
	move.l	a2,d7
	or.l	d7,d6				; DEPTH
	ori.l	#1<<15,d6			; PITCH = 1
	move.l	d5,d7
	andi.l	#15,d7
	ror.l	#4,d7				; IWIDTH low 4 bits -> 31-28
	or.l	d7,d6
	andi.l	#$FFF,d2
	or.l	d2,d6
	move.l	d6,12(a0)
	; phrase 0: TYPE 0-2, YPOS 3-13, HEIGHT 14-23, LINK 24-42, DATA 43-63
	lsr.l	#3,d0
	moveq	#11,d7
	lsl.l	d7,d0				; DATA << 11 (high long)
	lsr.l	#3,d1
	move.l	d1,d7
	lsr.l	#8,d7
	or.l	d7,d0				; LINK high bits
	andi.l	#$FF,d1
	ror.l	#8,d1				; LINK low 8 bits -> 31-24
	andi.l	#$3FF,d4
	lsl.l	#8,d4
	lsl.l	#6,d4
	or.l	d4,d1				; HEIGHT << 14
	andi.l	#$7FE,d3
	lsl.l	#3,d3
	or.l	d3,d1				; YPOS
	move.l	a1,d7
	or.l	d7,d1				; TYPE
	move.l	d0,(a0)
	move.l	d1,4(a0)
	movem.l	(a7)+,d0-d7/a1
	rts

;---------------------------------------------------------------------------- VBlank
; Jaguar VBlank: refresh the object, show the finished frame, read the pad, start the next
; GPU frame, then chain to the game's VBlank handler (MD level 6) when the VDP enables it.
vbl_isr:
	movem.l	d0-d7/a0-a6,-(a7)
	move.l	hal_val,-(a7)			; the interrupted code may be between hal_rd and its use
	addq.l	#1,jag_vbl
	st	vdp_vbs				; (vdp.s vdp_status_r: VBlank flag)
	tst.b	vbl_in
	bne.s	.nest
	tst.b	gm_mask
	bne.s	.masked
	st	vbl_in
	bsr	frame_flip
	bsr	op_refresh
	move.w	#C_VIDCLR|C_VIDENA,INT1
	bra.s	vbl_body
	; the game masks the interrupts for long (recomp/config.py): only its part waits, for vbl_unmask
	; (one VBlank, as a pending interrupt); a list refreshed late shows a picture shifted down
.masked:
	tst.b	gm_late
	bne.s	.ref
	st	gm_late
	bsr	frame_flip
	bra.s	.ref
.nest:	addq.b	#1,vbl_late			; (no flip: frame_start may be using the buffers)
.ref:	bsr	op_refresh			; before INT2: the GPU and the blitter, stopped until then,
	move.w	#C_VIDCLR|C_VIDENA,INT1		; would slow it down
	move.w	#0,INT2
	move.l	(a7)+,hal_val
	movem.l	(a7)+,d0-d7/a0-a6
	rte

; the game unmasks the interrupts: what a VBlank left to do meanwhile. Saves everything.
vbl_unmask:
	sf	gm_mask
	move.w	sr,-(a7)			; with the return address: an interrupt's frame
	ori.w	#$0700,sr
	tst.b	gm_late
	bne.s	.do
	rte
.do:	sf	gm_late
	movem.l	d0-d7/a0-a6,-(a7)
	move.l	hal_val,-(a7)
	st	vbl_in
; the rest of the VBlank: stack = hal_val, registers, interrupt's frame
vbl_body:
	.if	ZT_DIAG
	jsr	diag_vbl
	.endif
	; the rest can outlast the field (3D frame start, sound driver): the next VBlank may interrupt
	; it, only to refresh the object list (vbl_isr .nest), else that field shows nothing or a shifted picture
	move.w	#$2000,sr
	bsr	pad_read
	tst.w	gpu_prog			; 2D screens: * + # + Option clears the save (save.s)
	bne.s	.nsk
	move.l	jag_pad,d0
	bsr	save_clrkeys
	bra.s	.key
.nsk:	bsr	hud_mapkey			; 3D: 1 shows the map
.key:	bsr	frame_start
	; until INT2 is written the GPU and the blitter stand still. 2D: at once (faster screens). 3D:
	; after the sound driver, much slower with them on the bus (the game ran at half the speed).
	; Always before a wait for the GPU: gpu_post (rule 11)
	tst.w	gpu_prog
	bne.s	.snd
	move.w	#0,INT2
.snd:	bsr	snd_vbl				; the sound driver's frame (snd.s)
	move.w	#$2700,sr
	move.w	#0,INT2
	move.l	(a7)+,hal_val
	movem.l	(a7)+,d0-d7/a0-a6
	tst.b	vbl_late			; a VBlank came meanwhile: its sound and game parts
	beq.s	.last				; are done after this one (.again)
	subq.b	#1,vbl_late
	move.l	#.again,-(a7)			; the rte of the game's handler returns there
	move.w	sr,-(a7)
	bra.s	.game
.last:	sf	vbl_in
.game:	btst	#5,vdp_regs+1			; VDP reg 1 IE0
	beq.s	.noint
	.if	ZT_DIAG
	move.l	d0,-(a7)
	moveq	#2,d0				; stage 2 (yellow): the game runs
	jsr	diag_stage
	move.l	(a7)+,d0
	.endif
	move.w	#$2700,sr
	; the game's handler changes hal_val (VDP writes) and the interrupted code may be between a
	; hal_rd and its use: a pad read then saw keys nobody pressed (view turning, weapon changed)
	move.l	hal_val,-(a7)
	move.l	#.gret,-(a7)			; its rte returns there
	move.w	sr,-(a7)
	jmp	zt_000AA2
.gret:	move.l	(a7)+,hal_val
.noint:	rte					; to the interrupted code
.again:	movem.l	d0-d7/a0-a6,-(a7)
	move.l	hal_val,-(a7)
	move.w	#$2000,sr
	bra	.snd

;---------------------------------------------------------------------------- modules
	.include "gpuctl.s"
	.include "hal.s"
	.include "vdp.s"
	.include "r3d.s"
	.include "raywalk.s"
	.include "hud.s"
	.include "save.s"
	.include "snd.s"
	.if	ZT_DIAG
	.include "diag.s"
	.endif

;---------------------------------------------------------------------------- game code
	.include "../build/gen/zt_code.s"
	.include "../build/gen/zt_dispatch.s"

	.data
	.phrase
gpu_image:					; GPU programs, assembled separately (build.py)
	.incbin	"../build/gpu2d.bin"
	.phrase
gpu_image_end:
gpu3d_image:
	.incbin	"../build/gpu3d.bin"
	.phrase
gpu3d_image_end:
dsp_image:					; the sound synthesizer (dsp.s), loaded at $F1B000
	.incbin	"../build/dsp.bin"
	.phrase
dsp_image_end:
	.include "../build/gen/dsp_ext.s"	; its tables in main RAM
op_ones:	dc.l	-1,-1			; r3d_sky_op: 8 pixels 255

	.bss
	.long
bss_start:
jag_vbl:	ds.l	1
fb_shown:	ds.l	1
a_vdb:		ds.w	1
a_vde:		ds.w	1
scr_width:	ds.w	1
disp_mode:	ds.w	1
is_ntsc:	ds.b	1
		ds.b	1
	.long
bss_vars:
	.include "vars.inc"
	.long
bss_end:
	.end
