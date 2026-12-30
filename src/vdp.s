; Zero Tolerance (Jaguar) - Mega Drive VDP emulation (68000 side).
; VRAM/CRAM/VSRAM/registers are kept in DRAM; the GPU draws the picture from them (gpu.s).
; Entry points are called by hw_read_w / hw_write_w with a0 = port address (even) and may
; use d0-d2/a0-a1 only (anything else is saved).

	.68000

vdp_init:
	lea	VRAM,a0
	move.w	#$10000/4-1,d0
	moveq	#0,d1
.c:	move.l	d1,(a0)+
	dbf	d0,.c
	lea	vram_dirty,a0			; every tile to check
	move.w	#2048/4-1,d0
	moveq	#-1,d1
.dm:	move.l	d1,(a0)+
	dbf	d0,.dm
	lea	SKEY,a0			; no sprite cached (RAM keeps old values: rule 10)
	move.w	#160-1,d0
	moveq	#0,d1
.sk:	move.l	d1,(a0)+
	dbf	d0,.sk
	lea	spr_raw,a0			; no sprite converted (vdp_sprites)
	move.w	#2*80-1,d0
	moveq	#-1,d1
.sr:	move.l	d1,(a0)+
	dbf	d0,.sr
	move.b	#1,vram_gen
	move.b	#2,vdp_regs+15
	move.w	#2,vdp_inc
	move.l	#VRAM,vdp_wptr
	rts

;---------------------------------------------------------------------------- fast entries
; Called by the translated code when the port is known at compile time. The value is in
; hal_val (right-aligned). Every register and the CCR are preserved.
hal_vdpd_w:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	tst.w	vdp_fastw
	ble.s	.slow
	btst	#0,vdp_wptr+3
	bne.s	.slow
	movem.l	d0/a0,-(a7)
	movea.l	vdp_wptr,a0
	move.w	hal_val+2,(a0)
	move.w	a0,d0				; VRAM offset: tile written (data first, then
	lsr.w	#5,d0				; the mark: see gpu.s g2_check)
	lea	vram_dirty,a0
	move.b	vram_gen,(a0,d0.w)
	st	vram_new
	move.w	vdp_inc,d0
	add.w	d0,vdp_wptr+2
	movem.l	(a7)+,d0/a0
	move.w	(a7)+,sr
	rts
.slow:	movem.l	d0-d2/a0-a1,-(a7)
	move.w	hal_val+2,d0
	bsr	vdp_data_w
	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	rts

hal_vdpd_l:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	tst.w	vdp_fastw
	beq	.slow
	btst	#0,vdp_wptr+3
	bne	.slow
	movem.l	d0-d1/a0,-(a7)
	move.w	vdp_inc,d0
	movea.l	vdp_wptr,a0
	move.w	hal_val,(a0)
	move.w	a0,d1
	add.w	d0,vdp_wptr+2
	movea.l	vdp_wptr,a0
	move.w	hal_val+2,(a0)
	add.w	d0,vdp_wptr+2
	lsr.w	#5,d1				; tiles written (both words)
	move.w	a0,d0
	lsr.w	#5,d0
	lea	vram_dirty,a0
	move.b	vram_gen,(a0,d1.w)
	move.b	vram_gen,(a0,d0.w)
	st	vram_new
	movem.l	(a7)+,d0-d1/a0
	move.w	(a7)+,sr
	rts
.slow:	movem.l	d0-d2/a0-a1,-(a7)
	move.w	hal_val,d0
	bsr	vdp_data_w
	move.w	hal_val+2,d0
	bsr	vdp_data_w
	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	rts

; the game leaves the 3D view for a 2D screen (VRAM cleared, or display off for the map): the view would
; stay a few VBlanks with the colours of that screen. Nothing shown until its first frame.
r3d_off:
	clr.w	r3d_alive
	cmpi.w	#1,disp_mode
	bne.s	.n3
	move.w	#2,disp_mode
	move.w	#0,BG
.n3:	rts

; $1F62C, $9E8 (recomp/config.py REPLACE), before every 2D screen: VRAM cleared, address already 0 and step 2.
; Word by word through hal_vdpd_w: 3 s of black. Ends as the loop: address back to 0, d0.w = -1.
vram_zero:
	bsr	r3d_off
	movem.l	d1-d3/a0,-(a7)
	lea	VRAM,a0
	moveq	#0,d1				; as vram_tiles: 256 bytes, then their marks
	move.l	#256,d2
	moveq	#0,d3
.blk:	move.w	sr,-(a7)
	ori.w	#$0700,sr
	moveq	#256/16-1,d0
.z:	move.l	d3,(a0)+
	move.l	d3,(a0)+
	move.l	d3,(a0)+
	move.l	d3,(a0)+
	dbf	d0,.z
	bsr	vram_mark
	move.w	(a7)+,sr
	add.w	d2,d1
	bne.s	.blk
	moveq	#-1,d0
	movem.l	(a7)+,d1-d3/a0
	rts

; Tiles of the 2D screens (REPLACE): d1.w + 1 longs from a0 to VRAM.
; Ends as the loop: a0 advanced, d1.w = -1.
vram_tiles:
	movem.l	d2/a1,-(a7)
	tst.w	vdp_fastw			; as hal_vdpd_l; step 2, and not past the end of VRAM:
	beq.s	.one				; or one by one
	btst	#0,vdp_wptr+3
	bne.s	.one
	cmpi.w	#2,vdp_inc
	bne.s	.one
	moveq	#0,d2
	move.w	d1,d2
	addq.l	#1,d2
	lsl.l	#2,d2				; bytes
	add.w	vdp_wptr+2,d2
	bcs.s	.one
	; 256 bytes at a time with the interrupts masked: a frame started between the data and its marks
	; would draw the new tiles as the old ones
.blk:	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movea.l	vdp_wptr,a1
	move.l	d1,-(a7)
	cmpi.w	#64-1,d1
	bls.s	.last
	moveq	#64-1,d1
.last:	moveq	#1,d2
	add.w	d1,d2
	add.w	d2,d2
	add.w	d2,d2				; bytes
.c:	move.l	(a0)+,(a1)+
	dbf	d1,.c
	moveq	#0,d1
	move.w	vdp_wptr+2,d1
	bsr	vram_mark
	add.w	d2,vdp_wptr+2
	move.l	(a7)+,d1
	move.w	(a7)+,sr
	subi.w	#64,d1
	bcc.s	.blk
.end:	move.w	#-1,d1
	movem.l	(a7)+,d2/a1
	rts
.one:	move.l	(a0)+,hal_val
	bsr	hal_vdpd_l
	dbf	d1,.one
	bra.s	.end

; sky of the original view (REPLACE $1592): 16 cells, one per row, from a0 (256 bytes apart) to VRAM d4.w
; (128 bytes apart). Not in vram_new: no panel shows them. Uses d0-d1.
plane_col:
	movem.l	d2/a0-a2,-(a7)
	moveq	#0,d0
	move.w	d4,d0
	lea	VRAM,a1
	adda.l	d0,a1
	lsr.w	#5,d0
	lea	vram_dirty,a2
	adda.w	d0,a2
	move.b	vram_gen,d2
	moveq	#16-1,d1
.lp:	move.w	(a0),(a1)
	move.b	d2,(a2)
	lea	256(a0),a0
	lea	128(a1),a1
	addq.l	#128/32,a2
	dbf	d1,.lp
	movem.l	(a7)+,d2/a0-a2
	rts

; title screen (recomp/config.py REPLACE), at every frame: 8 "move.l (a0)+,(a4)" to CRAM. As
; hal_vdpd_l, but a0 advanced.
vdp_cram8:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a1-a2,-(a7)
	move.w	vdp_addr,d1
	andi.w	#$7E,d1
	moveq	#$0F,d0
	and.w	vdp_code,d0
	cmpi.w	#3,d0				; not CRAM, step 2, 16 colours before its end: one by one
	bne.s	.gen
	cmpi.w	#2,vdp_inc
	bne.s	.gen
	cmpi.w	#$60,d1
	bhi.s	.gen
	lea	cram,a1
	adda.w	d1,a1
	lea	md2rgbw,a2
	move.l	#$0EEE0EEE,d2
	moveq	#8-1,d1
.lp:	move.l	(a0)+,d0
	and.l	d2,d0
	cmp.l	(a1)+,d0
	beq.s	.eq
	move.l	d0,-4(a1)
	move.w	(a2,d0.w),clut_cur-cram-2(a1)
	swap	d0
	move.w	(a2,d0.w),clut_cur-cram-4(a1)
	st	cram_chg			; (as in vdp_data_w1)
.eq:	dbf	d1,.lp
	addi.w	#32,vdp_addr
	bra.s	.end
.gen:	moveq	#8-1,d1
.gl:	move.l	(a0)+,hal_val
	bsr	hal_vdpd_l
	dbf	d1,.gl
.end:	movem.l	(a7)+,d0-d2/a1-a2
	move.w	(a7)+,sr
	rts

; the same screen's scroll table at a0: 208 words d0 (the title), then for 120 lines the light on the
; floor: d2 -= d0, d3 -= d4, words (d2 >> 4) & ~1 and (d3 >> 4) | 1. The original's registers after
; them are not used.
title_flat:
	move.w	d0,d1
	swap	d1
	move.w	d0,d1
	moveq	#208/8-1,d7
.lp:	move.l	d1,(a0)+
	move.l	d1,(a0)+
	move.l	d1,(a0)+
	move.l	d1,(a0)+
	dbf	d7,.lp
	rts
title_floor:
	moveq	#12,d7				; x 4096: the integer part in the high word
	asl.l	d7,d0
	asl.l	d7,d4
	asl.l	d7,d2
	asl.l	d7,d3
	move.l	#$FFFEFFFE,d6
	moveq	#120/4-1,d7
.lp:	.rept	4
	sub.l	d0,d2
	sub.l	d4,d3
	move.l	d3,d5
	swap	d5
	move.l	d2,d1
	move.w	d5,d1
	and.l	d6,d1
	addq.l	#1,d1
	move.l	d1,(a0)+
	.endr
	dbf	d7,.lp
	rts

hal_vdpc_w:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	move.w	hal_val+2,d0
	bsr	vdp_ctrl_w
	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	rts

hal_vdpc_l:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	move.l	hal_val,d0
	move.l	d0,d1
	swap	d1				; first word
	move.w	d1,d2
	rol.w	#2,d2
	andi.w	#3,d2				; CD1-0 (2: a register)
	tst.w	vdp_pend
	bne	.two
	cmpi.w	#2,d2
	beq.s	.pair
	move.w	d0,a0				; an address and its code, both words at once
	andi.w	#$3FFF,d1
	andi.w	#3,d0
	ror.w	#2,d0				; A15-14
	or.w	d0,d1
	move.w	d1,vdp_addr
	move.w	a0,d0
	lsr.w	#2,d0
	andi.w	#$3C,d0				; CD5-2
	or.w	d0,d2
	move.w	d2,vdp_code
	bsr	vdp_coded
	bra.s	.done
.pair:	move.l	d0,d2				; two registers at once (not the step)
	andi.l	#$C000,d2
	cmpi.w	#$8000,d2
	bne.s	.two
	lea	vdp_regs,a0
	lsr.w	#8,d1
	andi.w	#$1F,d1
	move.w	d0,d2
	lsr.w	#8,d2
	andi.w	#$1F,d2
	cmpi.w	#15,d1
	beq.s	.two
	cmpi.w	#15,d2
	beq.s	.two
	cmpi.w	#24,d1
	bcc.s	.two
	cmpi.w	#24,d2
	bcc.s	.two
	move.b	hal_val+1,(a0,d1.w)
	move.b	d0,(a0,d2.w)
	clr.w	vdp_code
	clr.w	vdp_fastw
	bra.s	.done
.two:	move.w	hal_val,d0
	bsr	vdp_ctrl_w
	move.w	hal_val+2,d0
	bsr	vdp_ctrl_w
.done:	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	rts

hal_vdps_w:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	bsr	vdp_status_r
	move.w	d0,hal_val+2
	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	rts

; recompute vdp_fastw from the code and the fill state (uses d1)
vdp_upd_fast:
	move.w	vdp_code,d1
	andi.w	#$0F,d1
	cmpi.w	#1,d1
	bne.s	.no
	tst.w	vdp_fill
	bne.s	.no
	move.w	#1,vdp_fastw
	rts
.no:	clr.w	vdp_fastw
	rts

;---------------------------------------------------------------------------- read
; a0 = $C00000-$C0001E. Returns d0.w.
vdp_port_rw:
	move.l	a0,d1
	andi.w	#$1E,d1
	cmpi.w	#4,d1
	bcs.s	vdp_data_r
	cmpi.w	#8,d1
	bcs.s	vdp_status_r
	cmpi.w	#$10,d1
	bcs.s	vdp_hv_r
	moveq	#0,d0
	rts

vdp_status_r:
	clr.w	vdp_pend
	move.w	#$3600,d0			; FIFO empty, ...
	tst.b	is_ntsc
	bne.s	.n
	ori.w	#1,d0				; PAL
.n:	tst.b	vdp_vbs			; a VBlank since the last read: seen once (the VBlank
	bne.s	.vbs			; interrupt, sound driver included, can outlast the blanking)
	move.w	VC,d1
	andi.w	#$7FF,d1
	cmp.w	a_vdb,d1
	bcs.s	.vb
	cmp.w	a_vde,d1
	bcs.s	.novb
.vb:	ori.w	#$0008,d0			; vertical blanking
.novb:	rts
.vbs:	sf	vdp_vbs
	ori.w	#$0008,d0
	rts

vdp_hv_r:
	move.w	VC,d0
	andi.w	#$7FF,d0
	sub.w	a_vdb,d0
	lsr.w	#1,d0				; lines
	lsl.w	#8,d0
	move.w	HC,d1
	lsr.w	#2,d1
	move.b	d1,d0
	rts

vdp_data_r:
	clr.w	vdp_pend
	move.w	vdp_code,d1
	andi.w	#$0F,d1
	moveq	#0,d0
	move.w	vdp_addr,d2
	tst.w	d1
	beq.s	.vram
	cmpi.w	#8,d1
	beq.s	.cram
	cmpi.w	#4,d1
	beq.s	.vsram
	rts
.vram:	lea	VRAM,a1
	andi.l	#$FFFE,d2
	move.w	(a1,d2.l),d0
	bra.s	.inc
.cram:	lsr.w	#1,d2
	andi.w	#63,d2
	add.w	d2,d2
	lea	cram,a1
	move.w	(a1,d2.w),d0
	bra.s	.inc
.vsram:	lsr.w	#1,d2
	cmpi.w	#40,d2
	bcc.s	.inc
	add.w	d2,d2
	lea	vsram,a1
	move.w	(a1,d2.w),d0
.inc:	move.b	vdp_regs+15,d1
	ext.w	d1
	andi.w	#$FF,d1
	add.w	d1,vdp_addr
	rts

;---------------------------------------------------------------------------- write
; a0 = port, d0.w = value
vdp_port_ww:
	move.l	a0,d1
	andi.w	#$1E,d1
	cmpi.w	#4,d1
	bcs	vdp_data_w
	cmpi.w	#8,d1
	bcs.s	vdp_ctrl_w
	rts					; HV counter, PSG ($11, byte), debug: ignored

vdp_ctrl_w:
	tst.w	vdp_pend
	bne.s	.second
	move.w	d0,d1
	andi.w	#$C000,d1
	cmpi.w	#$8000,d1
	bne.s	.first
	; register write
	move.w	d0,d1
	lsr.w	#8,d1
	andi.w	#$1F,d1
	cmpi.w	#24,d1
	bcc.s	.ret
	lea	vdp_regs,a1
	move.b	d0,(a1,d1.w)
	clr.w	vdp_code			; a register write resets the code
	cmpi.w	#15,d1
	bne.s	.nr15
	moveq	#0,d1
	move.b	d0,d1
	move.w	d1,vdp_inc
.nr15:	bra	vdp_upd_fast
.ret:	rts
.first:
	move.w	d0,d1
	andi.w	#$3FFF,d1
	move.w	vdp_addr,d2
	andi.w	#$C000,d2
	or.w	d1,d2
	move.w	d2,vdp_addr
	move.w	d0,d1
	rol.w	#2,d1
	andi.w	#3,d1				; CD1-0
	move.w	vdp_code,d2
	andi.w	#$3C,d2
	or.w	d1,d2
	move.w	d2,vdp_code
	move.w	#1,vdp_pend
	bra	vdp_upd_fast
.second:
	clr.w	vdp_pend
	move.w	d0,d1
	andi.w	#3,d1
	ror.w	#2,d1				; A15-14
	move.w	vdp_addr,d2
	andi.w	#$3FFF,d2
	or.w	d1,d2
	move.w	d2,vdp_addr
	move.w	d0,d1
	lsr.w	#2,d1
	andi.w	#$3C,d1				; CD5-2
	move.w	vdp_code,d2
	andi.w	#3,d2
	or.w	d1,d2
	move.w	d2,vdp_code
vdp_coded:					; address and code (d2) set
	btst	#5,d2				; CD5: DMA
	beq.s	.ret2
	btst	#4,vdp_regs+1			; M1: DMA enabled
	beq.s	.ret2
	move.b	vdp_regs+23,d1
	bpl	vdp_dma_68k			; bit 7 = 0: 68000 -> VDP
	btst	#6,d1
	bne	vdp_dma_copy
	move.w	#1,vdp_fill			; fill: waits for the data port write
.ret2:	bra	vdp_upd_fast

; d0.w = data
vdp_data_w:
	clr.w	vdp_pend
	tst.w	vdp_fill
	bne	vdp_dma_fill
vdp_data_w1:					; (also used by DMA)
	move.w	vdp_code,d1
	andi.w	#$0F,d1
	move.w	vdp_addr,d2
	cmpi.w	#1,d1
	beq.s	.vram
	cmpi.w	#3,d1
	beq.s	.cram
	cmpi.w	#5,d1
	beq	.vsram
	bra	.inc
.vram:	lea	VRAM,a1
	btst	#0,d2
	beq.s	.even
	ror.w	#8,d0				; odd address: bytes swapped
.even:	andi.l	#$FFFE,d2
	move.w	d0,(a1,d2.l)
	lsr.w	#5,d2				; tile written
	lea	vram_dirty,a1
	move.b	vram_gen,(a1,d2.w)
	st	vram_new
	bra.s	.inc
.cram:	lsr.w	#1,d2
	andi.w	#63,d2
	add.w	d2,d2
	lea	cram,a1
	andi.w	#$0EEE,d0
	cmp.w	(a1,d2.w),d0			; (the game writes the same colours again and again)
	beq.s	.inc
	move.w	d0,(a1,d2.w)
	st	cram_chg			; (colour first, then the mark: hud.s hud_clut)
	lea	md2rgbw,a1
	move.w	(a1,d0.w),d1
	lea	clut_cur,a1
	move.w	d1,(a1,d2.w)
	bra.s	.inc
.vsram:	lsr.w	#1,d2
	cmpi.w	#40,d2
	bcc.s	.inc
	add.w	d2,d2
	lea	vsram,a1
	andi.w	#$07FF,d0
	move.w	d0,(a1,d2.w)
.inc:	moveq	#0,d1
	move.b	vdp_regs+15,d1
	add.w	d1,vdp_addr
	rts

;---------------------------------------------------------------------------- DMA
; MD bus address d0 -> Jaguar address a1 (ROM, identity block, RAM, or already Jaguar)
md_to_jag:
	andi.l	#$FFFFFF,d0
	cmpi.l	#$FF0000,d0
	bcs.s	.notram
	andi.l	#$FFFF,d0
	addi.l	#ZRAM,d0
	bra.s	.ok
.notram:
	cmpi.l	#IDENT_DATA,d0
	bcs.s	.ok				; identity copy in DRAM
	cmpi.l	#$1F0000,d0
	bcc.s	.ok				; relocated RAM pointer, or cartridge address
	addi.l	#ZROM,d0
.ok:	movea.l	d0,a1
	rts

vdp_dma_68k:
	movem.l	d3-d4/a2,-(a7)
	moveq	#0,d0
	move.b	vdp_regs+23,d0
	andi.b	#$7F,d0
	swap	d0
	lsl.l	#1,d0				; bits 23-17
	moveq	#0,d1
	move.b	vdp_regs+22,d1
	lsl.l	#8,d1
	lsl.l	#1,d1
	or.l	d1,d0
	moveq	#0,d1
	move.b	vdp_regs+21,d1
	add.l	d1,d1
	or.l	d1,d0				; source (MD)
	bsr	md_to_jag
	movea.l	a1,a2
	moveq	#0,d3
	move.b	vdp_regs+20,d3
	lsl.w	#8,d3
	move.b	vdp_regs+19,d3			; words (0 = 65536)
	subq.l	#1,d3
	andi.l	#$FFFF,d3
	move.w	vdp_code,d1
	andi.w	#$0F,d1
	cmpi.w	#1,d1				; VRAM, increment 2, even address: direct copy
	bne	.lp
	cmpi.w	#2,vdp_inc
	bne	.lp
	btst	#0,vdp_wptr+3
	bne	.lp
	lea	VRAM,a1
	moveq	#0,d0
	move.w	vdp_addr,d0
	; the original 3D view ($0020-$281F): the game's view buffer ($FF3926-$FF6125) is never drawn
	; (r3d.s records the views instead), so it is not copied: the area is blanked once instead,
	; and the in-game screen shown in 2D before or between 3D views has an empty monitor (not the
	; tiles of the previous screen). r3d_vblk is cleared on entering and leaving 3D mode (other
	; writes there do not clear it). Other DMAs there are not copied in 3D mode either.
	cmpi.w	#$0020,d0
	bcs.s	.cp
	cmpi.w	#$2820,d0
	bcc.s	.cp
	move.l	d3,d4
	addq.w	#1,d4
	add.w	d4,d4				; bytes
	cmpa.l	#ZRAM+$3926,a2
	bcs.s	.nv
	cmpa.l	#ZRAM+$6126,a2
	bcc.s	.nv
	moveq	#0,d1				; bit 0: first half of the buffer, bit 1: second
	cmpa.l	#ZRAM+$4D26,a2
	bcs.s	.h0
	moveq	#1,d1
.h0:	bset	d1,r3d_vblk+1
	bne.s	.sk
	bsr	.mark
	lea	(a1,d0.l),a2
	move.w	d4,d1
	lsr.w	#2,d1
	bra.s	.zn
.z:	clr.l	(a2)+
.zn:	dbf	d1,.z
	btst	#1,d4
	beq.s	.sk
	clr.w	(a2)
	bra.s	.sk
.nv:	tst.w	r3d_alive
	bne.s	.sk
	clr.w	r3d_vblk			; copied: the area is no longer blank
	bra.s	.cp
.sk:	add.w	d4,d0
	move.w	d0,vdp_addr
	bra.s	.done
.cp:	bsr.s	.mark
	move.l	d3,d1				; by longs, four at a time, unless it wraps in the 64 KB
	addq.l	#1,d1
	move.l	d1,d2
	add.l	d2,d2
	add.l	d0,d2				; end
	cmpi.l	#$10000,d2
	bhi.s	.cpl
	adda.l	d0,a1
	move.w	d2,vdp_addr
	move.w	d1,d3
	lsr.l	#3,d1
	bra.s	.cn
.c8:	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
	move.l	(a2)+,(a1)+
.cn:	dbf	d1,.c8
	andi.w	#7,d3
	bra.s	.cr
.c1:	move.w	(a2)+,(a1)+
.cr:	dbf	d3,.c1
	bra.s	.done
.cpl:	move.w	(a2)+,(a1,d0.l)
	addq.w	#2,d0				; wraps in 64 KB (high word stays 0)
	dbf	d3,.cpl
	move.w	d0,vdp_addr
	bra.s	.done
.mark:	move.l	d0,d1				; tiles written: [address, + words * 2)
	move.l	d3,d2
	addq.l	#1,d2
	add.l	d2,d2
	bra	vram_mark
.lp:	move.w	(a2)+,d0
	bsr	vdp_data_w1
	dbf	d3,.lp
.done:	andi.w	#$1F,vdp_code			; DMA done
	moveq	#0,d0
	move.b	d0,vdp_regs+19
	move.b	d0,vdp_regs+20
	movem.l	(a7)+,d3-d4/a2
	bra	vdp_upd_fast

vdp_dma_fill:
	clr.w	vdp_fill
	movem.l	d3/a2,-(a7)
	bsr	vdp_data_w1			; the written word itself
	moveq	#0,d3
	move.b	vdp_regs+20,d3
	lsl.w	#8,d3
	move.b	vdp_regs+19,d3
	subq.w	#1,d3				; bytes
	lsr.w	#8,d0				; fill byte = high byte
	moveq	#0,d2
	move.b	vdp_regs+15,d2
	bsr	vram_mark_inc			; tiles written
	lea	VRAM,a2
.lp:	moveq	#0,d1
	move.w	vdp_addr,d1
	eori.w	#1,d1
	move.b	d0,(a2,d1.l)
	add.w	d2,vdp_addr
	dbf	d3,.lp
	andi.w	#$1F,vdp_code
	movem.l	(a7)+,d3/a2
	bra	vdp_upd_fast

vdp_dma_copy:					; VRAM -> VRAM, bytes
	movem.l	d3-d4/a2,-(a7)
	moveq	#0,d0
	move.b	vdp_regs+22,d0
	lsl.w	#8,d0
	move.b	vdp_regs+21,d0			; source byte address
	moveq	#0,d3
	move.b	vdp_regs+20,d3
	lsl.w	#8,d3
	move.b	vdp_regs+19,d3
	subq.w	#1,d3				; bytes - 1
	moveq	#0,d2
	move.b	vdp_regs+15,d2
	bsr	vram_mark_inc			; tiles written
	lea	VRAM,a2
.lp:	moveq	#0,d1
	move.w	d0,d1
	move.b	(a2,d1.l),d4
	move.w	vdp_addr,d1
	move.b	d4,(a2,d1.l)
	addq.w	#1,d0
	add.w	d2,vdp_addr
	dbf	d3,.lp
	andi.w	#$1F,vdp_code
	movem.l	(a7)+,d3-d4/a2
	bra	vdp_upd_fast

; vram_mark_inc: fill / copy about to write d3.w + 1 bytes from vdp_addr, step d2 (register 15):
; mark those tiles. vram_mark: mark the tiles of bytes [d1, d1 + d2) (d2 > 0; wraps in 64 KB).
; Both save every register.
vram_mark_inc:
	movem.l	d1-d2,-(a7)
	moveq	#0,d1
	move.w	d3,d1
	mulu.w	d2,d1
	add.l	d1,d2				; (d3 + 1) * step
	bne.s	.n0
	moveq	#1,d2				; step 0: one byte
.n0:	moveq	#0,d1
	move.w	vdp_addr,d1
	bsr.s	vram_mark
	movem.l	(a7)+,d1-d2
	rts

vram_mark:
	movem.l	d0-d2/a0,-(a7)
	move.l	d1,d0
	add.l	d2,d0
	subq.l	#1,d0
	lsr.l	#5,d0				; last tile
	lsr.l	#5,d1				; first tile
	sub.l	d1,d0				; tiles - 1
	cmpi.l	#2047,d0
	bls.s	.n
	move.l	#2047,d0
.n:	moveq	#0,d2				; vram_new, but for the sprite table (at every step)
	move.b	vdp_regs+5,d2
	andi.w	#$7E,d2
	lsl.w	#4,d2
	neg.w	d2
	add.w	d1,d2				; first tile, in the table
	cmpi.w	#640/32,d2
	bcc.s	.new
	add.w	d0,d2				; the last one
	cmpi.w	#640/32,d2
	bcs.s	.old
.new:	st	vram_new
.old:	lea	vram_dirty,a0
	move.b	vram_gen,d2
.mk:	andi.w	#2047,d1
	move.b	d2,(a0,d1.w)
	addq.w	#1,d1
	dbf	d0,.mk
	movem.l	(a7)+,d0-d2/a0
	rts

;---------------------------------------------------------------------------- frame setup
; Decode the registers into the GPU parameter block, build the sprite list, snapshot CRAM.
vdp_prepare:
	movem.l	d0-d7/a0-a3,-(a7)
	lea	vdp_regs,a0
	lea	vdp_par,a1
	move.l	fb_drawing,(a1)			; P_FB
	; H40?
	move.w	#320,d7
	move.b	12(a0),d0
	andi.b	#$81,d0
	bne.s	.h40
	move.w	#256,d7
.h40:
	moveq	#0,d0
	move.b	2(a0),d0
	andi.w	#$38,d0
	lsl.l	#8,d0
	lsl.l	#2,d0
	addi.l	#VRAM,d0
	move.l	d0,4(a1)			; P_PA
	moveq	#0,d0
	move.b	4(a0),d0
	andi.w	#7,d0
	lsl.l	#8,d0
	lsl.l	#5,d0
	addi.l	#VRAM,d0
	move.l	d0,8(a1)			; P_PB
	moveq	#0,d0
	move.b	3(a0),d0
	andi.w	#$3E,d0
	cmpi.w	#320,d7
	bne.s	.w32
	andi.w	#$3C,d0
.w32:	lsl.l	#8,d0
	lsl.l	#2,d0
	addi.l	#VRAM,d0
	move.l	d0,12(a1)			; P_WIN
	moveq	#0,d0
	move.b	13(a0),d0
	andi.w	#$3F,d0
	lsl.l	#8,d0
	lsl.l	#2,d0
	addi.l	#VRAM,d0
	move.l	d0,16(a1)			; P_HS
	move.l	#vsram,20(a1)			; P_VS
	; plane size
	move.b	16(a0),d0
	move.w	d0,d1
	andi.w	#3,d0
	lsr.w	#4,d1
	andi.w	#3,d1
	lea	.cells(pc),a2
	add.w	d0,d0
	move.w	(a2,d0.w),d0			; width cells
	add.w	d1,d1
	move.w	(a2,d1.w),d1			; height cells
	moveq	#-6,d2				; -log2(row bytes): 32 cells = 64 bytes
	cmpi.w	#64,d0
	bne.s	.s1
	moveq	#-7,d2
.s1:	cmpi.w	#128,d0
	bne.s	.s2
	moveq	#-8,d2
.s2:	move.l	d2,24(a1)			; P_SHIFT
	ext.l	d0
	lsl.l	#3,d0
	subq.l	#1,d0
	move.l	d0,28(a1)			; P_WMASK
	ext.l	d1
	lsl.l	#3,d1
	subq.l	#1,d1
	move.l	d1,32(a1)			; P_HMASK
	moveq	#0,d0
	move.b	11(a0),d0
	move.l	d0,d1
	andi.l	#3,d0
	move.l	d0,36(a1)			; P_HSM
	lsr.l	#2,d1
	andi.l	#1,d1
	move.l	d1,40(a1)			; P_VSM
	moveq	#0,d0
	move.b	7(a0),d0
	andi.w	#$3F,d0
	move.w	d0,bg_index
	mulu	#$0101,d0
	move.l	d0,d1
	swap	d1
	or.l	d1,d0
	move.l	d0,44(a1)			; P_BG
	moveq	#0,d0
	btst	#6,1(a0)
	sne	d0
	ext.w	d0
	ext.l	d0
	move.l	d0,48(a1)			; P_DISP
	; window
	moveq	#0,d0
	move.b	17(a0),d0
	moveq	#0,d1
	move.w	d0,d1
	andi.w	#$1F,d1
	lsl.w	#4,d1				; x boundary (2-cell units)
	cmp.w	d7,d1
	bls.s	.wx
	move.w	d7,d1
.wx:	btst	#7,d0
	bne.s	.wright
	moveq	#0,d2				; window [0,whp)
	move.l	d2,52(a1)
	move.l	d1,56(a1)
	bra.s	.wy
.wright:
	move.l	d1,52(a1)			; window [whp,width)
	moveq	#0,d2
	move.w	d7,d2
	move.l	d2,56(a1)
.wy:	moveq	#0,d0
	move.b	18(a0),d0
	moveq	#0,d1
	move.w	d0,d1
	andi.w	#$1F,d1
	lsl.w	#3,d1
	btst	#7,d0
	bne.s	.wdown
	moveq	#0,d2
	move.l	d2,60(a1)
	move.l	d1,64(a1)
	bra.s	.wdone
.wdown:	move.l	d1,60(a1)
	move.l	#FB2D_H,64(a1)
.wdone:
	move.l	#spr_list,68(a1)		; P_SPR
	move.l	#g2_hlist,88(a1)		; P_HLIST (gpu.s: high priority tiles of a line)
	move.l	#vram_dirty,92(a1)		; P_DIRTY (gpu.s: tiles to check again)
	move.l	#FB2D_H,76(a1)			; P_LINES
	moveq	#0,d0
	move.w	d7,d0
	move.l	d0,80(a1)			; P_WIDTH
	moveq	#-7,d0
	cmpi.w	#320,d7
	beq.s	.wsh
	moveq	#-6,d0
.wsh:	move.l	d0,84(a1)			; P_WSH
	moveq	#0,d0				; P_SAT (gpu2dl.s: its writes are not tile changes)
	move.b	vdp_regs+5,d0
	andi.w	#$7F,d0
	cmpi.w	#320,d7
	bne.s	.sh32
	andi.w	#$7E,d0
.sh32:	lsl.l	#8,d0
	lsl.l	#1,d0
	addi.l	#VRAM,d0
	move.l	d0,96(a1)
	move.l	#gpu_image,100(a1)		; P_GIMG (gpu.s overlays)
	move.l	#G2_HSC,104(a1)			; P_HSC
	cmpi.l	#3,36(a1)			; scroll per line: the table copied now, by the blitter (idle:
	bne.s	.nhs				; no 2D frame is being drawn), the game writes the next one
	moveq	#0,d0				; meanwhile
	move.l	d0,A1_PIXEL
	move.l	d0,A2_PIXEL
	move.l	d0,A1_CLIP
	move.l	#G2_HSC,A1_BASE
	move.l	16(a1),A2_BASE
	move.l	#PITCH1|PIXEL16|XADDPHR,A1_FLAGS
	move.l	#PITCH1|PIXEL16|XADDPHR,A2_FLAGS
	move.l	#(1<<16)|448,B_COUNT
	move.l	#SRCEN|LFU_REPLACE,B_CMD
.nhs:
	bsr	op_xo
	ext.l	d2
	move.l	d2,108(a1)			; P_XO
	moveq	#0,d0
	move.w	a_vdb,d0
	move.l	d0,112(a1)			; P_VY
	.if	ZT_DIAG
	move.l	#OP_PERF,116(a1)		; P_OEND
	.else
	move.l	#OBJ_STOP,116(a1)
	.endif
	bsr	vdp_sprites			; -> d0 = count
	move.l	d0,72(a1)			; P_NSPR
	; palette snapshot -> clut_next (RGB16)
	lea	clut_cur,a0
	lea	clut_next,a2
	moveq	#64/2-1,d1
.pal:	move.l	(a0)+,(a2)+
	dbf	d1,.pal
	move.w	bg_index,d0
	add.w	d0,d0
	lea	clut_next,a2
	move.w	(a2,d0.w),bg_next
	movem.l	(a7)+,d0-d7/a0-a3
	rts
.cells:	dc.w	32,64,64,128

; Sprite attribute table -> spr_list (8 longs each, GPU format, see gpu.s draw_sprites).
; Returns d0 = number of sprites. Uses d0-d6/a2-a3 (saved by the caller).
vdp_sprites:
	movem.l	a0-a1,-(a7)
	moveq	#0,d0
	move.b	vdp_regs+5,d0
	andi.w	#$7F,d0
	cmpi.w	#320,d7
	bne.s	.h32
	andi.w	#$7E,d0
.h32:	lsl.l	#8,d0
	lsl.l	#1,d0
	lea	VRAM,a2
	adda.l	d0,a2				; SAT
	lea	spr_list,a3
	lea	spr_raw,a1			; the entries they were made from
	moveq	#0,d6				; count
	moveq	#0,d5				; current link
	moveq	#80-1,d4			; at most 80 entries
.lp:	move.w	d5,d0
	lsl.w	#3,d0
	lea	(a2,d0.w),a0
	move.l	(a0),d0
	move.l	4(a0),d1
	moveq	#$7F,d5				; link
	and.w	d0,d5
	cmp.l	(a1)+,d0
	bne.s	.new
	cmp.l	(a1)+,d1
	bne.s	.new2
	lea	32(a3),a3			; same entry: same 8 longs
	bra	.nx
.new:	addq.l	#4,a1
.new2:	move.l	d0,-8(a1)
	move.l	d1,-4(a1)
	move.w	(a0),d1
	andi.l	#$3FF,d1
	subi.l	#128,d1
	move.l	d1,(a3)+			; y0
	moveq	#0,d2
	move.b	2(a0),d2			; size
	move.w	d2,d3
	andi.w	#3,d3
	addq.w	#1,d3				; cells high
	moveq	#0,d1
	move.w	d3,d1
	lsl.w	#3,d1
	move.l	d1,(a3)+			; height px
	move.w	6(a0),d1
	andi.l	#$1FF,d1
	subi.l	#128,d1
	move.l	d1,(a3)+			; x0
	move.w	d2,d1
	lsr.w	#2,d1
	andi.l	#3,d1
	addq.l	#1,d1
	move.l	d1,(a3)+			; width cells
	move.w	4(a0),d1
	moveq	#0,d0
	btst	#15,d1
	beq.s	.lo
	move.l	#$8000,d0
.lo:	move.l	d0,(a3)+			; priority
	moveq	#0,d0
	move.w	d1,d0
	andi.w	#$7800,d0			; pal, vflip, hflip
	move.l	d0,(a3)+			; entry template
	moveq	#0,d0
	move.w	d3,d0
	move.l	d0,(a3)+			; cells high
	andi.l	#$7FF,d1
	move.l	d1,(a3)+			; first tile
.nx:	addq.w	#1,d6
	tst.w	d5
	beq.s	.end
	dbf	d4,.lp
.end:	move.l	d6,d0
	movem.l	(a7)+,a0-a1
	rts
