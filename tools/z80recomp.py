"""Static translation of the Zero Tolerance Z80 sound driver into 68000 code (rmac source).

usage: python tools/z80recomp.py rom.md out.s
The driver (MD ROM $58F78, $188C bytes) is followed from its entries; each Z80 instruction
becomes a few 68000 instructions:
  d0 = A, d1 = BC, d2 = DE, d3 = HL (B, D, H in bits 8-15), d7 = F as a 68000 CCR image (C, V,
  Z, N; X kept equal to C), a3 = IX, a4 = IY, a5 = the Z80 memory (z80ram, 8 KB), the 68000
  stack for PUSH / POP / CALL / RET. d4-d6, a0-a2 are scratch.
  Memory at a variable address goes through zs_rd / zs_wr (address d6.w, value d5.b): RAM, the
  YM2612 ($4000-$4003), the bank register ($6000), the PSG ($7F11), the ROM window ($8000+).
  Parity is not kept (the driver never tests it); H and N are not kept (no DAA).
The main loop ($08F7) becomes a function (zs_loop): jumps back to it return; the scheduler
(snd.s) calls it once per VBlank until the driver is idle. zs_init runs the cold start ($0000)
up to that loop. The DAC streaming routines (self-modified at run time) are not translated:
the DSP plays the samples (STUBS, REPL).
Flags are computed only where they are read later (flag_flow); a conditional jump right after the
instruction that sets its flag uses the 68000 flags directly.
"""
import re
import sys

from z80dis import z80

BASE = 0x58F78
SIZE = 0x188C
LOOP = 0x08F7
STUBS = {0x02B7, 0x0302, 0x0310}            # DAC streaming: done by the DSP
REPL = {0x14EE: ["jsr\tzs_fmpatch"],       # CALL $15D2 (an instrument's 30 registers to the YM2612): by hand,
                                            # two thirds of the time of a note (snd.s)
        0x0472: ["jmp\tzs_voices"],         # next voice: by hand, the idle ones are skipped (snd.s)
        0x13F1: ["jsr\tsnd_dac_start"],     # CALL $0310 (first DAC buffer): the DSP starts
        0x0D8C: ["jsr\tsnd_dac_stop"],      # LD ($0302),A (no more DAC buffers): the DSP stops
        # BIT 0,(IX) with IX = $1B20: the 68000 asks the Z80 to stop reading the ROM (the MD bus
        # is shared). Here the driver runs inside the VBlank, the game could never clear it:
        # read as 0 (Z set)
        0x026B: ["ori.b\t#$04,d7"], 0x027D: ["ori.b\t#$04,d7"],
        0x0294: ["ori.b\t#$04,d7"], 0x02A7: ["ori.b\t#$04,d7"]}
ENTRIES = [0x0000, LOOP, 0x03CC]             # cold start, main loop, end of a sample
# self-modifying code: instructions whose (IX+d) displacement the driver rewrites at run time:
# {instruction: address of its displacement byte}, read from the Z80 RAM each time
SMC_DISP = {0x15F9: 0x15FB, 0x1616: 0x1618}      # SUB (IX+d), LD A,(IX+d) (FM patch writer)

R8 = {"A": ("d0", 0), "C": ("d1", 0), "B": ("d1", 8), "E": ("d2", 0), "D": ("d2", 8),
      "L": ("d3", 0), "H": ("d3", 8)}
R16 = {"BC": "d1", "DE": "d2", "HL": "d3"}
REG16 = {**R16, "IX": "a3", "IY": "a4"}
CC = {"nz": "ne", "z": "eq", "nc": "cc", "c": "cs", "p": "pl", "m": "mi"}


def num(s):
    s = s.strip()
    neg = s.startswith("-")
    if s[:1] in "+-":
        s = s[1:]
    v = int(s, 16) if s.lower().startswith("0x") else int(s)
    return -v if neg else v


class Gen:
    def __init__(self, drv):
        self.drv = drv
        self.out = []
        self.n = 0
        self.live, self.fuse = {}, set()       # flag_flow

    def e(self, *lines):
        self.out.extend("\t" + ln for ln in lines)

    def lab(self):
        self.n += 1
        return ".k%d" % self.n

    # ---- flags
    def need(self):                            # flags set by this instruction and read later
        return "" if self.pc in self.fuse else self.live[self.pc]

    def sr(self):                              # flags of a 68000 op whose X is its C
        if self.need():
            self.e("move\tsr,d7")

    def sr_logic(self):                        # and / or / eor / tst: C = 0, X := 0
        if self.need():
            self.e("move\tsr,d7")
            if "C" in self.need():
                self.e("andi.b\t#$EF,d7")

    def sr_rot(self):                          # rol / ror / btst-like: X := C
        if not self.need():
            return
        k = self.lab()
        self.e("move\tsr,d7", "andi.b\t#$EF,d7", "btst\t#0,d7", "beq.s\t%s" % k, "ori.b\t#$10,d7")
        self.out.append(k + ":")

    def sr_keepc(self):                        # INC / DEC: N Z V new, C X kept
        if not set(self.need()) & set("ZNV"):
            return
        if "C" not in self.need():
            return self.e("move\tsr,d7")
        self.e("move\tsr,d4", "andi.b\t#$0E,d4", "andi.b\t#$F1,d7", "or.b\t%s,d7" % "d4")

    def sr_onlyc(self):                        # ADD HL / RLCA...: C X new, N Z V kept
        if "C" not in self.need():
            return
        self.e("move\tsr,d4", "andi.b\t#$11,d4", "andi.b\t#$EE,d7", "or.b\td4,d7")

    def ccr(self):
        if self.prev not in self.fuse:
            self.e("move\td7,ccr")

    def ccr_x(self):                           # before addx / subx: X = C, Z = 1
        self.e("move\td7,d4", "ori.b\t#$04,d4", "move\td4,ccr")

    def zrd(self):                             # d5.b = byte at d6.w: zs_rd, its usual case (RAM) in line
        k, k2 = self.lab(), self.lab()
        self.e("cmpi.w\t#$2000,d6", "bcs.s\t%s" % k, "jsr\tzs_rd", "bra.s\t%s" % k2)
        self.out.append(k + ":")
        self.e("move.b\t(a5,d6.w),d5")
        self.out.append(k2 + ":")

    def zwr(self):                             # byte at d6.w = d5.b: the same with zs_wr
        k, k2 = self.lab(), self.lab()
        self.e("cmpi.w\t#$2000,d6", "bcs.s\t%s" % k, "jsr\tzs_wr", "bra.s\t%s" % k2)
        self.out.append(k + ":")
        self.e("move.b\td5,(a5,d6.w)")
        self.out.append(k2 + ":")

    # ---- 8-bit operands
    def rd8(self, op, tmp="d5"):
        """code reading 8-bit operand op; returns the 68000 operand (register or ea)"""
        op = op.strip()
        if op in R8:
            reg, sh = R8[op]
            if sh == 0:
                return reg
            self.e("move.w\t%s,%s" % (reg, tmp), "lsr.w\t#8,%s" % tmp)
            return tmp
        m = re.match(r"\((IX|IY)([+-]0x[0-9a-f]+|[+-]\d+)?\)$", op)
        if m:
            d = num(m.group(2)) if m.group(2) else 0
            if m.group(1) == "IX" and self.pc in SMC_DISP:    # displacement rewritten at run time
                self.e("move.b\t$%X(a5),d6" % SMC_DISP[self.pc], "ext.w\td6", "add.w\ta3,d6")
                self.zrd()
                return "d5"
            if m.group(1) == "IX":
                return "%d(a5,a3.w)" % d
            self.e("move.w\ta4,d6")
            if d:
                self.e("addi.w\t#%d,d6" % d)
            self.zrd()
            return "d5"
        if op in ("(HL)", "(BC)", "(DE)"):
            self.e("move.w\t%s,d6" % R16[op[1:3]])
            self.zrd()
            return "d5"
        m = re.match(r"\((0x[0-9a-f]+|\d+)\)$", op)
        if m:
            a = num(m.group(1))
            if a < 0x2000:
                return "$%X(a5)" % a
            self.e("move.w\t#$%X,d6" % a, "jsr\tzs_rd")
            return "d5"
        return "#%d" % (num(op) & 0xFF)

    def wr8(self, op, src):
        """code writing 8-bit value src (68000 register / immediate) to operand op"""
        op = op.strip()
        if op in R8:
            reg, sh = R8[op]
            if sh == 0:
                self.e("move.b\t%s,%s" % (src, reg))
            elif src == "#0":
                self.e("andi.w\t#$FF,%s" % reg)
            else:
                if src.startswith(reg):
                    self.e("move.b\t%s,d6" % src)
                    src = "d6"
                self.e("ror.w\t#8,%s" % reg, "move.b\t%s,%s" % (src, reg), "rol.w\t#8,%s" % reg)
            return
        m = re.match(r"\((IX|IY)([+-]0x[0-9a-f]+|[+-]\d+)?\)$", op)
        if m:
            d = num(m.group(2)) if m.group(2) else 0
            if m.group(1) == "IX":
                self.e("move.b\t%s,%d(a5,a3.w)" % (src, d))
                return
            if src != "d5":
                self.e("move.b\t%s,d5" % src)
            self.e("move.w\ta4,d6")
            if d:
                self.e("addi.w\t#%d,d6" % d)
            self.zwr()
            return
        if op in ("(HL)", "(BC)", "(DE)"):
            if src != "d5":
                self.e("move.b\t%s,d5" % src)
            self.e("move.w\t%s,d6" % R16[op[1:3]])
            self.zwr()
            return
        m = re.match(r"\((0x[0-9a-f]+|\d+)\)$", op)
        a = num(m.group(1))
        if a < 0x2000:
            self.e("move.b\t%s,$%X(a5)" % (src, a))
        else:
            if src != "d5":
                self.e("move.b\t%s,d5" % src)
            self.e("move.w\t#$%X,d6" % a, "jsr\tzs_wr")

    def rmw8(self, op):
        """read-modify-write operand: (operand to modify in d5 or a register, writeback fn)"""
        op = op.strip()
        if op in R8:
            reg, sh = R8[op]
            if sh == 0:
                return reg, (lambda: None)
            self.e("ror.w\t#8,%s" % reg)
            return reg, (lambda: self.e("rol.w\t#8,%s" % reg))     # (flags saved before)
        m = re.match(r"\((IX)([+-]0x[0-9a-f]+|[+-]\d+)?\)$", op)
        if m:
            d = num(m.group(2)) if m.group(2) else 0
            return "%d(a5,a3.w)" % d, (lambda: None)
        v = self.rd8(op)                        # (HL), (IY+d): via zs_rd / zs_wr
        self.e("move.w\td6,-(a7)")
        return "d5", (lambda: (self.e("move.w\t(a7)+,d6"), self.zwr()))

    # ---- 16-bit
    def rd16(self, op, dst):
        op = op.strip()
        if op in R16:
            self.e("move.w\t%s,%s" % (R16[op], dst))
        elif op == "IX":
            self.e("move.w\ta3,%s" % dst)
        elif op == "IY":
            self.e("move.w\ta4,%s" % dst)
        else:
            raise ValueError(op)

    def wr16reg(self, op, src):
        if op in R16:
            self.e("move.w\t%s,%s" % (src, R16[op]))
        elif op == "IX":
            self.e("movea.w\t%s,a3" % src)
        elif op == "IY":
            self.e("movea.w\t%s,a4" % src)
        else:
            raise ValueError(op)

    def ld16mem(self, a, dst):                 # little-endian word at constant RAM address
        assert a + 1 < 0x2000
        if not a & 1:
            self.e("move.w\t$%X(a5),%s" % (a, dst), "ror.w\t#8,%s" % dst)
            return
        self.e("move.b\t$%X(a5),%s" % (a + 1, dst), "lsl.w\t#8,%s" % dst, "move.b\t$%X(a5),%s" % (a, dst))

    def st16mem(self, a, src):
        assert a + 1 < 0x2000
        if not a & 1:
            self.e("move.w\t%s,d4" % src, "ror.w\t#8,d4", "move.w\td4,$%X(a5)" % a)
            return
        self.e("move.b\t%s,$%X(a5)" % (src, a), "move.w\t%s,d4" % src, "lsr.w\t#8,d4",
               "move.b\td4,$%X(a5)" % (a + 1))

    # ---- one instruction
    def insn(self, pc, text, length):
        self.pc = pc
        if pc in REPL:
            self.e(*REPL[pc])
            return
        parts = text.split(None, 1)
        mn = parts[0]
        ops = [o.strip() for o in re.split(r",(?![^()]*\))", parts[1])] if len(parts) > 1 else []
        f = getattr(self, "i_" + mn, None)
        if f is None:
            raise NotImplementedError("%04X %s" % (pc, text))
        f(pc, ops)

    # loads
    def i_LD(self, pc, ops):
        d, s = ops
        if d == "SP":
            return                              # the 68000 stack
        if d in R16 or d in ("IX", "IY"):
            m = re.match(r"\((0x[0-9a-f]+|\d+)\)$", s)
            if m:                               # LD rr,(nn)
                self.ld16mem(num(m.group(1)), R16.get(d, "d4"))
                if d not in R16:
                    self.wr16reg(d, "d4")
            elif s in R16 or s in ("IX", "IY"):
                self.wr16reg(d, REG16[s])
            else:
                v = num(s) & 0xFFFF
                if d in R16:
                    self.e("move.w\t#$%X,%s" % (v, R16[d]))
                else:
                    self.e("movea.w\t#$%X,%s" % (v, "a3" if d == "IX" else "a4"))
            return
        m = re.match(r"\((0x[0-9a-f]+|\d+)\)$", d)
        if m and (s in R16 or s in ("IX", "IY")):   # LD (nn),rr
            self.st16mem(num(m.group(1)), REG16[s])
            return
        if d == s:
            return                              # LD A,A
        v = self.rd8(s, "d5")
        self.wr8(d, v)

    def i_PUSH(self, pc, ops):
        r = ops[0]
        if r == "AF":
            self.e("move.b\td0,-(a7)", "move.b\td7,-(a7)")
        elif r in R16:
            self.e("move.w\t%s,-(a7)" % R16[r])
        else:
            self.e("move.w\t%s,-(a7)" % ("a3" if r == "IX" else "a4"))

    def i_POP(self, pc, ops):
        r = ops[0]
        if r == "AF":
            self.e("move.b\t(a7)+,d7", "move.b\t(a7)+,d0")
        elif r in R16:
            self.e("move.w\t(a7)+,%s" % R16[r])
        else:
            self.e("movea.w\t(a7)+,%s" % ("a3" if r == "IX" else "a4"))

    def i_EX(self, pc, ops):
        if ops == ["DE", "HL"]:
            self.e("exg\td2,d3")
        elif ops[0] == "AF":
            self.e("jsr\tzs_exaf")
        else:
            raise NotImplementedError("EX " + ",".join(ops))

    def i_EXX(self, pc, ops):
        self.e("jsr\tzs_exx")

    def i_LDIR(self, pc, ops):
        self.e("jsr\tzs_ldir")

    # 8-bit arithmetic / logic
    def alu(self, ops, kind):
        src = ops[-1]
        v = self.rd8(src, "d5")
        if kind in ("add", "sub"):
            self.e("%s.b\t%s,d0" % (kind, v))
            self.sr()
        elif kind in ("addx", "subx"):
            if v != "d5":
                self.e("move.b\t%s,d5" % v)
            self.ccr_x()
            self.e("%s.b\td5,d0" % kind)
            self.sr()
        elif kind == "cmp":
            self.e("move.b\td0,d4", "sub.b\t%s,d4" % v)
            self.sr()
        else:
            if kind == "eor" and not v.startswith("d") and not v.startswith("#"):
                self.e("move.b\t%s,d5" % v)
                v = "d5"
            self.e("%s.b\t%s,d0" % (kind, v))
            self.sr_logic()

    def i_ADD(self, pc, ops):
        if ops[0] == "A":
            return self.alu(ops, "add")
        d = ops[0]                               # ADD HL/IX/IY,rr: C only
        s = REG16[ops[1]]
        if d == "HL":
            self.e("add.w\t%s,d3" % s)
        else:
            r = REG16[d]
            if "C" not in self.need() and pc not in self.fuse:
                self.e("adda.w\t%s,%s" % (s, r))        # (only its low word is ever used)
                return
            self.e("move.w\t%s,d6" % r, "add.w\t%s,d6" % s)
            self.sr_onlyc()
            self.e("movea.w\td6,%s" % r)
            return
        self.sr_onlyc()

    def i_ADC(self, pc, ops):
        if ops[0] == "A":
            return self.alu(ops, "addx")
        self.rd16(ops[1], "d5")
        self.ccr_x()
        self.e("addx.w\td5,d3")
        self.sr()

    def i_SBC(self, pc, ops):
        if ops[0] == "A":
            return self.alu(ops, "subx")
        self.rd16(ops[1], "d5")
        self.ccr_x()
        self.e("subx.w\td5,d3")
        self.sr()

    def i_SUB(self, pc, ops):
        self.alu(ops, "sub")

    def i_AND(self, pc, ops):
        self.alu(ops, "and")

    def i_OR(self, pc, ops):
        self.alu(ops, "or")

    def i_XOR(self, pc, ops):
        self.alu(ops, "eor")

    def i_CP(self, pc, ops):
        self.alu(ops, "cmp")

    def incdec(self, ops, q):
        o = ops[0]
        if o in R16:
            self.e("%s.w\t#1,%s" % (q, R16[o]))
            return
        if o in ("IX", "IY"):
            self.e("%s.w\t#1,%s" % (q, "a3" if o == "IX" else "a4"))
            return
        if o in R8 and R8[o][1] == 8 and not set(self.need()) & set("ZNV"):
            self.e("%si.w\t#$100,%s" % (q[:3], R8[o][0]))
            return
        t, wb = self.rmw8(o)
        self.e("%s.b\t#1,%s" % (q, t))
        self.sr_keepc()
        wb()

    def i_INC(self, pc, ops):
        self.incdec(ops, "addq")

    def i_DEC(self, pc, ops):
        self.incdec(ops, "subq")

    def i_NEG(self, pc, ops):
        self.e("neg.b\td0")
        self.sr()

    def i_CPL(self, pc, ops):
        self.e("not.b\td0")

    def i_SCF(self, pc, ops):
        self.e("ori.b\t#$11,d7")

    def i_CCF(self, pc, ops):
        self.e("eori.b\t#$11,d7")

    # rotates / shifts
    def i_RLCA(self, pc, ops):
        self.e("rol.b\t#1,d0")
        if "C" not in self.need():
            return
        self.e("move\tsr,d4", "andi.b\t#$01,d4", "andi.b\t#$EE,d7", "or.b\td4,d7", "lsl.b\t#4,d4",
               "or.b\td4,d7")

    def i_RRCA(self, pc, ops):
        self.e("ror.b\t#1,d0")
        if "C" not in self.need():
            return
        self.e("move\tsr,d4", "andi.b\t#$01,d4", "andi.b\t#$EE,d7", "or.b\td4,d7", "lsl.b\t#4,d4",
               "or.b\td4,d7")

    def i_RLA(self, pc, ops):
        self.ccr()
        self.e("roxl.b\t#1,d0")
        self.sr_onlyc()

    def i_RRA(self, pc, ops):
        self.ccr()
        self.e("roxr.b\t#1,d0")
        self.sr_onlyc()

    def shift(self, ops, op68, kind):
        t, wb = self.rmw8(ops[-1])
        if t.startswith("d"):
            if kind == "x":
                self.ccr()
            self.e("%s.b\t#1,%s" % (op68, t))
        else:                                   # memory: byte shifts by 1 exist only on words
            self.e("move.b\t%s,d5" % t)
            if kind == "x":
                self.ccr()
            self.e("%s.b\t#1,d5" % op68)
        if kind == "rot":
            self.sr_rot()
        else:
            self.sr()
        if not t.startswith("d"):
            self.e("move.b\td5,%s" % t)
        wb()

    def i_RLC(self, pc, ops):
        self.shift(ops, "rol", "rot")

    def i_RRC(self, pc, ops):
        self.shift(ops, "ror", "rot")

    def i_RL(self, pc, ops):
        self.shift(ops, "roxl", "x")

    def i_RR(self, pc, ops):
        self.shift(ops, "roxr", "x")

    def i_SLA(self, pc, ops):
        self.shift(ops, "asl", "")

    def i_SRA(self, pc, ops):
        self.shift(ops, "asr", "")

    def i_SRL(self, pc, ops):
        self.shift(ops, "lsr", "")

    def bitop(self, ops, op68):
        b = num(ops[0])
        t, wb = self.rmw8(ops[1])
        self.e("%s\t#%d,%s" % (op68, b, t))
        return wb

    def i_BIT(self, pc, ops):
        b = num(ops[0])
        o = ops[1]
        if o in R8 and R8[o][1] == 8:
            self.e("btst\t#%d,%s" % (b + 8, R8[o][0]))
        else:
            v = self.rd8(o, "d5")
            self.e("btst\t#%d,%s" % (b, v))
        if "Z" in self.need():
            if self.need() == "Z":
                self.e("move\tsr,d7")
            else:
                self.e("move\tsr,d4", "andi.b\t#$04,d4", "andi.b\t#$FB,d7", "or.b\td4,d7")

    def i_SET(self, pc, ops):
        o = ops[1]
        if o in R8 and R8[o][1] == 8:
            self.e("bset\t#%d,%s" % (num(ops[0]) + 8, R8[o][0]))
            return
        self.bitop(ops, "bset")()

    def i_RES(self, pc, ops):
        o = ops[1]
        if o in R8 and R8[o][1] == 8:
            self.e("bclr\t#%d,%s" % (num(ops[0]) + 8, R8[o][0]))
            return
        self.bitop(ops, "bclr")()

    # control flow
    def target(self, t):
        if t == LOOP:
            return "zs_ret"
        if t in STUBS:
            return "zs_ret"
        return "zs_%04X" % t

    def i_JP(self, pc, ops):
        if len(ops) == 1:
            self.e("bra\t%s" % self.target(num(ops[0])))
        else:
            self.ccr()
            self.e("b%s\t%s" % (CC[ops[0]], self.target(num(ops[1]))))

    def i_JR(self, pc, ops):
        self.i_JP(pc, ops)

    def i_DJNZ(self, pc, ops):
        self.e("subi.w\t#$100,d1", "move.w\td1,d4", "andi.w\t#$FF00,d4",
               "bne\t%s" % self.target(num(ops[0])))

    def i_CALL(self, pc, ops):
        t = num(ops[-1])
        if t in STUBS:
            return                              # DAC streaming: nothing
        if len(ops) == 1:
            self.e("jsr\tzs_%04X" % t)
        else:
            k = self.lab()
            inv = {"ne": "eq", "eq": "ne", "cc": "cs", "cs": "cc", "pl": "mi", "mi": "pl"}
            self.ccr()
            self.e("b%s.s\t%s" % (inv[CC[ops[0]]], k), "jsr\tzs_%04X" % t)
            self.out.append(k + ":")

    def i_RET(self, pc, ops):
        if not ops:
            self.e("rts")
        else:
            self.ccr()
            self.e("b%s\tzs_ret" % CC[ops[0]])

    def i_RETI(self, pc, ops):
        self.e("rts")

    def i_DI(self, pc, ops):
        pass

    def i_EI(self, pc, ops):
        pass

    def i_IM(self, pc, ops):
        pass

    def i_NOP(self, pc, ops):
        pass


def flow(drv):
    """recursive descent: {pc: (length, text)}, branch targets"""
    code, targets = {}, set()
    todo = list(ENTRIES)
    while todo:
        pc = todo.pop()
        while 0 <= pc < SIZE and pc not in code and pc not in STUBS:
            d = z80.decode(drv[pc:pc + 4], pc)
            if d.len == 0:
                raise ValueError("undecodable at %04X" % pc)
            text = z80.disasm(d)
            code[pc] = (d.len, text)
            mn = text.split()[0]
            rest = text.split(None, 1)[1] if " " in text else ""
            if mn in ("JP", "JR", "CALL", "DJNZ") and "(" not in rest:
                t = num(re.findall(r"(0x[0-9a-f]+|\d+)$", rest)[0])
                if pc not in REPL:
                    targets.add(t)
                    todo.append(t)
            pc += d.len
            if mn in ("RET", "RETI") and not rest:
                break
            if mn in ("JP", "JR") and "," not in rest:
                break
    return code, targets


ALL = frozenset("CZNV")


def flags_of(pc, text):
    """(flags the translation sets, flags it reads, may a jump use the 68000 flags it leaves)"""
    mn, _, rest = text.partition(" ")
    ops = [o.strip() for o in rest.split(",")] if rest else []
    none = frozenset()
    if pc in REPL:
        return (frozenset("Z") if REPL[pc][0].startswith("ori.b") else none), none, False
    if mn in ("JP", "JR", "RET", "CALL") and ops and ops[0] in CC:
        return none, frozenset({"z": "Z", "c": "C", "p": "N", "m": "N"}[ops[0][-1]]), False
    if mn == "PUSH":
        return none, ALL if ops[0] == "AF" else none, False
    if mn == "POP":
        return (ALL if ops[0] == "AF" else none), none, False
    if mn == "EX" and ops[0] == "AF":
        return ALL, ALL, False
    if mn == "LDIR":
        return none, none, False
    if mn == "ADD" and ops[0] != "A":
        return frozenset("C"), none, False
    if mn in ("ADC", "SBC"):
        return ALL, frozenset("C"), False
    if mn in ("ADD", "SUB", "CP", "AND", "OR", "XOR", "NEG"):
        return ALL, none, True
    if mn in ("INC", "DEC"):
        if ops[0] in R16 or ops[0] in ("IX", "IY"):
            return none, none, False
        low = R8.get(ops[0], (0, 8))[1] == 0 or ops[0].startswith("(IX")
        return frozenset("ZNV"), none, low
    if mn == "BIT":
        return frozenset("Z"), none, True
    if mn in ("SCF", "CCF", "RLCA", "RRCA", "RLA", "RRA"):
        return frozenset("C"), frozenset("C") if mn in ("CCF", "RLA", "RRA") else none, False
    if mn in ("RLC", "RRC", "RL", "RR", "SLA", "SRA", "SRL"):
        return ALL, frozenset("C") if mn in ("RL", "RR") else none, False
    if mn in ("LD", "NOP", "EXX", "EX", "SET", "RES", "CPL", "DJNZ", "JP", "JR", "CALL", "RET", "RETI",
              "DI", "EI", "IM"):
        return none, none, False
    raise ValueError("flags of " + text)


def flag_flow(code, labels):
    """backward liveness of the flags. Returns {pc: flags set there and read later}, {pcs whose only
    reader is the conditional jump right after them}. RET: whatever the callers of its function
    read after their CALL (outside the calls: the main loop at its next pass, F is kept between two
    VBlanks, snd.s zs_save). PUSH AF: what is read after the POP AF that matches it."""
    succ, rets = {}, {}
    for pc, (ln, text) in code.items():
        mn, _, rest = text.partition(" ")
        ops = [o.strip() for o in rest.split(",")] if rest else []
        nxt, s = pc + ln, []
        if mn in ("JP", "JR", "CALL", "DJNZ"):
            t = num(ops[-1])
            if t in STUBS or pc in REPL:
                s = [nxt]
            else:
                s = [t] + ([nxt] if len(ops) > 1 or mn in ("CALL", "DJNZ") else [])
            if mn == "CALL":
                rets.setdefault(t, []).append(nxt)
            if t in STUBS and mn != "CALL":     # (a jump to a stub returns)
                s = ["ret"] + ([nxt] if len(ops) > 1 else [])
        elif mn in ("RET", "RETI"):
            s = ["ret"] + ([nxt] if ops else [])
        else:
            s = [nxt]
        succ[pc] = s
    fl = {pc: flags_of(pc, text) for pc, (ln, text) in code.items()}
    flat = lambda pc: [pc + code[pc][0]] if code[pc][1].startswith("CALL") else succ[pc]
    after = {pc: set() for pc in code}          # {instruction of a function: where that one returns}
    for f in set(ENTRIES) | set(rets):
        seen, todo = set(), [f]
        while todo:
            pc = todo.pop()
            if pc in code and pc not in seen:
                seen.add(pc)
                after[pc] |= set(rets.get(f, [])) | ({LOOP} if f in ENTRIES else set())
                todo += flat(pc)
    pops = {}                                   # {PUSH AF: its POP AF}
    for p in [pc for pc in code if code[pc][1] == "PUSH AF"]:
        seen, todo, pops[p] = set(), [(q, 1) for q in succ[p]], set()
        while todo:
            pc, depth = todo.pop()
            if (pc, depth) in seen:
                continue
            seen.add((pc, depth))
            mn, _, rest = code[pc][1].partition(" ") if pc in code else ("RET", "", "")
            depth += {"PUSH": 1, "POP": -1}.get(mn, 0)
            if depth == 0 or mn == "RET":
                pops[p].add(pc if (mn, rest) == ("POP", "AF") else None)
                continue
            todo += [(q, depth) for q in flat(pc)]
    inn = {pc: frozenset() for pc in code}
    get = lambda p: inn.get(p, ALL)
    out = lambda pc: frozenset().union(*[frozenset().union(*map(get, after[pc])) if p == "ret" else get(p)
                                         for p in succ[pc]])
    changed = True
    while changed:
        changed = False
        for pc in code:
            d, u, _ = fl[pc]
            if pc in pops:
                u = frozenset().union(*[ALL if q is None else out(q) for q in pops[pc]])
            v = u | (out(pc) - d)
            if v != inn[pc]:
                inn[pc], changed = v, True
    live = {pc: "".join(sorted(out(pc))) for pc in code}
    fuse = set()
    for pc, (ln, text) in code.items():
        nxt = pc + ln
        if fl[pc][2] and nxt in code and nxt not in labels:
            u = fl[nxt][1]
            if u and code[nxt][1].split()[0] in ("JP", "JR", "RET", "CALL") and u <= fl[pc][0] \
                    and not set(live[nxt]) & fl[pc][0]:
                fuse.add(pc)
    # instructions whose flags nobody reads: "" (their own flags, not those passing through them)
    for pc in code:
        if not set(live[pc]) & fl[pc][0]:
            live[pc] = ""
    return live, fuse


def smc_report(code):
    """constant-address writes that land inside translated instructions (self-modifying code)"""
    inside = {}
    for pc, (ln, text) in code.items():
        for a in range(pc, pc + ln):
            inside[a] = pc
    out = []
    for pc, (ln, text) in sorted(code.items()):
        m = re.match(r"LD \((0x[0-9a-f]+|\d+)\),(\w+)$", text)
        if m:
            a = num(m.group(1))
            n = 2 if m.group(2) in ("HL", "BC", "DE", "IX", "IY", "SP") else 1
            for b in range(a, a + n):
                if b in inside and inside[b] not in STUBS:
                    out.append((pc, b, inside[b], code[inside[b]][1]))
    return out


def main():
    rom = open(sys.argv[1], "rb").read()
    drv = rom[BASE:BASE + SIZE]
    code, targets = flow(drv)
    for pc, b, ipc, itext in smc_report(code):
        if ipc not in SMC_DISP or SMC_DISP[ipc] != b:
            print("self-modifying write at %04X -> %04X inside %04X %s" % (pc, b, ipc, itext))
    g = Gen(drv)
    g.out.append("; generated by tools/z80recomp.py from the Z80 sound driver (MD ROM $%X)" % BASE)
    g.out.append("\t.68000")
    g.out.append("zs_ret:\trts")
    labels = targets | set(ENTRIES)
    g.live, g.fuse = flag_flow(code, labels)
    g.prev = None
    prev_end = None
    for pc in sorted(code):
        ln, text = code[pc]
        if prev_end != pc and prev_end is not None:
            g.out.append("\t; (gap)")
        if pc == LOOP:
            if prev_end == pc:
                g.e("rts")                      # zs_init ends where the main loop starts
            g.out.append("zs_loop:")
        if pc in labels:
            g.out.append("zs_%04X:" % pc)
        g.out.append("\t\t; %04X  %s" % (pc, text))
        try:
            g.insn(pc, text, ln)
        except NotImplementedError as ex:
            print("not translated:", ex)
            g.e("illegal")
        prev_end, g.prev = pc + ln, pc
    g.out.append("zs_init\tequ\tzs_0000")
    g.out.append("zs_dac_end\tequ\tzs_03CC")
    open(sys.argv[2], "w").write("\n".join(g.out) + "\n")
    print("%d Z80 instructions -> %d lines" % (len(code), len(g.out)))


if __name__ == "__main__":
    main()
