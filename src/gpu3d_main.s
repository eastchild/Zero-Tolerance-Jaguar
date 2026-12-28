; GPU program for the 3D view, assembled on its own (build.py) and included in the 68000
; program with .incbin
	.include "JAGUAR.INC"
	.include "mem.inc"
	.if	^^defined ZT_DIAG		; -dZT_DIAG=1 (env ZT_DIAG): diagnostic build (diag.s)
	.else
ZT_DIAG	equ	0
	.endif
	.include "gpu3d.s"
