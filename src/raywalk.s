; Zero Tolerance (Jaguar) - rays of the 3D view through the map (the game's $BB00, $BFA2, $C19E, $C39A, $C596)
;
; A ray has two walkers: X looks at the cells behind the vertical grid lines (a0 = cell, d0 = column,
; d1 = row, d2 = fraction of the row), Y behind the horizontal ones (a1, d5 = row, d4 = column, d6).
; The game takes at each step the one that comes first (column, then row; Y when equal), until one of
; them is on a cell that stops the ray or outside the map. Same result here with fewer bus accesses:
; the walker with the long jumps (slope >= 1; the other one is always < 1) goes alone to its first
; cell that is not empty, then the other one goes up to there in a short loop. The cells between the
; two are empty, so only the order of the cells that are not empty counts: it is the game's.
; ray_view sends fewer rays than the game. Checked against the original code by tools/viewcheck.py.
;
; a4 = slopes (X, Y: 8.8), d7 = $FF. a2, a3 = map limits (column, row).

; one step of the X / Y walker, slope >= 1
	.macro	XLONG	xq,xqa,ya,yaa
	\xqa	#1,a0
	\xq	#1,d0
	add.w	(a4),d2
	move.w	d2,d3
	and.w	d7,d2
	lsr.w	#8,d3
	\ya	d3,d1
	lsl.w	#5,d3
	\yaa	d3,a0
	.endm
	.macro	YLONG	xa,xaa,yq,yaa
	\yaa	#32,a1
	\yq	#1,d5
	add.w	2(a4),d6
	move.w	d6,d3
	and.w	d7,d6
	lsr.w	#8,d3
	\xa	d3,d4
	\xaa	d3,a1
	.endm

; cell at \ptr (the game's $C014, $C044...), called by bsr from the walk
	.macro	CELL	ptr,frac,slope,diag,hit
	moveq	#0,d3
	move.b	(\ptr),d3
	lea	-$43A(a6),a5
	move.b	(a5,d3.w),d3			; type
	beq.s	.f\~
.t\~:	cmpi.b	#6,d3
	bcc.s	.s\~
	cmpi.b	#\diag,d3
	bne.s	.h\~
	move.w	\frac,d3
	add.w	\slope,d3
	cmp.w	d7,d3
	bhi.s	.r\~				; beside the diagonal
	moveq	#\diag,d3
.h\~:	addq.l	#4,a7				; hit: end of the ray
	cmpa.l	-$7188(a6),\ptr
	beq.s	.e\~				; the cell of the ray before: nothing to draw
	tst.b	ray_probe
	bne.s	.r\~
	st	ray_hit
	jmp	\hit
.e\~:	st	ray_hit
.r\~:	rts
.s\~:	cmpi.b	#$79,d3				; $79-$80: plain walls ($9458)
	bcs.s	.c\~
	cmpi.b	#$80,d3
	bhi.s	.c\~
	moveq	#1,d3
	bra.s	.h\~
.c\~:	XCHG	\ptr
	bsr	ray_spec
	XCHG	\ptr
	tst.b	d3
	bne.s	.t\~
	rts
.f\~:	XCHG	\ptr
	bsr	ray_seen
	XCHG	\ptr
	rts
	.endm
	.macro	XCHG	ptr			; the routines of the cells work on the X walker
	.if	^^defined ray_\ptr
	exg	d0,d4
	exg	d1,d5
	exg	d2,d6
	exg	a0,a1
	.endif
	.endm
ray_a1		equ	1

; xq xqa xa xaa: addq.w addq.l add.w adda.w, or sub; xgt xlt: branch if further / less far; same for y.
; dgx hx dgy hy: diagonal wall type that the X / Y walker can miss, the game's code for a hit.
	.macro	RAY	xq,xqa,xa,xaa,xgt,xlt,xlim,yq,ya,yaa,ygt,ylim,dgx,hx,dgy,hy
	movea.w	\xlim(a6),a2
	movea.w	\ylim(a6),a3
	cmpi.w	#256,(a4)
	bcc	.sx

; --- X slope < 1: Y first
.sy:	cmp.w	a2,d4
	\xgt	.dx
	cmp.w	a3,d5
	\ygt	.dx
	tst.b	(a1)
	bne.s	.dx
	YLONG	\xa,\xaa,\yq,\yaa
	bra.s	.sy
.dx:	move.w	d4,d3				; X stops at Y's column, or just outside the map
	cmp.w	a2,d3
	beq.s	.dx1
	\xlt	.dx1
	move.w	a2,d3
	\xq	#1,d3
.dx1:	movea.w	d3,a5
	sub.w	d0,d3
	.if	\xlim = -$71C6
	neg.w	d3
	.endif
	ble.s	.dx3				; already there
	cmp.w	a3,d1
	\ygt	.out
	subq.w	#1,d3
	move.w	d3,d0				; (d0: steps left)
	move.w	(a4),d3
.dx2:	tst.b	(a0)
	bne.s	.dxh
	\xqa	#1,a0
	add.b	d3,d2
	bcs.s	.dxc
	dbf	d0,.dx2
	bra.s	.dx4
.dxc:	\yaa	#32,a0
	\yq	#1,d1
	dbf	d0,.dxl
	bra.s	.dx4
.dxl:	cmp.w	a3,d1
	\ygt	.out
	bra.s	.dx2
.dxh:
	.if	\xlim = -$71C6
	addq.w	#1,d0
	.else
	not.w	d0
	.endif
	add.w	a5,d0
	bra.s	.dxt
.dx4:	move.w	a5,d0
.dx3:	cmp.w	d4,d0
	\xlt	.out				; (outside the map)
	bne.s	.yl
	cmp.w	a2,d0
	\xgt	.out
	cmp.w	d5,d1				; same column: X only if its row comes before
	beq.s	.yl
	\ygt	.yl
	cmp.w	a3,d1
	\ygt	.out
	tst.b	(a0)
	beq.s	.dxs
.dxt:	bsr	.tx
	movea.w	\xlim(a6),a2
	movea.w	\ylim(a6),a3
.dxs:	\xqa	#1,a0
	\xq	#1,d0
	add.b	1(a4),d2
	bcc	.dx
	\yaa	#32,a0
	\yq	#1,d1
	bra	.dx
.yl:	cmp.w	a2,d4				; Y's turn
	\xgt	.out
	cmp.w	a3,d5
	\ygt	.out
	tst.b	(a1)
	beq.s	.yl1
	bsr	.ty
	movea.w	\xlim(a6),a2
	movea.w	\ylim(a6),a3
.yl1:	YLONG	\xa,\xaa,\yq,\yaa
	bra	.sy
.out:	rts

; --- Y slope < 1: X first
.sx:	cmp.w	a2,d0
	\xgt	.dy
	cmp.w	a3,d1
	\ygt	.dy
	tst.b	(a0)
	bne.s	.dy
	XLONG	\xq,\xqa,\ya,\yaa
	bra.s	.sx
.dy:	cmp.w	d0,d4
	beq.s	.dye
	\xgt	.xl
	move.w	a3,d3				; Y goes on until X's column, or outside the map
	sub.w	d5,d3
	.if	\ylim = -$71CC
	neg.w	d3
	.endif
	blt	.out
	move.w	d3,d5				; (d5: steps left)
	move.b	3(a4),d3
	lea	32,a5
	.if	\ylim = -$71CC
	lea	-32,a5
	.endif
.dy2:	tst.b	(a1)
	bne.s	.dyh
	adda.w	a5,a1
	add.b	d3,d6
	bcs.s	.dyc
	dbf	d5,.dy2
	rts
.dyc:	\xqa	#1,a1
	\xq	#1,d4
	cmp.w	d0,d4
	beq.s	.dyr
	dbf	d5,.dy2
	rts
.dyr:	subq.w	#1,d5				; X's column: back to a row number
	.if	\ylim = -$71CA
	neg.w	d5
	.endif
	add.w	a3,d5
.dye:	cmp.w	d1,d5				; same column: Y until X's row
	\ygt	.xl
	cmp.w	a2,d4
	\xgt	.out
	cmp.w	a3,d5
	\ygt	.out
	tst.b	(a1)
	bne.s	.dyt
	bra.s	.dys
.dyh:
	.if	\ylim = -$71CA
	neg.w	d5
	.endif
	add.w	a3,d5
.dyt:	bsr	.ty
	movea.w	\xlim(a6),a2
	movea.w	\ylim(a6),a3
.dys:	\yaa	#32,a1
	\yq	#1,d5
	add.b	3(a4),d6
	bcc	.dy
	\xqa	#1,a1
	\xq	#1,d4
	bra	.dy
.xl:	cmp.w	a2,d0				; X's turn
	\xgt	.out
	cmp.w	a3,d1
	\ygt	.out
	tst.b	(a0)
	beq.s	.xl1
	bsr	.tx
	movea.w	\xlim(a6),a2
	movea.w	\ylim(a6),a3
.xl1:	XLONG	\xq,\xqa,\ya,\yaa
	bra	.sx

; cell that is not empty: returns if the ray goes through, else ends the ray
.tx:	CELL	a0,d2,(a4),\dgx,\hx
.ty:	CELL	a1,d6,2(a4),\dgy,\hy
	.endm

ray_xpyp:
	RAY	addq.w,addq.l,add.w,adda.w,bgt,blt,-$71C8,addq.w,add.w,adda.w,bgt,-$71CA,2,zt_00C088,4,zt_00C0B4
ray_xpym:
	RAY	addq.w,addq.l,add.w,adda.w,bgt,blt,-$71C8,subq.w,sub.w,suba.w,blt,-$71CC,3,zt_00C284,5,zt_00C2E2
ray_xmym:
	RAY	subq.w,subq.l,sub.w,suba.w,blt,bgt,-$71C6,subq.w,sub.w,suba.w,blt,-$71CC,4,zt_00C480,2,zt_00C4AC
ray_xmyp:
	RAY	subq.w,subq.l,sub.w,suba.w,blt,bgt,-$71C6,addq.w,add.w,adda.w,bgt,-$71CA,5,zt_00C67C,3,zt_00C6DA

; $9226: cell type d3 (>= 6), a0 = cell -> its routine, direct (hal_dcall looks the address up each
; time). Returns the type it stands for, 0 = goes through. In a probe ray (ray_view): no side effect.
ray_spec:
	andi.w	#$FF,d3
	tst.b	ray_probe
	bne.s	.probe
	lsl.w	#2,d3
	move.l	a4,-(a7)
	lea	spec_tab,a4
	movea.l	(a4,d3.w),a4
	cmpa.l	#zt_009454,a4			; always goes through
	beq.s	.free
	lsr.w	#2,d3
	move.w	d1,-(a7)			; (an enemy that wakes up loses the row of the ray, $9C0E)
	jsr	(a4)
	move.w	(a7)+,d1
	movea.l	(a7)+,a4
	tst.w	d3
	rts
.free:	movea.l	(a7)+,a4
	bsr	ray_seen
	moveq	#0,d3
	rts
.probe:	lea	r3d_dcell,a3			; doors already recorded in this view (r3d.s r3d_door): they
	move.w	r3d_dv,d3			; go through and do nothing more
	bra.s	.pn
.pl:	cmpa.l	(a3)+,a0
	beq.s	.pd
.pn:	dbf	d3,.pl
	bra.s	.stop
.pd:	moveq	#0,d3
	rts
.stop:	addq.l	#8,a7				; anything else: end of the probe, without a hit
	rts

; cell a0 has nothing more to do in this view (goes through; its object is recorded, $113A2): empty
; until ray_view puts it back. (Neither the VBlank nor the rays need the map as it was.)
ray_seen:
	.if	^^defined ZT_ORIGRAYS		; -dZT_ORIGRAYS=1 (env ZT_ORIGRAYS): test build, the game's rays
	rts
	.endif
	move.l	a3,-(a7)
	movea.l	ray_sp,a3
	cmpa.l	#ray_sl+RAY_NSEEN*6,a3
	bcc.s	.full
	move.l	a0,(a3)+
	move.b	(a0),(a3)
	addq.l	#2,a3
	move.l	a3,ray_sp
	clr.b	(a0)
.full:	movea.l	(a7)+,a3
	rts

; the rays of a view, columns 0-$80 ($BB00: every other one; $BB28: all, view from inside a special cell).
; When a ray stops on a wall, a probe ray is sent at the last column of the wall's face (ray_end,
; r3d_face): if it stops on the same cell, the rays between them do too (a cell is too wide to be
; between two rays that meet on the same cell) and are not needed. Else the last column that does is
; searched by halves.
ray_view2:
	moveq	#2,d0
	bra.s	ray_view
ray_view1:
	moveq	#1,d0
ray_view:
	move.w	d0,ray_step
	movea.l	-$71EE(a6),a0			; no probes inside a cell with a diagonal wall (its faces
	moveq	#0,d0				; are drawn at the start of the rays) or with an enemy that
	move.b	(a0),d0
	lea	-$43A(a6),a5
	move.b	(a5,d0.w),d0			; sleeps (only a ray along an axis wakes it up: this view)
	lea	.nop(pc),a0
.n1:	move.b	(a0)+,d1			; first type - 1, last type
	beq.s	.n2
	cmp.b	(a0)+,d0
	bhi.s	.n1
	cmp.b	d1,d0
.n2:	shi	ray_nop
	move.w	-$718C(a6),d0
.ray:	sf	ray_hit				; column d0
	move.w	#-1,ray_end
	add.w	d0,d0				; (.angle2)
	lea	$9124,a0
	move.w	(a0,d0.w),d0
	add.w	-$71FC(a6),d0
	andi.w	#$1FF,d0
	jsr	zt_00BC90
	move.w	ray_end,d1
	bmi	.next				; no face (most rays)
	tst.b	ray_hit
	beq	.next
	tst.b	ray_nop
	bne	.next
	move.w	#$7FFF,ray_miss
.try:	move.w	-$718C(a6),d0			; probe at column d1
	sub.w	d0,d1
	cmpi.w	#2,ray_step
	bne.s	.s1
	bclr	#0,d1
.s1:	cmpi.w	#3,d1
	blt.s	.next
	add.w	d1,d0
	move.w	d0,ray_col
	bsr	.angle2
	move.w	d0,d1
	andi.w	#$7F,d1				; along an axis: the game's own code, no probe
	beq.s	.miss
	sf	ray_hit
	st	ray_probe
	jsr	zt_00BC90
	sf	ray_probe
	tst.b	ray_hit
	beq.s	.miss
	move.w	ray_col,-$718C(a6)
	cmpi.w	#$7FFF,ray_miss
	beq.s	.next
	bra.s	.half
.miss:	move.w	ray_col,ray_miss
.half:	move.w	ray_miss,d1
	add.w	-$718C(a6),d1
	lsr.w	#1,d1
	bra.s	.try
.next:	move.w	-$718C(a6),d0
	add.w	ray_step,d0
	move.w	d0,-$718C(a6)
	cmpi.w	#$80,d0
	ble	.ray
	movea.l	ray_sp,a0			; the cells emptied by ray_seen
	lea	ray_sl,a1
.bk:	cmpa.l	a1,a0
	beq.s	.done
	subq.l	#2,a0
	move.b	(a0),d0
	movea.l	-(a0),a2
	move.b	d0,(a2)
	bra.s	.bk
.done:	jmp	zt_00BB4E
.angle2:
	lea	$9124,a0			; angle of column d0
	add.w	d0,d0
	move.w	(a0,d0.w),d0
	add.w	-$71FC(a6),d0
	andi.w	#$1FF,d0
	rts

.nop:	dc.b	1,5,$25,$26,$28,$2B,$64,$6B,0,0
ray_init:
	lea	zt_00923A,a2			; the game's table (Mega Drive addresses)
	lea	spec_tab,a3
	move.w	#SPEC_N-1,d2
.t:	move.l	(a2)+,d0
	bsr	dispatch_find
	move.l	a0,(a3)+
	dbf	d2,.t
	rts
