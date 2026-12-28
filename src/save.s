; Zero Tolerance (Jaguar) - progress saved in the cartridge EEPROM (128 bytes, 93C46).
; The Mega Drive game has passwords only: the one it computes when a level is completed
; ($058720, 9 characters) is kept in the EEPROM, and put back at power on where the game keeps
; it across a soft reset ($FF000A, set to "_________" only at the first boot): the options
; screen shows it and a new game starts from it, as after a reset on the Mega Drive.
; Layout: words 0-4 the 9 characters (+ 0), word 5 SAVE_MAGIC, word 63 Atari's checksum (sum of
; words 0-62, xor $FFFF). Any fault (bad checksum, no EEPROM): nothing is restored; the routines
; never wait for the chip (fixed delays, as Atari's EEPROM.S).
; * + # + Option held in a 2D screen (title, options) clears the save (Atari standard).

	.68000

SAVE_MAGIC	equ	$5A54			; "ZT"
GPIO_0		equ	$F14800			; DI on bit 0 (write), each access clocks the chip
GPIO_1		equ	$F15000			; any access strobes chip select
EE_READ		equ	%110000000		; 9-bit commands: start, opcode, 6-bit address
EE_EWEN		equ	%100110000
EE_WRITE	equ	%101000000
EE_EWDS		equ	%100000000
SAVE_KEYS	equ	(1<<KEY_STAR)|(1<<KEY_HASH)|(1<<OPTION)	; jag_pad bits

;---------------------------------------------------------------------------- hooks
; end of the password encoder ($058978: rts): a0 = past the 9 characters. Saves everything.
save_pw:
	movem.l	d0-d3/a0-a2,-(a7)
	lea	-9(a0),a1
	lea	save_buf,a2			; words 0-4: the characters
	moveq	#0,d2				; changed?
	moveq	#9-1,d1
.lc:	move.b	(a1)+,d0
	cmp.b	(a2),d0
	beq.s	.ls
	moveq	#1,d2
.ls:	move.b	d0,(a2)+
	dbf	d1,.lc
	clr.b	(a2)
	tst.w	d2
	beq.s	.out
	bsr	save_write
.out:	movem.l	(a7)+,d0-d3/a0-a2
	rts

; end of the game's init ($0006DA): the saved password, once, at power on. Saves everything.
save_restore:
	movem.l	d0-d2/a0-a1,-(a7)
	tst.b	save_done
	bne.s	.out
	st	save_done
	bsr	save_read
	tst.w	d0
	bne.s	.out				; nothing valid
	lea	save_buf,a0
	lea	ZRAM+$A,a1
	moveq	#9-1,d1
.lc:	move.b	(a0)+,(a1)+
	dbf	d1,.lc
	clr.b	(a1)
.out:	movem.l	(a7)+,d0-d2/a0-a1
	rts

; VBlank, 2D mode: * + # + Option clears the save. d0 = jag_pad. Saves everything.
save_clrkeys:
	movem.l	d0-d3/a0-a2,-(a7)
	tst.b	save_clr
	bne.s	.held
	andi.l	#SAVE_KEYS,d0
	cmpi.l	#SAVE_KEYS,d0
	bne.s	.out
	st	save_clr
	lea	save_buf,a0			; blank: the game's own "no password"
	moveq	#9-1,d1
.lb:	move.b	#$5F,(a0)+
	dbf	d1,.lb
	clr.b	(a0)
	.if	ZT_SAVETEST			; test build: a known password instead (MAME nvram)
	lea	save_buf,a0
	move.l	#"TEST",(a0)+
	move.l	#"PASS",(a0)+
	move.b	#"9",(a0)+
	.endif
	bsr	save_write
	lea	ZRAM+$A,a1			; and the one in memory
	lea	save_buf,a0
	moveq	#10-1,d1
.lm:	move.b	(a0)+,(a1)+
	dbf	d1,.lm
	bra.s	.out
.held:	andi.l	#SAVE_KEYS,d0			; released: armed again
	bne.s	.out
	sf	save_clr
.out:	movem.l	(a7)+,d0-d3/a0-a2
	rts

;---------------------------------------------------------------------------- EEPROM
; save_buf -> words 0-5, then the checksum (word 63). Uses d0-d3.
save_write:
	moveq	#0,d3				; checksum: words 0-5 (the others read as they are)
	lea	save_buf,a0
	moveq	#0,d1
.lw:	move.w	(a0)+,d0
	cmpi.w	#5,d1
	bne.s	.ld
	move.w	#SAVE_MAGIC,d0
.ld:	add.w	d0,d3
	bsr	ee_write
	addq.w	#1,d1
	cmpi.w	#6,d1
	blt.s	.lw
.lr:	bsr	ee_read				; words 6-62: whatever they hold
	add.w	d0,d3
	addq.w	#1,d1
	cmpi.w	#63,d1
	blt.s	.lr
	eori.w	#$FFFF,d3
	move.w	d3,d0
	bra	ee_write			; word 63

; words 0-62 checked, words 0-4 -> save_buf. d0 = 0 if valid (checksum, magic, characters).
; Uses d1-d2, a0.
save_read:
	moveq	#0,d2
	lea	save_buf,a0
	moveq	#0,d1
.lr:	bsr	ee_read
	add.w	d0,d2
	cmpi.w	#5,d1
	bcc.s	.ln
	move.w	d0,(a0)+
	bra.s	.nx
.ln:	bne.s	.nx
	cmpi.w	#SAVE_MAGIC,d0
	bne.s	.bad
.nx:	addq.w	#1,d1
	cmpi.w	#63,d1
	blt.s	.lr
	eori.w	#$FFFF,d2
	bsr	ee_read				; d1 = 63
	cmp.w	d0,d2
	bne.s	.bad
	lea	save_buf,a0			; 9 characters A-Z / 0-9 / _ and a 0
	moveq	#9-1,d1
.ch:	move.b	(a0)+,d0
	cmpi.b	#$20,d0
	bcs.s	.bad
	cmpi.b	#$7F,d0
	bcc.s	.bad
	dbf	d1,.ch
	tst.b	(a0)
	bne.s	.bad
	moveq	#0,d0
	rts
.bad:	clr.b	save_buf			; not what the EEPROM holds: save_pw must write
	moveq	#1,d0
	rts

; d1.w = word address (0-63) -> d0.w. Uses nothing else.
ee_read:
	movem.l	d1-d3/a0,-(a7)
	lea	JOYSTICK,a0
	tst.w	GPIO_1-JOYSTICK(a0)		; chip select
	andi.w	#$3F,d1
	ori.w	#EE_READ,d1
	move.w	d1,d2
	bsr	ee_out9
	moveq	#0,d0
	moveq	#16-1,d2			; 16 bits (after the dummy 0 the chip sends first)
.in:	tst.w	GPIO_0-JOYSTICK(a0)		; clock
	nop
	move.w	(a0),d1
	lsr.w	#1,d1				; DO = bit 0
	addx.w	d0,d0
	nop
	nop
	nop
	nop
	nop
	nop
	dbf	d2,.in
	movem.l	(a7)+,d1-d3/a0
	rts

; d0.w -> word d1.w (0-63). Uses nothing else.
ee_write:
	movem.l	d0-d3/a0,-(a7)
	lea	JOYSTICK,a0
	tst.w	GPIO_1-JOYSTICK(a0)
	move.w	#EE_EWEN,d2			; erase / write enable
	bsr	ee_out9
	tst.w	GPIO_1-JOYSTICK(a0)
	andi.w	#$3F,d1
	ori.w	#EE_WRITE,d1
	move.w	d1,d2
	bsr	ee_out9
	move.w	d0,d2
	rol.w	#1,d2				; bit 15 first
	moveq	#16-1,d3
	bsr	ee_outn
	tst.w	GPIO_1-JOYSTICK(a0)
	move.w	#2874,d0			; ~6 ms: the write completes (no status polling)
.wt:	nop
	nop
	nop
	nop
	nop
	nop
	dbf	d0,.wt
	move.w	#EE_EWDS,d2			; erase / write disable
	bsr	ee_out9
	tst.w	GPIO_1-JOYSTICK(a0)
	movem.l	(a7)+,d0-d3/a0
	rts

; d2.w = 9-bit command, sent bit 8 first; ee_outn: d2 rotated so that its first bit is bit 0,
; d3 = bits - 1. a0 = JOYSTICK. Uses d2-d3.
ee_out9:
	rol.w	#8,d2
	moveq	#9-1,d3
ee_outn:
.lo:	move.w	d2,GPIO_0-JOYSTICK(a0)		; DI = bit 0
	nop
	nop
	nop
	nop
	nop
	nop
	rol.w	#1,d2
	dbf	d3,.lo
	rts
