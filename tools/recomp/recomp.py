"""Zero Tolerance: Mega Drive 68000 code -> relocated rmac source for the Jaguar 68000.

usage: python -I recomp.py rom.md outdir coverage.txt [coverage.txt ...]

Writes outdir/zt_code.s (translated regions), outdir/zt_dispatch.s (MD -> Jaguar entry table),
outdir/report.txt. See docs/RECOMP.md for the rules.
"""
import bisect
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(PROJ, "analysis"))
sys.path.insert(0, HERE)
import m68k  # noqa: E402
import zdis  # noqa: E402
import config  # noqa: E402

ROMSIZE = 0x200000
FAR = 0x4000        # MD branch distance beyond which the translation uses jmp/jsr
INV_CC = {"hi": "ls", "ls": "hi", "cc": "cs", "cs": "cc", "ne": "eq", "eq": "ne", "vc": "vs",
          "vs": "vc", "pl": "mi", "mi": "pl", "ge": "lt", "lt": "ge", "gt": "le", "le": "gt"}


def is_ram(v):
    return 0xFF0000 <= v <= 0xFFFFFF


def is_hw(v):
    return 0xA00000 <= v <= 0xA1FFFF or 0xC00000 <= v <= 0xC0001F


def is_rom(v):
    return 0 <= v < ROMSIZE


class Recomp:
    def __init__(self, rom, covs):
        self.rom = rom
        pcs, edges = zdis.load_cov(covs)
        for src, tgts in config.EXTRA_EDGES.items():
            edges.setdefault(src, set()).update(tgts)
        self.prog = p = zdis.Program(rom)
        p.ijumps = edges
        vec = struct.unpack(">64I", rom[:256])
        seeds = [(v, "sub") for v in vec[1:] if v < len(rom)]
        seeds += [(a, "sub") for a in config.EXTRA_ENTRIES]
        seeds += [(a, None) for a in sorted(pcs, reverse=True) if a < len(rom)]
        p.trace(seeds)
        # pc-indexed tables of code pointers (movea.l tab(pc,dn),an then jsr/jmp (an)):
        # every entry is code, even the ones never executed in the traces
        while True:
            new = (self.pcidx_code_tables(p) | self.object_handlers(p)) - set(p.insns)
            if not new:
                break
            p.trace([(a, "sub") for a in sorted(new)])
        self.pcs = pcs
        self.insns = p.insns
        self.starts = sorted(self.insns)
        self.report = []
        self.reloc = config.load_data_relocs(rom)      # addr -> "rom"/"ram"/"code"

    def pcidx_code_tables(self, p):
        out = set()
        for a, ins in list(p.insns.items()):
            if not (ins.mn == "movea" and ins.size == "l" and ins.ops[0].kind == "pcidx"):
                continue
            reg = ins.ops[1].reg
            b = a + ins.length
            jumps = False
            for _ in range(4):
                n = p.insns.get(b)
                if n is None:
                    break
                if n.mn in ("jsr", "jmp") and n.ops[0].kind == "ind" and n.ops[0].reg == reg:
                    jumps = True
                    break
                b += n.length
            if not jumps:
                continue
            t = ins.ops[0].value
            while t + 4 <= len(self.rom) and t not in p.owner:
                v = struct.unpack(">I", self.rom[t:t + 4])[0]
                if v & 1 or not (0x200 <= v < 0x200000) or v in p.owner and v not in p.insns:
                    break
                out.add(v)
                t += 4
        return out

    def object_handlers(self, p):
        """move.l #addr,d16(a0-a5) with addr in the code area: an object's handler field (state,
        hit, death, sound routines at $A/$E/$12/$16/$1A(a0)), called later through a pointer.
        a6 (RAM globals) is left out: its long immediates there are data tables."""
        out = set()
        for ins in list(p.insns.values()):
            if ins.mn != "move" or ins.size != "l" or len(ins.ops) != 2:
                continue
            s, d = ins.ops
            if s.kind != "imm" or d.kind != "disp" or d.reg > 5:
                continue
            v = s.value & 0xFFFFFFFF
            if 0x200 <= v < config.IDENT_END and not v & 1 and v not in p.owner:
                a, ok = v, True
                for _ in range(3):             # must decode as code
                    n = m68k.decode(self.rom, a)
                    if n is None:
                        ok = False
                        break
                    a += n.length
                if ok:
                    out.add(v)
        return out

    # ------------------------------------------------------------------ regions
    def make_regions(self):
        regs = [list(r) for r in config.REGIONS]
        covered = lambda a: any(s <= a < e for s, e in regs)  # noqa: E731
        # islands: clusters of code not covered by the fixed regions
        isl = []
        for a in self.starts:
            if covered(a):
                continue
            e = a + self.insns[a].length
            if isl and a - isl[-1][1] <= 0x400:
                isl[-1][1] = max(isl[-1][1], e)
            else:
                isl.append([a, e])
        regs += isl
        # extend regions to include pc-relative targets
        changed = True
        while changed:
            changed = False
            for r in regs:
                for a in self.starts:
                    if not (r[0] <= a < r[1]):
                        continue
                    for o in self.insns[a].ops:
                        if o.kind in ("pcdisp", "pcidx"):
                            t = o.value
                            if t < r[0] and r[0] - t < 0x8000:
                                r[0] = t & ~1
                                changed = True
                            elif t >= r[1] and t - r[1] < 0x8000:
                                r[1] = (t + 2 + 1) & ~1
                                changed = True
        regs.sort()
        merged = []
        for s, e in regs:
            if merged and s <= merged[-1][1]:
                merged[-1][1] = max(merged[-1][1], e)
            else:
                merged.append([s, e])
        self.regions = merged
        self.reg_starts = [r[0] for r in merged]

    def region_of(self, a):
        i = bisect.bisect_right(self.reg_starts, a) - 1
        if i >= 0 and a < self.regions[i][1]:
            return i
        return None

    # ------------------------------------------------------------------ labels
    def lab(self, a):
        return "zt_%06X" % a

    def collect_labels(self):
        need = set()
        self.pcidx_tables = set()
        for a, ins in self.insns.items():
            if ins.target is not None:
                need.add(ins.target)
            for o in ins.ops:
                if o.kind == "pcidx":
                    need.add(o.value)
                    self.pcidx_tables.add(o.value)
                elif o.kind in ("absw", "absl", "pcdisp") and ins.mn in ("jsr", "jmp"):
                    need.add(o.value & 0xFFFFFF)
        # dispatch: every subroutine entry and every traced indirect target
        disp = set(a for a, n in self.prog.labels.items() if n.startswith("sub_"))
        for tg in self.prog.ijumps.values():
            disp.update(tg)
        disp.update(config.EXTRA_ENTRIES)
        # code pointers stored in the data, and long immediates that are code addresses
        for a, k in self.reloc.items():
            if k == "code":
                disp.add(struct.unpack(">I", self.rom[a:a + 4])[0] & 0xFFFFFF)
        for ins in self.insns.values():
            for o in ins.ops:
                if o.kind == "imm" and o.size == "l" and (o.value & 0xFFFFFF) in self.insns:
                    disp.add(o.value & 0xFFFFFF)
                if o.kind == "pcdisp" and ins.mn in ("lea", "pea") and o.value in self.insns:
                    disp.add(o.value)
        disp = set(a for a in disp if a in self.insns)
        need.update(disp)
        self.need = set(a for a in need if self.region_of(a) is not None)
        self.dispatch = sorted(disp)
        outside = sorted(a for a in need if self.region_of(a) is None and is_rom(a))
        self.report.append("labels outside regions (data -> ZROM): %d" % len(outside))

    # ------------------------------------------------------------------ HW dataflow
    def hw_analysis(self):
        """For each instruction: possible values of a0-a7 that are MD hardware addresses.
        hwvals[a][r] = frozenset of ints (exact HW addresses), -1 (unknown HW address) and
        'X' (anything else). Missing register = no information (treated as 'X')."""
        self.hw_analysis_mask()
        succ = self.succ
        vals = {a: {} for a in self.insns}
        work = list(self.insns)
        callee_sets = {}
        for a, ins in self.insns.items():
            if ins.mn in ("lea", "movea") and ins.ops[-1].kind == "an":
                o = ins.ops[0]
                if o.kind in ("absw", "absl", "imm") and is_hw(o.value & 0xFFFFFF):
                    callee_sets.setdefault(a, set()).add(ins.ops[-1].reg)

        def join(dst, src):
            ch = False
            for r, s in src.items():
                old = dst.get(r, frozenset())
                new = old | s
                if new != old:
                    dst[r] = new
                    ch = True
            return ch

        while work:
            a = work.pop()
            ins = self.insns[a]
            out = self.transfer_vals(ins, vals[a])
            if ins.flow == "call" and ins.target in self.insns:
                if join(vals[ins.target], vals[a]):
                    work.append(ins.target)
                # registers the callee may set to HW: unknown HW after the call
                for r in self.callee_hw_regs(ins.target):
                    out[r] = out.get(r, frozenset()) | {-1}
            for s in succ[a]:
                if join(vals[s], out):
                    work.append(s)
        self.hwvals = vals

    def callee_hw_regs(self, t):
        bits = self.callee_hw.get(t, 0)
        return [r for r in range(8) if bits & (1 << r)]

    def transfer_vals(self, ins, st):
        out = dict(st)
        if not ins.ops:
            return out
        d = ins.ops[-1]
        X = frozenset(["X"])
        if ins.mn in ("lea", "movea") and d.kind == "an":
            s = ins.ops[0]
            if s.kind in ("absw", "absl", "imm"):
                v = s.value & 0xFFFFFF
                out[d.reg] = frozenset([v]) if is_hw(v) else X
            elif ins.mn == "lea" and s.kind in ("disp", "ind"):
                base = st.get(s.reg, X)
                off = s.value if s.kind == "disp" else 0
                out[d.reg] = frozenset((v + off) if isinstance(v, int) and v >= 0 else v for v in base)
            elif ins.mn == "movea" and s.kind == "an":
                out[d.reg] = st.get(s.reg, X)
            else:
                out[d.reg] = X
            return out
        if ins.mn == "exg" and ins.ops[0].kind == "an" and d.kind == "an":
            out[d.reg], out[ins.ops[0].reg] = st.get(ins.ops[0].reg, X), st.get(d.reg, X)
            return out
        if d.kind == "an" and ins.mn in ("adda", "suba", "addq", "subq"):
            s = st.get(d.reg, X)
            out[d.reg] = frozenset((-1 if isinstance(v, int) else v) for v in s)
            return out
        if ins.mn == "movem" and ins.ops[1].kind == "reglist":
            for r in range(8):
                if ins.ops[1].value & (1 << (8 + r)):
                    out[r] = X
            return out
        if ins.mn == "unlk":
            out[ins.ops[0].reg] = X
        # (An)+ / -(An) on a HW register: the address moves
        for o in ins.ops:
            if o.kind in ("postinc", "predec") and any(isinstance(v, int) for v in st.get(o.reg, ())):
                out[o.reg] = frozenset((-1 if isinstance(v, int) else v) for v in st.get(o.reg, X))
        return out

    def hw_analysis_mask(self):
        """may-analysis: for each insn, set of address registers that may hold a HW address."""
        succ = {}
        for a, ins in self.insns.items():
            s = []
            nxt = a + ins.length
            if ins.flow not in ("jump", "ret", "ijump", "stop"):
                if nxt in self.insns:
                    s.append(nxt)
            if ins.flow in ("jump", "branch") and ins.target in self.insns:
                s.append(ins.target)
            if ins.flow == "ijump":
                s += [t for t in self.prog.ijumps.get(a, ()) if t in self.insns]
            succ[a] = s
        self.succ = succ
        # registers a routine may set to HW (any lea/movea #HW in its body, approximated per insn)
        state = {a: 0 for a in self.insns}          # bitmask a0..a7 may-HW at entry
        work = list(self.insns)
        sets_hw = {}
        for a, ins in self.insns.items():
            m = 0
            if ins.mn in ("lea", "movea") and ins.ops[-1].kind == "an":
                o = ins.ops[0]
                if (o.kind in ("absw", "absl", "imm")) and is_hw(o.value & 0xFFFFFF):
                    m |= 1 << ins.ops[-1].reg
            sets_hw[a] = m
        callee_hw = {}
        # callee summary: union of sets_hw over its body (bounded walk)
        for a in self.dispatch_candidates():
            seen, st, m = set(), [a], 0
            while st and len(seen) < 3000:
                x = st.pop()
                if x in seen or x not in self.insns:
                    continue
                seen.add(x)
                m |= sets_hw[x]
                st += succ[x]
            callee_hw[a] = m
        self.callee_hw = callee_hw
        while work:
            a = work.pop()
            ins = self.insns[a]
            out = self.transfer(ins, state[a])
            if ins.flow == "call" and ins.target in callee_hw:
                out |= callee_hw[ins.target]
                if ins.target in state and (state[ins.target] | state[a]) != state[ins.target]:
                    state[ins.target] |= state[a]
                    work.append(ins.target)
            for s in succ[a]:
                if (state[s] | out) != state[s]:
                    state[s] |= out
                    work.append(s)
        self.hwstate = state

    def dispatch_candidates(self):
        return [a for a, n in self.prog.labels.items() if n.startswith("sub_") and a in self.insns]

    def transfer(self, ins, m):
        if not ins.ops:
            return m
        d = ins.ops[-1]
        if ins.mn in ("lea", "movea") and d.kind == "an":
            s = ins.ops[0]
            bit = 1 << d.reg
            m &= ~bit
            if s.kind in ("absw", "absl", "imm") and is_hw(s.value & 0xFFFFFF):
                m |= bit
            elif s.kind in ("disp", "ind", "idx") and ins.mn == "lea" and m & (1 << s.reg):
                m |= bit
            elif s.kind == "an" and m & (1 << s.reg):
                m |= bit
            return m
        if ins.mn == "exg" and ins.ops[0].kind == "an" and d.kind == "an":
            b0, b1 = 1 << ins.ops[0].reg, 1 << d.reg
            x0, x1 = bool(m & b0), bool(m & b1)
            m &= ~(b0 | b1)
            m |= (b1 if x0 else 0) | (b0 if x1 else 0)
            return m
        if ins.mn == "movem" and ins.ops[1].kind == "reglist":
            return m & ~((ins.ops[1].value >> 8) & 0xFF)
        if ins.mn in ("unlk",):
            return m & ~(1 << ins.ops[0].reg)
        return m

    # ------------------------------------------------------------------ emission
    def J(self, v):
        """Jaguar expression for MD data address v.
        ROM below IDENT_END is copied to the same address in DRAM; data from IDENT_DATA on and
        the rest are read in the cartridge copy at ZROM; MD RAM is at ZRAM."""
        v &= 0xFFFFFF
        if is_ram(v):
            return "(ZRAM+$%X)" % (v - 0xFF0000)
        if 0x400 <= v < config.IDENT_DATA:
            return "$%X" % v
        if is_rom(v):
            return "(ZROM+$%X)" % v
        raise ValueError("unmapped address %06X" % v)

    def opnd(self, ins, o, ri):
        k = o.kind
        if k in ("absw", "absl"):
            v = o.value & 0xFFFFFF
            if is_rom(v) and ins.mn in ("jsr", "jmp") and v in self.insns:
                return self.lab(v)
            if is_hw(v):            # lea $C00000,a4 : the HAL sees the MD address at run time
                return "$%X.l" % v
            return self.J(v) + ".l"
        if k == "pcdisp":
            t = o.value
            if ins.mn in ("lea", "pea") and t in self.insns and t not in config.DATA_IN_CODE:
                self.report.append("%06X code pointer via pc: MD address kept" % ins.addr)
                return "$%X.l" % t
            if ins.mn in ("jsr", "jmp"):
                return self.lab(t)
            return self.J(t) + ".l"
        if k == "pcidx":
            t = o.value
            if self.region_of(t) != ri or t not in self.need:
                raise ValueError("%06X pc-indexed target %06X outside region" % (ins.addr, t))
            return "%s(pc,%s.%s)" % (self.lab(t), o.xreg, "l" if o.xlong else "w")
        if k == "imm":
            return "#" + self.imm(ins, o)
        if k == "target":
            return self.lab(o.value)
        return m68k.fmt_op(o)

    def imm(self, ins, o):
        v = o.value
        if ins.mn == "moveq":
            return "%d" % m68k.s8(v & 0xFF)
        if o.size != "l":
            return "$%X" % v
        key = ins.addr
        if key in config.IMM_KEEP:
            return "$%X" % v
        addrish = ins.mn in ("movea", "cmpa", "adda", "suba", "move", "cmpi", "addi", "subi")
        if key in config.IMM_DATA:
            self.report.append("%06X imm %06X relocated (config)" % (ins.addr, v))
            return self.J(v)
        if v in config.PTR_TARGETS and ins.mn not in ("andi", "ori", "eori"):
            self.report.append("%06X imm %06X = pointer target, relocated (%s)" % (ins.addr, v, ins.text()))
            return self.J(v)
        if not addrish:
            return "$%X" % v
        if is_ram(v) and (v >> 24) == 0:
            self.report.append("%06X imm RAM %06X relocated (%s)" % (ins.addr, v, ins.mn))
            return self.J(v)
        if is_hw(v):
            return "$%X" % v
        if is_rom(v) and v >= 0x200:
            dst = ins.ops[-1].kind
            to_mem = dst not in ("dn", "an")
            if v in self.insns and (dst == "an" or to_mem):
                self.report.append("%06X imm %06X = code pointer, MD kept (%s)" % (ins.addr, v, ins.text()))
                return "$%X" % v
            if dst == "an" or (ins.mn == "move" and to_mem):
                self.report.append("%06X imm ROM %06X relocated (%s)" % (ins.addr, v, ins.text()))
                return self.J(v)
            if v >= 0x1000:
                self.report.append("%06X imm %06X ambiguous, kept (%s)" % (ins.addr, v, ins.text()))
        return "$%X" % v

    def hw_op_index(self, ins):
        """indices of operands that may access HW."""
        m = self.hwstate.get(ins.addr, 0)
        out = []
        for i, o in enumerate(ins.ops):
            if o.kind in ("absw", "absl") and is_hw(o.value & 0xFFFFFF):
                out.append(i)
            elif o.kind in ("ind", "postinc", "predec", "disp", "idx") and m & (1 << o.reg):
                out.append(i)
        if ins.mn == "lea" or ins.mn == "pea":
            return []
        return out

    def ea_of(self, o):
        """pea-able expression for a memory operand (no pre/post adjust)."""
        if o.kind in ("absw", "absl"):
            return "$%X.l" % (o.value & 0xFFFFFF)
        if o.kind in ("ind", "postinc", "predec"):
            return "(a%d)" % o.reg
        if o.kind == "disp":
            return "%s(a%d)" % (m68k.fmt_hex(o.value), o.reg)
        if o.kind == "idx":
            return "%s(a%d,%s.%s)" % (m68k.fmt_hex(o.value), o.reg, o.xreg, "l" if o.xlong else "w")
        raise ValueError(o.kind)

    def exact_ea(self, ins, o):
        """Exact MD hardware address of operand o if known at compile time, else None."""
        if o.kind in ("absw", "absl"):
            return o.value & 0xFFFFFF
        if o.kind in ("ind", "disp"):
            s = self.hwvals.get(ins.addr, {}).get(o.reg)
            if s and len(s) == 1:
                v = next(iter(s))
                if isinstance(v, int) and v >= 0:
                    return v + (o.value if o.kind == "disp" else 0)
        return None

    def emit_vdp_fast(self, ins, idxs, ri):
        """move to/from a VDP port known at compile time -> direct HAL entry."""
        if ins.mn != "move" or len(idxs) != 1 or ins.size not in ("w", "l"):
            return None
        i = idxs[0]
        o = ins.ops[i]
        ea = self.exact_ea(ins, o)
        if ea is None or not (0xC00000 <= ea <= 0xC00007) or ea & 1:
            return None
        port = "d" if ea < 0xC00004 else "c"
        off = 2 if ins.size == "w" else 0
        if i == 1:                                  # write
            src = self.opnd(ins, ins.ops[0], ri)
            self.report.append("%06X VDP fast %s write: %s" % (ins.addr, port, ins.text()))
            return ["\tmove.%s\t%s,hal_val+%d" % (ins.size, src, off),
                    "\tjsr\thal_vdp%s_%s" % (port, ins.size)]
        if port == "c" and ins.size == "w":         # status read
            dst = self.opnd(ins, ins.ops[1], ri)
            self.report.append("%06X VDP fast status read: %s" % (ins.addr, ins.text()))
            return ["\tjsr\thal_vdps_w", "\tmove.w\thal_val+2,%s" % dst]
        return None

    def emit_hw(self, ins, idxs, ri):
        """Expand an instruction touching HW into HAL calls."""
        fast = self.emit_vdp_fast(ins, idxs, ri)
        if fast:
            return fast
        sz = ins.size or "b"
        if ins.mn in ("btst", "bset", "bclr", "bchg", "tas", "nbcd") or ins.mn.startswith("s") and ins.mn[1:] in m68k.CC:
            sz = "b" if ins.ops[-1].kind != "dn" else "l"
        if ins.mn == "movem":
            raise ValueError("%06X movem on HW" % ins.addr)
        off = {"b": 3, "w": 2, "l": 0}[sz]
        val = "hal_val+%d" % off
        out = []
        reads, writes = set(), set()
        last = len(ins.ops) - 1
        for i in idxs:
            is_dst = (i == last and len(ins.ops) > 1) or (len(ins.ops) == 1)
            src_only = ins.mn in ("tst", "btst", "cmp", "cmpi", "cmpa", "chk") or not is_dst
            if ins.mn == "move" and is_dst:
                writes.add(i)
            elif ins.mn in ("clr", "scc") or (ins.mn.startswith("s") and ins.mn[1:] in m68k.CC and is_dst):
                writes.add(i)
            elif src_only:
                reads.add(i)
            else:
                reads.add(i)
                writes.add(i)
        ops_txt = []
        pre, post = [], []
        for i, o in enumerate(ins.ops):
            if i in idxs:
                osz = sz
                if i != last and ins.mn == "move":
                    osz = ins.size
                inc = {"b": 1, "w": 2, "l": 4}[osz]
                if o.kind == "predec":
                    pre.append("\tsubq.l\t#%d,a%d" % (inc, o.reg))
                if i in reads:
                    pre.append("\tpea\t%s" % self.ea_of(o))
                    pre.append("\tjsr\thal_rd_%s" % osz)
                if i in writes:
                    post.append("\tpea\t%s" % self.ea_of(o))
                    post.append("\tjsr\thal_wr_%s" % osz)
                if o.kind == "postinc":
                    post.append("\taddq.l\t#%d,a%d" % (inc, o.reg))
                ops_txt.append(val)
            else:
                ops_txt.append(self.opnd(ins, o, ri))
        if len(idxs) > 1:
            raise ValueError("%06X two HW operands: %s" % (ins.addr, ins.text()))
        mn = ins.mn + ("." + ins.size if ins.size and ins.size != "s" else "")
        out += pre
        out.append("\t%s\t%s" % (mn, ",".join(ops_txt)))
        out += post
        self.report.append("%06X HAL: %s" % (ins.addr, ins.text()))
        return out

    def emit_insn(self, ins, ri):
        pre = ["\t" + ln for ln in config.PRE.get(ins.addr, [])]
        body = self.emit_insn1(ins, ri)
        return pre + body if pre else body

    def emit_insn1(self, ins, ri):
        a = ins.addr
        if a in config.HOOKS:
            return ["\tjmp\t%s\t\t; hook" % config.HOOKS[a]]
        if a in config.REPLACE:
            return ["\t" + ln for ln in config.REPLACE[a]]
        # indirect jumps -> dispatcher
        if ins.flow in ("ijump", "icall"):
            o = ins.ops[0]
            if o.kind == "pcidx":
                pass
            else:
                return ["\tpea\t%s" % self.opnd_ea_plain(o, ins, ri),
                        "\t%s\t%s" % ("jsr" if ins.flow == "icall" else "jmp",
                                      "hal_dcall" if ins.flow == "icall" else "hal_djump")]
        idxs = self.hw_op_index(ins)
        if idxs:
            return self.emit_hw(ins, idxs, ri)
        if ins.mn == "reset":
            return ["\tnop\t\t; reset"]
        if ins.ops and ins.ops[-1].kind == "sr" and ins.ops[0].kind == "imm" and ins.mn in ("move", "ori"):
            # MD: VBlank is level 6, masks below 6 let it through. Jaguar: every interrupt comes
            # through one autovector, so mask >= 6 -> 7, else 0.
            v = ins.ops[0].value
            m = (v >> 8) & 7
            if ins.mn == "move":
                v = (v & ~0x700) | ((7 if m >= 6 else 0) << 8)
            else:
                v = (v & ~0x700) | ((7 if m >= 6 else 0) << 8)
            return ["\t%s.w\t#$%X,sr\t\t; %06X (MD %s)" % (ins.mn, v, ins.addr, ins.text())]
        mn = ins.mn
        if (ins.flow in ("branch", "jump", "call") and mn.startswith("b") and mn not in ("btst", "bchg",
                "bclr", "bset") and ins.target is not None and abs(ins.target - ins.addr) > FAR):
            # the translated code is larger than the MD one: a far bra/bsr/bcc may not reach
            # its target with a 16-bit displacement any more
            t = self.lab(ins.target)
            if mn == "bsr":
                return ["\tjsr\t%s" % t]
            if mn == "bra":
                return ["\tjmp\t%s" % t]
            inv = INV_CC[mn[1:]]
            return ["\tb%s.s\tzf_%06X" % (inv, ins.addr), "\tjmp\t%s" % t, "zf_%06X:" % ins.addr]
        if ins.size and ins.size not in ("s",):
            if ins.flow in ("branch", "jump", "call") and ins.size == "w" and ins.mn.startswith("b"):
                pass            # let the assembler size (word, ~oall)
            else:
                mn += "." + ins.size
        ops = ",".join(self.opnd(ins, o, ri) for o in ins.ops)
        return ["\t%s\t%s" % (mn, ops) if ops else "\t" + mn]

    def opnd_ea_plain(self, o, ins, ri):
        if o.kind in ("ind", "disp", "idx"):
            return self.ea_of(o)
        if o.kind in ("absw", "absl"):
            return "$%X.l" % (o.value & 0xFFFFFF)
        raise ValueError("%06X indirect jump form %s" % (ins.addr, o.kind))

    def emit(self, outdir):
        os.makedirs(outdir, exist_ok=True)
        self.need_sorted = sorted(self.need)
        lines = ["; generated by tools/recomp/recomp.py - do not edit", ""]
        for ri, (s, e) in enumerate(self.regions):
            lines.append("; ==== region %06X-%06X" % (s, e))
            lines.append("\t.even")
            a = s
            while a < e:
                if a in self.need:
                    lines.append("%s:" % self.lab(a))
                ins = self.insns.get(a)
                if ins is not None:
                    try:
                        body = self.emit_insn(ins, ri)
                    except ValueError as ex:
                        self.report.append("ERROR %s" % ex)
                        body = ["\t.error \"%s\"" % ex]
                    body[0] = body[0] + "\t\t; %06X" % a if len(body) == 1 else body[0]
                    lines += body
                    if len(body) > 1:
                        lines.append("\t\t\t; ^ %06X %s" % (a, ins.text()))
                    a += ins.length
                    continue
                # data run up to the next instruction: copied only if a pc-indexed table is in it
                b = a
                while b < e and b not in self.insns:
                    b += 1
                if any(a <= t < b for t in self.pcidx_tables):
                    lines.append("\t; data %06X-%06X (pc-indexed table copy)" % (a, b))
                    x = a
                    while x < b:
                        if x != a and x in self.need:
                            lines.append("%s:" % self.lab(x))
                        if x in self.reloc and x + 4 <= b:
                            v = struct.unpack(">I", self.rom[x:x + 4])[0]
                            expr = "$%X" % v if self.reloc[x] == "code" else self.J(v & 0xFFFFFF)
                            lines.append("\tdc.l\t%s\t\t; reloc %06X" % (expr, x))
                            x += 4
                            continue
                        y = x + 1
                        while y < b and y - x < 16 and y not in self.need and y not in self.reloc:
                            y += 1
                        lines.append("\tdc.b\t" + ",".join("$%02X" % c for c in self.rom[x:y]))
                        x = y
                    lines.append("\t.even")
                else:
                    lines.append("\t; data %06X-%06X skipped" % (a, b))
                a = b
            lines.append("")
        with open(os.path.join(outdir, "zt_code.s"), "w") as f:
            f.write("\n".join(lines) + "\n")
        with open(os.path.join(outdir, "zt_dispatch.s"), "w") as f:
            f.write("; MD entry -> Jaguar label, sorted by MD address\n\t.long\nzt_dispatch:\n")
            n = 0
            for a in self.dispatch:
                if self.region_of(a) is not None:
                    f.write("\tdc.l\t$%06X,%s\n" % (a, self.lab(a)))
                    n += 1
            f.write("zt_dispatch_end:\nZT_DISPATCH_N\tequ\t%d\n" % n)
        with open(os.path.join(outdir, "report.txt"), "w") as f:
            f.write("regions:\n")
            for s, e in self.regions:
                f.write("  %06X-%06X (%d bytes)\n" % (s, e, e - s))
            f.write("\n".join(self.report) + "\n")
        errs = [r for r in self.report if r.startswith("ERROR")]
        print("%d insns, %d regions, %d labels, %d dispatch, %d errors"
              % (len(self.insns), len(self.regions), len(self.need), len(self.dispatch), len(errs)))
        for r in errs[:20]:
            print(r)


def main():
    rom = open(sys.argv[1], "rb").read()
    outdir = sys.argv[2]
    rc = Recomp(rom, sys.argv[3:])
    rc.make_regions()
    rc.collect_labels()
    rc.hw_analysis()
    rc.emit(outdir)


if __name__ == "__main__":
    main()
