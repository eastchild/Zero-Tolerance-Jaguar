; GPU program for the 2D (VDP) picture, assembled on its own (build.py) and included in the
; 68000 program with .incbin
	.include "JAGUAR.INC"
	.include "mem.inc"
	.if	^^defined ZT_TEST		; -dZT_TEST=1 (env ZT_TEST): test build, each frame drawn
	.else					; twice (layers, tiles) and compared (tools/fbcmp.py --2d)
ZT_TEST	equ	0
	.endif
	.if	^^defined ZT_REFTILE		; -dZT_REFTILE=1 (env ZT_REFTILE, with ZT_TEST): the tile
	.else					; renderer's own test instead, each line drawn pixel by pixel
ZT_REFTILE	equ	0			; then with the fast paths (fbcmp.py --2d --tile); no layers
	.endif
	.if	^^defined ZT_NODCOMP		; 0 (default): transparent layers by the blitter (DCOMPEN
	.else					; with DSTEN: without it BigPEmu erased the background);
ZT_NODCOMP	equ	0			; 1 (env ZT_NODCOMP): merged by the GPU (slower)
	.endif
	.if	^^defined ZT_SPRGPU		; -dZT_SPRGPU=1 (env ZT_SPRGPU): sprites drawn by the GPU
	.else					; (draw_sprites) instead of the sprite cache + blitter
ZT_SPRGPU	equ	0
	.endif
	.if	^^defined ZT_FILLALL		; -dZT_FILLALL=1 (env ZT_FILLALL): background always filled
	.else					; (no opaque copy of the first layer)
ZT_FILLALL	equ	0
	.endif
	.if	^^defined ZT_SPRPIX		; -dZT_SPRPIX=1 (env ZT_SPRPIX): sprite blits pixel by pixel
	.else					; (no phrase alignment)
ZT_SPRPIX	equ	0
	.endif
G2_SPRBLT	equ	(1-ZT_NODCOMP)*(1-ZT_SPRGPU)	; sprites from the cache by the blitter
	.if	^^defined ZT_NOLAYERS		; -dZT_NOLAYERS=1 (env ZT_NOLAYERS): tile renderer only
	.else
ZT_NOLAYERS	equ	0
	.endif
	.if	^^defined ZT_DIAG
	.else
ZT_DIAG	equ	0
	.endif
	.if	^^defined ZT_REFREF		; -dZT_REFREF=1 (env ZT_REFREF): test build control run,
	.else					; the reference render compared with itself
ZT_REFREF	equ	0
	.endif
	.include "gpu.s"
