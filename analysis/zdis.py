"""Recursive disassembler for the Zero Tolerance Mega Drive ROM.

usage: python -I dis.py rom.md [coverage.txt ...] [-o out/zt.lst]

Seeds: the 68000 vectors, every executed pc of the coverage files, the targets of the traced
indirect jumps and the entries of extra_entries.txt (one hex address per line, # comments).
"""
import argparse
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import m68k  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))

HW = [
    (0xC00000, 0xC0001F, "VDP"),
    (0xA00000, 0xA0FFFF, "Z80RAM"),
    (0xA10000, 0xA1001F, "IO"),
    (0xA11000, 0xA112FF, "Z80CTL"),
    (0xA14000, 0xA14103, "TMSS"),
    (0xFF0000, 0xFFFFFF, "RAM"),
]


def hw_name(a):
    for lo, hi, n in HW:
        if lo <= a <= hi:
            return n
    return None


class Program:
    def __init__(self, rom):
        self.rom = rom
        self.insns = {}          # addr -> Insn
        self.owner = {}          # byte addr -> insn addr (code bytes)
        self.labels = {}         # addr -> name
        self.callers = {}        # target -> set(src)
        self.ijumps = {}         # src -> set(targets) (traced)
        self.bad = []            # (addr, reason)

    def add_label(self, a, prefix):
        if a not in self.labels or self.labels[a].startswith("loc_") and prefix == "sub_":
            self.labels[a] = "%s%06X" % (prefix, a)

    def trace(self, seeds):
        work = list(seeds)
        while work:
            a, kind = work.pop()
            if a in self.insns:
                if kind == "sub":
                    self.add_label(a, "sub_")
                continue
            if a & 1 or a >= len(self.rom):
                self.bad.append((a, "odd/out of rom"))
                continue
            if kind:
                self.add_label(a, "sub_" if kind == "sub" else "loc_")
            while True:
                if a in self.insns:
                    break
                if a in self.owner:
                    self.bad.append((a, "overlaps insn %06X" % self.owner[a]))
                    break
                ins = m68k.decode(self.rom, a)
                if ins is None:
                    self.bad.append((a, "invalid opcode"))
                    break
                self.insns[a] = ins
                for b in range(a, a + ins.length):
                    self.owner[b] = a
                fl = ins.flow
                if fl in ("jump", "branch", "call"):
                    t = ins.target
                    self.callers.setdefault(t, set()).add(a)
                    if t < len(self.rom):
                        self.add_label(t, "sub_" if fl == "call" else "loc_")
                        work.append((t, "sub" if fl == "call" else "loc"))
                if fl in ("ijump", "icall"):
                    for t in self.ijumps.get(a, ()):
                        self.add_label(t, "sub_" if fl == "icall" else "loc_")
                        work.append((t, "sub" if fl == "icall" else "loc"))
                if fl in ("jump", "ret", "ijump", "stop"):
                    break
                a += ins.length


def load_cov(paths):
    pcs, edges = set(), {}
    for p in paths:
        for ln in open(p):
            f = ln.split()
            if f[0] == "pc":
                pcs.add(int(f[1], 16))
            elif f[0] == "edge":
                edges.setdefault(int(f[1], 16), set()).add(int(f[2], 16))
    return pcs, edges


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rom")
    ap.add_argument("cov", nargs="*")
    ap.add_argument("-o", default=os.path.join(HERE, "out", "zt.lst"))
    args = ap.parse_args()
    rom = open(args.rom, "rb").read()
    prog = Program(rom)
    pcs, edges = load_cov(args.cov)
    prog.ijumps = edges
    seeds = []
    vec = struct.unpack(">64I", rom[:256])
    for i, v in enumerate(vec[1:], 1):
        if v < len(rom):
            seeds.append((v, "sub"))
    extra = os.path.join(HERE, "extra_entries.txt")
    if os.path.exists(extra):
        for ln in open(extra):
            ln = ln.split("#")[0].strip()
            if ln:
                seeds.append((int(ln.split()[0], 16), "sub"))
    for a in sorted(pcs, reverse=True):
        if a < len(rom):
            seeds.append((a, None))
    prog.trace(seeds)
    # labels for in-rom data references
    for ins in prog.insns.values():
        for o in ins.ops:
            if o.kind in ("pcdisp", "pcidx") or (o.kind in ("absl", "absw") and o.value < len(rom)):
                t = o.value & 0xFFFFFF
                if t not in prog.labels:
                    prog.labels[t] = ("loc_%06X" if t in prog.insns else "dat_%06X") % t
    write_listing(prog, args.o, pcs)
    write_regions(prog, os.path.join(os.path.dirname(args.o), "regions.txt"))


def write_regions(prog, path):
    """Code ranges (instructions closer than $400 bytes merged)."""
    rs = []
    for a in sorted(prog.insns):
        n = prog.insns[a].length
        if rs and a - rs[-1][1] <= 0x400:
            rs[-1][1] = max(rs[-1][1], a + n)
            rs[-1][2] += n
        else:
            rs.append([a, a + n, n])
    with open(path, "w") as f:
        for s, e, n in rs:
            f.write("%06X-%06X span %6d code %6d\n" % (s, e, e - s, n))


def write_listing(prog, path, pcs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rom = prog.rom
    lab = prog.labels.get
    code_bytes = sum(i.length for i in prog.insns.values())
    with open(path, "w") as f:
        f.write("; Zero Tolerance (MD) - %d instructions, %d code bytes, %d executed pcs\n"
                % (len(prog.insns), code_bytes, len(pcs)))
        f.write("; %d decode problems\n" % len(prog.bad))
        for a, why in sorted(set(prog.bad)):
            f.write(";   %06X %s\n" % (a, why))
        prev_end = None
        for a in sorted(prog.insns):
            ins = prog.insns[a]
            if prev_end is not None and a != prev_end:
                f.write("\n; ---- %06X-%06X data (%d bytes)\n\n" % (prev_end, a, a - prev_end))
            if a in prog.labels:
                n = len(prog.callers.get(a, ()))
                f.write("%s:%s\n" % (prog.labels[a], ("    ; %d refs" % n) if n else ""))
            notes = []
            for o in ins.ops:
                if o.kind in ("absl", "absw", "imm") and o.kind != "imm" or (o.kind == "imm" and o.size == "l"):
                    h = hw_name(o.value & 0xFFFFFF) if (o.kind != "imm" or o.value >> 24 in (0, 0xFF)) else None
                    if h:
                        notes.append(h)
            if ins.flow in ("ijump", "icall"):
                ts = prog.ijumps.get(a)
                notes.append("-> " + (",".join("%06X" % t for t in sorted(ts)) if ts else "UNRESOLVED"))
            mark = " " if a in pcs else "?"
            f.write("  %06X%s %-44s%s\n" % (a, mark, ins.text(lab), ("; " + " ".join(notes)) if notes else ""))
            prev_end = a + ins.length
    print("%d insns, %d code bytes, %d problems -> %s" % (len(prog.insns), code_bytes, len(prog.bad), path))


if __name__ == "__main__":
    main()
