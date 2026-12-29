; Zero Tolerance (Jaguar) - GPU program (Tom), loaded at $F03000 by gpu_load.
;
; Main loop: waits for a command in g_cmd (local RAM long, written by the 68000 with move.l),
; runs it, writes 0 back to g_cmd.
;   1  OLP := g_arg (already word-swapped)
;   2  render the Mega Drive VDP picture described by the parameter block at g_arg (DRAM)
;
; Rules (SKILL.md): local RAM accessed with load/store only; branches only run from local RAM;
; no DMAEN/BUS_HOG; the GPU never stopped from outside (it idles in its loop).
;
; Overlays: the program is a resident part (this file up to g2_res_end: commands, frame setup,
; draw_tile, draw_sprites, all the data) and three blocks assembled at OVL_BASE, copied there from
; the program image in DRAM (P_GIMG) by ovl_run when needed: T the tile renderer (gpu2d_t.s), L1
; the layers' update (gpu2dl1.s, gpu2dl6.s), L2 the composition (gpu2dl2.s). The 68000 loads only the
; resident part (its size in longs at $F0300C).

	.gpu
	.org	$F03000
gpu_start:
	movei	#gpu_entry,r0
	jump	t,(r0)
	nop
	nop
	dc.l	(g2_res_end-gpu_start)/4	; longs the 68000 copies (gpuctl.s gpu_load)

VRAM_G	equ	$0E0000			; = VRAM (mem.inc)
G2T_SCR	equ	G2T_ZONE		; test build (ZT_REFTILE): reference line
G2T_LINES equ	G_HLV			; test build: lines compared, lines differing (local RAM)
G2T_BAD	equ	G_VIL
G2T_Y	equ	G_VBL			; test build: line of the first difference
G2T_LOG	equ	G2T_SCR+1024		; test build: differing lines (count at G2T_LOG - 4)

; parameter block (DRAM, prepared by the 68000, see vdp.s vdp_prepare)
P_FB	equ	0			; destination frame (8 bpp, pitch FB2D_W)
P_PA	equ	1			; plane A name table (absolute)
P_PB	equ	2			; plane B name table
P_WIN	equ	3			; window name table
P_HS	equ	4			; hscroll table (absolute)
P_VS	equ	5			; VSRAM copy (40 words)
P_SHIFT	equ	6			; -log2(plane row bytes) (negative: left shift for sh)
P_WMASK	equ	7			; plane width in pixels - 1
P_HMASK	equ	8			; plane height in pixels - 1
P_HSM	equ	9			; hscroll mode: 0 full, 2 cell, 3 line
P_VSM	equ	10			; vscroll mode: 0 full, 1 2-cell columns
P_BG	equ	11			; background index * $01010101
P_DISP	equ	12			; 0 = display off
P_WX0	equ	13			; window x range [WX0,WX1) on lines outside [WY0,WY1)
P_WX1	equ	14
P_WY0	equ	15			; lines [WY0,WY1) are entirely window
P_WY1	equ	16
P_SPR	equ	17			; sprite list (8 longs each, drawn in list order)
P_NSPR	equ	18
P_LINES	equ	19
P_WIDTH	equ	20			; 320 (H40) or 256 (H32)
P_WSH	equ	21			; -log2(window row bytes)
P_HLIST	equ	22			; high priority tiles of the line (4 longs each: row << 16 |
					; entry, x, clip0, clip1), drawn by the second pass
P_DIRTY	equ	23			; vram_dirty: one byte per tile, set by the 68000 when it
					; writes the tile (data first, then the mark)
P_SAT	equ	24			; sprite attribute table (absolute)
P_GIMG	equ	25			; this program's image in DRAM (overlays)
P_HSC	equ	26			; scroll per line: copy of the hscroll table (gpu2dl4.s)
P_XO	equ	27			; XPOS of column 0, VC of line 0, object after the 2D ones
P_VY	equ	28			; (gpu2dl5.s)
P_OEND	equ	29
P_N	equ	30			; longs copied to local RAM (g2_par) at the start of a frame

FB2D_W_G equ	320			; frame pitch

OV_T	equ	0			; overlays (ovl_run)
OV_L1	equ	1
OV_L2	equ	2
OV_L3	equ	3
OV_L4	equ	4
OV_L5	equ	5
OV_L6	equ	6
	.include "gpu2dl.inc"

	.if	ZT_REFTILE|ZT_NOLAYERS		; tile renderer test: no layers (local RAM); or a
G2_LAYERS	equ	0			; build without them (comparisons)
	.else
G2_LAYERS	equ	1			; planes from cached layers when possible (gpu2dl.s)
	.endif

gpu_entry:
	movei	#g2_all,r1			; program just loaded: g2_empty unknown, every tile
	moveq	#1,r0				; checked by the first frame
	store	r0,(r1)
	.if	ZT_REFTILE
	movei	#G2T_LOG-4,r1			; difference log emptied
	moveq	#0,r0
	store	r0,(r1)
	.endif
	movei	#G_CMD,r14
gpu_idle:
	load	(r14),r0
	cmpq	#0,r0
	jr	eq,gpu_idle
	nop
	cmpq	#1,r0
	jr	ne,.not1
	nop
	load	(r14+1),r1			; G_ARG
	movei	#OLP,r2
	store	r1,(r2)
	movei	#gpu_done,r0
	jump	t,(r0)
	nop
.not1:
	cmpq	#9,r0
	jr	ne,.not9
	nop
	moveq	#0,r0
	store	r0,(r14)			; command done
	movei	#G_CTRL,r1
	store	r0,(r1)				; GO = 0: the GPU stops itself (rule 4)
	nop
	nop
.not9:
	cmpq	#2,r0
	jr	ne,gpu_done
	nop
	movei	#vdp_render,r0
	jump	t,(r0)
	nop
gpu_done:
	moveq	#0,r0
	movei	#G_CMD,r14
	movei	#gpu_idle,r1
	jump	t,(r1)
	store	r0,(r14)

;--------------------------------------------------------------------------------------------
; VDP frame
; frame registers: r15 = parameter block, r20 = dest line, r21 = y, r22 = lines, r23 = width
vdp_render:
	.if	ZT_REFTILE
	movei	#g2_frm,r1			; frames drawn (difference log)
	load	(r1),r0
	addq	#1,r0
	store	r0,(r1)
	.endif
	load	(r14+1),r15			; parameter block (DRAM)
	movei	#g2_par,r1			; copied to local RAM: r15 = the copy
	moveq	#P_N,r2
.pc:	load	(r15),r0
	addqt	#4,r15
	subq	#1,r2
	store	r0,(r1)
	jr	ne,.pc
	addqt	#4,r1
	movei	#g2_par,r15
	; ---- g2_check: empty tiles (g2_empty bit = 1: the 32 bytes are 0) for the tiles written
	; since the last frame (every tile after the program was loaded: g2_all). The marks of 4 tiles
	; are cleared before their data is read: a write after the read leaves its mark set.
	; Also g2_chg: the 32-byte blocks written (4 per mark long), and g2_tchg: one of them holds
	; tile data, not plane A / B names, hscroll or sprite table (gpu2dl.s: cells to redraw).
	.if	G2_LAYERS
	movei	#g2_chg,r1
	moveq	#16,r2
	moveq	#0,r0
.cz:	store	r0,(r1)				; g2_chg := 0
	addqt	#4,r1
	store	r0,(r1)
	addqt	#4,r1
	store	r0,(r1)
	addqt	#4,r1
	store	r0,(r1)
	subq	#1,r2
	jr	ne,.cz
	addqt	#4,r1
	load	(r15+P_WMASK),r1		; ranges that are not tiles, [start, end) (absolute)
	load	(r15+P_HMASK),r2
	addq	#1,r1
	addq	#1,r2
	mult	r2,r1
	shrq	#5,r1				; name table bytes: (w / 8) * (h / 8) * 2
	movei	#g2_excl,r3
	load	(r15+P_PA),r0
	store	r0,(r3)
	add	r1,r0
	addqt	#4,r3
	store	r0,(r3)
	load	(r15+P_PB),r0
	addqt	#4,r3
	store	r0,(r3)
	add	r1,r0
	addqt	#4,r3
	store	r0,(r3)
	load	(r15+P_HS),r0
	addqt	#4,r3
	store	r0,(r3)
	movei	#896,r1				; 224 lines x 4 bytes
	add	r1,r0
	addqt	#4,r3
	store	r0,(r3)
	load	(r15+P_SAT),r0
	addqt	#4,r3
	store	r0,(r3)
	movei	#640,r1				; 80 sprites x 8 bytes
	add	r1,r0
	addqt	#4,r3
	store	r0,(r3)
	movei	#g2_chg,r20			; changed bits, in step with r7
	moveq	#0,r3				; no tile changed yet
	.endif
	load	(r15+P_DIRTY),r1
	movei	#g2_all,r0
	load	(r0),r4				; all tiles?
	moveq	#0,r5
	store	r5,(r0)
	movei	#VRAM_G,r6			; data of the 4 tiles of the mark long
	movei	#g2_empty,r7			; their bits: long r7, bits r8..r8+3
	moveq	#0,r8
	movei	#512,r2
	movei	#.ck,r10
	movei	#.ckn,r11
.ck:	load	(r1),r0
	or	r4,r0
	cmpq	#0,r0
	jump	eq,(r11)
	nop
	store	r5,(r1)				; (r5 = 0) marks cleared, then the data read
	.if	G2_LAYERS
	movei	#.cx9,r12
	cmpq	#0,r3				; tile data? (not yet known to have changed)
	jump	ne,(r12)
	nop
	movei	#g2_excl,r12			; r6 inside one of the 4 ranges: not tile data
	moveq	#4,r13
.cx:	load	(r12),r16
	addqt	#4,r12
	load	(r12),r17
	addqt	#4,r12
	cmp	r16,r6				; r6 - start
	jr	mi,.cx1
	nop
	cmp	r17,r6				; r6 - end
	jr	mi,.cx9				; inside
	nop
.cx1:	subq	#1,r13
	jr	ne,.cx
	nop
	moveq	#1,r3				; tile data written
.cx9:
	.endif
	moveq	#0,r9				; empty bits of the 4 tiles
	moveq	#1,r12
	moveq	#4,r13
	move	r6,r14
	movei	#.ct,r19
.ct:	load	(r14),r16
	addqt	#4,r14
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	load	(r14),r17
	addqt	#4,r14
	or	r17,r16
	cmpq	#0,r16
	jr	ne,.cne
	nop
	or	r12,r9				; empty
.cne:	shlq	#1,r12
	subq	#1,r13
	jump	ne,(r19)
	nop
	load	(r7),r16			; bits r8..r8+3 := r9
	moveq	#15,r17
	move	r8,r18
	neg	r18
	sh	r18,r17				; (negative count: left)
	sh	r18,r9
	not	r17
	and	r17,r16
	or	r9,r16
	store	r16,(r7)
	.if	G2_LAYERS
	load	(r20),r16			; the 4 blocks changed
	not	r17
	or	r17,r16
	store	r16,(r20)
	.endif
.ckn:	addqt	#4,r1
	movei	#128,r0
	add	r0,r6
	addq	#4,r8
	btst	#5,r8				; 32: next long of bits
	jr	eq,.ck1
	nop
	moveq	#0,r8
	addqt	#4,r7
	.if	G2_LAYERS
	addqt	#4,r20
	.endif
.ck1:	subq	#1,r2
	jump	ne,(r10)
	nop
	.if	G2_LAYERS
	movei	#g2_tchg,r0
	store	r3,(r0)
	.endif
	; ---- g2_sy: the lines of each sprite, y0 << 16 | priority ($8000) | y1 (end, >= 0), so
	; that draw_sprites tests them in local RAM
	moveq	#0,r11				; high priority sprites on the screen
	moveq	#0,r12				; low ones
	load	(r15+P_NSPR),r2
	movei	#.sye,r0
	cmpq	#0,r2
	jump	eq,(r0)
	nop
	load	(r15+P_SPR),r14
	movei	#g2_sy,r3
	movei	#$7FFF,r9
	movei	#.sy,r10
.sy:	load	(r14),r4			; y0
	load	(r14+1),r5			; height
	load	(r14+4),r6			; priority
	move	r4,r7
	add	r5,r7				; y1
	jr	pl,.syp
	nop
	moveq	#0,r7
.syp:	and	r9,r7
	or	r6,r7
	shlq	#16,r4
	or	r4,r7
	store	r7,(r3)
	addqt	#4,r3
	shlq	#17,r7				; on the screen? (y1 > 0 and y0 < lines)
	jr	eq,.syl
	nop
	load	(r15+P_LINES),r5
	sharq	#16,r4				; y0
	cmp	r5,r4
	jr	pl,.syl
	nop
	btst	#15,r6
	jr	eq,.syo
	nop
	addq	#1,r11				; high
	jr	t,.syl
	nop
.syo:	addq	#1,r12				; low
.syl:	addqt	#32,r14
	subq	#1,r2
	jump	ne,(r10)
	nop
.sye:	movei	#g2_nsh,r0
	store	r11,(r0)
	addqt	#4,r0				; g2_nsl
	store	r12,(r0)
	.if	G2_LAYERS
	moveq	#OV_L1,r0			; layers: up to date (L1), then the frame from them (L2)
	.else					; when they can give it, else tile by tile (T)
	moveq	#OV_T,r0
	.endif
	movei	#ovl_run,r1
	jump	t,(r1)
	nop

;--------------------------------------------------------------------------------------------
; ovl_run: overlay r0 (OV_T / OV_L1 / OV_L2) copied to OVL_BASE unless it is there, then run.
; Uses r0-r4.
ovl_run:
	movei	#g2_ovl,r1
	load	(r1),r2
	movei	#OVL_BASE,r3
	cmp	r0,r2
	jump	eq,(r3)
	nop
	store	r0,(r1)
	shlq	#3,r0
	movei	#g2_ovt,r1
	add	r0,r1
	load	(r1),r2				; offset in the image
	addqt	#4,r1
	load	(r1),r4				; longs
	load	(r15+P_GIMG),r1
	add	r2,r1
	shrq	#1,r4
	movei	#G_HIDATA,r5
.ol:	loadp	(r1),r2
	addqt	#8,r1
	or	r2,r2				; loaded: its high long is in G_HIDATA
	load	(r5),r0
	subq	#1,r4
	store	r0,(r3)
	addqt	#4,r3
	store	r2,(r3)
	jr	ne,.ol
	addqt	#4,r3
	movei	#OVL_BASE,r3
	jump	t,(r3)
	nop

;--------------------------------------------------------------------------------------------
; draw_tile: 8 pixels of tile entry r2 (pal, hflip, index), fine row r4, at screen x r12,
; clipped to [r6,r7), transparent colour 0. Dest line r20. Return: jump (r29).
; uses r0, r2-r5, r8, r9, r25-r27 (not r30/r31: draw_sprites keeps values there)
; Fast path (the 8 pixels inside the clip): the nibbles spread into bytes and their opaque masks
; computed (no table); two longs are stored (x multiple of 4) or three (shifted), read-modify-write
; where some pixels are transparent. Otherwise (tile cut by the clip) pixel by pixel.
draw_tile:
	movei	#$7FF,r0
	move	r2,r3
	and	r0,r3
	movei	#VRAM_G,r0
	shlq	#5,r3				; tile * 32
	shlq	#2,r4
	add	r0,r3
	move	r2,r25
	add	r4,r3
	shrq	#9,r25
	load	(r3),r3				; 8 pixels, 4 bpp (external: the palette and the clip
	movei	#$30,r0				; tests are done meanwhile)
	and	r0,r25				; palette * 16
	.if	ZT_REFTILE				; test build, reference render: pixel by pixel
	movei	#g2_ref,r0
	load	(r0),r0
	movei	#.slow,r5
	cmpq	#0,r0
	jump	ne,(r5)
	nop
	.endif
	movei	#.slow,r5
	cmp	r6,r12				; x - clip0
	jump	mi,(r5)
	move	r12,r0
	addq	#8,r0
	cmp	r0,r7				; clip1 - (x + 8)
	jump	mi,(r5)
	nop
	movei	#.ret,r0
	cmpq	#0,r3				; empty row
	jump	eq,(r0)
	nop
	; hflip: the 8 nibbles in reverse order (halves, then bytes, then nibbles swapped)
	movei	#.nf,r0
	btst	#11,r2
	jump	eq,(r0)
	nop
	rorq	#16,r3
	movei	#$00FF00FF,r27
	move	r3,r0
	and	r27,r0
	shlq	#8,r0
	shrq	#8,r3
	and	r27,r3
	or	r0,r3
	movei	#$0F0F0F0F,r27
	move	r3,r0
	and	r27,r0
	shlq	#4,r0
	shrq	#4,r3
	and	r27,r3
	or	r0,r3
.nf:	; nibbles -> bytes (x | x << 8, x | x << 4, masked): A = pixels 0-3 (r0) from the high
	; half, B = pixels 4-7 (r9) from the low half; the two computed side by side
	move	r3,r9
	shrq	#16,r3
	movei	#$00FF00FF,r26
	shlq	#16,r9
	move	r3,r0
	shrq	#16,r9
	shlq	#8,r0
	move	r9,r8
	or	r3,r0
	shlq	#8,r8
	and	r26,r0
	or	r8,r9
	movei	#$0F0F0F0F,r27
	and	r26,r9
	move	r0,r3
	move	r9,r8
	shlq	#4,r3
	shlq	#4,r8
	or	r3,r0
	or	r8,r9
	and	r27,r0				; A: pixel value (0-15) in each byte
	and	r27,r9				; B
	; opaque masks: (x + $0F0F0F0F) & $10101010 has bit 4 of each byte set where the pixel is
	; not 0 (no carry between bytes: 15 + 15 < 256); >> 4, then * 255 = << 8 - itself
	movei	#$10101010,r26
	move	r0,r8
	move	r9,r4
	add	r27,r8
	add	r27,r4
	and	r26,r8
	and	r26,r4
	shrq	#4,r8
	shrq	#4,r4
	move	r8,r3
	move	r4,r5
	shlq	#8,r8
	shlq	#8,r4
	sub	r3,r8				; mask of A: $FF where opaque
	sub	r5,r4				; mask of B
	move	r25,r2				; palette * 16 in the four bytes, where opaque
	shlq	#8,r2
	or	r25,r2
	move	r2,r27
	shlq	#16,r27
	or	r27,r2
	move	r2,r3
	and	r8,r3
	and	r4,r2
	or	r3,r0
	or	r2,r9
	moveq	#3,r3
	and	r12,r3				; x & 3
	move	r12,r5
	sub	r3,r5
	add	r20,r5				; aligned destination
	movei	#.mis,r26
	cmpq	#0,r3
	jump	ne,(r26)
	nop
	; x multiple of 4: A, B -> 2 longs (a long is read first only if partly transparent)
	cmpq	#0,r8
	jr	eq,.a2
	nop
	not	r8
	cmpq	#0,r8
	jr	eq,.a1
	nop
	load	(r5),r2
	and	r8,r2
	or	r2,r0
.a1:	store	r0,(r5)
.a2:	addqt	#4,r5
	cmpq	#0,r4
	jr	eq,.b2
	nop
	not	r4
	cmpq	#0,r4
	jr	eq,.b1
	nop
	load	(r5),r2
	and	r4,r2
	or	r2,r9
.b1:	store	r9,(r5)
.b2:	jump	t,(r29)
	nop
.mis:	; x & 3 = s: 3 longs, A >> 8s | B >> 8s with the bytes shifted out carried on (r3 = 8s
	; right, r26 = 8s - 32: left by 32 - 8s). Bytes outside the 8 pixels have mask 0: kept.
	shlq	#3,r3
	move	r3,r26
	subq	#32,r26
	move	r0,r27
	sh	r3,r27
	move	r8,r25
	sh	r3,r25
	cmpq	#0,r25				; long 0
	jr	eq,.c2
	nop
	not	r25
	cmpq	#0,r25
	jr	eq,.c1
	nop
	load	(r5),r2
	and	r25,r2
	or	r2,r27
.c1:	store	r27,(r5)
.c2:	addqt	#4,r5
	sh	r26,r0
	move	r9,r27
	sh	r3,r27
	or	r27,r0
	sh	r26,r8
	move	r4,r25
	sh	r3,r25
	or	r25,r8
	cmpq	#0,r8				; long 1
	jr	eq,.d2
	nop
	not	r8
	cmpq	#0,r8
	jr	eq,.d1
	nop
	load	(r5),r2
	and	r8,r2
	or	r2,r0
.d1:	store	r0,(r5)
.d2:	addqt	#4,r5
	sh	r26,r9
	sh	r26,r4
	cmpq	#0,r4				; long 2
	jr	eq,.e2
	nop
	not	r4
	cmpq	#0,r4
	jr	eq,.e1
	nop
	load	(r5),r2
	and	r4,r2
	or	r2,r9
.e1:	store	r9,(r5)
.e2:	jump	t,(r29)
	nop
.slow:	or	r3,r3				; waits for the load: with every pixel clipped nothing
						; reads it, it could land in the next tile's r3
	moveq	#28,r26				; nibble shift
	moveq	#4,r27				; shift step (subtracted)
	btst	#11,r2
	jr	eq,.nohf
	nop
	moveq	#0,r26
	movei	#-4,r27
.nohf:
	move	r12,r8				; x
	moveq	#8,r5
	movei	#.px,r9				; loop address (r9 is free here)
.px:
	cmp	r6,r8				; x - clip0
	jr	mi,.skip
	cmp	r7,r8				; x - clip1  (flags of this cmp are used if not skipped)
	jr	pl,.skip
	move	r3,r0
	sh	r26,r0
	shlq	#28,r0
	shrq	#28,r0				; nibble
	cmpq	#0,r0
	jr	eq,.skip
	or	r25,r0
	move	r20,r2
	add	r8,r2
	storeb	r0,(r2)
.skip:
	sub	r27,r26
	subq	#1,r5
	jump	ne,(r9)
	addq	#1,r8
.ret:
	jump	t,(r29)
	nop

;--------------------------------------------------------------------------------------------
; draw_sprites: sprites of priority r24 on line r21. List entries, 8 longs:
;   +0 y0  +1 height px  +2 x0  +3 width cells  +4 priority ($8000/0)  +5 entry template
;   (pal<<13 | vflip<<12 | hflip<<11, tile bits 0)  +6 cells high  +7 first tile index
; Sprites are drawn last to first so the first one ends on top. Their priority and lines are
; tested in g2_sy (local RAM), the rest is read in the list only for the sprites on the line.
draw_sprites:
	load	(r15+P_NSPR),r10
	movei	#.ret,r0
	cmpq	#0,r10
	jump	eq,(r0)
	nop
	load	(r15+P_SPR),r11
	move	r10,r0
	shlq	#5,r0
	add	r0,r11				; end of list
	movei	#g2_sy,r1			; their lines (local: vdp_render), end of the table
	move	r10,r0
	shlq	#2,r0
	add	r0,r1
	moveq	#0,r6
	move	r23,r7				; clip to the screen
.spr:
	subq	#32,r11
	subq	#4,r1
	movei	#.nexts,r9			; (draw_tile uses r9: reloaded every sprite)
	.if	ZT_REFTILE				; test build, reference render: the tests on the list
	movei	#g2_ref,r0
	load	(r0),r0
	movei	#.snew,r3
	cmpq	#0,r0
	jump	eq,(r3)
	nop
	move	r11,r14
	load	(r14+4),r0			; priority
	cmp	r24,r0
	jump	ne,(r9)
	load	(r14),r3			; y0
	move	r21,r13
	sub	r3,r13				; row in sprite
	jump	mi,(r9)
	load	(r14+1),r0			; height
	cmp	r0,r13
	jump	pl,(r9)
	nop
	movei	#.sok,r3
	jump	t,(r3)
	nop
.snew:
	.endif
	load	(r1),r0				; y0 << 16 | priority | y1
	move	r21,r13
	move	r0,r3
	xor	r24,r3
	btst	#15,r3
	jump	ne,(r9)				; other priority
	move	r0,r3
	sharq	#16,r3				; y0
	sub	r3,r13				; row in sprite
	jump	mi,(r9)
	shlq	#17,r0
	shrq	#17,r0				; y1
	cmp	r0,r21				; y - y1
	jump	pl,(r9)
	nop
	move	r11,r14
	load	(r14+1),r0			; height
.sok:	load	(r14+5),r2			; entry template
	btst	#12,r2
	jr	eq,.nvf
	nop
	subq	#1,r0
	sub	r13,r0
	move	r0,r13				; flipped row
.nvf:
	move	r13,r4
	moveq	#7,r0
	and	r0,r4				; fine row
	shrq	#3,r13				; cell row
	load	(r14+3),r16			; width cells
	load	(r14+6),r17			; cells high
	load	(r14+7),r18			; first tile
	add	r13,r18				; tile of column 0 (not flipped)
	load	(r14+2),r12			; x
	moveq	#0,r19				; column
.col:
	move	r19,r0
	btst	#11,r2
	jr	eq,.nhf
	nop
	move	r16,r0
	subq	#1,r0
	sub	r19,r0				; mirrored column
.nhf:
	mult	r17,r0				; column * cells high
	add	r18,r0
	movei	#$7FF,r3
	and	r3,r0
	movei	#$FFFFF800,r3
	and	r2,r3
	or	r0,r3				; entry with this tile
	move	r2,r30				; keep template (no GPU interrupts: r30/r31 are free)
	move	r4,r31				; keep fine row (draw_tile shifts r4)
	move	r3,r2
	movei	#draw_tile,r0
	move	pc,r29
	jump	t,(r0)
	addq	#6,r29
	move	r30,r2
	move	r31,r4
	addq	#8,r12
	addq	#1,r19
	cmp	r16,r19
	movei	#.col,r0
	jump	ne,(r0)
	nop
.nexts:
	subq	#1,r10
	movei	#.spr,r0
	jump	ne,(r0)
	nop
	movei	#G_CMD,r14			; r14 is the command pointer elsewhere
.ret:
	jump	t,(r28)
	nop

;--------------------------------------------------------------------------------------------
	.long
g2_hn:		dc.l	0			; high priority tiles listed for pass 1
g2_all:		dc.l	1			; 1: check every tile (vdp_render g2_check)
g2_par:		ds.l	P_N			; the frame's parameter block (vdp_render)
g2_sy:		ds.l	80			; lines of each sprite (vdp_render, draw_sprites)
g2_nsh:		dc.l	0			; how many of them are on the screen: high priority
g2_nsl:		dc.l	0			; low priority (follows g2_nsh)
g2_tret:	dc.l	gpu_done		; where vdp_tiles ends
g2_ovl:		dc.l	-1			; overlay at OVL_BASE (none yet)
g2_ovt:		dc.l	OVT_OFF,(ovt_end-ovt)/4		; T: offset in the image, longs
		dc.l	OVL1_OFF,(ovl1_end-ovl1)/4	; L1
		dc.l	OVL2_OFF,(ovl2_end-ovl2)/4	; L2
		dc.l	OVL3_OFF,(ovl3_end-ovl3)/4	; L3
		dc.l	OVL4_OFF,(ovl4_end-ovl4)/4	; L4
		dc.l	OVL5_OFF,(ovl5_end-ovl5)/4	; L5
		dc.l	OVL6_OFF,(ovl6_end-ovl6)/4	; L6
	.if	G2_LAYERS
g2_chg:		ds.l	64			; blocks written since the last frame (g2_check)
g2_excl:	ds.l	8			; name tables, hscroll, sprites: [start, end) x 4
g2_tchg:	dc.l	0			; 1: tile data written
	.include "gpu2dlr.s"
	.endif
g2_empty:	ds.l	64			; bit t & 31 of long t >> 5: tile t is empty
	.if	ZT_REFTILE
g2_ref:		dc.l	0			; test build: 1 = reference render (pixel by pixel)
g2_phase:	dc.l	1			; control run (ZT_REFREF): 1 = first render of the line
g2_frm:		dc.l	0			; frames drawn since the program was loaded
	.endif
	.long
	.phrase					; (ovl_run copies phrases)
g2_res_end:
OVL_BASE	equ	g2_res_end

;--------------------------------------------------------------------------------------------
; overlays, one after the other in the image, each assembled at OVL_BASE
OVT_OFF		equ	g2_res_end-gpu_start
	.org	OVL_BASE
ovt:
	.include "gpu2d_t.s"
	.phrase
ovt_end:
	.if	ovt_end>G_HLV
	.error	"overlay T too big"
	.endif
OVL1_OFF	equ	OVT_OFF+(ovt_end-ovt)
	.if	G2_LAYERS
	.org	OVL_BASE
ovl1:
	.include "gpu2dl1.s"
	.phrase
ovl1_end:
	.if	ovl1_end>G_HLV
	.error	"overlay L1 too big"
	.endif
OVL2_OFF	equ	OVL1_OFF+(ovl1_end-ovl1)
	.org	OVL_BASE
ovl2:
	.include "gpu2dl2.s"
	.phrase
ovl2_end:
	.if	ovl2_end>G_HLV
	.error	"overlay L2 too big"
	.endif
OVL3_OFF	equ	OVL2_OFF+(ovl2_end-ovl2)
	.org	OVL_BASE
ovl3:
	.include "gpu2dl3.s"
	.phrase
ovl3_end:
	.if	ovl3_end>G_HLV
	.error	"overlay L3 too big"
	.endif
OVL4_OFF	equ	OVL3_OFF+(ovl3_end-ovl3)
	.org	OVL_BASE
ovl4:
	.include "gpu2dl4.s"
	.phrase
ovl4_end:
	.if	ovl4_end>G_HLV
	.error	"overlay L4 too big"
	.endif
OVL5_OFF	equ	OVL4_OFF+(ovl4_end-ovl4)
	.org	OVL_BASE
ovl5:
	.include "gpu2dl5.s"
	.phrase
ovl5_end:
	.if	ovl5_end>G_HLV
	.error	"overlay L5 too big"
	.endif
OVL6_OFF	equ	OVL5_OFF+(ovl5_end-ovl5)
	.org	OVL_BASE
ovl6:
	.include "gpu2dl6.s"
	.phrase
ovl6_end:
	.if	ovl6_end>G_HLV
	.error	"overlay L6 too big"
	.endif
	.else
ovl1:
ovl1_end:
ovl2:
ovl2_end:
ovl3:
ovl3_end:
ovl4:
ovl4_end:
ovl5:
ovl5_end:
ovl6:
ovl6_end:
OVL2_OFF	equ	OVL1_OFF
OVL3_OFF	equ	OVL1_OFF
OVL4_OFF	equ	OVL1_OFF
OVL5_OFF	equ	OVL1_OFF
OVL6_OFF	equ	OVL1_OFF
	.endif
