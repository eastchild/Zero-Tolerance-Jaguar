; resident part of the layer renderer (gpu.s): test comparison and state

;--------------------------------------------------------------------------------------------
	.long
lay_st:	dc.l	0,0,0,0,LAYER_A,LCACHE_A,P_PA*4,0,0,LMIN_A,0,0		; plane A
	dc.l	0,0,0,0,LAYER_B,LCACHE_B,P_PB*4,2|(1<<8),0,LMIN_B,0,0	; plane B
g2_lk:	dc.l	0				; planes left (lay_frame)
g2_ln:	dc.l	0				; cells of the plane
g2_lpw:	dc.l	0				; log2(cells per row)
g2_pl:	dc.l	0,0,0				; name table, cache, layer of the plane
g2_pa:	dc.l	0,0				; A, B: 0 empty, 1 low, 2 high
g2_sret: dc.l	0				; lay_spr's return
g2_mret: dc.l	0				; lay_min's return
g2_mg:	dc.l	0,0,0,0,0,0			; lay_min: plane geometry
g2_mx:	dc.l	0				; lay_min: x of a cell drawn twice
g2_res:	dc.l	0				; L2 address to resume at after L3 (0: none)
g2_mpl:	dc.l	0				; plane state for L3
	.if	ZT_TEST
g2_fbsv: dc.l	0				; P_FB while vdp_tiles draws the reference
	.endif

