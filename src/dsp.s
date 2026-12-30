; Zero Tolerance (Jaguar) - sound synthesizer (DSP), assembled on its own (build.py) and loaded
; by the 68000 (snd.s snd_boot).
; The translated Z80 driver (snd.s) puts its YM2612 / PSG writes into a ring in main RAM; the
; main loop (register bank 1) reads them into a model of the chips: the 6 FM channels of the YM2612
; with their 4 operators (sine, level, envelope, multiple, detune), 8 algorithms and feedback (not
; the LFO, the SSG envelopes, the special mode of channel 3, the panning: the game does not use
; them); the PSG's 3 square tones and its noise; the DAC samples
; (voices) read from the cartridge at the YM timer A rate. The main loop mixes blocks of BLK
; samples ahead; the I2S interrupt (register bank 0, ~21.9 kHz, SCLK 18) only plays them, so it
; stays short and never waits on the bus.
; 68000 interface (snd.s): the longs at dsp_par, the ring and its indices, the DAC block.

	.include "JAGUAR.INC"

DSP_SR		equ	21867			; output rate: 26.59 MHz / (2 * 19) / 32
FM_K		equ	4989			; phase step = F-number * FM_K << block (53267 * 2048 / SR)
PSG_C5		equ	686575294		; tone step = (PSG_C5 / N) << 5 (2^32 * 3579545 / 32 / SR / 32)
DAC_C		equ	159639			; DAC step (16.16) = DAC_C / (1024 - timer A)
RING_MASK	equ	2047

; channel state (local RAM longs)
FM_LATCH	equ	0			; F-number high / block written ($A4-$A6), applied at $A0
FM_FINC		equ	1			; phase step of the F-number (before detune, multiple)
FM_KC		equ	2			; key code (block, F-number bits: envelope rates, detune)
FM_ALG		equ	3
FM_FB		equ	4			; feedback of operator 1, its last two outputs
FM_F1		equ	5
FM_F2		equ	6
FM_SZ		equ	8			; longs
; operator state (op_st: channel * 4 + operator)
OP_TL		equ	0			; total level, attenuation units (* 8)
OP_MUL		equ	1			; frequency multiple | detune << 4 (register $30)
OP_RAR		equ	2			; raw envelope rates R: attack | key scaling << 8, decay 1,
OP_RD1		equ	3			; decay 2, sustain level (16.16) | release
OP_RD2		equ	4
OP_SLRR		equ	5
OP_PHASE	equ	6
OP_INC		equ	7			; phase step
OP_AMP		equ	8			; amplitude at the start, at the end of the next block (mix
OP_AMPT		equ	9			; ramps)
OP_STAGE	equ	10			; envelope: 0 off, 1 attack, 2 decay 1, 3 decay 2, 4 release
OP_ATT		equ	11			; its attenuation (16.16, 0-1023)
OP_AR		equ	12			; its rates since the last key on / off (tables ext_ea, ext_eg)
OP_D1R		equ	13
OP_D2R		equ	14
OP_RR		equ	15
OP_SZ		equ	16			; longs
; tables in main RAM (dsp_par + 8, tools/dsptab.py)
EXT_EG		equ	0
EXT_EA		equ	256
EXT_DT		equ	512
EG_N		equ	64			; samples per envelope tick (tools/dsptab.py EG_N): a block
BLK		equ	EG_N			; samples mixed at a time (mixbuf: 2 blocks)
DAC_MUL		equ	71			; DAC sample (-128..127) * DAC_MUL: as loud as an FM channel at
						; full level (64: dsptab.py FM_MAX), + 0.9 dB for the output
						; step of the YM2612 (FM_STEP), measured on the game's voices
ATT_MAX		equ	$3FF0000
FM_STEP		equ	256			; the YM2612's converter at zero: 8 steps of 9 bits (dsptab.py FM_MAX)

	.dsp
	.org	D_RAM
	; interrupt vectors, 16 bytes each: 1 = I2S; any other one turns itself off (x_irq).
	; (padded by hand: rmac's .org moves the labels, not the code)
	movei	#x_irq0,r28
	jump	t,(r28)
	nop
	dc.w	0,0,0
	movei	#i2s_isr,r28
	jump	t,(r28)
	nop
	dc.w	0,0,0
	movei	#x_irq2,r28
	jump	t,(r28)
	nop
	dc.w	0,0,0
	movei	#x_irq3,r28
	jump	t,(r28)
	nop
	dc.w	0,0,0
	movei	#x_irq4,r28
	jump	t,(r28)
	nop
	dc.w	0,0,0
	movei	#x_irq5,r28
	jump	t,(r28)
	nop
	dc.w	0
i2s_count:	dc.l	0			; samples played (I2S interrupts; the DIAG ROM reads it)
	.if	(i2s_count-D_RAM)<>$5C
	.error	"i2s_count not at D_RAM+$5C"
	.endif
dsp_par:	dc.l	0,0,0,0,0,0,0,0		; 68000: ring, &wi, tables (EXT_*), &dac_go, &dac_addr,
						; &dac_len, &dac_left (words: wi, dac_go)
	.if	(dsp_par-D_RAM)<>$60
	.error	"dsp_par not at D_RAM+$60"
	.endif
;---------------------------------------------------------------------------- main (bank 1)
dsp_main:
	.if	(dsp_main-D_RAM)<>$80
	.error	"dsp_main not at D_RAM+$80"
	.endif
	movei	#D_FLAGS,r0			; register bank 1, no interrupt (the BIOS's sound
	movei	#REGPAGE,r1			; program had I2S and timer 1 on)
	store	r1,(r0)
	nop
	nop
	movei	#D_DIVCTRL,r0			; integer division (the BIOS may have left 16.16)
	moveq	#0,r1
	store	r1,(r0)
	; the interrupt's registers (bank 0): stack, sample counter and its address, I2S
	; registers, mix buffer start, end, read pointer
	movei	#D_ENDRAM-4,r0
	moveta	r0,r31
	movei	#i2s_count,r0
	moveta	r0,r20
	moveq	#0,r0
	moveta	r0,r21
	movei	#R_I2S,r0
	moveta	r0,r22
	movei	#L_I2S,r0
	moveta	r0,r23
	movei	#mixbuf,r0
	moveta	r0,r24
	moveta	r0,r26
	movei	#mixbuf+(2*BLK*4),r0
	moveta	r0,r25
	moveq	#0,r0
	movei	#i2s_count,r1
	store	r0,(r1)
	movei	#st_start,r1			; state := 0 (and the mix buffer)
	movei	#(st_end-st_start)/4,r2
.cl:	store	r0,(r1)
	subq	#1,r2
	jr	ne,.cl
	addqt	#4,r1
	movei	#noise_sr,r1			; noise shift register
	movei	#$8000,r2
	store	r2,(r1)
	movei	#SCLK,r1			; I2S: ~21.9 kHz, the DSP as master
	moveq	#18,r2
	store	r2,(r1)
	movei	#SMODE,r1
	moveq	#%01101,r2
	store	r2,(r1)
	movei	#L_I2S,r1
	store	r0,(r1)
	addq	#4,r1
	store	r0,(r1)
	movei	#isr_on,r1
	moveq	#1,r2
	store	r2,(r1)
	movei	#D_FLAGS,r1			; I2S interrupt on
	load	(r1),r2
	movei	#D_I2SENA,r3
	or	r3,r2
	store	r2,(r1)
	movei	#dsp_par,r14			; main RAM addresses
	load	(r14),r10			; ring
	load	(r14+1),r11			; &wi
	load	(r14+3),r13			; &dac_go
	moveq	#0,r20				; ring read index
	loadw	(r13),r21			; dac_go seen
	movei	#.loop,r22
	movei	#apply,r23
	movei	#.rg,r25
	; a block (BLK samples, ~3 ms) mixed ahead of the interrupt, which plays the other half of
	; mixbuf (the wait reads local RAM only: main RAM is left to the others). Per block: the
	; ring's new writes, a new DAC sample, the envelopes, the mix.
.loop:	movei	#i2s_count,r0
	load	(r0),r1				; samples played
	movei	#produced,r2
	load	(r2),r3				; samples mixed
	sub	r1,r3
	subq	#1,r3				; mixed - played - 1
	jr	pl,.ok				; not ahead of the interrupt (too slow, or the start):
	nop					; mix the half it is not playing
	shrq	#6,r1				; (BLK)
	addq	#1,r1
	shlq	#6,r1
	store	r1,(r2)
	jr	t,.go
	nop
.ok:	movei	#BLK,r4
	cmp	r4,r3
	jump	pl,(r22)			; a block ahead already: wait
	nop
.go:	loadw	(r13),r12			; samples started: read before the ring, so that the stop
						; written before a start is applied before it
	loadw	(r11),r26			; ring: the entries written so far
.rg:	cmp	r26,r20
	movei	#.dq,r0
	jump	eq,(r0)
	move	r20,r3				; (delay slot)
	shlq	#2,r3
	add	r10,r3
	load	(r3),r4
	movei	#.rt1,r24
	jump	t,(r23)				; apply r4
	nop
.rt1:
	addq	#1,r20
	movei	#RING_MASK,r5
	and	r5,r20
	jump	t,(r25)
	nop
.dq:	cmp	r12,r21				; a new DAC sample?
	jr	eq,.nd
	nop
	move	r12,r21
	movei	#dac_start,r0
	movei	#.rt2,r24
	jump	t,(r0)
	nop
.rt2:
.nd:	movei	#eg_tick,r0
	movei	#.rt3,r24
	jump	t,(r0)
	nop
.rt3:
	movei	#mix,r0
	movei	#.rt4,r24
	jump	t,(r0)
	nop
.rt4:
	jump	t,(r22)
	nop

; r4 = kind << 16 | reg << 8 | value (kind 0 / 1: YM2612 part, 2: PSG). Return (r24).
; Uses r0-r9, r14-r19.
apply:
	move	r4,r5
	shrq	#16,r5				; kind
	move	r4,r6
	shrq	#8,r6
	movei	#$FF,r0
	and	r0,r6				; reg
	move	r4,r7
	and	r0,r7				; value
	cmpq	#2,r5
	movei	#psg_w,r0
	jump	eq,(r0)
	nop
	movei	#$28,r0				; key on / off
	cmp	r0,r6
	movei	#.n28,r0
	jump	ne,(r0)
	nop
	moveq	#3,r8
	and	r7,r8
	cmpq	#3,r8
	jump	eq,(r24)			; (codes 3, 7: none)
	nop
	moveq	#7,r8
	and	r7,r8				; channel code 0-2, 4-6
	btst	#2,r8
	jr	eq,.k1
	nop
	subq	#1,r8				; -> channel 0-5
.k1:
	movei	#ym_key,r0
	jump	t,(r0)
	nop
.n28:	movei	#$2B,r0				; DAC enable
	cmp	r0,r6
	jr	ne,.n2b
	nop
	movei	#dac_en,r0
	store	r7,(r0)
	btst	#7,r7				; off: the sample stops
	jump	ne,(r24)
	nop
	moveq	#0,r1
	movei	#dac_st,r0
	store	r1,(r0)
	jump	t,(r24)
	nop
.n2b:	movei	#$24,r0				; timer A (DAC rate)
	cmp	r0,r6
	jr	ne,.n24
	nop
	movei	#ta_hi,r0
	store	r7,(r0)
	jump	t,(r24)
	nop
.n24:	movei	#$25,r0
	cmp	r0,r6
	jr	ne,.n25
	nop
	movei	#ta_lo,r0
	store	r7,(r0)
	jump	t,(r24)
	nop
.n25:	moveq	#3,r8				; per channel registers: channel = reg & 3 + part * 3
	and	r6,r8
	cmpq	#3,r8
	jump	eq,(r24)
	nop
	move	r5,r9
	add	r9,r8
	add	r9,r8
	add	r9,r8				; channel 0-5
	move	r8,r14
	shlq	#5,r14				; * FM_SZ * 4
	movei	#fm_st,r0
	add	r0,r14
	movei	#$F0,r0
	and	r6,r0				; register group
	movei	#$A0,r1
	cmp	r1,r0
	movei	#.na0,r1
	jump	ne,(r1)
	nop
	btst	#2,r6
	jr	eq,.fno				; $A0-$A2: F-number low: the frequency now
	nop
	store	r7,(r14+FM_LATCH)		; $A4-$A6: high part, latched
	jump	t,(r24)
	nop
.fno:	load	(r14+FM_LATCH),r1
	moveq	#7,r2
	and	r1,r2
	shlq	#8,r2
	or	r7,r2				; F-number
	shrq	#3,r1
	moveq	#7,r3
	and	r3,r1				; block
	move	r2,r3				; key code: block * 4 + 0 / 1 / 2 / 3 for F-number bits
	shrq	#7,r3				; 10-7 = 0-6 / 7 / 8 / 9-15 (2 bits each in the constant)
	shlq	#1,r3
	movei	#$FFFE4000,r9
	sh	r3,r9
	moveq	#3,r3
	and	r3,r9
	move	r1,r3
	shlq	#2,r3
	or	r3,r9
	store	r9,(r14+FM_KC)
	movei	#FM_K,r3
	mult	r3,r2
	neg	r1
	sh	r1,r2				; << block
	store	r2,(r14+FM_FINC)
	movei	#fm_freq,r0
	jump	t,(r0)
	nop
.na0:	movei	#$B0,r1				; algorithm
	cmp	r1,r0
	jr	ne,.nb0
	nop
	btst	#2,r6
	jump	ne,(r24)			; ($B4-$B6: panning, not kept)
	nop
	moveq	#7,r1
	and	r7,r1
	store	r1,(r14+FM_ALG)
	shrq	#3,r7
	moveq	#7,r1
	and	r7,r1
	store	r1,(r14+FM_FB)
	jump	t,(r24)
	nop
.nb0:	movei	#$30,r1				; operator registers $30-$9F
	cmp	r1,r0
	jump	mi,(r24)
	nop
	movei	#$A0,r1
	cmp	r1,r0
	jump	pl,(r24)
	nop
	move	r6,r1
	shrq	#2,r1
	moveq	#3,r2
	and	r2,r1				; slot: $x0 op 1, $x4 op 3, $x8 op 2, $xC op 4
	movei	#slot_op,r2
	shlq	#2,r1
	add	r2,r1
	load	(r1),r1				; operator 0-3
	move	r8,r15
	shlq	#2,r15
	add	r1,r15
	shlq	#6,r15				; (channel * 4 + operator) * OP_SZ * 4
	movei	#op_st,r1
	add	r1,r15
	movei	#ym_op,r1
	jump	t,(r1)
	nop

; phase steps of the 4 operators of channel r8 (state r14): (F-number step + detune) * multiple.
; Uses r0-r7, r9, r15. Return (r24).
fm_freq:
	move	r8,r15
	shlq	#8,r15
	movei	#op_st,r0
	add	r0,r15
	load	(r14+FM_KC),r1			; detunes 1, 2, 3 of the key code: bits 8, 16, 24
	movei	#dsp_par+8,r0
	load	(r0),r0
	shlq	#2,r1
	add	r1,r0
	movei	#EXT_DT,r1
	add	r1,r0
	load	(r0),r7
	moveq	#4,r5
	movei	#.op,r9
.op:	load	(r15+OP_MUL),r1
	move	r1,r2
	shrq	#4,r2
	moveq	#3,r3
	and	r2,r3
	shlq	#3,r3
	move	r7,r4
	sh	r3,r4
	shlq	#24,r4
	shrq	#24,r4
	movei	#FM_K*2,r3			; one unit of the YM2612's detune
	mult	r3,r4
	btst	#2,r2				; 4-7: below
	load	(r14+FM_FINC),r2
	jr	eq,.dp
	nop
	neg	r4
.dp:	add	r4,r2
	moveq	#15,r3
	and	r3,r1
	jr	ne,.mm
	move	r2,r3
	jr	t,.ms				; multiple 0: / 2
	shrq	#1,r2
.mm:	shrq	#16,r3				; * r1: low half, high half
	mult	r1,r2
	mult	r1,r3
	shlq	#16,r3
	add	r3,r2
.ms:	store	r2,(r15+OP_INC)
	addqt	#32,r15
	subq	#1,r5
	jump	ne,(r9)
	addqt	#32,r15
	jump	t,(r24)
	nop

; operator register (group r0 $30-$90, value r7) of operator state r15, channel r8 (state r14).
; Return (r24).
ym_op:
	movei	#$30,r1
	cmp	r1,r0
	jr	ne,.o4
	nop
	movei	#$7F,r1				; frequency multiple, detune
	and	r7,r1
	movei	#fm_freq,r0
	store	r1,(r15+OP_MUL)
	jump	t,(r0)
	nop
.o4:	movei	#$40,r1
	cmp	r1,r0
	jr	ne,.o5
	nop
	movei	#$7F,r1				; total level
	and	r7,r1
	shlq	#3,r1				; 0.75 dB = 8 attenuation units
	store	r1,(r15)
	jump	t,(r24)
	nop
.o5:	moveq	#31,r2
	and	r7,r2				; a 5-bit rate: R = 2 * rate
	add	r2,r2
	movei	#$50,r1
	cmp	r1,r0
	jr	ne,.e6
	nop
	move	r7,r1				; attack, key scaling (bits 6-7)
	shrq	#6,r1
	shlq	#8,r1
	or	r1,r2
	store	r2,(r15+OP_RAR)
	jump	t,(r24)
	nop
.e6:	movei	#$60,r1
	cmp	r1,r0
	jr	ne,.e7
	nop
	store	r2,(r15+OP_RD1)
	jump	t,(r24)				; decay 1
	nop
.e7:	movei	#$70,r1
	cmp	r1,r0
	jr	ne,.e8
	nop
	store	r2,(r15+OP_RD2)
	jump	t,(r24)				; decay 2
	nop
.e8:	movei	#$80,r1
	cmp	r1,r0
	jump	ne,(r24)
	nop
	move	r7,r2				; sustain level: 3 dB steps (15: 93 dB)
	shrq	#4,r2
	cmpq	#15,r2
	jr	ne,.sl
	nop
	moveq	#31,r2
.sl:	shlq	#21,r2				; * 32, 16.16
	moveq	#15,r1				; release: R = 4 * RR + 2, in the low bits
	and	r7,r1
	shlq	#2,r1
	addq	#2,r1
	or	r1,r2
	store	r2,(r15+OP_SLRR)
	jump	t,(r24)
	nop

; envelope rate R (r3, 0: none) + key scaling (r2) -> its entry of table r16, in r3. Uses r0.
; Return (r9).
eg_rate:
	cmpq	#0,r3
	jr	eq,.z
	add	r2,r3
	movei	#63,r0
	cmp	r0,r3
	jr	mi,.ok
	nop
	move	r0,r3
.ok:	shlq	#2,r3
	add	r16,r3
	load	(r3),r3
.r:	jump	t,(r9)
	nop
.z:	jr	t,.r
	moveq	#0,r3

; key on / off of channel r8, value r7 (operator bits 4-7). Return (r24).
ym_key:
	move	r8,r14
	shlq	#5,r14
	movei	#fm_st,r0
	add	r0,r14
	cmpq	#5,r8				; channel 6 carries the DAC when it is on
	jr	ne,.k
	nop
	movei	#dac_en,r0
	load	(r0),r0
	btst	#7,r0
	jump	ne,(r24)
	nop
.k:	load	(r14+FM_KC),r17
	move	r8,r15
	shlq	#8,r15
	movei	#op_st,r0
	add	r0,r15
	movei	#dsp_par+8,r18			; the rates' tables
	load	(r18),r18
	shrq	#4,r7				; bit 0: this operator
	moveq	#4,r19
.op:	load	(r15+OP_STAGE),r1
	btst	#0,r7
	movei	#.off,r0
	jump	eq,(r0)
	nop
	cmpq	#0,r1				; on: attack from the current level (silence when off),
	jr	ne,.on				; phase 0; nothing if it is on already
	nop
	movei	#ATT_MAX,r0
	store	r0,(r15+OP_ATT)
	moveq	#4,r1
.on:	cmpq	#4,r1
	movei	#.nx,r0
	jump	ne,(r0)
	nop
	moveq	#0,r0
	store	r0,(r15+OP_PHASE)
	jr	t,.rt
	moveq	#1,r1
.off:	cmpq	#0,r1				; off: release
	movei	#.nx,r0
	jump	eq,(r0)
	nop
	moveq	#4,r1
.rt:	store	r1,(r15+OP_STAGE)
	load	(r15+OP_RAR),r4			; its rates: key code >> (3 - key scaling) added
	move	r17,r2
	move	r4,r1
	shrq	#8,r1
	moveq	#3,r5
	sub	r1,r5
	sh	r5,r2
	movei	#eg_rate,r6
	move	r18,r16
	movei	#EXT_EA,r0
	add	r0,r16
	movei	#63,r3
	and	r4,r3
	move	pc,r9
	jump	t,(r6)
	addq	#6,r9
	store	r3,(r15+OP_AR)
	move	r18,r16				; (EXT_EG = 0)
	load	(r15+OP_RD1),r3
	move	pc,r9
	jump	t,(r6)
	addq	#6,r9
	store	r3,(r15+OP_D1R)
	load	(r15+OP_RD2),r3
	move	pc,r9
	jump	t,(r6)
	addq	#6,r9
	store	r3,(r15+OP_D2R)
	load	(r15+OP_SLRR),r3
	movei	#63,r1
	and	r1,r3
	move	pc,r9
	jump	t,(r6)
	addq	#6,r9
	store	r3,(r15+OP_RR)
.nx:	shrq	#1,r7
	addqt	#32,r15
	subq	#1,r19
	movei	#.op,r0
	jump	ne,(r0)
	addqt	#32,r15
	jump	t,(r24)
	nop

; the 24 FM envelopes, one tick (EG_N samples), and the amplitudes at the end of the block.
; Uses r0-r9, r14-r19. Return (r24).
eg_tick:
	movei	#op_st,r14
	moveq	#24,r5
	movei	#ATT_MAX,r9
	movei	#.ch,r16
	movei	#.st,r17
	movei	#.n1,r18
	movei	#.ai,r19
	movei	#.am,r7
.ch:	load	(r14+OP_STAGE),r1
	load	(r14+OP_ATT),r2
	cmpq	#0,r1
	jump	eq,(r7)				; off
	moveq	#0,r6
	cmpq	#1,r1
	jump	ne,(r18)
	nop
	load	(r14+OP_AR),r3			; attack: att -= att * share
	cmpq	#0,r3
	jump	eq,(r17)			; (AR 0: never)
	nop
	move	r2,r4
	shrq	#16,r4
	movei	#65536,r6
	cmp	r6,r3
	jump	eq,(r19)			; at once
	nop
	move	r4,r6
	mult	r3,r6
	shrq	#16,r6
	jr	ne,.a1
	nop
	moveq	#1,r6
.a1:	sub	r6,r4
	jr	mi,.a0
	nop
	jr	eq,.a0
	nop
	shlq	#16,r4
	move	r4,r2
	jump	t,(r17)
	nop
.a0:	moveq	#0,r2				; the top: decay 1
	jump	t,(r17)
	moveq	#2,r1
.ai:	load	(r14+OP_TL),r3			; at once: the block starts at the top (the phase is at 0:
	moveq	#0,r2				; no click) and decays already. A ramp up would make the
	movei	#63,r4				; short effects last 3 ms more, and louder
	and	r3,r4
	shlq	#2,r4
	movei	#dsp_exp,r6
	add	r4,r6
	load	(r6),r6
	shrq	#6,r3
	sh	r3,r6
	store	r6,(r14+OP_AMP)
	moveq	#2,r1
.n1:	cmpq	#2,r1
	jr	ne,.n2
	nop
	load	(r14+OP_D1R),r3			; decay 1 down to the sustain level
	load	(r14+OP_SLRR),r4
	shrq	#6,r4				; (without the release rate, in the low bits)
	add	r3,r2
	shlq	#6,r4
	cmp	r4,r2
	jr	mi,.cl
	nop
	move	r4,r2				; not past it: a tick of a fast decay is up to 39 dB
	jr	t,.cl
	moveq	#3,r1
.n2:	cmpq	#3,r1
	jr	ne,.n3
	nop
	load	(r14+OP_D2R),r3			; decay 2
	jr	t,.ad
	nop
.n3:	load	(r14+OP_RR),r3			; release
.ad:	add	r3,r2
.cl:	cmp	r9,r2
	jr	mi,.st
	nop
	move	r9,r2
	cmpq	#4,r1
	jr	ne,.st
	nop
	moveq	#0,r1				; released: off
.st:	store	r1,(r14+OP_STAGE)
	store	r2,(r14+OP_ATT)
	moveq	#0,r6				; amplitude: dsp_exp[t & 63] >> (t >> 6)
	load	(r14+OP_TL),r3
	move	r2,r4
	shrq	#16,r4
	add	r3,r4				; t = envelope + total level
	movei	#1023,r3
	cmp	r3,r4
	jump	pl,(r7)
	nop
	movei	#63,r3
	and	r4,r3
	shlq	#2,r3
	movei	#dsp_exp,r6
	add	r3,r6
	load	(r6),r6
	shrq	#6,r4
	sh	r4,r6
.am:	store	r6,(r14+OP_AMPT)
	addqt	#32,r14
	subq	#1,r5
	jump	ne,(r16)
	addqt	#32,r14
	jump	t,(r24)
	nop

; PSG write r7 (SN76489: latch byte bit 7 = 1: channel, kind, low 4 bits; else the high 6 bits
; of the latched tone). Return (r24).
psg_w:
	movei	#psg_latch,r15
	btst	#7,r7
	movei	#.data,r0
	jump	eq,(r0)
	nop
	move	r7,r1
	shrq	#4,r1
	moveq	#7,r2
	and	r2,r1				; channel * 2 + kind
	store	r1,(r15)
	moveq	#15,r3
	and	r7,r3				; data
	btst	#0,r1
	movei	#.tone,r0
	jump	eq,(r0)
	nop
	shrq	#1,r1				; volume: channel r1
	movei	#dsp_psgv,r0
	shlq	#2,r3
	add	r0,r3
	load	(r3),r3
	movei	#psg_st,r14
	shlq	#4,r1
	add	r1,r14
	store	r3,(r14+2)
	jump	t,(r24)
	nop
.tone:	shrq	#1,r1				; tone low bits (channel 3: noise mode)
	movei	#psg_st,r14
	move	r1,r2
	shlq	#4,r2
	add	r2,r14
	cmpq	#3,r1
	jr	eq,.noise
	nop
	load	(r14+3),r2			; N
	movei	#$3F0,r0
	and	r0,r2
	or	r3,r2
	store	r2,(r14+3)
	movei	#psg_inc,r0
	jump	t,(r0)
	nop
.noise:	store	r3,(r14+3)			; mode: rate (bits 0-1), white (bit 2)
	movei	#noise_sr,r0
	movei	#$8000,r1
	store	r1,(r0)
	movei	#psg_inc,r0
	jump	t,(r0)
	nop
.data:	load	(r15),r1
	btst	#0,r1
	jump	ne,(r24)			; (volume data byte: rare, not kept)
	nop
	shrq	#1,r1
	cmpq	#3,r1
	jump	eq,(r24)
	nop
	movei	#psg_st,r14
	shlq	#4,r1
	add	r1,r14
	load	(r14+3),r2
	moveq	#15,r0
	and	r0,r2
	movei	#$3F,r0
	and	r7,r0
	shlq	#4,r0
	or	r0,r2
	store	r2,(r14+3)
	; fall through

; phase steps of the 3 tones and of the noise from their N. Return (r24).
psg_inc:
	movei	#psg_st,r14
	moveq	#3,r5
.t:	load	(r14+3),r1
	movei	#psg_div,r0
	movei	#.rt11,r9
	jump	t,(r0)
	nop
.rt11:
	store	r2,(r14+1)
	addqt	#16,r14
	subq	#1,r5
	jr	ne,.t
	nop
	movei	#psg_st+48,r14			; noise: rate from its mode
	load	(r14+3),r1
	moveq	#3,r2
	and	r1,r2
	cmpq	#3,r2
	jr	ne,.nr
	nop
	movei	#psg_st+32+12,r0		; rate of tone 3
	load	(r0),r1
	jr	t,.nd
	nop
.nr:	moveq	#16,r1
	neg	r2
	sh	r2,r1				; 16, 32, 64
.nd:	movei	#psg_div,r0
	movei	#.rt12,r9
	jump	t,(r0)
	nop
.rt12:
	store	r2,(r14+1)
	jump	t,(r24)
	nop

; r1 = N (0 = 1024) -> r2 = phase step. Return (r9).
psg_div:
	movei	#$3FF,r0
	and	r0,r1
	jr	ne,.nz
	nop
	movei	#1024,r1
.nz:	cmpq	#8,r1
	jr	pl,.ok
	nop
	moveq	#8,r1
.ok:	movei	#PSG_C5,r2
	div	r1,r2
	or	r2,r2
	shlq	#5,r2
	jump	t,(r9)
	nop

; a DAC sample: address, bytes (snd.s snd_dac_start), rate from timer A. Return (r24).
dac_start:
	movei	#dac_en,r0			; stopped since
	load	(r0),r0
	btst	#7,r0
	jump	eq,(r24)
	nop
	movei	#dac_st,r14
	load	(r14+5),r0			; (&dac_left: set at the first start)
	cmpq	#0,r0
	jr	ne,.pp
	nop
	movei	#dsp_par+24,r0
	load	(r0),r0
	store	r0,(r14+5)
.pp:	movei	#dsp_par+16,r0
	load	(r0),r0
	load	(r0),r1				; address
	store	r1,(r14+4)
	movei	#dsp_par+20,r0
	load	(r0),r0
	load	(r0),r1				; bytes
	store	r1,(r14+3)
	moveq	#0,r1
	store	r1,(r14+1)			; position (the step: mix, from timer A)
	moveq	#1,r1
	store	r1,(r14)			; playing
	jump	t,(r24)
	nop

;---------------------------------------------------------------------------- I2S (bank 0)
; one sample of mixbuf out (mixed by the main loop, already clamped). Bank 0 registers set by
; dsp_main: r20 = &i2s_count, r21 = samples played, r22 / r23 = R_I2S / L_I2S, r24 / r25 =
; mixbuf start / end, r26 = read pointer; r28-r30 scratch.
i2s_isr:
	movei	#D_FLAGS,r30
	load	(r30),r29
	movei	#isr_on,r28			; it can come before dsp_main has set its registers:
	load	(r28),r28			; nothing then
	cmpq	#0,r28
	jr	eq,.out
	nop
	load	(r26),r28
	addqt	#4,r26
	store	r28,(r23)
	cmp	r26,r25
	jr	ne,.wr
	store	r28,(r22)			; (delay slot)
	move	r24,r26				; wrap
.wr:	addq	#1,r21
	store	r21,(r20)
.out:	bset	#10,r29				; I2S latch cleared, return
	load	(r31),r28
	bclr	#3,r29
	addq	#2,r28
	addq	#4,r31
	jump	t,(r28)
	store	r29,(r30)

;---------------------------------------------------------------------------- mix (bank 1)
; the next block: mixbuf half (produced / BLK) & 1 := the FM sines, the PSG squares and noise,
; the DAC sample, clamped; produced += BLK. Uses r0-r9, r14-r19. Return (r24).
mix:
	movei	#produced,r0
	load	(r0),r1
	movei	#BLK,r2
	add	r1,r2
	store	r2,(r0)
	movei	#BLK,r2
	and	r2,r1				; (BLK = 64: bit 6 = the half)
	shlq	#2,r1
	movei	#mixbuf,r16
	add	r1,r16				; the block
	move	r16,r4				; clear
	moveq	#0,r0
	movei	#BLK,r5
.zsl:	store	r0,(r4)
	subq	#1,r5
	jr	ne,.zsl
	addqt	#4,r4
	; FM: the operators in order 1-4, each for the whole block: its sine, its phase moved by the
	; output of its modulators (modbuf A, B), into A or B (alg_rt; at the end B holds the channel);
	; amplitude ramped from OP_AMP to OP_AMPT. r12: bits 0 / 1 = something in A / B.
	movei	#op_st,r14
	movei	#fm_st,r15
	movei	#dsp_sin,r17
	movei	#$3FC,r18
	moveq	#6,r28
.fc:	load	(r15+FM_ALG),r0
	movei	#alg_rt,r1
	shlq	#2,r0
	add	r0,r1
	load	(r1),r19
	moveq	#0,r12
	moveq	#4,r31
.fo:	load	(r14+OP_AMP),r3
	load	(r14+OP_AMPT),r7
	load	(r14+OP_INC),r2
	load	(r14+OP_PHASE),r1
	moveq	#3,r26				; modulated by A (1) or B (2), if there is something
	and	r19,r26
	and	r12,r26
	move	r19,r8				; into A (1), B (2)
	shrq	#2,r8
	moveq	#3,r0
	and	r0,r8
	btst	#4,r19				; in place of what is there
	jr	eq,.fa
	nop
	or	r8,r12
	xor	r8,r12
.fa:	move	r3,r0
	or	r7,r0
	movei	#.act,r0
	jump	ne,(r0)
	nop
	shlq	#6,r2				; silent: the phase runs on
	movei	#.fe,r0
	jump	t,(r0)
	add	r2,r1
.act:	moveq	#0,r29				; r4: where, r29: what to keep there
	subq	#1,r29
	move	r8,r4
	shlq	#8,r4
	movei	#modbuf-(BLK*4),r0
	add	r0,r4
	move	r8,r0
	and	r12,r0
	jr	ne,.dst
	or	r8,r12
	moveq	#0,r29
.dst:	move	r7,r6
	sub	r3,r6
	move	r6,r0				; ramp step, rounded towards 0: down, a slow decay would fall
	sharq	#31,r0				; by a whole unit per sample
	shrq	#26,r0
	add	r0,r6
	sharq	#6,r6
	movei	#BLK,r5
	cmpq	#4,r31				; operator 1: feedback
	jr	ne,.nfb
	nop
	load	(r15+FM_FB),r30
	cmpq	#0,r30
	movei	#.fbk,r0
	jump	ne,(r0)
	nop
.nfb:	cmpq	#0,r26
	movei	#.mod,r0
	jump	ne,(r0)
	nop
.l0:	add	r2,r1				; alone
	move	r1,r8
	shrq	#22,r8
	and	r18,r8
	add	r17,r8
	load	(r8),r8
	load	(r4),r9
	imult	r3,r8
	and	r29,r9
	sharq	#17,r8
	add	r6,r3
	add	r8,r9
	subq	#1,r5
	store	r9,(r4)
	jr	ne,.l0
	addqt	#4,r4
	movei	#.fe,r0
	jump	t,(r0)
	nop
.mod:	shlq	#8,r26
	movei	#modbuf-(BLK*4),r0
	add	r0,r26
	movei	#.l1,r0
.l1:	load	(r26),r8			; modulated: +-8192 = +-4 turns
	add	r2,r1
	shlq	#21,r8
	addqt	#4,r26
	add	r1,r8
	shrq	#22,r8
	and	r18,r8
	add	r17,r8
	load	(r8),r8
	load	(r4),r9
	imult	r3,r8
	and	r29,r9
	sharq	#17,r8
	add	r6,r3
	add	r8,r9
	subq	#1,r5
	store	r9,(r4)
	jump	ne,(r0)
	addqt	#4,r4
	movei	#.fe,r0
	jump	t,(r0)
	nop
.fbk:	addq	#12,r30				; the sum of its last two outputs << (12 + feedback)
	neg	r30
	load	(r15+FM_F1),r26
	load	(r15+FM_F2),r27
	movei	#.l2,r0
.l2:	add	r26,r27
	add	r2,r1
	sh	r30,r27
	move	r27,r8
	move	r26,r27
	add	r1,r8
	shrq	#22,r8
	and	r18,r8
	add	r17,r8
	load	(r8),r26
	load	(r4),r9
	imult	r3,r26
	and	r29,r9
	sharq	#17,r26
	add	r6,r3
	add	r26,r9
	subq	#1,r5
	store	r9,(r4)
	jump	ne,(r0)
	addqt	#4,r4
	store	r26,(r15+FM_F1)
	store	r27,(r15+FM_F2)
.fe:	store	r1,(r14+OP_PHASE)
	store	r7,(r14+OP_AMP)
	shrq	#8,r19
	addqt	#32,r14
	subq	#1,r31
	movei	#.fo,r0
	jump	ne,(r0)
	addqt	#32,r14
	; the channel (B) into the mix, through the YM2612's output stage: its converter jumps by
	; FM_STEP at zero ("ladder effect"), much of the Mega Drive's sound at low levels
	btst	#1,r12
	movei	#.fn,r0
	jump	eq,(r0)
	move	r16,r4
	movei	#modbuf+(BLK*4),r26
	movei	#BLK,r5
	movei	#FM_STEP,r6
	movei	#.fm,r0
.fm:	load	(r26),r8
	load	(r4),r9
	shlq	#2,r8				; the channel clipped at 14 bits, as in the chip: loud effects
	sat16s	r8				; add up to 4 operators
	addqt	#4,r26
	sharq	#2,r8
	move	r8,r3
	addq	#1,r3				; (-1 is a rounded 0)
	add	r8,r9
	sharq	#31,r3
	and	r6,r3				; the step below zero only: silence stays 0
	sub	r3,r9
	subq	#1,r5
	store	r9,(r4)
	jump	ne,(r0)
	addqt	#4,r4
.fn:	subq	#1,r28
	movei	#.fc,r0
	jump	ne,(r0)
	addqt	#32,r15
	; PSG: 3 squares
	movei	#psg_st,r14
	moveq	#3,r15
.pc:	load	(r14+1),r1
	move	r1,r2
	load	(r14),r1
	load	(r14+2),r3
	cmpq	#0,r3
	jr	ne,.ps
	nop
	move	r2,r0				; silent: the phase runs on
	shlq	#6,r0
	movei	#.pn,r17
	jump	t,(r17)
	add	r0,r1
.ps:	move	r16,r4
	movei	#BLK,r5
.psl:	add	r2,r1
	move	r1,r8
	sharq	#31,r8				; -1 in the second half
	move	r3,r7
	xor	r8,r7
	sub	r8,r7
	load	(r4),r9
	add	r7,r9
	store	r9,(r4)
	subq	#1,r5
	jr	ne,.psl
	addqt	#4,r4
.pn:	store	r1,(r14)
	subq	#1,r15
	movei	#.pc,r0
	jump	ne,(r0)
	addqt	#16,r14
	; PSG noise (psg_st + 48): phase, step, amplitude, mode; shift register noise_sr
	load	(r14+2),r3
	cmpq	#0,r3
	movei	#.nx,r0
	jump	eq,(r0)
	nop
	load	(r14+1),r1
	move	r1,r2
	load	(r14),r1
	movei	#noise_sr,r0
	load	(r0),r15
	move	r16,r4
	movei	#BLK,r5
	movei	#.nsl,r18
.nsl:	add	r2,r1
	jr	cc,.nn				; a step of the noise clock: shift
	nop
	move	r15,r6
	shrq	#3,r6
	xor	r15,r6
	moveq	#1,r7
	and	r7,r6				; feedback: bits 0 ^ 3
	shrq	#1,r15
	shlq	#15,r6
	or	r6,r15
.nn:	move	r3,r7
	btst	#0,r15
	jr	ne,.np
	nop
	neg	r7
.np:	load	(r4),r9
	add	r7,r9
	store	r9,(r4)
	subq	#1,r5
	jump	ne,(r18)
	addqt	#4,r4
	store	r1,(r14)
	movei	#noise_sr,r0
	store	r15,(r0)
.nx:	; DAC sample: dac_st = playing, position (16.16), -, bytes, address, &dac_left
	movei	#dac_st,r14
	load	(r14),r0
	cmpq	#0,r0
	movei	#.dx,r0
	jump	eq,(r0)
	nop
	movei	#ta_hi,r0			; step: DAC_C / (1024 - timer A), at every block (the
	load	(r0),r1				; driver may set the timer after the start)
	shlq	#2,r1
	movei	#ta_lo,r0
	load	(r0),r2
	moveq	#3,r3
	and	r3,r2
	or	r2,r1
	movei	#1024,r3
	sub	r1,r3
	jr	ne,.dd
	nop
	moveq	#1,r3
.dd:	movei	#DAC_C,r2
	div	r3,r2
	or	r2,r2
	load	(r14+1),r1			; position
	load	(r14+3),r7			; bytes
	load	(r14+4),r3			; address
	movei	#128,r6
	movei	#DAC_MUL,r19
	move	r16,r4
	movei	#BLK,r5
	movei	#.dsl,r18
	movei	#.dp,r0
.dsl:	add	r2,r1
	move	r1,r8
	shrq	#16,r8
	cmp	r7,r8				; byte - bytes
	jump	cs,(r0)
	nop
	moveq	#0,r9				; the end: the 68000 calls the driver's end
	store	r9,(r14)
	load	(r14+5),r8
	movei	#.dx,r0
	loadw	(r13),r7			; (not if it has just started another one)
	cmp	r7,r21
	jump	ne,(r0)
	nop
	load	(r8),r7			; (hardware bug: an external store must follow a
	or	r7,r7				; completed external load)
	store	r9,(r8)				; dac_left := 0
	jump	t,(r0)
	nop
.dp:	add	r3,r8
	loadb	(r8),r8				; 8-bit unsigned
	sub	r6,r8
	imult	r19,r8
	load	(r4),r9
	add	r8,r9
	store	r9,(r4)
	subq	#1,r5
	jump	ne,(r18)
	addqt	#4,r4
	store	r1,(r14+1)
.dx:	; a soft low-pass (y += (x - y) * 3 / 4, -3 dB near 5 kHz: the Mega Drive's output has one,
	; at 3 kHz), then clamp to 16 bits
	movei	#lp_y,r14
	load	(r14),r3
	movei	#32767,r6
	movei	#-32768,r7
	move	r16,r4
	movei	#BLK,r5
	movei	#.csl,r0
.csl:	load	(r4),r8
	sub	r3,r8
	move	r8,r2
	sharq	#2,r2
	sub	r2,r8
	add	r8,r3
	move	r3,r8
	cmp	r6,r8
	jr	mi,.c1
	nop
	move	r6,r8
.c1:	cmp	r7,r8
	jr	pl,.c2
	nop
	move	r7,r8
.c2:	store	r8,(r4)
	subq	#1,r5
	jump	ne,(r0)
	addqt	#4,r4
	store	r3,(r14)
	jump	t,(r24)
	nop

; an interrupt that should not come (vector r27): counted (irq_n), its enable bit cleared, its
; latch too. Uses r27-r30 only (r20-r26 belong to the I2S interrupt).
x_irq0:	movei	#x_irq,r30
	jump	t,(r30)
	moveq	#0,r27
x_irq2:	movei	#x_irq,r30
	jump	t,(r30)
	moveq	#2,r27
x_irq3:	movei	#x_irq,r30
	jump	t,(r30)
	moveq	#3,r27
x_irq4:	movei	#x_irq,r30
	jump	t,(r30)
	moveq	#4,r27
x_irq5:	moveq	#5,r27
x_irq:	movei	#irq_n,r30
	move	r27,r28
	shlq	#2,r28
	add	r28,r30
	load	(r30),r28
	addq	#1,r28
	store	r28,(r30)
	movei	#D_FLAGS,r30
	load	(r30),r29
	cmpq	#5,r27
	jr	ne,.lo
	nop
	movei	#$10000,r28			; external 1: enable bit 16, latch bit 17
	or	r28,r29
	xor	r28,r29
	movei	#$20000,r28
	jr	t,.cl
	or	r28,r29
.lo:	neg	r27				; others: enable $10 << n, latch $200 << n
	movei	#$10,r28
	sh	r27,r28
	or	r28,r29
	xor	r28,r29
	movei	#$200,r28
	sh	r27,r28
	or	r28,r29
.cl:	load	(r31),r28
	bclr	#3,r29
	addq	#2,r28
	addq	#4,r31
	jump	t,(r28)
	store	r29,(r30)

;---------------------------------------------------------------------------- tables, state
	.long
irq_n:		dc.l	0,0,0,0,0,0		; interrupts seen (1: I2S, not counted)
slot_op:	dc.l	0,2,1,3			; $40 / $44 / $48 / $4C -> operator 1 / 3 / 2 / 4
; by algorithm, a byte per operator (1 in the low one): modulated by (0 none, 1 A, 2 B) | into (1 A,
; 2 B: the output, or on its way) << 2 | in place of what is there << 4
alg_rt:		dc.l	$19151514		; 1 > 2 > 3 > 4
		dc.l	$19150414		; (1 + 2) > 3 > 4
		dc.l	$19061814		; (1 + (2 > 3)) > 4
		dc.l	$19041514		; ((1 > 2) + 3) > 4
		dc.l	$09141914		; (1 > 2) + (3 > 4)
		dc.l	$09091914		; 1 > (2, 3, 4)
		dc.l	$08081914		; (1 > 2) + 3 + 4
		dc.l	$08080818		; 1 + 2 + 3 + 4
isr_on:		dc.l	0			; dsp_main ready (the interrupt mixes)
	.include "../build/gen/dsp_tab.s"
	.long
st_start:
fm_st:		ds.l	6*FM_SZ
op_st:		ds.l	6*4*OP_SZ
psg_st:		ds.l	4*4			; phase, step, amplitude, N (noise: mode)
noise_st	equ	psg_st+48
dac_st:		ds.l	6			; playing, position (16.16), (unused), bytes, address,
						; &dac_left
psg_latch:	ds.l	1
noise_sr:	ds.l	1			; noise shift register (16 bits)
dac_en:		ds.l	1
ta_hi:		ds.l	1
ta_lo:		ds.l	1
produced:	ds.l	1			; samples mixed (mix)
lp_y:		ds.l	1			; the low-pass's last output
mixbuf:		ds.l	2*BLK			; two blocks: the interrupt plays one
modbuf:		ds.l	2*BLK			; A, B (mix)
st_end:
dsp_end:
	.if	dsp_end>(D_ENDRAM-64)
	.error	"DSP program too big"
	.endif
