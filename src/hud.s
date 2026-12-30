; Zero Tolerance (Jaguar) - in-game HUD over the full-screen 3D view.
; The dashboard of the original is gone; a few of its elements are copied from the emulated VDP
; (what the game draws there, unchanged) into small 8 bpp panels shown by the OP over the view:
;   weapon     sprites in the bottom middle of the original view, x2.5 around its bottom centre
;   inventory  sprites of the top slots (weapon, vest...), unscaled, top of the view; C turns them,
;              the one in the middle is in use (its grid is orange in the original: a frame here)
;   left/right the two counters beside the original view (plane B), x2, bottom corners
;   portrait   the commando's photo on the ID card (plane B), unscaled, above the left counter
;   map        the dashboard's radar map (plane B, its dots are sprites), unscaled, above the right
;              counter; key 1 shows / hides it (hud_mapkey)
; Before each game iteration (r3d_pace), a panel is rebuilt only if what it shows changed: the
; signature of its sources (sprite entries over it or plane cells) differs from the last one, or
; one of their tiles was written since the last check (vram_dirty holds the generation of the last
; write to each tile). It is drawn into its buffer not shown, then published: the next
; VBlank (op_refresh -> hud_op) shows it. The weapon's picture starts at its own top left corner
; (hud_org) and HW_N buffers keep the last ones: moving it (recoil) or going back to one of them (the
; steps of an animation) draws nothing, only its object changes (hud_weap). Pixel = palette line * 16
; + index (CLUT = CRAM), 0 = transparent.

	.68000

; panel: x0, y0, w, h (Mega Drive screen pixels; w multiple of 8), offset in the set (long),
; kind (low byte: 0 sprites, 1 plane B; HK_S2X: shown smoothed x2 from hw_buf, one panel
; only; HK_SEL: frame around the middle slot; HK_MAP: 4 bpp, opaque, hud_map; HK_MIX: hud_mix), OP scale (3.5 fixed point, 0 = none; of the smoothed picture), OP x, OP y (view
; pixels), columns copied (<= w, the rest stays transparent)
HK_S2X	equ	$100
HK_SEL	equ	$200
HK_MAP	equ	$400
HK_MIX	equ	$800
HP_X	equ	0
HP_Y	equ	2
HP_W	equ	4
HP_H	equ	6
HP_OFF	equ	8
HP_KIND	equ	12
HP_SC	equ	14
HP_OX	equ	16
HP_OY	equ	18
HP_CW	equ	20
HP_SIZE	equ	24
HUD_NP	equ	6
HUD_SETSZ equ	8192+9600+512+512+3072+3200 ; multiple of 16 (mem.inc HUD_SET1)
	.if	HUD_NP>8
	.error	"HUD_NP: vars.inc hud_st and mem.inc OP_HUD hold 8 panels"
	.endif

	.long
hud_panels:
	dc.w	96,56,128,64			; weapon: smoothed x2 (Scale2x, hud_s2x) then x1.25 by
	dc.l	0				; the OP (= x2.5), (160,120) -> the bottom, full width
	dc.w	HK_S2X,40,0,FB3D_H-160,128,0
	dc.w	40,0,240,40			; inventory
	dc.l	8192
	dc.w	HK_SEL,0,40,HUD_Y,240,0
	dc.w	0,68,32,16			; left counter
	dc.l	8192+9600
	dc.w	1,64,4,HUD_Y+164,32,0
	dc.w	288,68,32,16			; right counter (its last columns are the dashboard)
	dc.l	8192+9600+512
	dc.w	1,64,252,HUD_Y+164,27,0
	dc.w	196,132,48,64			; portrait: the photo of the ID card (bottom right of the
	dc.l	8192+9600+512+512		; dashboard), unscaled, above the left counter
	dc.w	HK_MIX|1,0,8,HUD_Y+98,48,0
	dc.w	104,136,80,80			; map
	dc.l	8192+9600+512+512+3072
	dc.w	HK_MAP|1,0,236,HUD_Y+82,80,0

; panel state (hud_st): buffer shown (0/1), buffer to show from the next VBlank (-1: none),
; signature of the sprites over it
; (the weapon: its number in hw_buf)
HS_CUR	equ	0
HS_PEND	equ	2
HS_SIG	equ	4
HS_N	equ	8				; rebuilds (statistics)
HS_SIZE	equ	12

hud_init:
	lea	hud_st,a0
	moveq	#HUD_NP-1,d0
.st:	clr.w	HS_CUR(a0)
	move.w	#-1,HS_PEND(a0)
	move.l	#$A5A5A5A5,HS_SIG(a0)		; never built
	lea	HS_SIZE(a0),a0
	dbf	d0,.st
	clr.w	hud_on
	st	vram_new
	lea	hs2x_bb,a0
	moveq	#HW_N-1,d0
.bb:	move.w	#-1,(a0)
	addq.l	#8,a0
	dbf	d0,.bb
	; hud_pix: two pixels of a tile (a byte) -> two pixels of a panel, by palette line; then the
	; same, exchanged (sprites flipped)
	movem.l	d2-d3/a1,-(a7)
	lea	hud_pix,a0
	lea	2048(a0),a1
	moveq	#0,d0				; palette line * 16
.tp:	moveq	#0,d1
.tb:	move.b	d1,d2
	lsr.b	#4,d2
	beq.s	.t0
	or.b	d0,d2
.t0:	moveq	#15,d3
	and.b	d1,d3
	beq.s	.t1
	or.b	d0,d3
.t1:	move.b	d2,(a0)+
	move.b	d3,(a0)+
	move.b	d3,(a1)+
	move.b	d2,(a1)+
	addq.b	#1,d1
	bne.s	.tb
	addi.w	#16,d0
	cmpi.w	#64,d0
	bne.s	.tp
	movem.l	(a7)+,d2-d3/a1
	rts

; the weapon's buffers, smoothed (32 KB each): the first two are its own, the others in the 2D frames,
; free while the 3D view is shown
HW_N	equ	6
	.long
hw_buf:	dc.l	HUD_W2X0,HUD_W2X1,FB2D_0,FB2D_0+$8000,FB2D_0+$10000,FB2D_0+$18000

;---------------------------------------------------------------------------- build
; Called before each game iteration in 3D mode.
hud_build:
	movem.l	d0-d7/a0-a6,-(a7)
	tst.b	map_on
	bne.s	.mp
	sf	map_ok				; hidden: its buffers get old
.mp:
	lea	hud_st,a5
	moveq	#HUD_NP-1,d0
.pw:	tst.w	HS_PEND(a5)
	bpl	.out				; a panel is not shown yet: next time
	lea	HS_SIZE(a5),a5
	dbf	d0,.pw
	; generations: writes from now on = d3, those since the start of the last check = d4 (one
	; made during that check may be found twice; an old mark after 255 checks: a useless rebuild)
	move.b	vram_gen,d4
	move.b	d4,d3
	addq.b	#1,d3
	bne.s	.gn
	addq.b	#1,d3				; (0: never written)
.gn:	move.b	d3,vram_gen
	bclr	#0,vram_new
	sne	hud_new				; not 0: some VRAM was written
	lea	vram_dirty,a4
	bclr	#0,hud_inval
	sne	hud_all
	; sprites in link order (hud_list .. hud_lend), without those off the left side and those of low
	; priority: they are behind the 3D view on the Mega Drive (the tower in the sky of zone 2, 32 x 16
	; sprites over the weapon's panel)
	moveq	#0,d0
	move.b	vdp_regs+5,d0
	andi.w	#$7F,d0
	btst	#0,vdp_regs+12			; H40: bit 0 of the address is ignored
	beq.s	.h32
	andi.w	#$7E,d0
.h32:	lsl.l	#8,d0
	lsl.l	#1,d0
	lea	VRAM,a2
	adda.l	d0,a2				; sprite attribute table
	lea	hud_list,a3
	moveq	#0,d5				; link
	moveq	#80-1,d6
.sat:	move.w	d5,d0
	lsl.w	#3,d0
	lea	(a2,d0.w),a0
	move.l	4(a0),d0
	bpl.s	.satn
	andi.w	#$1FF,d0
	cmpi.w	#128-32,d0
	bls.s	.satn
	move.l	a0,(a3)+
.satn:	move.b	3(a0),d5
	andi.w	#$7F,d5
	beq.s	.sate
	dbf	d6,.sat
.sate:	move.l	a3,hud_lend
	; panels
	lea	hud_panels,a1
	lea	hud_st,a5
	moveq	#HUD_NP-1,d7
.pn:	btst	#2,HP_KIND(a1)			; the map, hidden: nothing to do
	beq.s	.pn1
	tst.b	map_on
	beq	.nx
	tst.b	map_old				; or its cells are not drawn yet
	bne	.nx
.pn1:	moveq	#0,d6				; signature
	move.b	hud_all,d5			; not 0: to rebuild
	tst.b	HP_KIND+1(a1)
	bne	.plg
.spg:	clr.l	hs_sy
	clr.l	hs_sx
	clr.l	hs_chg
	lea	hud_list,a3			; the sprites over it -> hs_list
	lea	hs_list,a2
	bra.s	.hn
.hl:	movea.l	(a3)+,a0
	bsr	hud_hit
	beq.s	.hn
	move.l	a0,(a2)+
.hn:	cmpa.l	hud_lend,a3
	bne.s	.hl
	move.l	a2,hs_lend
	btst	#0,HP_KIND(a1)
	beq.s	.sg0
	bsr	hud_org				; the weapon: wherever it is
.sg0:	lea	hs_list,a3			; entry + tiles (whatever their order)
	bra.s	.sgn
.sg:	movea.l	(a3)+,a0
	move.l	(a0),d0
	clr.b	d0				; not the link
	sub.l	hs_sy,d0
	rol.l	#5,d0
	add.l	4(a0),d0
	sub.l	hs_sx,d0
	add.l	d0,d6
	move.l	d0,d1				; which tile is where: a sum alone is the same when two
	swap	d1				; sprites change places (the inventory turning)
	rol.w	#3,d1
	eor.w	d0,d1
	mulu	d1,d1
	add.l	d1,d6
	tst.b	hud_new				; no tile written
	beq.s	.sgn
	moveq	#0,d0
	move.b	2(a0),d0
	move.w	d0,d1
	andi.w	#3,d1
	addq.w	#1,d1
	lsr.w	#2,d0
	andi.w	#3,d0
	addq.w	#1,d0
	mulu	d1,d0				; tiles (consecutive)
	move.w	4(a0),d1
	movea.l	a0,a2
	move.b	d5,d2
	sf	d5
	bsr	hud_tchg
	tst.b	d5
	bne.s	.sgc
	move.b	d2,d5
	bra.s	.sgn
.sgc:	bsr	hud_mark
.sgn:	cmpa.l	hs_lend,a3
	bne.s	.sg
	bra.s	.chk
.plg:	btst	#2,HP_KIND(a1)
	bne.s	.plm
	move.b	hud_new,d0			; no cell and no tile written: as it was
	or.b	d5,d0
	beq	.nx
	bsr	hud_psig			; plane cells + tiles
	bra.s	.chk
.plm:	bsr	hud_psig
	tst.b	map_ok				; just shown again: to draw
	bne	.spg				; and the sprites over it
	st	d5
	bra	.spg
.chk:	btst	#0,HP_KIND(a1)
	beq.s	.chk1
	bsr	hud_weap
	bra.s	.nx
.chk1:	moveq	#-1,d0				; all of it to draw
	cmp.l	HS_SIG(a5),d6
	bne.s	.bld
	tst.b	d5
	beq.s	.nx
	tst.b	hud_all
	bne.s	.bld
	btst	#1,HP_KIND(a1)
	beq.s	.bld
	move.l	hs_chg,d0			; the inventory, same sprites: only those with other tiles
.bld:	move.l	d6,HS_SIG(a5)
	move.l	d0,hs_mask
	btst	#1,HP_KIND(a1)
	beq.s	.bl1
	move.l	hs_prev,d1			; and what the other buffer got last time
	or.l	d1,hs_mask
	move.l	d0,hs_prev
.bl1:	bsr	hud_panel
.nx:	lea	HP_SIZE(a1),a1
	lea	HS_SIZE(a5),a5
	dbf	d7,.pn
	move.w	#1,hud_on
.out:	movem.l	(a7)+,d0-d7/a0-a6
	rts

; hs_chg: the bit of sprite a2 over panel a1 set (hs_bit), all of them if hud_sprite would cut it in
; its slow way (nothing is erased there). Uses d0-d1.
hud_mark:
	bsr.s	hs_bit
	move.w	6(a2),d1
	andi.w	#$1FF,d1
	subi.w	#128,d1
	sub.w	HP_X(a1),d1
	bmi.s	.all
	btst	#0,d1
	bne.s	.all
	addi.w	#32,d1				; (its largest width)
	cmp.w	HP_W(a1),d1
	bgt.s	.all
	moveq	#0,d1
	bset	d0,d1
	or.l	d1,hs_chg
	rts
.all:	move.l	#-1,hs_chg
	rts
; d0 = number (0-31) of sprite a2 in a panel up to 256 pixels wide: its column
hs_bit:	move.w	6(a2),d0
	lsr.w	#3,d0
	andi.w	#31,d0
	rts

; HK_S2X panel a1: hw_new, hs_sy, hs_sx := top left corner of the sprites over it (within it),
; hw_max := their bottom right corner. Uses d0-d2, a0, a3.
hud_org:
	move.w	HP_X(a1),d1
	add.w	HP_W(a1),d1
	move.w	d1,hw_new
	move.w	HP_Y(a1),d1
	add.w	HP_H(a1),d1
	move.w	d1,hw_new+2
	clr.l	hw_max
	lea	hs_list,a3
	bra.s	.nx
.lp:	movea.l	(a3)+,a0
	moveq	#0,d2
	move.b	2(a0),d2			; size
	move.w	6(a0),d1
	andi.w	#$1FF,d1
	subi.w	#128,d1
	cmp.w	hw_new,d1
	bge.s	.mx
	move.w	d1,hw_new
.mx:	moveq	#%1100,d0
	and.w	d2,d0
	add.w	d0,d0
	addq.w	#8,d0
	add.w	d0,d1
	cmp.w	hw_max,d1
	ble.s	.my
	move.w	d1,hw_max
.my:	move.w	(a0),d1
	andi.w	#$3FF,d1
	subi.w	#128,d1
	cmp.w	hw_new+2,d1
	bge.s	.ny
	move.w	d1,hw_new+2
.ny:	andi.w	#%11,d2
	lsl.w	#3,d2
	addq.w	#8,d2
	add.w	d2,d1
	cmp.w	hw_max+2,d1
	ble.s	.nx
	move.w	d1,hw_max+2
.nx:	cmpa.l	hs_lend,a3
	bne.s	.lp
	move.w	HP_X(a1),d1
	cmp.w	hw_new,d1
	ble.s	.x0
	move.w	d1,hw_new
.x0:	add.w	HP_W(a1),d1			; (up to the panel's right edge)
	cmp.w	hw_max,d1
	bge.s	.x1
	move.w	d1,hw_max
.x1:	move.w	HP_Y(a1),d1
	cmp.w	hw_new+2,d1
	ble.s	.y0
	move.w	d1,hw_new+2
.y0:	move.w	hw_new+2,d1			; (its height at most)
	add.w	HP_H(a1),d1
	cmp.w	hw_max+2,d1
	bge.s	.y1
	move.w	d1,hw_max+2
.y1:	moveq	#0,d1
	move.w	hw_new,d1
	addi.w	#128,d1
	move.l	d1,hs_sx
	move.w	hw_new+2,d1
	addi.w	#128,d1
	swap	d1
	clr.w	d1
	move.l	d1,hs_sy
	rts

; HK_S2X panel a1 (state a5): d6 = signature of its sprites, d5.b = not 0 if a tile of them was
; written. Its picture is looked for in the buffers by its content (the game writes the steps of an
; animation in the same tiles), drawn if it is not there. Uses d0-d2, d6, a0, a2-a3.
hud_weap:
	lea	hw_sig,a0
	tst.b	hud_all				; the 2D screens have used the buffers
	beq.s	.k
	moveq	#HW_N-1,d0
.iv:	move.l	#$A5A5A5A5,(a0)+
	dbf	d0,.iv
	lea	hw_sig,a0
.k:	tst.b	d5
	bne.s	.hash
	cmp.l	hw_last,d6
	beq.s	.have
.hash:	move.l	d6,hw_last
	bsr	hw_hash
	move.l	d6,hw_key
.have:	move.l	hw_key,d6
	move.l	hw_new,d2
	lea	hw_pos,a2
	move.w	HS_CUR(a5),d0
	lsl.w	#2,d0
	cmp.l	(a0,d0.w),d6
	bne.s	.find
	cmp.l	(a2,d0.w),d2
	beq.s	.ret
	move.l	d2,(a2,d0.w)			; the picture shown has moved
	st	op_inval
.ret:	rts
.find:	moveq	#0,d1
.fl:	cmp.l	(a0,d1.w),d6
	beq.s	.swap
	addq.w	#4,d1
	cmpi.w	#4*HW_N,d1
	bne.s	.fl
	move.w	hw_next,d1			; the buffer drawn the longest ago, not the one shown
.nb:	addq.w	#4,d1
	cmpi.w	#4*2,d1
	blt.s	.ok
	cmpi.w	#1,disp_mode			; (a 2D frame can still be shown)
	bne.s	.z
	cmpi.w	#4*HW_N,d1
	blt.s	.ok
.z:	moveq	#0,d1
.ok:	cmp.w	d0,d1
	beq.s	.nb
	move.w	d1,hw_next
	move.l	d6,(a0,d1.w)
	move.l	d2,(a2,d1.w)
	move.l	a1,-(a7)			; drawn from its corner:
	lea	hw_panel,a2			; a copy of the panel, the VBlank reads the real one
	moveq	#(HP_SIZE/4)-1,d0
.cp:	move.l	(a1)+,(a2)+
	dbf	d0,.cp
	lea	hw_panel,a1
	move.l	d2,HP_X(a1)			; (x, y)
	move.w	hw_max,d0
	sub.w	HP_X(a1),d0
	move.w	d0,HP_CW(a1)
	move.w	hw_max+2,d0
	sub.w	HP_Y(a1),d0
	bgt.s	.h
	moveq	#0,d0				; no sprite
.h:	move.w	d0,HP_H(a1)
	bsr	hud_panel
	movea.l	(a7)+,a1
	rts
.swap:	move.l	d2,(a2,d1.w)
	lsr.w	#2,d1
	move.w	d1,HS_PEND(a5)
	st	op_inval
	rts

; d6 = signature of the sprites in hs_list -> with the content of their tiles. Uses d0-d1, a2-a3.
hw_hash:
	move.l	a0,-(a7)
	lea	hs_list,a3
	bra.s	.nx
.sp:	movea.l	(a3)+,a0
	moveq	#0,d0
	move.b	2(a0),d0
	move.w	d0,d1
	andi.w	#3,d1
	addq.w	#1,d1
	lsr.w	#2,d0
	andi.w	#3,d0
	addq.w	#1,d0
	mulu	d1,d0				; tiles (consecutive)
	subq.w	#1,d0
	move.w	4(a0),d1
	andi.l	#$7FF,d1
	lsl.l	#5,d1
	movea.l	#VRAM,a2
	adda.l	d1,a2
.t:	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	add.l	(a2)+,d6
	rol.l	#3,d6
	move.w	d6,d1				; (the order of the tiles counts)
	mulu	#$9E37,d1
	add.l	d1,d6
	dbf	d0,.t
.nx:	cmpa.l	hs_lend,a3
	bne.s	.sp
	movea.l	(a7)+,a0
	rts

; panel a1 (state a5, sprites hs_list) into its buffer not shown, published for the next VBlank (the
; weapon: drawn in HUD_SET0, then smoothed into the buffer hw_next). Saves everything.
hud_panel:
	movem.l	d0-d7/a0-a4,-(a7)
	moveq	#1,d5
	sub.w	HS_CUR(a5),d5			; buffer not shown
	btst	#0,HP_KIND(a1)
	beq.s	.set
	moveq	#0,d5
.set:	lea	HUD_SET0,a4
	tst.w	d5
	beq.s	.s0
	lea	HUD_SET1,a4
.s0:	btst	#2,HP_KIND(a1)
	beq.s	.s1
	bsr	hud_map
	move.w	d5,HS_PEND(a5)
	st	map_ok
	bra	.pub
.s1:	btst	#1,HP_KIND(a1)			; the inventory: only the sprites of hs_mask?
	beq.s	.all
	cmpi.l	#-1,hs_mask
	beq.s	.all
	movea.l	hs_lend,a3
	bra.s	.pan
.pas:	movea.l	-(a3),a2
	bsr	hs_bit
	move.l	hs_mask,d1
	btst	d0,d1
	beq.s	.pan
	movea.l	a2,a0
	st	hs_era
	bsr	hud_sprite
	sf	hs_era
.pan:	cmpa.l	#hs_list,a3
	bne.s	.pas
	bra	.ns
.all:	movea.l	a4,a0
	adda.l	HP_OFF(a1),a0
	move.w	HP_H(a1),d1
	btst	#0,HP_KIND(a1)
	beq.s	.ch
	cmpi.w	#64,d1				; (the weapon: a row of zeros below, for hud_s2x)
	bge.s	.ch
	addq.w	#1,d1
.ch:	mulu	HP_W(a1),d1
	lsr.l	#4,d1
	subq.w	#1,d1
	moveq	#0,d0
.cl:	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	move.l	d0,(a0)+
	dbf	d1,.cl
	tst.b	HP_KIND+1(a1)
	bne.s	.pl
	btst	#1,HP_KIND(a1)			; HK_SEL: frame, 36 x 36 pixels
	beq.s	.nf
	movea.l	a4,a0
	adda.l	HP_OFF(a1),a0
	lea	342(a0),a0			; row 1, x = 142 - 40
	move.l	#$36363636,d0			; (line 3, orange)
	moveq	#(36/4)-1,d1
.ft:	move.l	d0,(a0)+
	move.l	d0,8396(a0)			; 35 rows down
	dbf	d1,.ft
	moveq	#34-1,d1
.fs:	lea	204(a0),a0
	move.b	d0,(a0)
	lea	36(a0),a0
	move.b	d0,-1(a0)
	dbf	d1,.fs
.nf:
	movea.l	hs_lend,a3			; sprites from the last (lowest priority) to the first
	bra.s	.spn
.sp:	movea.l	-(a3),a0
	bsr	hud_sprite
.spn:	cmpa.l	#hs_list,a3
	bne.s	.sp
	bra.s	.done
.pl:	bsr	hud_plane
	btst	#3,HP_KIND(a1)
	beq.s	.done
	bsr	hud_mix
.done:	btst	#0,HP_KIND(a1)			; HK_S2X: the smoothed copy shown
	beq.s	.ns
	movea.l	a4,a0
	adda.l	HP_OFF(a1),a0
	move.w	hw_next,d5
	lea	hw_buf,a2
	movea.l	(a2,d5.w),a2
	lsr.w	#2,d5
	bsr	hud_s2x
.ns:	move.w	d5,HS_PEND(a5)
.pub:	st	op_inval
	addq.w	#1,hud_nbuild			; statistics
	addq.w	#1,HS_N(a5)
	movem.l	(a7)+,d0-d7/a0-a4
	rts

; d5.b := not 0 if one of the d0.w tiles from tile d1 (low 11 bits) was written in generation d3 or
; d4 (a4 = vram_dirty). Uses d0-d1, a0.
hud_tchg:
	andi.w	#$7FF,d1
	lea	(a4,d1.w),a0
	subq.w	#1,d0
.lp:	move.b	(a0)+,d1			; (past the last tile: other variables, harmless)
	cmp.b	d3,d1
	beq.s	.yes
	cmp.b	d4,d1
	beq.s	.yes
	dbf	d0,.lp
	rts
.yes:	st	d5
	rts

; d6 = signature, updated with the plane B cells under panel a1; d5.b := not 0 if one of their
; tiles was written in generation d3 or d4 (a4 = vram_dirty). Uses d0-d2, a0, a2.
hud_psig:
	bsr	hud_pb
	move.w	HP_X(a1),d1
	add.w	HP_CW(a1),d1
	addq.w	#7,d1
	lsr.w	#3,d1
	sub.w	d0,d1
	subq.w	#1,d1
	move.w	d1,hs_cw			; cells per row - 1
	move.w	HP_H(a1),hs_i			; rows left * 8
.row:	movea.l	a2,a0
	move.w	hs_cw,d0
.col:	move.w	(a0)+,d1
	rol.l	#5,d6
	add.w	d1,d6
	andi.w	#$7FF,d1
	move.b	(a4,d1.w),d1
	cmp.b	d3,d1
	beq.s	.yes
	cmp.b	d4,d1
	beq.s	.yes
.nc:	dbf	d0,.col
	adda.w	d2,a2
	subq.w	#8,hs_i
	bgt.s	.row
	rts
.yes:	st	d5
	bra.s	.nc

; a2 = the plane B cell at the top left corner of panel a1, d2 = bytes per cell row, d0 = its
; column. Uses d1, a0.
hud_pb:	moveq	#0,d0
	move.b	vdp_regs+4,d0
	andi.w	#7,d0
	moveq	#13,d1
	lsl.l	d1,d0
	lea	VRAM,a2
	adda.l	d0,a2				; plane B name table
	moveq	#0,d0
	move.b	vdp_regs+16,d0
	andi.w	#3,d0
	add.w	d0,d0
	lea	hud_pw,a0
	move.w	(a0,d0.w),d2
	add.w	d2,d2				; bytes per cell row
	move.w	HP_Y(a1),d0
	lsr.w	#3,d0
	mulu	d2,d0
	adda.l	d0,a2
	move.w	HP_X(a1),d0
	lsr.w	#3,d0
	move.w	d0,d1
	add.w	d1,d1
	adda.w	d1,a2				; first cell
	rts

; a0 = sprite attribute entry, a1 = panel -> d0 = 1 (Z clear) if the sprite overlaps the panel,
; else 0 (Z set). Uses d1-d2.
hud_hit:
	move.w	(a0),d1
	andi.w	#$3FF,d1
	subi.w	#128,d1				; y
	move.w	HP_Y(a1),d2
	add.w	HP_H(a1),d2
	cmp.w	d2,d1
	bge.s	.no
	moveq	#0,d0
	move.b	2(a0),d0
	andi.w	#3,d0
	addq.w	#1,d0
	lsl.w	#3,d0
	add.w	d0,d1				; y + height
	cmp.w	HP_Y(a1),d1
	ble.s	.no
	move.w	6(a0),d1
	andi.w	#$1FF,d1
	subi.w	#128,d1				; x
	move.w	HP_X(a1),d2
	add.w	HP_W(a1),d2
	cmp.w	d2,d1
	bge.s	.no
	moveq	#0,d0
	move.b	2(a0),d0
	lsr.w	#2,d0
	andi.w	#3,d0
	addq.w	#1,d0
	lsl.w	#3,d0
	add.w	d0,d1				; x + width
	cmp.w	HP_X(a1),d1
	ble.s	.no
	moveq	#1,d0
	rts
.no:	moveq	#0,d0
	rts

; one row of a cell, 4 pixels: tile bytes \b0, \b1 of row a0 -> \3(a3), by the table a5. Uses d0, d5, a6.
	.macro	HSPR4
	moveq	#0,d0
	move.b	\1(a0),d0
	add.w	d0,d0
	move.w	(a5,d0.w),d5
	swap	d5
	moveq	#0,d0
	move.b	\2(a0),d0
	add.w	d0,d0
	move.w	(a5,d0.w),d5
	tst.l	\3(a3)				; nothing there yet (nearly always)
	bne.s	.m\~
	move.l	d5,\3(a3)
	bra.s	.e\~
.m\~:	lea	\3(a3),a6
	bsr	hud_over
.e\~:
	.endm

; sprite at a0 (attribute table entry) into panel a1 of set a4, clipped: cell by cell, by the
; table hud_pix if the cell is not cut on the left or right, else pixel by pixel (put8).
; hs_era not 0: over the old picture, each cell erased first (not in the slow way: hud_mark).
; Saves everything.
hud_sprite:
	movem.l	d0-d7/a0-a6,-(a7)
	move.w	6(a0),d0
	andi.w	#$1FF,d0
	subi.w	#128,d0
	sub.w	HP_X(a1),d0
	move.w	d0,hs_x				; in the panel
	move.w	(a0),d0
	andi.w	#$3FF,d0
	subi.w	#128,d0
	sub.w	HP_Y(a1),d0
	move.w	d0,hs_y
	moveq	#0,d0
	move.b	2(a0),d0
	move.w	d0,d1
	andi.w	#3,d1
	addq.w	#1,d1
	move.w	d1,hs_ch			; cells high
	lsr.w	#2,d0
	andi.w	#3,d0
	addq.w	#1,d0
	move.w	d0,hs_cw			; cells wide
	move.w	4(a0),d3			; attributes (put8: hflip = bit 11)
	move.w	d3,d0
	andi.w	#$7FF,d0
	move.w	d0,hs_t0
	move.w	d3,d0
	andi.w	#$6000,d0			; palette line
	lsr.w	#4,d0
	move.w	d0,d2
	lsr.w	#5,d2				; * 16
	btst	#11,d3
	beq.s	.tb
	addi.w	#2048,d0
.tb:	lea	hud_pix,a5
	adda.w	d0,a5
	clr.w	hs_j
.col:	move.w	hs_j,d1				; cell column, flipped
	move.w	d1,d0
	lsl.w	#3,d0
	add.w	hs_x,d0
	cmp.w	HP_CW(a1),d0
	bge	.out
	cmpi.w	#-8,d0
	ble	.ncol
	move.w	d0,hs_cx
	btst	#11,d3
	beq.s	.nh
	neg.w	d1
	add.w	hs_cw,d1
	subq.w	#1,d1
.nh:	mulu	hs_ch,d1			; cells are column-major
	add.w	hs_t0,d1
	move.w	d1,hs_tc			; first one of the column
	clr.w	hs_i
.cell:	move.w	hs_i,d1				; cell row
	move.w	d1,d0
	lsl.w	#3,d0
	add.w	hs_y,d0
	moveq	#0,d5				; its first row in the panel
	moveq	#8,d7				; their number
	tst.w	d0
	bpl.s	.top
	sub.w	d0,d5
.top:	move.w	HP_H(a1),d4
	sub.w	d0,d4
	cmp.w	d7,d4
	bge.s	.bot
	move.w	d4,d7
.bot:	sub.w	d5,d7
	ble	.nc
	add.w	d5,d0
	mulu	HP_W(a1),d0
	movea.l	a4,a3
	adda.l	HP_OFF(a1),a3
	adda.l	d0,a3
	add.w	d5,d5
	add.w	d5,d5				; its place in the tile
	movea.w	#4,a2				; to the next one
	btst	#12,d3				; flipped
	beq.s	.nv
	neg.w	d1
	add.w	hs_ch,d1
	subq.w	#1,d1
	neg.w	d5
	addi.w	#28,d5
	movea.w	#-4,a2
.nv:	add.w	hs_tc,d1
	andi.l	#$7FF,d1
	lsl.l	#5,d1
	add.w	d5,d1
	movea.l	#VRAM,a0
	adda.l	d1,a0
	subq.w	#1,d7
	move.w	hs_cx,d1
	bmi	.slow
	btst	#0,d1				; (words at even addresses only)
	bne	.slow
	move.w	HP_CW(a1),d0
	subq.w	#8,d0
	cmp.w	d0,d1
	bgt	.slow
	adda.w	d1,a3
	tst.b	hs_era
	beq.s	.ne
	movea.l	a3,a6
	move.w	d7,d0
	moveq	#0,d1
.er:	move.l	d1,(a6)
	move.l	d1,4(a6)
	adda.w	HP_W(a1),a6
	dbf	d0,.er
.ne:	btst	#11,d3
	bne	.fl
.nf:	tst.l	(a0)
	beq.s	.nfe
	HSPR4	0,1,0
	HSPR4	2,3,4
.nfe:	adda.l	a2,a0
	adda.w	HP_W(a1),a3
	dbf	d7,.nf
	bra	.nc
.fl:	tst.l	(a0)
	beq.s	.fle
	HSPR4	3,2,0
	HSPR4	1,0,4
.fle:	adda.l	a2,a0
	adda.w	HP_W(a1),a3
	dbf	d7,.fl
	bra.s	.nc
.slow:	move.w	d7,hs_lr
	moveq	#0,d6				; columns [d6, d7)
	move.w	HP_CW(a1),d7
.sr:	move.l	(a0),d0
	move.w	hs_cx,d1
	bsr	put8
	adda.l	a2,a0
	adda.w	HP_W(a1),a3
	subq.w	#1,hs_lr
	bpl.s	.sr
.nc:	addq.w	#1,hs_i
	move.w	hs_i,d0
	cmp.w	hs_ch,d0
	blt	.cell
.ncol:	addq.w	#1,hs_j
	move.w	hs_j,d0
	cmp.w	hs_cw,d0
	blt	.col
.out:	movem.l	(a7)+,d0-d7/a0-a6
	rts
; the pixels of d5 that are not 0 -> (a6). Uses d0, d5, a6.
hud_over:
	moveq	#4-1,d0
.lp:	rol.l	#8,d5
	tst.b	d5
	beq.s	.nx
	move.b	d5,(a6)
.nx:	addq.l	#1,a6
	dbf	d0,.lp
	rts

; plane B rectangle of panel a1 into set a4 (not scrolled: the dashboard). Saves everything.
hud_plane:
	movem.l	d0-d7/a0-a3,-(a7)
	moveq	#0,d0
	move.b	vdp_regs+4,d0
	andi.w	#7,d0
	moveq	#13,d1
	lsl.l	d1,d0
	lea	VRAM,a2
	adda.l	d0,a2				; plane B name table
	moveq	#0,d0
	move.b	vdp_regs+16,d0
	andi.w	#3,d0
	add.w	d0,d0
	lea	hud_pw,a0
	move.w	(a0,d0.w),hs_cw			; plane width in cells
	move.w	HP_X(a1),d6
	move.w	d6,d7
	add.w	HP_CW(a1),d7
	clr.w	hs_i
.row:	move.w	hs_i,d0
	mulu	HP_W(a1),d0
	movea.l	a4,a3
	adda.l	HP_OFF(a1),a3
	adda.l	d0,a3
	suba.w	d6,a3				; (a3, screen x)
	move.w	HP_Y(a1),d0
	add.w	hs_i,d0				; screen row
	move.w	d0,d1
	andi.w	#7,d1
	move.w	d1,hs_lr			; line in the cell
	lsr.w	#3,d0
	mulu	hs_cw,d0
	move.w	d0,hs_cr			; first cell of the row
	move.w	d6,d0
	lsr.w	#3,d0
	move.w	d0,hs_j				; cell column
.col:	move.w	hs_j,d0
	add.w	hs_cr,d0
	add.w	d0,d0
	move.w	(a2,d0.w),d3			; cell (put8: hflip = bit 11)
	move.w	d3,d2
	lsr.w	#8,d2
	lsr.w	#1,d2
	andi.w	#$30,d2				; palette line * 16
	move.w	hs_lr,d1
	btst	#12,d3
	beq.s	.nv
	neg.w	d1
	addq.w	#7,d1
.nv:	lsl.w	#2,d1
	move.w	d3,d0
	andi.l	#$7FF,d0
	lsl.l	#5,d0
	add.w	d1,d0
	lea	VRAM,a0
	move.l	(a0,d0.l),d0
	move.w	hs_j,d1
	lsl.w	#3,d1
	bsr	put8
	addq.w	#1,hs_j
	move.w	hs_j,d0
	lsl.w	#3,d0
	cmp.w	d7,d0
	blt.s	.col
	addq.w	#1,hs_i
	move.w	hs_i,d0
	cmp.w	HP_H(a1),d0
	blt	.row
	movem.l	(a7)+,d0-d7/a0-a3
	rts
hud_pw:	dc.w	32,64,64,128

; HK_MIX panel a1 in set a4, drawn by hud_plane: the checkerboards of two colours (dithering) in one
; colour, their mean, as gpu2dl6.s does for the 2D screens (same method, same tables, explained
; there). shortcut: flipped cells are left as they are (the photo has none). Saves everything.
hud_mix:
	movem.l	d0-d7/a0-a6,-(a7)
	bsr	hud_pb
	movea.l	a4,a3
	adda.l	HP_OFF(a1),a3
	moveq	#7,d0				; the first cell starts left of / above the panel:
	and.w	HP_X(a1),d0			; hs_x, hs_y = where the cell is in it
	suba.w	d0,a3
	neg.w	d0
	move.w	d0,hs_x
	moveq	#7,d1
	and.w	HP_Y(a1),d1
	move.w	d1,d0
	mulu	HP_W(a1),d0
	suba.w	d0,a3
	neg.w	d1
	move.w	d1,hs_y
.cy:	movem.l	d2/a2-a3,-(a7)
	move.w	hs_x,-(a7)
.cx:	move.w	(a2)+,d3
	move.w	d3,d0
	andi.w	#$1800,d0
	bne	.nc
	move.w	d3,d0
	andi.l	#$7FF,d0
	lsl.l	#5,d0
	movea.l	#VRAM,a0
	adda.l	d0,a0				; its rows
	andi.w	#$6000,d3
	lsr.w	#5,d3
	lea	UND_TAB,a6
	adda.w	d3,a6				; its palette line's table
	lea	hm_c,a5				; blocks of the rows j, j + 1
	moveq	#0,d7
	moveq	#7-1,d6
	move.l	(a0)+,d0
.pair:	move.l	(a0)+,d2
	move.l	d0,d4
	lsl.l	#4,d4
	move.l	d2,d5
	lsl.l	#4,d5
	eor.l	d0,d5				; 0: a = a
	eor.l	d4,d0				; 0: a = b
	eor.l	d2,d4				; 0: b = b
	or.l	d5,d4
	move.l	d4,d5				; nibble not 0 -> its bit 0
	lsr.l	#1,d5
	or.l	d5,d4
	move.l	d4,d5
	lsr.l	#2,d5
	or.l	d5,d4
	move.l	d0,d5
	lsr.l	#1,d5
	or.l	d5,d0
	move.l	d0,d5
	lsr.l	#2,d5
	or.l	d5,d0
	not.l	d4
	and.l	d4,d0
	andi.l	#$11111110,d0
	move.l	d0,(a5)+
	or.l	d0,d7
	move.l	d2,d0
	dbf	d6,.pair
	tst.l	d7
	beq	.nc
	lea	-32(a0),a0
	lea	hm_c,a5				; (hm_c + 28, + 32: 0)
	move.l	a3,-(a7)
	moveq	#0,d7				; S(j - 1)
	moveq	#0,d6				; c(j - 1)
.row:	move.l	a5,d3				; its row in the panel
	subi.l	#hm_c,d3
	lsr.w	#2,d3
	add.w	hs_y,d3
	move.w	d3,hs_i
	move.l	(a5)+,d4
	move.l	(a5),d0
	or.l	d6,d0
	move.l	d4,d6
	move.l	d4,d5
	lsl.l	#4,d5
	or.l	d5,d0
	move.l	d4,d5
	lsr.l	#4,d5
	or.l	d5,d0
	and.l	d4,d0				; S(j)
	move.l	d0,d4
	or.l	d7,d4				; blocks over this row
	move.l	d0,d7
	move.l	(a0)+,d2			; the row
	tst.l	d4
	beq	.nr
	move.w	hs_i,d3
	cmp.w	HP_H(a1),d3			; (unsigned: above it too)
	bcc	.nr
	move.l	d4,d0
	lsl.l	#4,d0
	sub.l	d4,d0				; every bit of their left column
	move.l	d4,d5
	lsr.l	#4,d5
	or.l	d5,d4				; pixels to change
	move.l	d2,d5				; the other colour
	lsl.l	#4,d5
	and.l	d0,d5
	not.l	d0
	move.l	d2,d3
	lsr.l	#4,d3
	and.l	d0,d3
	or.l	d3,d5
	moveq	#8-1,d1
.px:	rol.l	#4,d2
	rol.l	#4,d5
	rol.l	#4,d4
	btst	#0,d4
	beq.s	.np
	moveq	#7,d3
	sub.w	d1,d3
	add.w	hs_x,d3
	cmp.w	HP_W(a1),d3
	bcc.s	.np
	moveq	#15,d3
	and.w	d2,d3
	beq.s	.np
	lsl.w	#4,d3
	moveq	#15,d0
	and.w	d5,d0
	beq.s	.np
	or.w	d0,d3
	move.b	(a6,d3.w),d0
	bne.s	.put
	bsr.s	.new
	beq.s	.np
.put:	move.b	d0,(a3)
.np:	addq.l	#1,a3
	dbf	d1,.px
	subq.l	#8,a3
.nr:	adda.w	HP_W(a1),a3
	cmpa.l	#hm_c+32,a5
	bne	.row
	movea.l	(a7)+,a3
.nc:	addq.l	#8,a3
	addq.w	#8,hs_x
	move.w	hs_x,d0
	cmp.w	HP_W(a1),d0
	blt	.cx
	move.w	(a7)+,hs_x
	movem.l	(a7)+,d2/a2-a3
	adda.w	d2,a2
	move.w	HP_W(a1),d0
	lsl.w	#3,d0
	adda.w	d0,a3
	addq.w	#8,hs_y
	move.w	hs_y,d0
	cmp.w	HP_H(a1),d0
	blt	.cy
	st	cram_chg			; the mixed colours to load (hud_clut)
	movem.l	(a7)+,d0-d7/a0-a6
	rts
; a new pair d3 (a * 16 + b) of table a6 -> d0 = its colour (Z set: none left)
.new:	movem.l	d1-d3/a0,-(a7)
	lea	UND_LIST,a0
	move.l	(a0),d1
	cmpi.w	#UND_MAX,d1
	bcc.s	.full
	move.l	a6,d2
	subi.l	#UND_TAB,d2
	lsr.w	#4,d2				; palette line * 16
	move.w	d2,d0
	swap	d2
	move.w	d0,d2
	move.w	d3,d0
	lsr.w	#4,d0
	swap	d2
	or.w	d0,d2				; a
	swap	d2
	andi.w	#15,d3
	or.w	d3,d2				; b
	add.l	d2,d2
	addq.w	#1,d1
	add.w	d1,d1
	add.w	d1,d1
	move.l	d2,(a0,d1.w)
	lsr.w	#2,d1
	move.l	d1,(a0)				; (then the count: the VBlank reads them)
	lsl.w	#4,d3
	or.w	d0,d3				; b, a
	moveq	#63,d0
	add.w	d1,d0
	move.b	d0,(a6,d3.w)
	movem.l	(a7),d1-d3/a0
	move.b	d0,(a6,d3.w)
	bra.s	.nw
.full:	moveq	#0,d0
.nw:	movem.l	(a7)+,d1-d3/a0
	tst.b	d0
	rts

; HK_MAP panel a1 into set a4, 4 bpp: its cells, then the sprites over it. The game draws the map
; with palette line 3 only, whole tiles not flipped, 8 x 8 sprites. Saves everything.
MAP_BPR	equ	40
hud_map:
	movem.l	d0-d7/a0-a3,-(a7)
	bsr	hud_pb
	subi.w	#2*80/8,d2			; to the next cell row
	movea.l	a4,a3
	adda.l	HP_OFF(a1),a3
	moveq	#(80/8)-1,d7
.row:	moveq	#(80/8)-1,d6
.cell:	move.w	(a2)+,d0
	andi.l	#$7FF,d0
	lsl.l	#5,d0
	movea.l	#VRAM,a0
	adda.l	d0,a0
	move.l	(a0)+,(a3)+
	move.l	(a0)+,36(a3)			; (MAP_BPR further, each time)
	move.l	(a0)+,76(a3)
	move.l	(a0)+,116(a3)
	move.l	(a0)+,156(a3)
	move.l	(a0)+,196(a3)
	move.l	(a0)+,236(a3)
	move.l	(a0)+,276(a3)
	dbf	d6,.cell
	lea	7*MAP_BPR(a3),a3
	adda.w	d2,a2
	dbf	d7,.row
	movea.l	hs_lend,a3			; sprites from the last (lowest priority) to the first
	bra.s	.nsp
.sp:	movea.l	-(a3),a0
	move.b	2(a0),d0
	andi.b	#15,d0
	bne.s	.nsp				; not a dot
	bsr.s	.dot
.nsp:	cmpa.l	#hs_list,a3
	bne.s	.sp
	movem.l	(a7)+,d0-d7/a0-a3
	rts
; the 8 x 8 sprite at a0, clipped. Uses d0-d7/a0/a2.
.dot:	move.w	6(a0),d4
	andi.w	#$1FF,d4
	subi.w	#128,d4
	sub.w	HP_X(a1),d4			; x (> -8) + 8: column of 8 pixels, shift
	addq.w	#8,d4
	move.w	d4,d3
	lsr.w	#3,d4
	andi.w	#7,d3
	lsl.w	#2,d3
	move.w	(a0),d5
	andi.w	#$3FF,d5
	subi.w	#128,d5
	sub.w	HP_Y(a1),d5			; y
	move.w	4(a0),d0
	andi.l	#$7FF,d0
	lsl.l	#5,d0
	movea.l	#VRAM,a0
	adda.l	d0,a0
	moveq	#8-1,d7
.dr:	move.l	(a0)+,d0
	beq.s	.dn
	cmpi.w	#80,d5				; (negative: large)
	bcc.s	.dn
	move.w	d5,d1
	mulu	#MAP_BPR,d1
	movea.l	a4,a2
	adda.l	HP_OFF(a1),a2
	adda.l	d1,a2
	adda.w	d4,a2
	adda.w	d4,a2
	adda.w	d4,a2
	adda.w	d4,a2				; the long on the right of the dot
	move.l	d0,d6
	lsr.l	d3,d0
	tst.w	d4				; its left part, if it is in the panel
	beq.s	.dl
	subq.l	#4,a2
	bsr.s	.put
	addq.l	#4,a2
.dl:	cmpi.w	#80/8,d4
	bcc.s	.dn
	moveq	#32,d1
	sub.w	d3,d1
	lsl.l	d1,d6				; (32: nothing left)
	move.l	d6,d0
	bsr.s	.put
.dn:	addq.w	#1,d5
	dbf	d7,.dr
	rts
; (a2) := the pixels of d0 that are not 0. Uses d1-d2.
.put:	move.l	d0,d1
	lsr.l	#1,d1
	or.l	d0,d1
	move.l	d1,d2
	lsr.l	#2,d2
	or.l	d2,d1
	andi.l	#$11111111,d1			; 1 per pixel, then its 4 bits
	move.l	d1,d2
	lsl.l	#4,d1
	sub.l	d2,d1
	not.l	d1
	and.l	(a2),d1
	or.l	d0,d1
	move.l	d1,(a2)
	rts

; VBlank, 3D mode: key 1 shows / hides the map. Uses d0.
hud_mapkey:
	move.l	jag_pad,d0
	btst	#KEY_1,d0
	sne	d0
	cmp.b	map_key,d0
	beq.s	.ret
	move.b	d0,map_key
	beq.s	.ret				; released
	not.b	map_on
	st	op_inval
.ret:	rts

; the game is about to draw the cells of the radar map (recomp/config.py): Z clear = not now, it is
; hidden; asked for again (-$7148) until it is shown.
map_skip:
	tst.w	r3d_alive
	beq.s	.draw
	tst.b	map_on
	bne.s	.draw
	move.w	#1,A6B-$7148
	st	map_old
	tst.b	map_old
	rts
.draw:	sf	map_old
	cmp.w	d0,d0
	rts

; pixel \n of the 4 just read by hud_s2x (.mix): its corners. Uses d3-d6.
	.macro	S2XPIX	n
	move.b	\n-4(a3),d3			; a
	move.b	\n-4(a5),d4			; d
	cmp.b	d3,d4
	beq.s	.e\~
	move.b	\n-5(a4),d5			; c
	move.b	\n-3(a4),d6			; b
	cmp.b	d5,d6
	beq.s	.e\~
	cmp.b	d5,d3
	bne.s	.a\~
	move.b	d3,2*\n(a1)
.a\~:	cmp.b	d6,d3
	bne.s	.b\~
	move.b	d3,2*\n+1(a1)
.b\~:	cmp.b	d5,d4
	bne.s	.c\~
	move.b	d4,2*\n(a6)
.c\~:	cmp.b	d6,d4
	bne.s	.e\~
	move.b	d4,2*\n+1(a6)
.e\~:
	.endm

; Scale2x of the weapon's picture at a0 (8 bpp, panel a1: HP_CW x HP_H, rows of HP_W) into a2 (rows of
; 2 HP_W), buffer number d5, as r3d.s spr_s2x: pixel p, neighbours a (up), b (right), c (left), d (down):
; the 4 pixels are p if a = d or b = c, else top-left a if c = a, top-right a if a = b, bottom-left d if
; d = c, bottom-right d if b = d. Only the bounding box of the picture is written, from an even row, all
; of it (what the object shows, hud_op): hs2x_bb of the buffer := rows y0, y1, groups of 4 pixels g0, g1.
; Rows above / below the picture repeat its edge rows. Saves everything.
hud_s2x:
	movem.l	d0-d7/a0-a6,-(a7)
	move.w	HP_W(a1),hs2x_w
	lea	hs2x_bb,a4
	lsl.w	#3,d5
	adda.w	d5,a4
	move.w	HP_CW(a1),d3
	addq.w	#3,d3
	lsr.w	#2,d3				; groups
	; the box, from its edges
	movea.l	a0,a5
	moveq	#-1,d7				; y0
.y0:	addq.w	#1,d7
	cmp.w	HP_H(a1),d7
	bge.s	.empty
	bsr.s	.rowz
	adda.w	hs2x_w,a5
	beq.s	.y0
	move.w	HP_H(a1),d6			; y1
	move.w	d6,d0
	mulu	hs2x_w,d0
	lea	(a0,d0.l),a5
.y1:	subq.w	#1,d6
	suba.w	hs2x_w,a5
	bsr.s	.rowz
	beq.s	.y1
	moveq	#-1,d5				; g0
.g0:	addq.w	#1,d5
	move.w	d5,d0
	bsr.s	.colz
	beq.s	.g0
	move.w	d3,d4				; g1
.g1:	subq.w	#1,d4
	move.w	d4,d0
	bsr.s	.colz
	beq.s	.g1
	move.w	d7,(a4)
	move.w	d6,2(a4)
	bra.s	.some
.empty:	move.l	#-1,(a4)			; the one phrase shown
	clr.l	(a2)+
	clr.l	(a2)+
	bra	.out
; Z set if row a5 is empty. Uses d2, a3.
.rowz:	movea.l	a5,a3
	move.w	d3,d2
	subq.w	#1,d2
.rz:	tst.l	(a3)+
	bne.s	.rr
	dbf	d2,.rz
.rr:	rts
; Z set if the groups d0 of rows d7 to d6 are empty. Uses d0-d2, a3.
.colz:	move.w	d7,d2
	mulu	hs2x_w,d2
	add.w	d0,d0
	add.w	d0,d0
	lea	(a0,d2.l),a3
	adda.w	d0,a3
	move.w	d6,d2
	sub.w	d7,d2
.cz:	tst.l	(a3)
	bne.s	.rr
	adda.w	hs2x_w,a3
	dbf	d2,.cz
	rts
.some:	move.w	d5,4(a4)
	move.w	d4,6(a4)
	sub.w	d5,d4
	move.w	d4,hs2x_ng			; groups - 1
	move.w	d6,hs2x_y1
	andi.w	#-2,d7
	move.w	d7,hs2x_y
	mulu	hs2x_w,d7
	add.w	d5,d5
	add.w	d5,d5
	adda.l	d7,a0
	adda.w	d5,a0				; first group
	add.l	d7,d7
	add.l	d7,d7
	adda.l	d7,a2
	adda.w	d5,a2
	adda.w	d5,a2
.row:	movea.l	a0,a4				; this row
	movea.l	a0,a3				; the one above
	tst.w	hs2x_y
	beq.s	.r0
	suba.w	hs2x_w,a3
.r0:	movea.l	a0,a5				; the one below
	cmpi.w	#63,hs2x_y
	beq.s	.r1
	adda.w	hs2x_w,a5
.r1:	movea.l	a2,a1				; the two rows written
	movea.l	a2,a6
	adda.w	hs2x_w,a6
	adda.w	hs2x_w,a6
	move.w	hs2x_ng,d7
.grp:	move.l	(a3)+,d0
	move.l	(a4)+,d1
	move.l	(a5)+,d2
	cmp.l	d0,d2
	bne	.mix
	tst.l	d1
	beq.s	.zero
	movep.l	d1,0(a1)
	movep.l	d1,1(a1)
	movep.l	d1,0(a6)
	movep.l	d1,1(a6)
	addq.l	#8,a1
	addq.l	#8,a6
	dbf	d7,.grp
	bra.s	.nrow
.zero:	move.l	d1,(a1)+
	move.l	d1,(a1)+
	move.l	d1,(a6)+
	move.l	d1,(a6)+
	dbf	d7,.grp
.nrow:	adda.w	hs2x_w,a0
	adda.w	hs2x_w,a2
	adda.w	hs2x_w,a2
	adda.w	hs2x_w,a2
	adda.w	hs2x_w,a2
	addq.w	#1,hs2x_y
	move.w	hs2x_y,d0
	cmp.w	hs2x_y1,d0
	ble	.row
.out:	movem.l	(a7)+,d0-d7/a0-a6
	rts
.mix:	movep.l	d1,0(a1)
	movep.l	d1,1(a1)
	movep.l	d1,0(a6)
	movep.l	d1,1(a6)
	S2XPIX	0
	S2XPIX	1
	S2XPIX	2
	S2XPIX	3
	addq.l	#8,a1
	addq.l	#8,a6
	dbf	d7,.grp
	bra	.nrow

; 8 pixels d0.l (high nibble first) at x d1.w, row (a3, x), palette bits d2.b,
; horizontally flipped if bit 11 of d3; only columns [d6, d7), index 0 skipped. Uses d0-d1, d4-d5.
put8:
	tst.l	d0
	beq.s	.ret
	moveq	#8-1,d5
	btst	#11,d3
	bne.s	.fl
.nf:	rol.l	#4,d0
	move.b	d0,d4
	andi.b	#15,d4
	beq.s	.n1
	cmp.w	d6,d1
	blt.s	.n1
	cmp.w	d7,d1
	bge.s	.n1
	or.b	d2,d4
	move.b	d4,(a3,d1.w)
.n1:	addq.w	#1,d1
	dbf	d5,.nf
	rts
.fl:	move.b	d0,d4
	lsr.l	#4,d0
	andi.b	#15,d4
	beq.s	.n2
	cmp.w	d6,d1
	blt.s	.n2
	cmp.w	d7,d1
	bge.s	.n2
	or.b	d2,d4
	move.b	d4,(a3,d1.w)
.n2:	addq.w	#1,d1
	dbf	d5,.fl
.ret:	rts

;---------------------------------------------------------------------------- display
; VBlank, 3D mode: CLUT := CRAM if it changed. Uses d0-d4/a0-a2.
hud_clut:
	bclr	#0,cram_chg
	beq.s	.ret
	st	r3d_palchg			; the 3D view's colours too (r3d_kick)
	st	op_inval			; (r3d_sky_op changes one CLUT entry)
	lea	cram,a0
	lea	CLUT,a1
	lea	md2rgb,a2
	moveq	#64-1,d4
.clut:	move.w	(a0)+,d0
	bsr	md_rgb16
	move.w	d0,(a1)+
	dbf	d4,.clut
	lea	clut_cur,a0
	bra	und_clut
.ret:	rts

; VBlank, 3D mode, object list to rebuild: publish the new panels, write the HUD objects (OP_HUD,
; chained, the last one to OBJ_STOP; into the copy, op_refresh). d2 = view XPOS, d3 = view YPOS
; (half-lines). Returns d1 = first object to link the frame to (OBJ_STOP if none). Uses d0-d7/a0-a2.
hud_op:
	lea	hud_st,a0			; publish
	moveq	#HUD_NP-1,d0
.pb:	move.w	HS_PEND(a0),d4
	bmi.s	.pn
	move.w	d4,HS_CUR(a0)
	move.w	#-1,HS_PEND(a0)
.pn:	lea	HS_SIZE(a0),a0
	dbf	d0,.pb
	move.l	#OBJ_STOP,d1
	tst.w	hud_on
	beq	.ret
	move.l	a3,-(a7)
	; objects, last panel first (each links to the one written before it)
	lea	hud_panels+(HP_SIZE*HUD_NP),a1	; (rmac: no operator precedence)
	lea	hud_st+(HS_SIZE*HUD_NP),a3
	lea	OP_HUD+OP_SHAD+(32*HUD_NP),a0
	moveq	#HUD_NP-1,d7
.obj:	lea	-HP_SIZE(a1),a1
	lea	-HS_SIZE(a3),a3
	lea	-32(a0),a0
	btst	#2,HP_KIND(a1)
	beq.s	.vis
	tst.b	map_on				; the map, hidden or not drawn yet: no object
	beq	.nobj
	tst.b	map_ok
	beq	.nobj
.vis:	movem.l	d2-d3/d7,-(a7)
	move.l	#HUD_SET0,d0
	tst.w	HS_CUR(a3)
	beq.s	.b0
	move.l	#HUD_SET1,d0
.b0:	add.l	HP_OFF(a1),d0			; data
	add.w	HP_OX(a1),d2			; xpos
	move.w	HP_OY(a1),d4
	add.w	d4,d4
	add.w	d4,d3				; ypos (half-lines)
	moveq	#0,d4
	move.w	HP_H(a1),d4			; height
	moveq	#0,d5
	move.w	HP_W(a1),d5
	btst	#0,HP_KIND(a1)			; HK_S2X: the smoothed copy, twice the size
	beq	.n2x
	move.w	HS_CUR(a3),d6			; (hud_weap: its buffer)
	lsl.w	#2,d6
	lea	hw_buf,a2
	move.l	(a2,d6.w),d0
	; only its bounding box (hs2x_bb: rows, groups of 4 pixels = a phrase once smoothed): the OP
	; keeps the bus while it reads a line, empty or not
	lea	hs2x_bb,a2
	adda.w	d6,a2
	adda.w	d6,a2
	moveq	#1,d4				; nothing drawn: one empty phrase
	moveq	#8,d5
	move.w	(a2),d6				; y0
	bmi	.n2x
	andi.w	#-2,d6				; even: the picture starts on a whole view row
	move.w	2(a2),d4
	sub.w	d6,d4
	addq.w	#1,d4
	add.w	d4,d4				; rows
	move.w	HS_CUR(a3),d7
	lsl.w	#2,d7
	lea	hw_pos,a2			; where the weapon is, x 2.5 from the panel's corner
	adda.w	d7,a2
	move.w	(a2)+,d5
	sub.w	HP_X(a1),d5
	muls	#5,d5
	asr.w	#1,d5
	add.w	d5,d2
	move.w	(a2),d7
	sub.w	HP_Y(a1),d7
	muls	#5,d7				; (YPOS: half-lines)
	add.w	d7,d3
	addq.w	#4,d3				; two view rows lower, cut by OP_CUT: the emulators do not
	lea	hs2x_bb,a2			; agree on the last rows of a scaled object (floor seen under it)
	move.w	HS_CUR(a3),d7
	lsl.w	#3,d7
	adda.w	d7,a2
	move.w	6(a2),d5
	sub.w	4(a2),d5
	addq.w	#1,d5
	lsl.w	#3,d5
	move.w	d6,d7				; view rows skipped: 2 y0 * 1.25 (YPOS: half-lines)
	mulu	#5,d7
	add.w	d7,d3
	move.w	HP_W(a1),d7
	add.w	d7,d7
	add.w	d6,d6
	mulu	d6,d7
	add.l	d7,d0
	moveq	#0,d6
	move.w	4(a2),d6			; columns skipped: 8 g0 * 1.25
	move.w	d6,d7
	mulu	#10,d7
	add.w	d7,d2
	lsl.l	#3,d6
	add.l	d6,d0
.n2x:	lsr.w	#3,d5				; phrases (8 bpp)
	moveq	#0,d6
	move.w	HP_SC(a1),d6
	move.l	#O_DEPTH8,a2
	move.l	#1<<15,d7			; TRANS
	btst	#2,HP_KIND(a1)			; HK_MAP: opaque, palette line 3 (INDEX = line * 8)
	beq.s	.d8
	move.l	#O_DEPTH4,a2
	lsr.w	#1,d5
	move.l	#3<<9,d7
.d8:	bsr	op_bmp
	btst	#0,HP_KIND(a1)
	beq.s	.nw
	andi.l	#$F003FFFF,12(a0)		; DWIDTH: the whole picture's
	moveq	#0,d1
	move.w	HP_W(a1),d1
	lsl.l	#8,d1				; / 8 * 2 << 18
	lsl.l	#8,d1
	or.l	d1,12(a0)
.nw:	move.l	a0,d1				; the next one links here
	subi.l	#OP_SHAD,d1
	movem.l	(a7)+,d2-d3/d7
.nobj:	dbf	d7,.obj
	move.l	d3,d1				; OP_CUT, before the weapon (the first object): below the view
	addi.w	#(2*FB3D_H)-1,d1		; (VC > YPOS, CC = 2), branch to the next one
	lsl.l	#3,d1
	ori.l	#((((OP_HUD+32)>>3)&$FF)<<24)|(2<<14)|BRANCHOBJ,d1
	move.l	#(OP_HUD+32)>>11,OP_CUT
	move.l	d1,OP_CUT+4
	move.l	#OP_CUT,d1
	movea.l	(a7)+,a3
.ret:	rts
