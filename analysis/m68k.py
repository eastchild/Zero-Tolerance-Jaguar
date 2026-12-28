"""MC68000 instruction decoder with structured operands.

decode(mem, addr) -> Insn or None (None = not a valid 68000 instruction).
mem is a bytes-like object indexed by address (the MD ROM, base 0).

Operands are Op objects; kind is one of
  dn an ind postinc predec disp idx absw absl pcdisp pcidx imm
  ccr sr usp reglist   and for branches: target (value = absolute address).
"""

SIZES = {0: "b", 1: "w", 2: "l"}
CC = ["t", "f", "hi", "ls", "cc", "cs", "ne", "eq", "vc", "vs", "pl", "mi", "ge", "lt", "gt", "le"]


def s8(v):
    return v - 0x100 if v & 0x80 else v


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def s32(v):
    return v - 0x100000000 if v & 0x80000000 else v


class Op:
    __slots__ = ("kind", "reg", "value", "xreg", "xlong", "size", "at")

    def __init__(self, kind, reg=0, value=0, xreg=None, xlong=False, size=None, at=None):
        self.kind = kind      # see module doc
        self.reg = reg        # register number (an/dn/...); for idx: base An
        self.value = value    # displacement / absolute address / immediate / reglist mask
        self.xreg = xreg      # index register name "d3" / "a1"
        self.xlong = xlong    # index register size .l
        self.size = size      # immediate size
        self.at = at          # address of the extension word(s) holding value (for relocation)

    def __repr__(self):
        return "Op(%s,%r,%r)" % (self.kind, self.reg, self.value)

    # memory-referencing absolute value (for analysis)
    def abs_addr(self, pc_base=None):
        if self.kind in ("absw", "absl"):
            return self.value & 0xFFFFFF
        if self.kind == "pcdisp":
            return self.value
        return None


class Insn:
    __slots__ = ("addr", "length", "mn", "size", "ops", "flow", "target", "cond")

    def __init__(self, addr, mn, size=None, ops=()):
        self.addr = addr
        self.mn = mn          # mnemonic without size
        self.size = size      # "b"/"w"/"l"/"s" or None
        self.ops = list(ops)
        self.length = 0
        self.flow = None      # None, "jump", "branch", "call", "ret", "ijump", "icall", "stop"
        self.target = None    # static target of jump/branch/call
        self.cond = None

    def __repr__(self):
        return "%06X %s" % (self.addr, self.text())

    def text(self, lab=None):
        m = self.mn + ("." + self.size if self.size else "")
        return m + (" " + ",".join(fmt_op(o, lab) for o in self.ops) if self.ops else "")


def regname(n):
    return ("d%d" % n) if n < 8 else ("a%d" % (n - 8) if n != 15 else "sp")


def fmt_hex(v):
    if v < 0:
        return "-$%X" % -v
    return "$%X" % v


def fmt_reglist(mask):
    # mask bit i = register i (d0..d7, a0..a7)
    out = []
    i = 0
    while i < 16:
        if mask & (1 << i):
            j = i
            while j + 1 < 16 and (mask & (1 << (j + 1))) and (j + 1) // 8 == i // 8:
                j += 1
            n1 = ("d%d" if i < 8 else "a%d") % (i & 7)
            n2 = ("d%d" if j < 8 else "a%d") % (j & 7)
            out.append(n1 if i == j else n1 + "-" + n2)
            i = j + 1
        else:
            i += 1
    return "/".join(out)


def fmt_op(o, lab=None):
    k = o.kind
    if k == "dn":
        return "d%d" % o.reg
    if k == "an":
        return "a%d" % o.reg
    if k == "ind":
        return "(a%d)" % o.reg
    if k == "postinc":
        return "(a%d)+" % o.reg
    if k == "predec":
        return "-(a%d)" % o.reg
    if k == "disp":
        return "%s(a%d)" % (fmt_hex(o.value), o.reg)
    if k == "idx":
        return "%s(a%d,%s.%s)" % (fmt_hex(o.value), o.reg, o.xreg, "l" if o.xlong else "w")
    if k == "absw":
        return "%s.w" % fmt_hex(o.value)
    if k == "absl":
        return "%s.l" % fmt_hex(o.value)
    if k == "pcdisp":
        return "%s(pc)" % ((lab(o.value) if lab else None) or fmt_hex(o.value))
    if k == "pcidx":
        return "%s(pc,%s.%s)" % ((lab(o.value) if lab else None) or fmt_hex(o.value), o.xreg,
                                  "l" if o.xlong else "w")
    if k == "imm":
        return "#%s" % fmt_hex(o.value)
    if k in ("ccr", "sr", "usp"):
        return k
    if k == "reglist":
        return fmt_reglist(o.value)
    if k == "target":
        return (lab(o.value) if lab else None) or fmt_hex(o.value)
    raise ValueError(k)


class Bad(Exception):
    pass


class Decoder:
    def __init__(self, mem, addr):
        self.mem = mem
        self.start = addr
        self.pos = addr

    def word(self):
        p = self.pos
        if p + 2 > len(self.mem) or p < 0:
            raise Bad()
        self.pos = p + 2
        return (self.mem[p] << 8) | self.mem[p + 1]

    def long(self):
        return (self.word() << 16) | self.word()

    def ea(self, mode, reg, size):
        """size: 'b','w','l' (needed for immediates)."""
        if mode == 0:
            return Op("dn", reg)
        if mode == 1:
            return Op("an", reg)
        if mode == 2:
            return Op("ind", reg)
        if mode == 3:
            return Op("postinc", reg)
        if mode == 4:
            return Op("predec", reg)
        if mode == 5:
            at = self.pos
            return Op("disp", reg, s16(self.word()), at=at)
        if mode == 6:
            at = self.pos
            ext = self.word()
            if ext & 0x0700:
                raise Bad()
            xr = ("a%d" if ext & 0x8000 else "d%d") % ((ext >> 12) & 7)
            return Op("idx", reg, s8(ext & 0xFF), xr, bool(ext & 0x800), at=at)
        if reg == 0:
            at = self.pos
            return Op("absw", 0, s16(self.word()) & 0xFFFFFFFF, at=at)
        if reg == 1:
            at = self.pos
            return Op("absl", 0, self.long(), at=at)
        if reg == 2:
            base = self.pos
            return Op("pcdisp", 0, base + s16(self.word()), at=base)
        if reg == 3:
            base = self.pos
            ext = self.word()
            if ext & 0x0700:
                raise Bad()
            xr = ("a%d" if ext & 0x8000 else "d%d") % ((ext >> 12) & 7)
            return Op("pcidx", 0, base + s8(ext & 0xFF), xr, bool(ext & 0x800), at=base)
        if reg == 4:
            at = self.pos
            if size == "b":
                w = self.word()
                if w & 0xFF00 and (w & 0xFF00) != 0xFF00:
                    raise Bad()
                return Op("imm", 0, w & 0xFF, size="b", at=at)
            if size == "w":
                return Op("imm", 0, self.word(), size="w", at=at)
            return Op("imm", 0, self.long(), size="l", at=at)
        raise Bad()


# addressing-mode classes, as sets of (mode, reg) checks
def is_data(m, r):      # all but An
    return m != 1 and not (m == 7 and r > 4)


def is_mem(m, r):       # all but Dn, An
    return m >= 2 and not (m == 7 and r > 4)


def is_alt(m, r):       # alterable: no pc-relative, no immediate
    return not (m == 7 and r > 1)


def is_data_alt(m, r):
    return is_data(m, r) and is_alt(m, r)


def is_mem_alt(m, r):
    return is_mem(m, r) and is_alt(m, r)


def is_ctrl(m, r):      # (An), d16(An), d8(An,Xn), abs, pc
    return m in (2, 5, 6) or (m == 7 and r <= 3)


def is_any(m, r):
    return not (m == 7 and r > 4)


def decode(mem, addr):
    d = Decoder(mem, addr)
    try:
        ins = _decode(d)
    except Bad:
        return None
    if ins is None:
        return None
    ins.addr = addr
    ins.length = d.pos - addr
    return ins


def _decode(d):
    op = d.word()
    hi = op >> 12
    mode = (op >> 3) & 7
    reg = op & 7
    rx = (op >> 9) & 7
    sz = (op >> 6) & 3
    a = d.start

    if hi == 0:
        if op & 0x0100:
            if mode == 1:  # MOVEP
                om = (op >> 6) & 7
                at = d.pos
                m = Op("disp", reg, s16(d.word()), at=at)
                size = "w" if om in (4, 6) else "l"
                if om in (4, 5):
                    return Insn(a, "movep", size, [m, Op("dn", rx)])
                return Insn(a, "movep", size, [Op("dn", rx), m])
            mn = ["btst", "bchg", "bclr", "bset"][sz]
            if not (is_data(mode, reg) if mn == "btst" else is_data_alt(mode, reg)):
                raise Bad()
            return Insn(a, mn, None, [Op("dn", rx), d.ea(mode, reg, "b")])
        top = op & 0x0F00
        if top == 0x0800:
            mn = ["btst", "bchg", "bclr", "bset"][sz]
            at = d.pos
            n = d.word()
            if n & 0xFF00:
                raise Bad()
            if not (is_data(mode, reg) and not (mode == 7 and reg == 4) if mn == "btst"
                    else is_data_alt(mode, reg)):
                raise Bad()
            return Insn(a, mn, None, [Op("imm", 0, n, size="b", at=at), d.ea(mode, reg, "b")])
        names = {0x000: "ori", 0x200: "andi", 0x400: "subi", 0x600: "addi", 0xA00: "eori",
                 0xC00: "cmpi"}
        if top in names:
            mn = names[top]
            if mn in ("ori", "andi", "eori") and mode == 7 and reg == 4:
                if sz == 0:
                    at = d.pos
                    w = d.word()
                    if w & 0xFF00:
                        raise Bad()
                    return Insn(a, mn, None, [Op("imm", 0, w, size="b", at=at), Op("ccr")])
                if sz == 1:
                    at = d.pos
                    return Insn(a, mn, None, [Op("imm", 0, d.word(), size="w", at=at), Op("sr")])
                raise Bad()
            if sz == 3:
                raise Bad()
            if not is_data_alt(mode, reg):
                raise Bad()
            s = SIZES[sz]
            imm = d.ea(7, 4, s)
            return Insn(a, mn, s, [imm, d.ea(mode, reg, s)])
        raise Bad()

    if hi in (1, 2, 3):
        s = {1: "b", 3: "w", 2: "l"}[hi]
        dmode = (op >> 6) & 7
        if not is_any(mode, reg):
            raise Bad()
        if s == "b" and mode == 1:
            raise Bad()
        src = d.ea(mode, reg, s)
        if dmode == 1:
            if s == "b":
                raise Bad()
            return Insn(a, "movea", s, [src, Op("an", rx)])
        if not is_data_alt(dmode, rx):
            raise Bad()
        return Insn(a, "move", s, [src, d.ea(dmode, rx, s)])

    if hi == 4:
        if op == 0x4AFC:
            i = Insn(a, "illegal")
            i.flow = "stop"
            return i
        if op == 0x4E70:
            return Insn(a, "reset")
        if op == 0x4E71:
            return Insn(a, "nop")
        if op == 0x4E72:
            at = d.pos
            return Insn(a, "stop", None, [Op("imm", 0, d.word(), size="w", at=at)])
        if op in (0x4E73, 0x4E75, 0x4E77):
            i = Insn(a, {0x4E73: "rte", 0x4E75: "rts", 0x4E77: "rtr"}[op])
            i.flow = "ret"
            return i
        if op == 0x4E76:
            return Insn(a, "trapv")
        if (op & 0xFFF0) == 0x4E40:
            return Insn(a, "trap", None, [Op("imm", 0, op & 15, size="b")])
        if (op & 0xFFF8) == 0x4E50:
            at = d.pos
            return Insn(a, "link", None, [Op("an", reg), Op("imm", 0, s16(d.word()), size="w", at=at)])
        if (op & 0xFFF8) == 0x4E58:
            return Insn(a, "unlk", None, [Op("an", reg)])
        if (op & 0xFFF8) == 0x4E60:
            return Insn(a, "move", "l", [Op("an", reg), Op("usp")])
        if (op & 0xFFF8) == 0x4E68:
            return Insn(a, "move", "l", [Op("usp"), Op("an", reg)])
        if (op & 0xFF80) == 0x4E80:
            if not is_ctrl(mode, reg):
                raise Bad()
            jsr = not (op & 0x40)
            t = d.ea(mode, reg, "l")
            i = Insn(a, "jsr" if jsr else "jmp", None, [t])
            if t.kind in ("absw", "absl", "pcdisp"):
                i.flow = "call" if jsr else "jump"
                i.target = t.value & 0xFFFFFF
            else:
                i.flow = "icall" if jsr else "ijump"
            return i
        if (op & 0xF1C0) == 0x41C0:
            if not is_ctrl(mode, reg):
                raise Bad()
            return Insn(a, "lea", None, [d.ea(mode, reg, "l"), Op("an", rx)])
        if (op & 0xF1C0) == 0x4180:
            if not is_data(mode, reg):
                raise Bad()
            return Insn(a, "chk", "w", [d.ea(mode, reg, "w"), Op("dn", rx)])
        if (op & 0xFFC0) == 0x40C0:
            if not is_data_alt(mode, reg):
                raise Bad()
            return Insn(a, "move", "w", [Op("sr"), d.ea(mode, reg, "w")])
        if (op & 0xFFC0) == 0x44C0:
            if not is_data(mode, reg):
                raise Bad()
            return Insn(a, "move", "w", [d.ea(mode, reg, "w"), Op("ccr")])
        if (op & 0xFFC0) == 0x46C0:
            if not is_data(mode, reg):
                raise Bad()
            return Insn(a, "move", "w", [d.ea(mode, reg, "w"), Op("sr")])
        sub = op & 0xFF00
        if sub in (0x4000, 0x4200, 0x4400, 0x4600) and sz != 3:
            if not is_data_alt(mode, reg):
                raise Bad()
            s = SIZES[sz]
            mn = {0x4000: "negx", 0x4200: "clr", 0x4400: "neg", 0x4600: "not"}[sub]
            return Insn(a, mn, s, [d.ea(mode, reg, s)])
        if (op & 0xFFC0) == 0x4800:
            if not is_data_alt(mode, reg):
                raise Bad()
            return Insn(a, "nbcd", None, [d.ea(mode, reg, "b")])
        if (op & 0xFFF8) == 0x4840:
            return Insn(a, "swap", None, [Op("dn", reg)])
        if (op & 0xFFC0) == 0x4840:
            if not is_ctrl(mode, reg):
                raise Bad()
            return Insn(a, "pea", None, [d.ea(mode, reg, "l")])
        if (op & 0xFFF8) == 0x4880:
            return Insn(a, "ext", "w", [Op("dn", reg)])
        if (op & 0xFFF8) == 0x48C0:
            return Insn(a, "ext", "l", [Op("dn", reg)])
        if (op & 0xFB80) == 0x4880:
            s = "l" if op & 0x40 else "w"
            at = d.pos
            mask = d.word()
            if op & 0x0400:   # mem -> regs
                if not (is_ctrl(mode, reg) or mode == 3):
                    raise Bad()
                ea = d.ea(mode, reg, s)
                return Insn(a, "movem", s, [ea, Op("reglist", 0, mask, at=at)])
            if not ((is_ctrl(mode, reg) and is_alt(mode, reg)) or mode == 4):
                raise Bad()
            if mode == 4:  # reversed mask
                mask = int("{:016b}".format(mask)[::-1], 2)
            ea = d.ea(mode, reg, s)
            return Insn(a, "movem", s, [Op("reglist", 0, mask, at=at), ea])
        if (op & 0xFFC0) == 0x4AC0:
            if not is_data_alt(mode, reg):
                raise Bad()
            return Insn(a, "tas", None, [d.ea(mode, reg, "b")])
        if (op & 0xFF00) == 0x4A00 and sz != 3:
            if not is_data_alt(mode, reg):
                raise Bad()
            s = SIZES[sz]
            return Insn(a, "tst", s, [d.ea(mode, reg, s)])
        raise Bad()

    if hi == 5:
        if sz == 3:
            cc = CC[(op >> 8) & 15]
            if mode == 1:
                base = d.pos
                disp = s16(d.word())
                i = Insn(a, "db" + cc, None, [Op("dn", reg), Op("target", 0, (base + disp) & 0xFFFFFF)])
                i.flow = "branch"
                i.target = (base + disp) & 0xFFFFFF
                return i
            if not is_data_alt(mode, reg):
                raise Bad()
            return Insn(a, "s" + cc, None, [d.ea(mode, reg, "b")])
        n = rx or 8
        s = SIZES[sz]
        if not is_alt(mode, reg) or (s == "b" and mode == 1):
            raise Bad()
        return Insn(a, "subq" if op & 0x100 else "addq", s,
                    [Op("imm", 0, n, size="b"), d.ea(mode, reg, s)])

    if hi == 6:
        c = (op >> 8) & 15
        disp = op & 0xFF
        base = d.pos
        if disp == 0:
            disp = s16(d.word())
            size = "w"
        elif disp == 0xFF:
            raise Bad()
        else:
            disp = s8(disp)
            size = "s"
        t = (base + disp) & 0xFFFFFF
        mn = "bra" if c == 0 else "bsr" if c == 1 else "b" + CC[c]
        i = Insn(a, mn, size, [Op("target", 0, t)])
        i.flow = "jump" if c == 0 else "call" if c == 1 else "branch"
        i.target = t
        return i

    if hi == 7:
        if op & 0x100:
            raise Bad()
        return Insn(a, "moveq", None, [Op("imm", 0, s8(op & 0xFF) & 0xFFFFFFFF, size="b"), Op("dn", rx)])

    if hi in (8, 0xC):
        if (op & 0x1C0) in (0x0C0, 0x1C0):
            if not is_data(mode, reg):
                raise Bad()
            if hi == 8:
                mn = "divu" if (op & 0x1C0) == 0x0C0 else "divs"
            else:
                mn = "mulu" if (op & 0x1C0) == 0x0C0 else "muls"
            return Insn(a, mn, "w", [d.ea(mode, reg, "w"), Op("dn", rx)])
        if (op & 0x1F0) == 0x100:
            mn = "sbcd" if hi == 8 else "abcd"
            if op & 8:
                return Insn(a, mn, None, [Op("predec", reg), Op("predec", rx)])
            return Insn(a, mn, None, [Op("dn", reg), Op("dn", rx)])
        if hi == 0xC and (op & 0x1F8) in (0x140, 0x148, 0x188):
            k = op & 0x1F8
            if k == 0x140:
                return Insn(a, "exg", None, [Op("dn", rx), Op("dn", reg)])
            if k == 0x148:
                return Insn(a, "exg", None, [Op("an", rx), Op("an", reg)])
            return Insn(a, "exg", None, [Op("dn", rx), Op("an", reg)])
        mn = "or" if hi == 8 else "and"
        s = SIZES[sz]
        if op & 0x100:
            if not is_mem_alt(mode, reg):
                raise Bad()
            return Insn(a, mn, s, [Op("dn", rx), d.ea(mode, reg, s)])
        if not is_data(mode, reg):
            raise Bad()
        return Insn(a, mn, s, [d.ea(mode, reg, s), Op("dn", rx)])

    if hi in (9, 0xD):
        base = "sub" if hi == 9 else "add"
        om = (op >> 6) & 7
        if om in (3, 7):
            s = "w" if om == 3 else "l"
            if not is_any(mode, reg):
                raise Bad()
            return Insn(a, base + "a", s, [d.ea(mode, reg, s), Op("an", rx)])
        s = SIZES[sz]
        if (op & 0x130) == 0x100:
            if op & 8:
                return Insn(a, base + "x", s, [Op("predec", reg), Op("predec", rx)])
            return Insn(a, base + "x", s, [Op("dn", reg), Op("dn", rx)])
        if op & 0x100:
            if not is_mem_alt(mode, reg):
                raise Bad()
            return Insn(a, base, s, [Op("dn", rx), d.ea(mode, reg, s)])
        if not is_any(mode, reg) or (s == "b" and mode == 1):
            raise Bad()
        return Insn(a, base, s, [d.ea(mode, reg, s), Op("dn", rx)])

    if hi == 0xB:
        om = (op >> 6) & 7
        if om in (3, 7):
            s = "w" if om == 3 else "l"
            if not is_any(mode, reg):
                raise Bad()
            return Insn(a, "cmpa", s, [d.ea(mode, reg, s), Op("an", rx)])
        s = SIZES[sz]
        if om < 3:
            if not is_any(mode, reg) or (s == "b" and mode == 1):
                raise Bad()
            return Insn(a, "cmp", s, [d.ea(mode, reg, s), Op("dn", rx)])
        if mode == 1:
            return Insn(a, "cmpm", s, [Op("postinc", reg), Op("postinc", rx)])
        if not is_data_alt(mode, reg):
            raise Bad()
        return Insn(a, "eor", s, [Op("dn", rx), d.ea(mode, reg, s)])

    if hi == 0xE:
        if sz == 3:
            if op & 0x800 or not is_mem_alt(mode, reg):
                raise Bad()
            t = ["as", "ls", "rox", "ro"][(op >> 9) & 3]
            return Insn(a, t + ("l" if op & 0x100 else "r"), "w", [d.ea(mode, reg, "w")])
        t = ["as", "ls", "rox", "ro"][(op >> 3) & 3]
        mn = t + ("l" if op & 0x100 else "r")
        s = SIZES[sz]
        if op & 0x20:
            return Insn(a, mn, s, [Op("dn", rx), Op("dn", reg)])
        return Insn(a, mn, s, [Op("imm", 0, rx or 8, size="b"), Op("dn", reg)])

    raise Bad()  # line A / line F
