; Zero Tolerance (Jaguar) - memory map
;
; $000000-$0003FF  68000 vectors (Jaguar)
; $000400-$01FFFF  Mega Drive ROM $000400-$01FFFF, same addresses (data read by the game)
; $020000-...      program: translated game code, HAL, GPU/DSP code images, variables
; $0E0000-$0EFFFF  emulated VDP VRAM (64 KB, MD byte order)
; $100000-$1EFFFF  framebuffers
; $1F0000-$1FFFFF  Mega Drive work RAM ($FF0000-$FFFFFF), game stack at its top
; $A00000-$BFFFFF  cartridge: Mega Drive ROM copy (pointers relocated by the build)

ZRAM		equ	$1F0000		; MD $FF0000
ZROM		equ	$A00000		; MD $000000 (cartridge copy)
IDENT_END	equ	$020000		; MD ROM below this is also in DRAM at the same address
IDENT_DATA	equ	$01C000		; data from here on is read in the cartridge (a block may
					; run past IDENT_END: tools/recomp/config.py)
PROG_BASE	equ	$020000

VRAM		equ	$0E0000		; 64 KB, 64 KB aligned
OP_LIST		equ	$0F0000		; object list (32-byte aligned, 64 bytes)
OP_STOP0	equ	$0F0040		; boot stop object
OP_SHAD		equ	$000800		; 3D mode: the objects are built this much further, then copied
					; every VBlank ($0F0880-; the OP changes them while displaying)
OP_CUT		equ	$0F0078		; 3D mode: branch over the weapon below the view (just before OP_HUD)
OP_HUD		equ	$0F0080		; 3D mode: HUD objects, 32 bytes each (hud.s, HUD_NP <= 8)
HUD_SET0	equ	$0F1000		; HUD panels (8 bpp), two sets (hud.s HUD_SETSZ each)
HUD_SET1	equ	$0F7200		; >= HUD_SET0 + HUD_SETSZ (set 1 ends below DIAG_BUF)
OP_SKY		equ	$0F01A0		; 3D mode: sky (scaled, 32-byte aligned), black strips left and
OP_MSKL		equ	$0F01C0		; right of the view, frame; copied together (main.s op_copy)
OP_MSKR		equ	$0F01D0
OP_FRM		equ	$0F01E0
G2_HSC		equ	$0F0C00		; 2D: hscroll table of the frame being drawn (896 bytes, vdp.s
					; vdp_prepare)
OP_PERF		equ	$0F0180		; diagnostic build: the measurement line (scaled bitmap)
DIAG_BUF	equ	$0FE000		; diagnostic build: its pixels (8 bpp, DIAG_W x 8)

; 2D (VDP) frame: 320x224, 8 bpp through the CLUT
FB2D_W		equ	320
FB2D_H		equ	224
FB2D_SIZE	equ	FB2D_W*FB2D_H
FB2D_0		equ	$100000
FB2D_1		equ	FB2D_0+FB2D_SIZE

; 3D frames: 320x224, 16 bpp
FB3D_W		equ	320
FB3D_H		equ	224
FB3D_Y		equ	(FB3D_H-100)/2	; view row of the original's first one (its 80 rows x 1.25, centred)
HUD_Y		equ	(FB3D_H-200)/2	; HUD: first row (margin of the TV's edges; the weapon: to the bottom)
FB3D_SIZE	equ	FB3D_W*FB3D_H*2
FB3D_0		equ	$140000
FB3D_1		equ	FB3D_0+FB3D_SIZE
FB3D_2		equ	FB3D_1+FB3D_SIZE

; 2D layers (gpu2dl.s, docs/PLAN_2D_CALQUES.md): planes A / B rendered into 8 bpp bitmaps of
; the plane size (up to 1024x256 or 512x512 = 256 KB), in the 3D frames' place (unused in 2D);
; the entries they were drawn from (1 long per cell) after the 2D frames
LAYER_A		equ	$140000
LAYER_B		equ	$180000
LCACHE_A	equ	$123000		; 4096 longs
LCACHE_B	equ	$127000		; 4096 longs (ends $12B000)
SKEY		equ	$12B940		; sprite cache keys, 160 longs (gpu2dl.inc), cleared by vdp_init
G2T_ZONE	equ	$1C0000		; test builds (2D): reference frame, lines, log

STACK_TOP	equ	ZRAM+$F000	; = MD $FFF000 (the game sets it too)

; wall textures, smoothed x2 (tools/assets/textures.py bank2: 256 strips of 64 x 64 texels) in the
; cartridge; a cache of TEX_NSLOT strips in DRAM, loaded as the faces need them (r3d.s tex_get);
; sky panorama built from the game's own (r3d.s sky_col). The program (bss included) must end
; below TEX_BASE (build.py checks it).
TEX_NSLOT	equ	64
TEX_BASE	equ	$080000		; slots of 4 KB: column * 64 + row
CART_TEX	equ	$900000		; the bank in the cartridge (strip * 4096)
CART_TEXF	equ	$8FF800		; its zero flags (strip * 8): bit x & 31 of long x >> 5 =
					; pixel column x of the strip has a texel 0
; object sprites smoothed x2 (r3d.s spr_get), slots of 2 KB: above the 2D layers (LAYER_B ends
; there), free in 3D mode (test builds put G2T_ZONE here: no sprites in them)
SNDLOG		equ	$070000		; ZT_SNDLOG: YM / PSG writes (VBlank, write), 8 bytes each,
SNDLOG_N	equ	7680		; below TEX_BASE (the program and its bss must end before)
SPR_NSLOT	equ	64
SPR_CACHE	equ	$1C0000		; to $1E0000
HUD_W2X0	equ	$1E0000		; HUD panels smoothed x2 (hud.s hw_buf, the weapon): 32 KB each
HUD_W2X1	equ	$1E8000
SKY_BASE	equ	$0C0000		; sky panorama, 4 bits per pixel (r3d.s sky_col)
SKY_W		equ	1024		; columns of a turn, rows
SKY_H		equ	128
SKY_BPR		equ	(1024+272)/2	; bytes per row (its first 272 columns again at the end)
SKY_ROWS	equ	200		; with the empty rows under it (ends below VRAM)

; 2D: colours mixed in place of the checkerboards (gpu2dl6.s): their CLUT number by palette line * 256
; + colour * 16 + colour (0: none yet); how many, then for each its two colours * 2 (gpuctl.s und_clut)
UND_TAB		equ	$0FF000
UND_LIST	equ	$0FF400
UND_MAX		equ	189			; CLUT 64-252 (diag.s, r3d_sky_op use the next ones)

; GPU command words (same addresses in every GPU program: gpu.s and gpu3d.s), longs in GPU local
; RAM (the 68000 accesses them with move.l only)
G_HLV		equ	$F03FE0		; diagnostic build: half-lines per frame (525 NTSC, 625 PAL)
G_VIL		equ	$F03FE4		; diagnostic build: VBlank interrupt half-line (VI)
G_VBL		equ	$F03FE8		; diagnostic build: VBlank count (written by the VBlank ISR)
G_BUSY		equ	$F03FEC		; diagnostic build: half-lines spent drawing 3D frames (GPU)
G_DONE		equ	$F03FF0		; 3D: frame buffer of the last frame finished (0: none yet)
G_QARG		equ	$F03FF4		; 3D: queued frame (parameter block), started at the end of the
					; frame being drawn (0: none)
G_CMD		equ	$F03FF8
G_ARG		equ	$F03FFC
