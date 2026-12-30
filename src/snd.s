; Zero Tolerance (Jaguar) - sound: the Mega Drive Z80 driver, translated to 68000 code
; (tools/z80recomp.py -> build/gen/zs_code.s), run by the 68000 once per VBlank; its YM2612 and
; PSG writes go into a ring for the DSP synthesizer (dsp.s), its DAC samples are played by the
; DSP straight from the cartridge.
; Translated code registers: d0 = A, d1 = BC, d2 = DE, d3 = HL, d7 = F (68000 CCR image),
; a3 = IX, a4 = IY, a5 = the Z80 RAM (z80ram); d4-d6, a0-a2 scratch. The Z80 registers are kept
; in zs_regs between two VBlanks.
;
; The game talks to the driver as to the Z80: it uploads it into z80ram, releases the reset
; ($A11200: snd_reset), requests the bus around its FIFO writes ($A11100: snd_busreq; the
; driver does not run meanwhile) and writes commands into the FIFO at $1B40 (index $0036).

	.68000

SND_RING	equ	2048			; ring entries (longs: kind << 16 | reg << 8 | value)
SND_MAXIT	equ	16			; main loop passes per VBlank at most

;---------------------------------------------------------------------------- game side
; at boot: the Z80 reset counts as released (the game releases it once before the upload)
snd_boot:
	st	snd_rst
	sf	snd_on
	clr.w	snd_wi
	clr.w	snd_dac_go
	sf	snd_dac_busy
	; the synthesizer: stopped, loaded (longs only), its parameters, started in register bank 1
	moveq	#0,d0
	move.l	d0,D_CTRL
	lea	dsp_image,a0
	lea	D_RAM,a1
	move.l	#(dsp_image_end-dsp_image+3)/4-1,d0
.cp:	move.l	(a0)+,(a1)+
	dbf	d0,.cp
	lea	D_RAM+$60,a1			; dsp.s dsp_par
	move.l	#snd_ring,(a1)+
	move.l	#snd_wi,(a1)+
	move.l	#dsp_eg,(a1)+			; its tables in main RAM (tools/dsptab.py)
	move.l	#snd_dac_go,(a1)+
	move.l	#snd_dac_addr,(a1)+
	move.l	#snd_dac_len,(a1)+
	move.l	#snd_dac_left,(a1)+
	rts

; start the synthesizer (main.s boot, once the GPU runs its 2D program)
snd_dsp_go:
	move.l	#$4000,D_FLAGS			; REGPAGE: bank 1 (bank 0 for the interrupt)
	move.l	#D_RAM+$80,D_PC			; dsp_main
	move.l	#DSPGO,D_CTRL
	rts

; $A11200 written (d0.w bit 8: 1 = reset released). Saves everything.
snd_reset:
	movem.l	d0-d1,-(a7)
	move.w	d0,d1
	andi.w	#$100,d1
	sne	d1
	cmp.b	snd_rst,d1
	beq.s	.out
	move.b	d1,snd_rst
	tst.b	d1
	beq.s	.stop				; reset asserted: the driver stops
	bsr	snd_start			; released: cold start
	bra.s	.out
.stop:	sf	snd_on
.out:	movem.l	(a7)+,d0-d1
	rts

; $A11100 written (d0.w bit 8: 1 = bus requested). Saves everything.
snd_busreq:
	btst	#8,d0
	sne	snd_held
	rts

; cold start: the driver's init ($0000 up to its main loop)
snd_start:
	movem.l	d0-d7/a0-a6,-(a7)
	move.w	sr,-(a7)
	ori.w	#$0700,sr			; (the VBlank must not run the driver meanwhile)
	sf	snd_on
	lea	zs_regs,a0
	moveq	#(ZS_REGSZ/2)-1,d0
.cl:	clr.w	(a0)+
	dbf	d0,.cl
	clr.w	snd_bank
	clr.l	snd_dac_left
	lea	z80ram,a5
	moveq	#0,d0
	moveq	#0,d1
	moveq	#0,d2
	moveq	#0,d3
	moveq	#0,d7
	suba.l	a3,a3
	suba.l	a4,a4
	jsr	zs_init
	bsr	zs_save
	st	snd_on
	move.w	(a7)+,sr
	movem.l	(a7)+,d0-d7/a0-a6
	rts

;---------------------------------------------------------------------------- VBlank
; the Z80 interrupt (the MD VBlank): its handler only stores SP at $003E; the main loop sees $003F
; non-zero and counts a frame. Then the main loop runs until it has nothing left to do: no frame
; or tempo tick pending ($0040, $08C1), FIFO empty ($0036 = $0037). Saves everything.
snd_vbl:
	tst.b	snd_on
	beq	.ret
	tst.b	snd_held
	bne	.ret				; the game is writing the FIFO: next VBlank
	tst.b	snd_part			; a command half sent: the driver would wait for its end
	bne	.ret				; ($01D3) inside this interrupt, for ever
	movem.l	d0-d7/a0-a6,-(a7)
	lea	z80ram,a5
	move.b	#$1B,$3F(a5)			; (SP high byte: $1B20)
	bsr	zs_load
	moveq	#SND_MAXIT-1,d6
.it:	move.w	d6,-(a7)
	move.l	a7,snd_sp
	jsr	zs_loop
	cmpa.l	snd_sp,a7			; (a translation fault: the stack must be as it was)
	beq.s	.sok
	addq.w	#1,snd_spbad
	move.l	a7,snd_spdif
	movea.l	snd_sp,a7
.sok:	move.w	(a7)+,d6
	tst.b	$3F(a5)
	bne.s	.more
	tst.b	$40(a5)
	bne.s	.more
	tst.b	$8C1(a5)
	bne.s	.more
	move.b	$36(a5),d4
	cmp.b	$37(a5),d4
	beq.s	.idle
.more:	dbf	d6,.it
.idle:	tst.b	snd_dac_busy			; a sample played by the DSP: at its end (the DSP
	beq.s	.nd				; clears snd_dac_left) the driver's own end
	tst.l	snd_dac_left
	bne.s	.nd
	sf	snd_dac_busy
	bsr	zs_dacend
.nd:	bsr	zs_save
	movem.l	(a7)+,d0-d7/a0-a6
.ret:	rts

; end of a sample: the driver's own end ($03CC, inside its DAC refill: it pops HL, DE, BC, AF)
zs_dacend:
	pea	.back
	move.b	d0,-(a7)
	move.b	d7,-(a7)
	move.w	d1,-(a7)
	move.w	d2,-(a7)
	move.w	d3,-(a7)
	jmp	zs_dac_end
.back:	rts

zs_load:
	lea	zs_regs,a0
	move.w	(a0)+,d0
	move.w	(a0)+,d7
	move.w	(a0)+,d1
	move.w	(a0)+,d2
	move.w	(a0)+,d3
	movea.w	(a0)+,a3
	movea.w	(a0)+,a4
	rts

zs_save:
	lea	zs_regs,a0
	move.w	d0,(a0)+
	move.w	d7,(a0)+
	move.w	d1,(a0)+
	move.w	d2,(a0)+
	move.w	d3,(a0)+
	move.w	a3,(a0)+
	move.w	a4,(a0)+
	rts
ZS_REGSZ	equ	7*2+4*2			; + the alternate set (zs_alt: AF', BC', DE', HL')

;---------------------------------------------------------------------------- Z80 machine
; d6.w = Z80 address -> d5.b. Saves everything else.
zs_rd:
	cmpi.w	#$2000,d6
	bcs.s	.ram
	cmpi.w	#$4000,d6
	bcc.s	.io
	andi.w	#$1FFF,d6			; 8 KB of RAM ($2000-$3FFF: mirror)
.ram:	move.b	(a5,d6.w),d5
	rts
.io:	cmpi.w	#$8000,d6
	bcc.s	.rom
	moveq	#0,d5				; YM2612 status: never busy, no timer flag
	rts
.rom:	movem.l	d4/a0,-(a7)			; ROM window: bank << 15 | address & $7FFF
	moveq	#0,d4
	move.w	snd_bank,d4
	lsl.l	#8,d4
	lsl.l	#7,d4
	move.w	d6,d5
	andi.w	#$7FFF,d5
	or.w	d5,d4
	cmpi.l	#ZROM,d4			; the table pointers the game sends were relocated
	bcc.s	.cart				; (ZROM + x), the ones inside the data were not
	addi.l	#ZROM,d4			; (the MD ROM copy in the cartridge)
.cart:	movea.l	d4,a0
	move.b	(a0),d5
	movem.l	(a7)+,d4/a0
	rts

; d5.b -> Z80 address d6.w. Saves everything.
zs_wr:
	cmpi.w	#$2000,d6
	bcc.s	.up
	move.b	d5,(a5,d6.w)
	rts
.up:	cmpi.w	#$4000,d6
	bcc.s	.io
	move.w	d6,-(a7)
	andi.w	#$1FFF,d6
	move.b	d5,(a5,d6.w)
	move.w	(a7)+,d6
	rts
.io:	cmpi.w	#$6000,d6
	bcc	.bk
	btst	#0,d6				; YM2612: $4000 / $4002 address (parts 0 / 1), odd: data
	bne.s	.ymd
	move.b	d5,snd_ymreg
	move.w	d6,-(a7)
	lsr.w	#1,d6
	andi.w	#1,d6
	move.b	d6,snd_ympart
	move.w	(a7)+,d6
	rts
.ymd:	move.l	d4,-(a7)
	moveq	#0,d4
	move.b	snd_ympart,d4
	swap	d4
	move.b	snd_ymreg,d4
	lsl.w	#8,d4
	move.b	d5,d4				; part << 16 | reg << 8 | value
	bsr	snd_put
	move.l	(a7)+,d4
	rts
.bk:	cmpi.w	#$7F00,d6
	bcc.s	.psg
	move.w	d4,-(a7)			; bank register: 9 writes of bit 0 (A15 first)
	move.w	snd_bank,d4
	lsr.w	#1,d4
	btst	#0,d5
	beq.s	.b0
	bset	#8,d4
.b0:	move.w	d4,snd_bank
	move.w	(a7)+,d4
	rts
.psg:	cmpi.w	#$8000,d6
	bcc.s	.ign
	move.l	d4,-(a7)
	moveq	#2,d4				; kind 2: PSG
	swap	d4
	move.b	d5,d4
	bsr	snd_put
	move.l	(a7)+,d4
.ign:	rts

; $0472 of the driver: from the voice IX (a3) to the next one: IX += $20, ($0454) += $10, ($0456) += $27,
; B += 1; d0 voices left. The idle ones (bit 4 of IX+6 clear) are passed over without going back to memory.
; As the original at the end: DE = $27, HL = ($0456).
zs_voices:
	move.w	$454(a5),d6
	ror.w	#8,d6
	move.w	$456(a5),d3
	ror.w	#8,d3
	moveq	#$27,d5
.nx:	lea	$20(a3),a3
	addi.w	#$10,d6
	add.w	d5,d3
	btst	#4,6(a5,a3.w)
	bne.s	.act
	addi.w	#$100,d1
	subq.b	#1,d0
	bne.s	.nx
	bsr.s	.put
	rts
.act:	bsr.s	.put
	jmp	zs_048C
.put:	move.w	d5,d2
	ror.w	#8,d6
	move.w	d6,$454(a5)
	move.w	d3,d6
	ror.w	#8,d6
	move.w	d6,$456(a5)
	rts

; $15D2 of the driver: the FM instrument IX (a3) to channel E of part D / 2, the list at BC (register,
; offset in the instrument; 0: value 0; bit 7: total level, scaled by the volume ($1207) on the
; operators set in $15D0). D, E and H are kept, the caller sets the rest.
zs_fmpatch:
	lea	(a5,d1.w),a0
	lea	(a5,a3.w),a1
	moveq	#0,d3
	moveq	#0,d4
	move.w	d2,d4
	lsr.w	#8,d4
	lsr.w	#1,d4
	andi.w	#1,d4
	move.b	d4,snd_ympart
	swap	d4				; part << 16 | reg << 8 | value
	move.b	$15D0(a5),d5
.lp:	move.b	(a0)+,d0
	beq.s	.end
	add.b	d2,d0
	move.b	d0,snd_ymreg
	move.b	d0,d4
	lsl.w	#8,d4				; (value 0)
	moveq	#0,d6
	move.b	(a0)+,d6
	beq.s	.wr
	bpl.s	.pl
	andi.w	#$7F,d6
	lsr.b	#1,d5
	bcc.s	.pl
	moveq	#$7F,d0				; x = 127 - level; 127 - (x - (volume * (2x & 255) >> 8))
	sub.b	(a1,d6.w),d0
	move.w	d0,d6
	add.b	d6,d6
	move.b	$1207(a5),d3
	mulu	d3,d6
	lsr.w	#8,d6
	sub.b	d6,d0
	moveq	#$7F,d6
	sub.b	d0,d6
	move.b	d6,d4
	bra.s	.wr
.pl:	move.b	(a1,d6.w),d4
.wr:	bsr.s	snd_put
	bra.s	.lp
.end:	move.b	d5,$15D0(a5)
	move.w	#$4000,d3
	rts

; d4.l -> the ring (the DSP empties it every ~3 ms: it never fills). Saves everything.
snd_put:
	movem.l	d5/a0,-(a7)
	move.w	snd_wi,d5
	lea	snd_ring,a0
	adda.w	d5,a0
	adda.w	d5,a0
	adda.w	d5,a0
	adda.w	d5,a0
	move.l	d4,(a0)
	addq.w	#1,d5
	andi.w	#SND_RING-1,d5
	move.w	d5,snd_wi
	.if	ZT_SNDLOG			; test build: every write, with the VBlank number
	move.l	snd_logn,d5
	cmpi.l	#SNDLOG_N,d5
	bcc.s	.nl
	addq.l	#1,snd_logn
	lsl.l	#3,d5
	lea	SNDLOG,a0
	move.l	jag_vbl,(a0,d5.l)
	move.l	d4,4(a0,d5.l)
.nl:
	.endif
	movem.l	(a7)+,d5/a0
	rts

; EXX: with zs_alt. Save everything else.
zs_exx:
	exg	d1,a0
	move.w	zs_alt+2,d1
	move.w	a0,zs_alt+2
	exg	d2,a0
	move.w	zs_alt+4,d2
	move.w	a0,zs_alt+4
	exg	d3,a0
	move.w	zs_alt+6,d3
	move.w	a0,zs_alt+6
	rts

; LDIR: BC bytes from (HL) to (DE). Saves everything else; BC = 0, P/V = 0.
zs_ldir:
	tst.w	d1
	beq.s	.done
.lp:	move.w	d3,d6
	bsr	zs_rd
	move.w	d2,d6
	bsr	zs_wr
	addq.w	#1,d3
	addq.w	#1,d2
	subq.w	#1,d1
	bne.s	.lp
.done:	andi.b	#$FD,d7
	rts

; replaces the driver's first DAC buffer fill ($13F1 CALL $0310): the sample is at ROM $02FE:$02FC,
; $02FF bytes, mode $0301 (4: once, 5: looped by $142B). The DSP plays it (snd_dac*).
snd_dac_start:
	movem.l	d4-d6,-(a7)
	moveq	#0,d4
	move.b	$2FE(a5),d4
	swap	d4
	move.b	$2FD(a5),d5
	lsl.w	#8,d5
	move.b	$2FC(a5),d5
	move.w	d5,d4
	cmpi.l	#ZROM,d4			; (see zs_rd)
	bcc.s	.cart
	addi.l	#ZROM,d4
.cart:	move.l	d4,snd_dac_addr
	moveq	#0,d4
	move.b	$300(a5),d4
	lsl.w	#8,d4
	move.b	$2FF(a5),d4
	move.l	d4,snd_dac_len
	bne.s	.len
	moveq	#1,d4
.len:	move.l	d4,snd_dac_left			; (not 0 while it plays)
	move.b	$301(a5),snd_dac_mode
	st	snd_dac_busy
	addq.w	#1,snd_dac_go			; (the DSP starts it)
	movem.l	(a7)+,d4-d6
	rts

; $0D8C of the driver: a sample cut (its $2B write, just after, stops the DSP). No end ($03CC) to call.
snd_dac_stop:
	move.b	d0,$302(a5)
	sf	snd_dac_busy
	clr.l	snd_dac_left
	rts

	.include "../build/gen/zs_code.s"
