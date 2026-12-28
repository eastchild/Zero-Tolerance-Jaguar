"""Blitter check under MAME (docs/PLAN_2D_CALQUES.md, step 0): 8 bpp phrase-mode copies with
transparency (DCOMPEN: source pixels equal to B_PATD, here 0, are not written) and unaligned source
and destination, driven from jag.lua (load / poke32), results compared with the expected bytes.

usage: python tools/blittest.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
OUT = os.path.join(PROJ, "work", "blittest")
DATA = os.path.join(PROJ, "work", "blittest_in")

SRC, DST = 0x1C0000, 0x1C1000
BASE = 0xF00000
A1_BASE, A1_FLAGS, A1_CLIP, A1_PIXEL, A1_STEP = (BASE + o for o in (0x2200, 0x2204, 0x2208, 0x220C, 0x2210))
A2_BASE, A2_FLAGS, A2_PIXEL, A2_STEP = (BASE + o for o in (0x2224, 0x2228, 0x2230, 0x2234))
B_CMD, B_COUNT, B_PATD = BASE + 0x2238, BASE + 0x223C, BASE + 0x2268
SRCEN, SRCENX, DCOMPEN, LFU_S = 1, 4, 0x08000000, 0x01800000
FLAGS = 0x18 | 0x4200                   # PIXEL8 | WID320, PITCH1, XADDPHR

# (destination offset, source x, destination x, pixels)
CASES = [(0x000, 3, 0, 40), (0x100, 3, 5, 37), (0x200, 6, 2, 61), (0x300, 0, 7, 33)]


def main():
    os.makedirs(DATA, exist_ok=True)
    src = bytes(0 if i % 5 == 0 else 0x40 | (i & 0x3F) for i in range(512))
    open(os.path.join(DATA, "src.bin"), "wb").write(src)
    open(os.path.join(DATA, "dst.bin"), "wb").write(b"\xAA" * 0x400)
    p = lambda a, v: "poke32=%X:%X" % (a, v)  # noqa: E731
    ev = [(1100, "load=%X:%s" % (SRC, os.path.join(DATA, "src.bin").replace("\\", "/"))),
          (1100, "load=%X:%s" % (DST, os.path.join(DATA, "dst.bin").replace("\\", "/")))]
    for k, (off, sx, dx, n) in enumerate(CASES):
        f = 1101 + k
        ev += [(f, p(A1_BASE, DST + off)), (f, p(A1_FLAGS, FLAGS)), (f, p(A1_CLIP, 0)),
               (f, p(A1_PIXEL, dx)), (f, p(A1_STEP, 0)),
               (f, p(A2_BASE, SRC)), (f, p(A2_FLAGS, FLAGS)), (f, p(A2_PIXEL, sx)), (f, p(A2_STEP, 0)),
               (f, p(B_PATD, 0)), (f, p(B_PATD + 4, 0)),
               (f, p(B_COUNT, (1 << 16) | n)),
               (f, p(B_CMD, SRCEN | SRCENX | DCOMPEN | LFU_S))]
    ev.append((1110, "dump=%X:400:%s/dst.bin" % (DST, OUT.replace("\\", "/"))))
    script = ";".join("%d:%s" % e for e in ev)
    os.makedirs(OUT, exist_ok=True)
    subprocess.run([sys.executable, os.path.join(HERE, "jagrun.py"), "--frames", "1112", "--script", script,
                    "--out", OUT + "_run"], check=True, stdout=subprocess.DEVNULL)
    got = open(os.path.join(OUT, "dst.bin"), "rb").read()
    ok = True
    for off, sx, dx, n in CASES:
        exp = bytearray(b"\xAA" * 0x100)
        for j in range(n):
            if src[sx + j]:
                exp[dx + j] = src[sx + j]
        g = got[off:off + 0x100]
        bad = [i for i in range(0x100) if g[i] != exp[i]]
        ok &= not bad
        print("src x %d -> dst x %d, %d pixels: %s" % (sx, dx, n, "OK" if not bad else "differs at %s" % bad[:8]))
        if bad:
            print("  expected", bytes(exp[:dx + n + 8]).hex())
            print("  got     ", g[:dx + n + 8].hex())
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
