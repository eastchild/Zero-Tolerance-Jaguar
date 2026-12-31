; Zero Tolerance (Jaguar) - HAL variables (bss, cleared at boot)

hal_val:	ds.l	1		; value of the last hal_rd / to write with hal_wr
fatal_code:	ds.l	1
fatal_info:	ds.l	1
fatal_pc:	ds.l	1
jag_pad:	ds.l	1
md_pad:		ds.w	1
io_th1:		ds.b	1
		ds.b	1
gpu_busy:	ds.w	1
frames_done:	ds.w	1		; GPU frames shown (statistics)
fb_drawing:	ds.l	1
bg_index:	ds.w	1
bg_next:	ds.w	1

; VDP
vdp_regs:	ds.b	32
vdp_wptr:	ds.l	1		; VRAM | address: the VDP address is its low word
vdp_addr	equ	vdp_wptr+2
vdp_inc:	ds.w	1		; register 15
vdp_fastw:	ds.w	1		; 1: data writes go straight to VRAM (code 1, no fill)
vdp_code:	ds.w	1
vdp_pend:	ds.w	1
vdp_fill:	ds.w	1
cram:		ds.w	64
clut_cur:	ds.w	64		; the same in RGB16 (vdp_data_w1); just after cram: r3d_enter
vsram:		ds.w	40
clut_next:	ds.w	64
md2rgb:		ds.w	512
md2rgbw:	ds.w	2048		; the same, by the colour word itself (offset 0000 BBB0 GGG0 RRR0)
	.long
vdp_par:	ds.l	32		; GPU parameter block
g2_hlist:	ds.l	4*128		; GPU 2D: high priority tiles of the line being drawn
vram_dirty:	ds.b	2048		; per 32-byte VRAM block: vram_gen (1-255) when last written,
					; 0 = not since the GPU last checked whether that tile is
					; empty (2D, gpu.s g2_empty)
	.long
disp_cache:	ds.l	2*128		; hal.s dispatch_find
SPEC_N		equ	133
spec_tab:	ds.l	SPEC_N		; raywalk.s: routine of each special cell type
RAY_NSEEN	equ	256
ray_sp:		ds.l	1		; end of ray_sl
ray_sl:		ds.w	3*RAY_NSEEN	; cells emptied for the rest of the view: address, value
ray_step:	ds.w	1		; columns between two rays
ray_end:	ds.w	1		; last column of the faces the ray recorded
ray_col:	ds.w	1		; column of the probe ray
ray_miss:	ds.w	1		; column of the last probe that failed ($7FFF: none)
ray_hit:	ds.b	1		; the ray stopped on the cell -$7188
ray_probe:	ds.b	1		; probe ray: draws and records nothing
ray_nop:	ds.b	1		; no probe rays in this view
		ds.b	1
	.long				; (the GPU reads the next ones)
spr_raw:	ds.l	2*80		; SAT entries spr_list was made from (vdp_sprites)
spr_list:	ds.l	8*80

z80ram:		ds.b	$2000

; 3D view (r3d.s)
r3d_c1x:	ds.w	1
r3d_c1y:	ds.w	1
r3d_c2x:	ds.w	1
r3d_c2y:	ds.w	1
r3d_nf:		ds.w	1
r3d_camx:	ds.w	1
r3d_camy:	ds.w	1
r3d_cama:	ds.w	1
r3d_camc:	ds.w	1
r3d_cams:	ds.w	1
r3d_views:	ds.w	1
r3d_alive:	ds.w	1		; VBlanks left in 3D mode
r3d_vblk:	ds.w	1		; VRAM view area ($0020-$281F) halves blank (vdp.s vdp_dma_68k)
tex_owner:	ds.w	TEX_NSLOT	; texture cache (r3d.s tex_get): strip in each slot (-1: none)
tex_stamp:	ds.w	TEX_NSLOT	; r3d_views when the slot was last used
tex_map:	ds.b	256		; slot + 1 of each strip (0: not loaded)
tex_zero:	ds.b	TEX_NSLOT	; the slot's strip has holes ($FF)
tex_nz:		ds.w	1		; how many of them
tex_nload:	ds.w	1		; strips loaded (statistics)
spr_src:	ds.l	SPR_NSLOT	; sprite cache (r3d.s spr_get): graphics in each slot (0: none)
spr_stamp:	ds.w	SPR_NSLOT	; r3d_views when the slot was last used
spr_nconv:	ds.w	1		; sprites smoothed (statistics)
spr_wcol:	ds.w	1		; sprite being smoothed (spr_step): columns left (0: none),
spr_idle:	ds.w	1		; r3d_views when there was nothing to smooth
spr_wslot:	ds.w	1		; its slot, its graphics
spr_wkey:	ds.l	1
spr_grid:	ds.b	34*34		; spr_unpack: the sprite unpacked, 1 byte per pixel, border repeated
		.even
r3d_cur:	ds.w	1		; slot of the current view (-1: none)
r3d_prev:	ds.w	1		; slot of the previous view (-1: none)
r3d_period:	ds.w	1		; VBlanks between the last two views
r3d_gu0:	ds.w	1		; slots read by the GPU frame being drawn (-1: none)
r3d_gu1:	ds.w	1
r3d_gq0:	ds.w	1		; slots read by the frame queued (-1: none)
r3d_gq1:	ds.w	1
r3d_qd:		ds.w	1		; a frame is queued (G_QARG), not started yet
r3d_now:	ds.w	1		; r3d_kick: 1 = start the frame now, 0 = queue it
r3d_hold:	ds.w	1		; .b: r3d_pace is at work, r3d_alive does not count down
r3d_blk:	ds.w	1		; parameter block of the last frame sent (0/1)
r3d_skyline:	ds.w	1		; palette line of the sky panorama
r3d_skyreq:	ds.w	1		; sky to rebuild (sky_build)
r3d_nsky:	ds.w	1		; statistics: sky builds started
r3d_camh:	ds.w	1		; height of the eye in the view being recorded
ray_far:	ds.w	1		; length of the rays, cells (r3d_begin)
spr_far:	ds.w	1		; objects farther than this are not shown
spr_items:	ds.w	40*5		; items in view (the game's list, $10A2, longer)
r3d_sdh:	ds.w	1		; r3d_kick: height of the frame - that of its sprites, * 16
r3d_same:	ds.b	1		; r3d_kick: not 0: the previous view's faces can be used too
		ds.b	1
r3d_skycnt:	ds.w	1		; sky cell columns left to build
r3d_skycx:	ds.w	1		; next one
	.long
r3d_skymap:	ds.l	1		; game's sky map pointer it was built from
r3d_skysrc:	ds.l	1		; same, Jaguar address
r3d_skyxy:	ds.w	2		; sky column and row at the top left of the view (r3d_kick)
op_first:	ds.l	2		; 3D mode: branch to the first object (main.s op_refresh)
r3d_skyrows:	ds.w	1		; view rows down to the last one of sky (r3d_palbg)
r3d_zview:	ds.w	1		; last view that had a wall with holes
r3d_fbsky:	ds.l	3		; same for the frame in FB3D_0 / FB3D_1 / FB3D_2
gpu_prog:	ds.w	1		; GPU program loaded: 0 = 2D (gpu.s), 1 = 3D (gpu3d.s)
	.long
r3d_tcur:	ds.l	1		; jag_vbl when the current view was stored
r3d_tick:	ds.l	1		; jag_vbl of the last game iteration (r3d_pace)
r3d_faces:	ds.b	R3D_FREC*R3D_MAXF	; view being recorded
r3d_sprs:	ds.b	16*R3D_MAXS
r3d_gspr:	ds.b	16*R3D_MAXS	; sprites sorted far to near, for the GPU
r3d_ns:		ds.w	1
		ds.w	1
r3d_dv:		ds.b	DV_SIZE		; doors of the view being recorded
r3d_dcell:	ds.l	R3D_MAXD	; their cells
r3d_va:		ds.l	1		; r3d_kick: slot of the current view, of the previous one
r3d_vb:		ds.l	1
r3d_dt:		ds.w	1		; doors: VBlanks since the current view (r3d_doort)
r3d_dmove:	ds.b	1		; one was still on its way in the last frame
		ds.b	1
r3d_slots:	ds.b	R3D_NSLOT*SLOT_SIZE	; finished views
r3d_fullsky:	ds.l	1		; r3d_skyxy and r3d_views of the last frame drawn with the camera
r3d_full:	ds.w	1		; at the current view (r3d_kick)
		.even
		.long
r3d_par:	ds.l	32		; GPU parameter block (gpu3d.s Q_*): scratch set built
					; by r3d_kick, sent by r3d_post as a copy in r3d_blocks
r3d_pbs:	ds.b	2*R3D_PB	; palettes and background (r3d_palbg), two sets
r3d_bgkey:	ds.b	80		; the game's background they were made from
r3d_pb:		ds.w	1		; set in use (0/1)
r3d_palchg:	ds.b	1		; palette changed: make them again
		ds.b	1
r3d_blocks:	ds.b	2*R3D_BLK	; the two frames that can be in flight
r3d_lastblk:	ds.l	1		; block of the last frame sent
fb_queued:	ds.l	1		; frame buffer of the queued frame
	.phrase
r3d_cols:	ds.b	32*320		; GPU column buffer

; diagnostic build (diag.s)
	.if	ZT_DIAG
diag_st:	ds.w	1		; boot stage reached (1-5)
diag_hl:	ds.w	1		; half-lines per frame
diag_hz:	ds.w	1		; frames per second
diag_t1:	ds.l	1		; VBlank count at the start of the second measured
diag_vi:	ds.w	1		; VBlank interrupt half-line
diag_lfd:	ds.w	1		; counters at the last measurement
diag_lv:	ds.w	1
diag_f:		ds.w	1		; measures: frames shown, game iterations, 68000 waiting %,
diag_g:		ds.w	1		; GPU drawing %
diag_c:		ds.w	1
diag_p:		ds.w	1
diag_a:		ds.w	1		; I2S samples per second / 100
	.long
diag_la:	ds.l	1		; dsp.s i2s_count at the last measurement
diag_idle:	ds.l	1		; half-lines the 68000 spent waiting (stop in r3d_pace)
diag_li:	ds.l	1
diag_lb:	ds.l	1
diag_t0:	ds.l	1
	.endif

; HUD (hud.s)
		.even
zs_regs:	ds.w	7		; snd.s: the Z80 registers between VBlanks (A, F, BC, DE, HL,
zs_alt:		ds.w	4		; IX, IY), then the alternate set (A', F', BC', DE', HL')
snd_bank:	ds.w	1		; Z80 bank register (9 bits: A15-A23)
snd_wi:		ds.w	1		; ring write index (68000)
snd_dac_go:	ds.w	1		; samples started (the DSP plays a new one when it changes)
	.long				; (the DSP reads and writes longs: aligned)
snd_dac_addr:	ds.l	1		; sample: cartridge address, bytes, bytes left (until the DSP
snd_dac_len:	ds.l	1		; reports it), mode (4: once, 5: looped)
snd_dac_left:	ds.l	1
snd_logn:	ds.l	1		; ZT_SNDLOG: writes logged
snd_sp:		ds.l	1		; stack before a main loop pass (snd_vbl check)
snd_spdif:	ds.l	1		; stack found after a bad pass
snd_spbad:	ds.w	1		; bad passes
	.long
snd_ring:	ds.l	SND_RING	; YM2612 / PSG writes for the DSP
op_last:	ds.l	1		; object list op_refresh showed last (gpu2dl5.s)
vdp_vbs:	ds.b	1		; VBlank since the last status read (vdp.s)
snd_dac_mode:	ds.b	1
snd_dac_busy:	ds.b	1		; a sample started, its end not yet seen
snd_rst:	ds.b	1		; Z80 reset released
snd_on:		ds.b	1		; the driver runs
snd_held:	ds.b	1		; the game holds the Z80 bus
snd_part:	ds.b	1		; the game is sending a command in several parts (recomp/config.py PRE)
vbl_in:		ds.b	1			; main.s: in the VBlank interrupt (the next one: list refresh only)
vbl_late:	ds.b	1			; VBlanks whose sound and game parts are still to do
gm_mask:	ds.b	1			; the game masks the interrupts (recomp/config.py): list refresh only
gm_late:	ds.b	1			; a VBlank came meanwhile (main.s vbl_unmask)
vbl_behind:	ds.b	1			; the interrupt came late: the object list is copied, not built
vram_gen:	ds.b	1		; generation of the VRAM writes: changed by each hud_build
vram_new:	ds.b	1		; VRAM written since the last hud_build (not the sprite table)
hud_new:	ds.b	1		; the same, as hud_build found it
map_old:	ds.b	1		; radar map: its cells were not drawn, it was hidden (map_skip)
cram_chg:	ds.b	1		; CRAM written since the CLUT was last loaded from it (3D)
hud_inval:	ds.b	1		; bit 0: every panel to rebuild (3D mode entered)
op_inval:	ds.b	1		; 3D mode: the object list changes (else: copied, op_refresh)
snd_ymreg:	ds.b	1		; YM2612 address latched, its part
snd_ympart:	ds.b	1
map_on:		ds.b	1		; the map is wanted (hud.s hud_mapkey)
map_ok:		ds.b	1		; drawn since
map_key:	ds.b	1		; key 1 held
		.even
save_buf:	ds.b	12		; save.s: the saved password (9 characters, 0, magic slot)
save_done:	ds.b	1		; save.s: restored at power on already
save_clr:	ds.b	1		; save.s: clear keys held
hud_st:		ds.b	12*8		; panel states (HS_SIZE * HUD_NP, HUD_NP <= 8)
hs2x_bb:	ds.w	4*6		; hud_s2x: per buffer (HW_N), box of its picture (y0, y1, g0, g1; y0 < 0:
					; nothing)
hw_sig:		ds.l	6		; weapon panel, per buffer: signature of its picture, and where
hw_pos:		ds.l	6		; it is shown (x, y: Mega Drive screen)
hw_last:	ds.l	1		; hud_weap: signature of its sprites last time, then with the
hw_key:		ds.l	1		; content of their tiles
hw_next:	ds.w	1		; buffer drawn last * 4
hw_new:		ds.l	1		; hud_build: place of the picture now (top left corner)
hw_max:		ds.l	1		; and its bottom right corner
hw_panel:	ds.b	24		; hud_weap: the panel (HP_SIZE) as drawn
hs_sy:		ds.l	1		; hw_new as the sprite entries have it (y << 16, x; + 128)
hs_sx:		ds.l	1
hs2x_w:		ds.w	1		; hud_s2x: bytes per row, row, last row, groups per row - 1
hs2x_y:		ds.w	1
hs2x_y1:	ds.w	1
hs2x_ng:	ds.w	1
hud_pix:	ds.w	2*4*256		; hud_sprite: 2 pixels of a tile -> 2 of a panel (hud_init)
hud_lend:	ds.l	1		; end of hud_list
hm_c:		ds.l	9		; hud_mix: blocks of a cell (the last two: 0)
hud_list:	ds.l	80		; sprite attribute entries in link order
hs_list:	ds.l	80		; those over the panel being checked or drawn
hs_lend:	ds.l	1		; its end
hs_chg:		ds.l	1		; hud_build: sprites of the panel with tiles written (hs_bit)
hs_prev:	ds.l	1		; the inventory: those drawn last time
hs_mask:	ds.l	1		; hud_panel: those to draw (the inventory; -1: all)
hs_era:		ds.w	1		; hud_sprite: erase first
hud_on:		ds.w	1		; panels built at least once
hud_all:	ds.w	1		; hud_build: high byte not 0 = every panel to rebuild
hud_nbuild:	ds.w	1		; panels rebuilt (statistics)
hs_x:		ds.w	1
hs_y:		ds.w	1
hs_cw:		ds.w	1
hs_ch:		ds.w	1
hs_cx:		ds.w	1
hs_tc:		ds.w	1
hs_t0:		ds.w	1
hs_i:		ds.w	1
hs_j:		ds.w	1
hs_cr:		ds.w	1
hs_lr:		ds.w	1

