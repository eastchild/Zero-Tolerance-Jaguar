; Zero Tolerance (Jaguar) - 2D renderer, layers (docs/PLAN_2D_CALQUES.md). Included by gpu.s.
;
; Planes A and B are kept drawn into 8 bpp bitmaps of the plane size (LAYER_A / LAYER_B, pixel =
; palette line * 16 + colour, 0 where transparent). Each frame only the cells whose name entry or
; tile changed are drawn again (g2_check: g2_chg, g2_tchg). The frame is then composed by the
; blitter, one copy per line and layer at that line's scroll, in the Mega Drive order (background,
; low layers, low sprites, high layers, high sprites); the sprites are drawn by draw_sprites.
; Frames the layers cannot give (display off, window, column vscroll, a plane with both low and
; high priority cells) are drawn tile by tile (vdp_tiles); the layers are kept up to date anyway.

; layer state, L_SZ longs per plane (lay_st: A, then B)
L_NT	equ	0			; name table the layer was drawn from (absolute; 0: none)
L_SIZE	equ	1			; plane wmask << 16 | hmask it was drawn with
L_NVIS	equ	2			; cells whose tile is not empty
L_NHI	equ	3			; of those, high priority ones
L_BASE	equ	4			; the layer
L_CACHE	equ	5			; per cell: entry | visible << 16 | 1 << 17 (drawn)
L_PAR	equ	6			; byte offset of its name table in the parameter block
L_SCR	equ	7			; hscroll word offset (A 0, B 2) | VSRAM index << 8 (A 0, B 1)
L_MAJ	equ	8			; priority of the cells in the layer ($8000 / 0): the majority
L_MIN	equ	9			; bitmap (DRAM, 1 bit per cell) of the other visible cells, drawn
					; by draw_tile at their own priority (cache bit 18)
					; (longs 10, 11: gpu2dl2.s)
L_ROWS	equ	12			; 4 longs: cell rows with a visible cell since the last full
					; drawing, a bit per 2 KB of the layer (the row's first one)
L_SZ	equ	16			; longs per plane
LAY_MAXMIN equ	256			; more cells of the minority priority: frame drawn by tiles
LMIN_A	equ	$12B400			; 4096 bits
LMIN_B	equ	$12B600
LUSE_OFF equ	$800			; + L_MIN: the tiles a plane uses (64 longs, a bit per tile, as
					; g2_chg): $12BC00 (A), $12BE00 (B); set by render_cell
LTMP	equ	$12B800			; test build ZT_NODCOMP: one line (320 bytes)
	; SKEY (mem.inc): sprite cache keys: 80 x (template | first tile, w << 8 | h)
SCACHE	equ	$12C000			; sprite cache: 80 slots of 32 x 32 pixels (pitch 32), the
					; sprite at the same index of the list (L1 draws, L2 blits)

CELL_LIST equ	$0FF800			; cells L1 gives L6 to draw: layer address, cache address
CELL_MAX equ	240
LAY_LIST equ	$12B000			; changed name table blocks of a plane (DRAM, 256 longs)

