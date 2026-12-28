"""Real-hardware rule checks (atari-jaguar-game-dev SKILL.md, rules 1, 2 and 9).

usage: python tools/hwcheck.py [--late gpu.bin ...]   (--late: only the last check, on these files)

68000 (build/main.bin, linked at $020000; the embedded GPU images are skipped):
  every absolute operand in $F02000-$F07FFF / $F1A000-$F1FFFF (GPU/DSP/Blitter registers and
  local RAM) must be a long access, never clr, never a -(an) write; lea/movea of such an address
  are listed for review (the accesses through that register are not tracked).
GPU (build/gpu2d.bin, build/gpu3d.bin, at $F03000): loadb/loadw/storeb/storew whose address
  register holds a local RAM address set by movei are reported (others go to main RAM).
GPU and DSP: a load or div result still unread when an instruction that only writes (move*, load*,
  normi...) puts something else in the same register: on the console the late result can land last
  and win. MAME hides it. Followed through jumps, calls and returns, LATE_N instructions far. Left
  out: loads from local RAM (address from a movei), loads followed by another external load. Fix: read it (or rN,rN).
Exit code 1 if anything is reported.
"""
import os
import re
import struct
import sys

from capstone import CS_ARCH_M68K, CS_MODE_M68K_000, Cs

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
BUILD = os.path.join(PROJ, "build")
BASE = 0x020000
RANGES = ((0xF02000, 0xF07FFF), (0xF1A000, 0xF1FFFF))


def in_risc(a):
    a &= 0xFFFFFF
    return any(lo <= a <= hi for lo, hi in RANGES)


def symbols():
    syms = {}
    for ln in open(os.path.join(BUILD, "main.map")):
        for m in re.finditer(r"(\S+)\s+[GLA]\s+([0-9A-Fa-f]{8})", ln):
            syms[m.group(1)] = int(m.group(2), 16)
    return syms


def check_68k():
    img = open(os.path.join(BUILD, "main.bin"), "rb").read()
    syms = symbols()
    skip = [(syms["gpu_image"], syms["gpu3d_image_end"])]
    md = Cs(CS_ARCH_M68K, CS_MODE_M68K_000)
    md.skipdata = True
    bad = []
    review = []
    addr_re = re.compile(r"\$([0-9a-f]{6,8})\.l")
    pos = 0
    while pos < len(img):
        a = BASE + pos
        for lo, hi in skip:
            if lo <= a < hi:
                pos = hi - BASE
                break
        else:
            chunk_end = min([lo - BASE for lo, _ in skip if lo - BASE > pos] + [len(img)])
            for ins in md.disasm(img[pos:chunk_end], a):
                op = ins.op_str
                hits = [int(x, 16) for x in addr_re.findall(op)]
                if any(in_risc(h) for h in hits):
                    m = ins.mnemonic
                    if m.startswith(("lea", "movea", "pea")):
                        review.append((ins.address, m, op))
                    elif not m.endswith(".l") or m.startswith("clr") or "-(a" in op.split(",")[-1]:
                        bad.append((ins.address, m, op))
                pos = ins.address + ins.size - BASE
            pos = chunk_end
    return bad, review


def check_gpu(name):
    """Track movei constants per register (straight-line approximation) and flag byte/word
    accesses through a register last loaded with a local RAM address."""
    data = open(os.path.join(BUILD, name), "rb").read()
    regs = {}
    out = []
    i = 0
    prev = None
    while i + 2 <= len(data):
        w = struct.unpack(">H", data[i:i + 2])[0]
        op, r1, r2 = w >> 10, (w >> 5) & 31, w & 31
        pc = 0xF03000 + i
        if prev in (52, 53) and op in (38, 51, 52, 53):  # delay slot: no movei, move pc, jump
            out.append((pc, "in a delay slot: opcode %d" % op, 0, 0))
        prev = op
        if op == 38:                                    # movei: value follows, low word first
            lo, hi = struct.unpack(">HH", data[i + 2:i + 6])
            regs[r2] = (hi << 16) | lo
            i += 6
            continue
        if op in (39, 40):                              # loadb (Rn),Rm / loadw (Rn),Rm
            v = regs.get(r1)
            if v is not None and 0xF03000 <= v <= 0xF03FFF:
                out.append((pc, "loadb" if op == 39 else "loadw", r1, v))
        if op in (45, 46):                              # storeb/storew Rm,(Rn)
            v = regs.get(r1)
            if v is not None and 0xF03000 <= v <= 0xF03FFF:
                out.append((pc, "storeb" if op == 45 else "storew", r1, v))
        # r2 is written by most instructions; not by stores, compares, btst, jumps, nop
        if op not in (13, 30, 31, 45, 46, 47, 48, 49, 50, 52, 53, 57, 60, 61):
            regs.pop(r2, None)
        if op in (52, 53):                              # past a branch: forget everything
            regs.clear()
        i += 2
    return out


LATE_N = 40
DIV_N = 18                              # a division takes 18 cycles
# operands, by opcode: r1 read; r2 written without being read; r2 not a register / not read
READ1 = set((0, 1, 4, 5, 9, 10, 11, 16, 17, 18, 20, 21, 23, 26, 28, 30, 34, 36, 39, 40, 41, 45, 46, 47, 52,
             55, 56, 58, 59, 60, 61))
ONLY2 = set((19, 34, 35, 37, 38, 39, 40, 41, 43, 44, 51, 55, 56, 58, 59))
NONE2 = set((36, 52, 53, 54, 57))
BASE_REG = {43: 14, 49: 14, 58: 14, 60: 14, 44: 15, 50: 15, 59: 15, 61: 15}
LOADS = set((39, 40, 41, 43, 44, 58, 59))


class Risc:
    """One program image; sees through jumps to registers set by movei / move pc."""

    def __init__(self, img, org, entries, dsp, end):
        self.img, self.org, self.dsp = img, org, dsp
        self.read1 = READ1 | (set() if dsp else {42, 48})       # GPU loadp, storep
        self.only2 = ONLY2 | (set() if dsp else {42})
        self.loads = LOADS | (set() if dsp else {42})
        self.values = {r: set() for r in range(32)}             # return addresses (move pc) per register
        self.consts = {r: set() for r in range(32)}             # local addresses (movei) per register
        self.sweep, pc = set(), org                             # instruction addresses, in a straight line
        while pc < org + len(img) - 5:
            self.sweep.add(pc)
            self.learn(pc)
            pc += 6 if self.at(pc)[0] == 38 else 2
        self.code, self.unknown, seen, todo = set(), set(), set(), list(entries)
        while todo:
            pc = todo.pop()
            if pc not in seen and org <= pc < end:
                seen.add(pc)
                self.code.add(pc)
                todo += self.after(pc)
                if self.at(pc)[0] in (52, 53):
                    self.code.add(pc + 2)                       # the delay slot

    def at(self, pc):
        w = struct.unpack_from(">H", self.img, pc - self.org)[0]
        return w >> 10, (w >> 5) & 31, w & 31

    def learn(self, pc):
        op, r1, r2 = self.at(pc)
        if op == 38 and self.org <= self.movei(pc) < self.org + len(self.img) and not self.movei(pc) & 1:
            self.consts[r2].add(self.movei(pc))
        if op == 51:                                          # move pc,rN then addq #n,rN: a return
            v, q = pc, pc + 2
            for _ in range(8 if pc + 24 < self.org + len(self.img) else 0):
                o, a, b = self.at(q)
                if o in (2, 3) and b == r2:
                    v += a or 32
                    break
                q += 6 if o == 38 else 2
            self.values[r2].add(v)

    def movei(self, pc):
        lo, hi = struct.unpack_from(">HH", self.img, pc + 2 - self.org)
        return (hi << 16) | lo

    def local(self, pc):
        """The load at pc reads the local RAM."""
        op, r1, _ = self.at(pc)
        return self.points_local(BASE_REG.get(op, r1), pc)

    def points_local(self, r, pc):
        """r holds, before pc, a local address: a movei, copied or with an index added."""
        if self.dsp and r == 16:
            return True                                         # dsp.s: always one of its tables
        for q in range(pc - 2, self.org - 1, -2):
            if q in self.sweep:
                op, r1, r2 = self.at(q)
                if r2 != r or op in NONE2:
                    continue
                if op == 38:
                    return 0 <= self.movei(q) - self.org < (0x2000 if self.dsp else 0x1000)
                if op == 0 and r1 != r and self.points_local(r1, q):
                    return True
                if op == 34:
                    return self.points_local(r1, q)
                if op in self.only2 or op == 21:
                    return False
        return r in (14, 15) and bool(self.consts[r])           # (structure pointers, set far away)

    def jr(self, pc):
        r1 = self.at(pc)[1]
        return pc + 2 + 2 * (r1 - 32 if r1 > 15 else r1)

    def after(self, pc):
        """Where pc goes on (a jump: past its delay slot)."""
        op, r1, r2 = self.at(pc)
        if op not in (52, 53):
            return [pc + (6 if op == 38 else 2)]
        nxt = [] if r2 == 0 else [pc + 4]
        if op == 53:
            return nxt + [self.jr(pc)]
        near = []
        for q in range(pc - 6, self.org - 1, -2):
            if q not in self.sweep or self.at(q)[2] != r1:
                continue
            op = self.at(q)[0]
            if op in self.loads and not near and pc - q <= 24:
                return nxt                                      # an interrupt's return address
            if op == 38:
                if pc - q <= 24:                                # set just before; an older one counts if
                    if not near or any(self.at(k)[0] == 53 and self.jr(k) > last for k in range(q + 6, last, 2)):
                        near.append(self.movei(q))              # a jr skips the newer one
                    last = q
                elif not near and not self.values[r1] and q < self.movei(q) <= pc and (
                        self.at(q + 6)[0] != 52):               # (a jump there: a call's return address)
                    near.append(self.movei(q))                  # a loop
                if pc - q > 24:
                    break
        near = near or sorted(self.values[r1] or self.consts[r1])
        if not near:
            self.unknown.add(pc)
        return nxt + near

    def late(self):
        out = set()
        for start in sorted(self.code):
            op, _, reg = self.at(start)
            if op != 21 and (op not in self.loads or self.local(start)):
                continue
            div = op == 21
            slot = start - 2 in self.code and self.at(start - 2)[0] in (52, 53)
            todo = [(p, None, 0) for p in (self.after(start - 2) if slot else [start + 2])]
            seen = set()
            while todo:
                pc, then, n = todo.pop(0)                       # (nearest first); then: after this delay slot
                if (pc, then) in seen or n > (DIV_N if div else LATE_N) or pc not in self.code:
                    continue
                seen.add((pc, then))
                op, r1, r2 = self.at(pc)
                if (op in self.read1 and r1 == reg) or BASE_REG.get(op) == reg or (
                        r2 == reg and op not in self.only2 and op not in NONE2):
                    continue                                    # read: waits for the result
                if r2 == reg and op in self.only2:
                    out.add((start, pc, reg))
                    break
                if not div and op in self.loads and not self.local(pc):
                    continue                                    # external loads end in order
                if then is None and op in (52, 53):
                    todo += [(pc + 2, t, n + 1) for t in self.after(pc)]
                else:
                    todo.append((then or self.after(pc)[0], None, n + 1))
        return out


def late_images(path):
    """(name, image, origin, entries, dsp, end of the code) of a program: gpu2d once per overlay
    (gpu.s g2_ovt), dsp up to its tables."""
    data, name = open(path, "rb").read(), os.path.basename(path)
    lst = open(os.path.splitext(path)[0] + ".lst", encoding="latin-1").read()

    def offset(label):
        return int(re.search(r"([0-9A-F]{8})\s+\S+\s+%s:" % label, lst).group(1), 16)

    if name.startswith("dsp"):
        return [(name, data, 0xF1B000, [0xF1B000 + 16 * i for i in range(6)] + [0xF1B080], True,
                 0xF1B000 + offset("irq_n"))]
    if name.startswith("gpu3d"):
        return [(name, data, 0xF03000, [0xF03000], False, 0xF03000 + len(data) - 5)]
    tab, out = offset("g2_ovt"), []
    res = struct.unpack_from(">I", data, 12)[0] * 4             # resident part (gpuctl.s gpu_load)
    for i in range(5):
        off, n = struct.unpack_from(">II", data, tab + 8 * i)
        img = data[:res] + data[off:off + 4 * n]
        out.append(("%s overlay %d" % (name, i), img, 0xF03000, [0xF03000, 0xF03000 + res], False,
                    0xF03000 + len(img) - 5))
    return out


def check_late(paths):
    hits = 0
    for path in paths:
        for name, *image in late_images(path):
            r = Risc(*image)
            out = r.late()                                      # (the nearest overwrite of each load)
            hits += len(out)
            for a, b, reg in sorted(out):
                print("LATE RESULT  %s  r%d set at %06X, unread, set again at %06X" % (name, reg, a, b))
            print("%s: %d instructions followed%s" % (name, len(r.code), "; jumps not followed: " + " ".join(
                "%06X" % pc for pc in sorted(r.unknown)) if r.unknown else ""))
    return hits


def main():
    if sys.argv[1:2] == ["--late"]:
        sys.exit(1 if check_late(sys.argv[2:]) else 0)
    bad, review = check_68k()
    for a, m, o in bad:
        print("68000 RULE 1  %06X  %s %s" % (a, m, o))
    for a, m, o in review:
        print("68000 review  %06X  %s %s" % (a, m, o))
    gbad = []
    for name in ("gpu2d.bin", "gpu3d.bin"):
        for pc, m, r, v in check_gpu(name):
            gbad.append(1)
            print("GPU RULE 2  %s %06X  %s via r%d = %06X" % (name, pc, m, r, v))
    print("68000: %d violations, %d address loads to review; GPU: %d violations" % (
        len(bad), len(review), len(gbad)))
    late = check_late([os.path.join(BUILD, n) for n in ("gpu2d.bin", "gpu3d.bin", "dsp.bin")])
    sys.exit(1 if bad or gbad or late else 0)


if __name__ == "__main__":
    main()
