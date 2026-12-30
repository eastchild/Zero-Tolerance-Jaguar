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
	.if	^^defined ZT_DIAG
	.else
ZT_DIAG	equ	0
	.endif
	.if	^^defined ZT_REFREF		; -dZT_REFREF=1 (env ZT_REFREF): test build control run,
	.else					; the reference render compared with itself
ZT_REFREF	equ	0
	.endif
	.include "gpu.s"
