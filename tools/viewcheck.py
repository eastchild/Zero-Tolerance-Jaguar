"""The game's visibility code ($B9A6: rays, walls, objects) against the original one (raywalk.s).

usage: python tools/viewcheck.py [--views 150] [--levels 0,3,14]     (three minutes the first time, then under one)

Two builds, this one and the reference (ZT_ORIGRAYS=1: the game's own loops), run in unicorn (pip install unicorn) on
the same views: maps taken from the levels in jagrun, random cells and angles. Compared: the wall seen in each of the 320
columns of the picture, the objects, the game's RAM after the view. (Not the list of walls: the game records some twice.)
A few views differ: by rounding, a ray of the game may slip through the corner between two walls, and records something
hidden behind them. They must stay under 1 %. Work files: work/viewcheck/; the levels' RAM
(level_<N>.bin: the game's part, only a starting point) is kept there for the next runs.
"""
import argparse
import os
import random
import re
import shutil
import struct
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from unicorn import UC_ARCH_M68K, UC_HOOK_CODE, UC_MODE_BIG_ENDIAN, Uc, UcError
from unicorn.m68k_const import (UC_CPU_M68K_M68000, UC_M68K_REG_A0, UC_M68K_REG_A6, UC_M68K_REG_A7, UC_M68K_REG_D0,
                                UC_M68K_REG_PC, UC_M68K_REG_SR)

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from fbcmp import test_build                                                # noqa: E402
from jagrun import symbols                                                  # noqa: E402
from r3dcheck import start                                                  # noqa: E402

OUT = os.path.join(PROJ, "work", "viewcheck")
A6, STOP, SP = 0x1F8000, 0x3F0, 0x1FEFF8


class Build:
    def __init__(self, name):
        self.s = s = symbols(os.path.join(OUT, name + ".map"))
        self.ram = open(os.path.join(OUT, name + "_0.bin"), "rb").read()
        rom = open(os.path.join(OUT, name + ".j64"), "rb").read()
        u = self.u = Uc(UC_ARCH_M68K, UC_MODE_BIG_ENDIAN)
        u.ctl_set_cpu_model(UC_CPU_M68K_M68000)
        u.mem_map(0, 0x200000)
        u.mem_map(0x800000, 0x400000)
        u.mem_write(0x800000, rom)
        u.mem_map(0xF00000, 0x40000)
        for name in ("r3d_rec", "r3d_sprite", "fatal_code"):
            assert name in s, name
        u.hook_add(UC_HOOK_CODE, self.rec, begin=s["r3d_rec"], end=s["r3d_rec"])
        u.hook_add(UC_HOOK_CODE, self.spr, begin=s["r3d_sprite"], end=s["r3d_sprite"])

    def w(self, ad):
        return struct.unpack(">h", self.u.mem_read(ad, 2))[0]

    def rec(self, u, pc, size, _):
        s = self.s
        self.log.append(("face", u.reg_read(UC_M68K_REG_D0 + 6) & 0xFFFF) + tuple(
            self.w(s[n]) for n in ("r3d_c1x", "r3d_c1y", "r3d_c2x", "r3d_c2y")) + (
            self.w(A6 - 0x6E8E), self.w(A6 - 0x7190), self.w(A6 - 0x718E)))

    def spr(self, u, pc, size, _):
        r = lambda n: u.reg_read(n)
        self.log.append(("sprite",) + tuple(r(UC_M68K_REG_D0 + i) & 0xFFFF for i in (0, 1, 2, 4)) + (
            r(UC_M68K_REG_A0 + 1), self.w(A6 - 0x6F6C), self.w(A6 - 0x6F78)))

    def view(self, zram, x, y, ang):
        u = self.u
        u.mem_write(0, self.ram)
        u.mem_write(0x1F0000, zram)
        u.mem_write(STOP, b"\x60\xfe")
        u.mem_write(self.s["vbl_unmask"], b"\x4e\x75")                      # (its rte: not in unicorn, and no VBlank here)
        u.mem_write(SP, struct.pack(">I", STOP))
        cs = self.ram[0x8124 + ang * 4:0x8128 + ang * 4]
        for off, v in ((0x7214, struct.pack(">H", x)), (0x7212, struct.pack(">H", y)), (0x71FC, struct.pack(">H", ang)),
                       (0x7200, cs[:2]), (0x71FE, cs[2:])):
            u.mem_write(A6 - off, v)
        u.reg_write(UC_M68K_REG_SR, 0x2700)
        u.reg_write(UC_M68K_REG_A6, A6)
        u.reg_write(UC_M68K_REG_A7, SP)
        self.log = []
        try:
            u.emu_start(self.s["zt_00B9A6"], STOP, count=3000000)
        except UcError as e:
            self.log.append(("ERROR %s at %06X" % (e, u.reg_read(UC_M68K_REG_PC)),))
        if u.reg_read(UC_M68K_REG_PC) != STOP or self.w(self.s["fatal_code"] + 2):
            self.log.append(("NOT FINISHED %06X" % u.reg_read(UC_M68K_REG_PC),))
        n, doors = self.w(self.s["r3d_dv"]), self.s["r3d_dv"] + 20
        self.log += [("door", self.w(ad), self.w(ad + 2), self.w(ad + 4), self.w(ad + 6)) for ad in range(doors, doors + 8 * n, 8)]
        u.mem_write(0x1F116A, bytes(4))                                     # (end of spr_items: an address of this build)
        return self.log, bytes(u.mem_read(0x1F0000, SP - 0x1F0000 - 0x100))  # (without the stack)


def seen(log, x, y, cs):
    """nearest solid face in each of the 320 columns"""
    c, s = (v / 256 for v in struct.unpack(">2h", cs))
    f = [(q[2] - x, q[3] - y, q[4] - x, q[5] - y, q[6:]) for q in dict.fromkeys(log) if q[0] == "face" and not q[1] & 1]
    for q in log:
        if q[0] == "door" and not q[4]:                                     # closed: hides what is behind
            a, b = ((128, 0), (128, 256)) if q[3] == 0 else ((0, 128), (256, 128))
            f.append((q[1] + a[0] - x, q[2] + a[1] - y, q[1] + b[0] - x, q[2] + b[1] - y, "door"))
    out = []
    for i in range(320):
        k = (i - 159.7) / 160
        dx, dy = c - s * k, s + c * k
        best = (1e9, None)
        for x1, y1, x2, y2, tex in f:
            a, b = dx * y1 - dy * x1, dx * y2 - dy * x2                     # the ends, on each side of the column
            if a * b < 0:
                u = a / (a - b)
                px, py = x1 + (x2 - x1) * u, y1 + (y2 - y1) * u
                best = min(best, (round(px * dx + py * dy, 1), tex), key=lambda q: q[0]) if px * dx + py * dy > 0 else best
        out.append(best)
    return out


def dump(name, level, out):
    """RAM of the build at the start of a view of the level -> OUT/<out>.bin"""
    s = symbols(os.path.join(OUT, name + ".map"))
    p, c, rd = start(os.path.join(OUT, name + ".j64"), s, level)
    c("until 68k %X 200" % s["zt_00B9A6"])
    data = rd(0, 0x200000)
    open(os.path.join(OUT, out + ".bin"), "wb").write(data)
    p.kill()


def compare(level, views):
    """-> views, views that differ, columns that differ"""
    b = [Build("ref"), Build("new")]
    zram = open(os.path.join(OUT, "level_%d.bin" % level), "rb").read()[0x1F0000:]
    rnd = random.Random(level)
    m = struct.unpack(">I", zram[0x8000 - 0x6FDC:0x8000 - 0x6FD8])[0] - 0x1F0000
    kind = lambda i: zram[0x8000 - 0x43A + zram[m + i]]
    inside = [i for i in range(32, 992) if 0 < i % 32 < 31]
    empty = [i for i in inside if kind(i) == 0]
    other = [i for i in inside if 2 <= kind(i) < 0x79 and b[0].ram[0xE23E + kind(i)] != 1] or empty
    # (where the player can stand, $E238: diagonal walls, doors, objects, enemies that sleep)
    bad = faces = objs = cols = 0
    for i in range(views):
        c = rnd.choice(other if i % 4 == 1 else empty)
        x, y, ang = (c % 32) * 256 + rnd.randrange(48, 208), (c // 32) * 256 + rnd.randrange(48, 208), rnd.randrange(512)
        if i % 8 == 0:
            ang &= 0x180                                                    # the four axes have their own code
        (log, ram), (log2, ram2) = (k.view(zram, x, y, ang) for k in b)
        faces += sum(r[0] == "face" for r in log)
        objs += sum(r[0] in ("sprite", "door") for r in log)
        why = [r[0] for r in log + log2 if r[0][:3] in ("ERR", "NOT")]
        d = set(r for r in log if r[0] in ("sprite", "door")) ^ set(r for r in log2 if r[0] in ("sprite", "door"))
        if d:
            why.append("objects %s" % sorted(d)[:2])
        cs = b[0].ram[0x8124 + ang * 4:0x8128 + ang * 4]
        d = sum(p != q for p, q in zip(seen(log, x, y, cs), seen(log2, x, y, cs))) if log != log2 else 0
        cols += d
        if d > 5:                                                           # (2 columns of the game = 5)
            why.append("%d columns of walls" % d)
        d = [q for q in range(len(ram)) if ram[q] != ram2[q]] if ram != ram2 else []
        if d:
            why.append("RAM " + " ".join("%04X" % q for q in d[:8]))
        if why:
            bad += 1
            print("  level %d x %04X y %04X angle %03X: %s" % (level, x, y, ang, "; ".join(why)))
    print("level %d: %d views, %d walls, %d objects, %d different, %d columns" % (level, views, faces, objs, bad, cols))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--views", type=int, default=150)
    ap.add_argument("--levels", default="0,2,3,7,11,14,16,18,21,24,26,30,31,33,38,42")
    ap.add_argument("--one", type=int, help="(one level, everything ready)")
    a = ap.parse_args()
    if a.one is not None:
        return compare(a.one, a.views)
    os.makedirs(OUT, exist_ok=True)
    test_build(dict(os.environ, ZT_ORIGRAYS="1"), os.path.join(OUT, "ref.j64"))     # (then the normal build again)
    shutil.copy(os.path.join(PROJ, "build", "zt.j64"), os.path.join(OUT, "new.j64"))
    shutil.copy(os.path.join(PROJ, "build", "main.map"), os.path.join(OUT, "new.map"))
    lv = [int(x) for x in a.levels.split(",")]
    one = lambda x: subprocess.run([sys.executable, __file__, "--one", str(x), "--views", str(a.views)],
                                   stdout=subprocess.PIPE, text=True, check=True).stdout
    with ThreadPoolExecutor(4) as pool:                                     # (one per core)
        list(pool.map(lambda j: dump(*j), [("ref", 0, "ref_0"), ("new", 0, "new_0")] + [
            ("new", x, "level_%d" % x) for x in lv if not os.path.exists(os.path.join(OUT, "level_%d.bin" % x))]))
        out = "".join(pool.map(one, lv))
    print(out, end="")
    r = [[int(x) for x in q] for q in re.findall(r"level \d+: (\d+) views.* (\d+) different, (\d+) columns", out)]
    views, bad, cols = (sum(q) for q in zip(*r))
    ok = bad * 100 <= views and cols * 10000 <= views * 320 and "ERROR" not in out and "NOT FINISHED" not in out
    print("%d views: %d different, %d columns of walls of %d: %s" % (views, bad, cols, views * 320, "OK" if ok else "DIFFER"))
    sys.exit(not ok)


if __name__ == "__main__":
    main()
