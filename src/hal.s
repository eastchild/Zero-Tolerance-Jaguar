; Zero Tolerance (Jaguar) - hardware abstraction layer (68000 side).
;
; The translated game code calls:
;   pea <ea> / jsr hal_rd_b|w|l   read the MD hardware (or memory) at <ea> into hal_val
;   <insn on hal_val+n>           the original instruction, on the value
;   pea <ea> / jsr hal_wr_b|w|l   write hal_val (right-aligned) to <ea>
;   pea <target> / jsr hal_dcall  indirect call through an MD code address
;   pea <target> / jmp hal_djump  indirect jump
; All of them preserve every register and the CCR, and run with interrupts masked (an MD
; port access is atomic).

	.68000

hal_init:
	; exception vectors 2-63 -> one stub each (level 0 autovector set by boot)
	lea	8,a0
	lea	hal_exc_tab,a1
	move.w	#62-1,d0
.v:	move.l	a1,(a0)+
	addq.l	#4,a1
	dbf	d0,.v
	move.l	#-1,disp_cache			; empty: address 0 is not a known target
	bsr	vdp_init
	bsr	r3d_init
	bsr	ray_init
	; MD colour -> Jaguar RGB16 table (512 entries: index = 0BBB GGG RRR)
	lea	md2rgb,a0
	moveq	#0,d0
.c:	move.w	d0,d1
	andi.w	#7,d1				; R
	mulu	#31,d1
	divu	#7,d1
	lsl.w	#8,d1
	lsl.w	#3,d1				; red bits 15-11
	move.w	d0,d2
	lsr.w	#6,d2
	andi.w	#7,d2				; B
	mulu	#31,d2
	divu	#7,d2
	lsl.w	#6,d2				; blue bits 10-6
	or.w	d2,d1
	move.w	d0,d2
	lsr.w	#3,d2
	andi.w	#7,d2				; G
	mulu	#63,d2
	divu	#7,d2
	or.w	d2,d1				; green bits 5-0
	move.w	d1,(a0)+
	addq.w	#1,d0
	cmpi.w	#512,d0
	bne.s	.c
	lea	md2rgb,a0
	lea	md2rgbw,a1
	moveq	#0,d0				; the colour word (even)
.cw:	moveq	#$0E,d1
	and.w	d0,d1
	move.w	d0,d2
	lsr.w	#1,d2
	andi.w	#$70,d2
	or.w	d2,d1
	move.w	d0,d2
	lsr.w	#2,d2
	andi.w	#$380,d2
	or.w	d2,d1
	move.w	(a0,d1.w),(a1)+
	addq.w	#2,d0
	cmpi.w	#4096,d0
	bne.s	.cw
	move.b	#$40,io_th1			; TH high
	rts

;---------------------------------------------------------------------------- generic access
; stack on entry: ret.l, addr.l
HAL_FRAME equ	2+20				; saved sr + d0-d2/a0-a1

hal_rd_b:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	bsr	hw_read_b
	move.b	d0,hal_val+3
	bra	hal_ret
hal_rd_w:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	bsr	hw_read_w
	move.w	d0,hal_val+2
	bra	hal_ret
hal_rd_l:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	addq.l	#2,a0
	bsr	hw_read_w
	move.w	d0,hal_val+2
	subq.l	#2,a0
	bsr	hw_read_w
	move.w	d0,hal_val
	bra	hal_ret

hal_wr_b:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	move.b	hal_val+3,d0
	bsr	hw_write_b
	bra	hal_ret
hal_wr_w:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	move.w	hal_val+2,d0
	bsr	hw_write_w
	bra	hal_ret
hal_wr_l:
	move.w	sr,-(a7)
	ori.w	#$0700,sr
	movem.l	d0-d2/a0-a1,-(a7)
	movea.l	HAL_FRAME+4(a7),a0
	move.w	hal_val,d0			; high word first (VDP ports)
	bsr	hw_write_w
	addq.l	#2,a0
	move.w	hal_val+2,d0
	bsr	hw_write_w
hal_ret:
	move.l	HAL_FRAME(a7),HAL_FRAME+4(a7)	; return address over the argument
	movem.l	(a7)+,d0-d2/a0-a1
	move.w	(a7)+,sr
	addq.l	#4,a7
	rts

; a0 = address (MD hardware, or plain Jaguar memory). Return d0. May use d1-d2/a1.
hw_read_w:
	move.l	a0,d1
	andi.l	#$FFFFFF,d1
	cmpi.l	#$C00000,d1
	bcs.s	.notvdp
	cmpi.l	#$C00020,d1
	bcc.s	.notvdp
	bra	vdp_port_rw
.notvdp:
	cmpi.l	#$A00000,d1
	bcs.s	.mem
	cmpi.l	#$A20000,d1
	bcc.s	.mem
	bsr	io_read_b			; word read of an 8-bit port: value in both bytes
	move.b	d0,d1
	lsl.w	#8,d0
	move.b	d1,d0
	rts
.mem:	move.w	(a0),d0
	rts

hw_read_b:
	move.l	a0,d1
	andi.l	#$FFFFFF,d1
	cmpi.l	#$C00000,d1
	bcs.s	.notvdp
	cmpi.l	#$C00020,d1
	bcc.s	.notvdp
	move.l	a0,-(a7)
	move.l	a0,d0
	bclr	#0,d0
	movea.l	d0,a0
	bsr	vdp_port_rw
	movea.l	(a7)+,a0
	move.l	a0,d1
	btst	#0,d1
	bne.s	.lo
	lsr.w	#8,d0
.lo:	rts
.notvdp:
	cmpi.l	#$A00000,d1
	bcs.s	.mem
	cmpi.l	#$A20000,d1
	bcc.s	.mem
	bra	io_read_b
.mem:	move.b	(a0),d0
	rts

hw_write_w:
	move.l	a0,d1
	andi.l	#$FFFFFF,d1
	cmpi.l	#$C00000,d1
	bcs.s	.notvdp
	cmpi.l	#$C00020,d1
	bcc.s	.notvdp
	bra	vdp_port_ww
.notvdp:
	cmpi.l	#$A00000,d1
	bcs.s	.mem
	cmpi.l	#$A20000,d1
	bcc.s	.mem
	cmpi.l	#$A10000,d1			; 8-bit I/O ports: a word write lands on the odd byte
	bcs.s	.wz
	cmpi.l	#$A10020,d1
	bcc.s	.wz
	addq.l	#1,d1
.wz:	bra	io_write_b
.mem:	move.w	d0,(a0)
	rts

hw_write_b:
	move.l	a0,d1
	andi.l	#$FFFFFF,d1
	cmpi.l	#$C00000,d1
	bcs.s	.notvdp
	cmpi.l	#$C00020,d1
	bcc.s	.notvdp
	move.b	d0,d1				; byte write to a VDP port: byte in both halves
	lsl.w	#8,d0
	move.b	d1,d0
	move.l	a0,d1
	bclr	#0,d1
	movea.l	d1,a0
	bra	vdp_port_ww
.notvdp:
	cmpi.l	#$A00000,d1
	bcs.s	.mem
	cmpi.l	#$A20000,d1
	bcc.s	.mem
	bra	io_write_b
.mem:	move.b	d0,(a0)
	rts

;---------------------------------------------------------------------------- I/O, Z80
; d1 = MD address ($A00000-$A1FFFF). Read: d0.b.
io_read_b:
	cmpi.l	#$A10000,d1
	bcs.s	.z80ram
	cmpi.l	#$A10001,d1
	beq.s	.ver
	cmpi.l	#$A10003,d1
	beq.s	.pad1
	cmpi.l	#$A10005,d1
	beq.s	.pad2
	cmpi.l	#$A11100,d1
	beq.s	.busreq
	cmpi.l	#$A11101,d1
	beq.s	.busreq
	moveq	#0,d0
	rts
.ver:	moveq	#0,d0
	move.b	#$A0,d0				; overseas, NTSC, no expansion unit
	tst.b	is_ntsc
	bne.s	.v1
	move.b	#$E0,d0				; PAL
.v1:	rts
.busreq:
	moveq	#0,d0				; Z80 bus granted
	rts
.pad2:	moveq	#$7F,d0				; nothing connected
	rts
.pad1:	; 3-button pad: TH=1 -> ?1CBRLDU, TH=0 -> ?0SA00DU (0 = pressed)
	move.w	md_pad,d1			; active high: 0 U 1 D 2 L 3 R 4 B 5 C 6 A 7 Start
	not.w	d1
	tst.b	io_th1
	beq.s	.th0
	move.b	d1,d0
	andi.b	#$3F,d0
	ori.b	#$40,d0
	rts
.th0:	move.b	d1,d0
	andi.b	#$03,d0
	lsr.b	#2,d1
	andi.b	#$30,d1				; A (bit 6->4), Start (bit 7->5)
	or.b	d1,d0
	rts
.z80ram:
	andi.l	#$1FFF,d1
	lea	z80ram,a1
	move.b	(a1,d1.l),d0
	rts

; d1 = MD address, d0.b = value
io_write_b:
	cmpi.l	#$A10000,d1
	bcs.s	.z80ram
	cmpi.l	#$A10003,d1
	beq.s	.pad1
	cmpi.l	#$A11100,d1
	beq	snd_busreq			; Z80 bus request, reset (d0.w bit 8): the translated
	cmpi.l	#$A11200,d1			; driver (snd.s)
	beq	snd_reset
	rts					; ctrl ports: nothing to do
.pad1:	move.b	d0,d1
	andi.b	#$40,d1
	move.b	d1,io_th1
	rts
.z80ram:
	andi.l	#$1FFF,d1
	lea	z80ram,a1
	move.b	d0,(a1,d1.l)
	rts

;---------------------------------------------------------------------------- joypad
; Jaguar pad (port 1) -> md_pad (active high: U D L R B C A Start)
; Jaguar A -> MD A, B -> MD B, C -> MD C, Pause and Option -> MD Start
pad_read:
	move.l	#$f0fffffc,d1
	moveq	#-1,d2
	move.w	#$81fe,JOYSTICK
	move.l	JOYSTICK,d0
	or.l	d1,d0
	ror.l	#4,d0
	and.l	d0,d2
	move.w	#$81fd,JOYSTICK
	move.l	JOYSTICK,d0
	or.l	d1,d0
	ror.l	#8,d0
	and.l	d0,d2
	move.w	#$81fb,JOYSTICK
	move.l	JOYSTICK,d0
	or.l	d1,d0
	rol.l	#6,d0
	rol.l	#6,d0
	and.l	d0,d2
	move.w	#$81f7,JOYSTICK
	move.l	JOYSTICK,d0
	or.l	d1,d0
	rol.l	#8,d0
	and.l	d0,d2
	not.l	d2
	move.l	d2,jag_pad
	moveq	#0,d0
	btst	#JOY_UP,d2
	beq.s	.1
	bset	#0,d0
.1:	btst	#JOY_DOWN,d2
	beq.s	.2
	bset	#1,d0
.2:	btst	#JOY_LEFT,d2
	beq.s	.3
	bset	#2,d0
.3:	btst	#JOY_RIGHT,d2
	beq.s	.4
	bset	#3,d0
.4:	btst	#FIRE_B,d2
	beq.s	.5
	bset	#4,d0
.5:	btst	#FIRE_C,d2
	beq.s	.6
	bset	#5,d0
.6:	btst	#FIRE_A,d2
	beq.s	.7
	bset	#6,d0
.7:	btst	#PAUSE,d2
	beq.s	.8
	bset	#7,d0
.8:	btst	#OPTION,d2
	beq.s	.9
	bset	#7,d0
.9:
	.if	ZT_AUTOPLAY				; test build for other emulators (BigPEmu): Start
	move.l	jag_vbl,d1				; pressed as in the MAME scenario (title, then
	subi.l	#$641,d1				; the TV briefing), 10 frames each time
	cmpi.l	#10,d1
	bcs.s	.ap
	move.l	jag_vbl,d1
	subi.l	#$7D1,d1
	cmpi.l	#10,d1
	bcc.s	.apn
.ap:	bset	#7,d0
.apn:
	.endif
	move.w	d0,md_pad
	rts

;---------------------------------------------------------------------------- dispatch
; Indirect call / jump through an MD code address: binary search in zt_dispatch.
hal_dcall:					; stack: ret.l (after our jsr), target.l
	movem.l	d0-d1/a0,-(a7)
	move.w	sr,-(a7)
	move.l	2+12+4(a7),d0			; target (MD)
	bsr	dispatch_find			; -> a0
	move.l	2+12(a7),2+12+4(a7)		; caller's return address into the target slot
	move.l	a0,2+12(a7)			; translated target where our return address was
	move.w	(a7)+,sr
	movem.l	(a7)+,d0-d1/a0
	rts					; -> target, with the caller's return address on the stack

hal_djump:					; stack: target.l (jumped to, not called)
	movem.l	d0-d1/a0,-(a7)
	move.w	sr,-(a7)
	move.l	2+12(a7),d0
	bsr	dispatch_find
	move.l	a0,2+12(a7)
	move.w	(a7)+,sr
	movem.l	(a7)+,d0-d1/a0
	rts

; d0 = MD code address -> a0 = translated address (fatal if unknown). Uses d1. The callers restore
; SR. Cache (disp_cache, 128 entries: address, target) read by one instruction: an interrupt that
; dispatches too cannot come between the two longs.
dispatch_find:
	andi.l	#$FFFFFF,d0
	move.w	d0,d1
	lsl.w	#2,d1
	andi.w	#127*8,d1
	lea	disp_cache,a0
	movem.l	(a0,d1.w),d1/a0
	cmp.l	d1,d0
	bne.s	.find
	rts
.find:	ori.w	#$0700,sr
	bsr.s	.search
	move.w	d0,d1
	lsl.w	#2,d1
	andi.w	#127*8,d1
	move.l	a0,-(a7)
	lea	disp_cache,a0
	adda.w	d1,a0
	move.l	d0,(a0)+
	move.l	(a7),(a0)
	movea.l	(a7)+,a0
	rts
.search:
	movem.l	d2-d3,-(a7)
	moveq	#0,d2				; lo
	move.l	#ZT_DISPATCH_N,d3		; hi (exclusive)
.lp:	cmp.l	d2,d3
	bls.s	.miss
	move.l	d2,d1
	add.l	d3,d1
	lsr.l	#1,d1				; mid
	movea.l	d1,a0
	adda.l	a0,a0
	adda.l	a0,a0
	adda.l	a0,a0				; *8
	adda.l	#zt_dispatch,a0
	cmp.l	(a0),d0
	beq.s	.hit
	bcs.s	.below				; d0 < entry
	move.l	d1,d2
	addq.l	#1,d2
	bra.s	.lp
.below:	move.l	d1,d3
	bra.s	.lp
.hit:	movea.l	4(a0),a0
	movem.l	(a7)+,d2-d3
	rts
.miss:	movem.l	(a7)+,d2-d3
	move.l	d0,fatal_info
	move.l	#1,fatal_code
	bra	hal_fatal

;---------------------------------------------------------------------------- errors
; one 4-byte stub per vector 2-63: bsr.w pushes the address of the next stub
hal_exc_tab:
	.rept	62
	bsr.w	hal_exception
	.endr
hal_exception:
	move.w	#$2700,sr
	.if	ZT_DIAG
	tst.l	fatal_code			; a fault of the report itself: the first one stays
	bne.s	hal_fatal
	.endif
	move.l	(a7)+,d0
	subi.l	#hal_exc_tab,d0
	lsr.l	#2,d0
	addq.l	#1,d0				; vector number (2 = bus error, 3 = address error...)
	move.l	d0,fatal_code
	cmpi.l	#3,d0
	bhi.s	.g12
	move.l	2(a7),fatal_info		; group 0: access address
	move.l	10(a7),fatal_pc			; PC
	bra.s	hal_fatal
.g12:	move.l	2(a7),fatal_pc			; groups 1-2: PC
hal_fatal:
	move.w	#$2700,sr
	.if	ZT_DIAG
	jmp	diag_fatal
	.endif
.lp:	move.w	#$F800,BG			; red border: look at fatal_code / fatal_info
	bra.s	.lp
