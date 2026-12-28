; Zero Tolerance (Jaguar) - cartridge boot stub, linked at $802000.
; 0. stops the DSP (the BIOS's sound program) and the GPU, their interrupts off (rule 4)
; 1. points the OP at a stop object of its own (the boot ROM's list at $1000 is about to be
;    overwritten; OLP written by the GPU: rule 7)
; 2. copies the program to $020000 and the first 128 KB of the Mega Drive ROM copy to the same
;    addresses in DRAM ($000400-$01FFFF), then starts the program.

	.include "JAGUAR.INC"
	.include "mem.inc"

STOP_ADR equ	$1FFF00

	.68000
	.text
boot:
	move.w	#$2700,sr
	moveq	#0,d0
	move.l	d0,D_CTRL			; the BIOS's sound program stopped first: it reads main
						; RAM, which is about to be overwritten (it then runs wild,
						; writing anywhere: seen on JagMCP, not on MAME)
	move.l	d0,G_CTRL
	nop
	nop
	nop
	nop
	move.l	d0,D_FLAGS
	move.l	d0,G_FLAGS
	lea	$1FF000,a7
	move.l	#$00070007,G_END
	lea	STOP_ADR,a0
	move.l	d0,(a0)+
	move.l	#STOPOBJ,(a0)
	; set_olp -> GPU local RAM (long moves)
	lea	set_olp_img(pc),a0
	lea	$F03000,a1
	moveq	#(set_olp_end-set_olp+3)/4-1,d0
.g:	move.l	(a0)+,(a1)+
	dbf	d0,.g
	move.l	#STOP_ADR,d0
	swap	d0
	move.l	d0,olp_val
	move.l	#set_olp,G_PC
	move.l	#RISCGO,G_CTRL
.wt:	move.l	G_CTRL,d0
	btst	#0,d0
	bne.s	.wt
	; program image (cartridge $802100) -> $020000
	lea	$802100,a0
	lea	$020000,a1
	move.l	img_size(pc),d0
	addq.l	#3,d0
	lsr.l	#2,d0
.c1:	move.l	(a0)+,(a1)+
	subq.l	#1,d0
	bne.s	.c1
	; MD ROM $000400-$01FFFF (cartridge $A00400) -> $000400
	lea	$A00400,a0
	lea	$000400,a1
	move.l	#($20000-$400)/4,d0
.c2:	move.l	(a0)+,(a1)+
	subq.l	#1,d0
	bne.s	.c2
	jmp	$020000				; (wall textures: loaded strip by strip, r3d.s)

	.long
img_size:
	dc.l	$5A54494D			; "ZTIM": replaced by the program size (build.py)

	.long
set_olp_img:
	.gpu
	.org	$F03000
set_olp:
	movei	#olp_val,r1
	load	(r1),r0
	movei	#OLP,r2
	store	r0,(r2)
	movei	#G_CTRL,r1
	moveq	#0,r3
	store	r3,(r1)				; the GPU stops itself
	nop
	nop
	.long
olp_val: dc.l	0
set_olp_end:
	.68000
