"""2D screens against a Python Mega Drive VDP (jagrun; MAME does not show the blitter's SRCENX fault).

usage: python tools/check2d.py [--rom build/zt.j64] [--map build/main.map] [--out build/check2d]

Three runs at once: boot (logos, copyright), title (the scrolling title, shown as an object list),
start (options, ID card, briefing). A picture is compared only when the VDP state it comes from is
known: a still screen (same VDP memory 6 fields apart), or the object list two VBlanks later.
Every compared picture must be exact. out/<case>_NN.png = shown | expected | difference, if any.
"""
import argparse
import json
import os
import subprocess
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emucheck import JAGRUN
from jagrun import symbols

VRAM = 0xE0000
# case: fields before the first picture, between two, pictures, pad by picture, compared at least
CASES = {"boot": (510, 19, 68, {}, 8), "title": (420, 45, 22, {}, 10),
         "start": (0, 20, 60, {i: "pause" for i in range(20, 60, 6)}, 8)}


def mixed(t):
    """tile t (8 x 8): the other colour where a checkerboard of two colours is mixed (gpu2dl6.s), else 0"""
    c = np.zeros((10, 10), bool)                    # 2 x 2 blocks a b / b a, with a border
    c[1:8, 1:8] = (t[:-1, :-1] == t[1:, 1:]) & (t[:-1, 1:] == t[1:, :-1]) & (t[:-1, :-1] != t[:-1, 1:])
    s = c[1:9, 1:9] & (c[:8, 1:9] | c[2:, 1:9] | c[1:9, :8] | c[1:9, 2:])       # another one beside it
    left = s | np.pad(s, ((1, 0), (0, 0)))[:8]
    right = np.pad(left, ((0, 0), (1, 0)))[:, :8]
    o = np.where(left, np.roll(t, -1, 1), np.where(right, np.roll(t, 1, 1), 0))
    return np.where(t > 0, o, 0)


def ref(vram, regs, vsram):
    """-> colour numbers (0-63), h x w; + 64 * the colour each is mixed with, in the planes"""
    v = np.frombuffer(vram, "u1").astype(int)
    word = lambda a: (v[a & 0xFFFF] << 8) | v[(a + 1) & 0xFFFF]
    w, h = 320 if regs[12] & 0x81 else 256, 224
    cells = (32, 64, 64, 128)
    pw, ph = cells[regs[16] & 3], cells[(regs[16] >> 4) & 3]
    hs, hsm = (regs[13] & 0x3F) << 10, regs[11] & 3
    vs = np.frombuffer(vsram, ">u2").astype(int)
    y, x = np.mgrid[0:h, 0:w]
    layers = []                                     # (pixel 0-15, colour, priority), back to front
    for base, k in (((regs[4] & 7) << 13, 1), ((regs[2] & 0x38) << 10, 0)):
        row = 0 if hsm == 0 else (y & ~7) * 4 if hsm == 2 else y * 4
        px = (x - word(hs + row + k * 2)) & (pw * 8 - 1)
        py = (y + (vs[(x // 16) * 2 + k] if regs[11] & 4 else vs[k])) & (ph * 8 - 1)
        e = word(base + ((py >> 3) * pw + (px >> 3)) * 2)
        fx, fy = np.where(e & 0x800, 7 - (px & 7), px & 7), np.where(e & 0x1000, 7 - (py & 7), py & 7)
        b = v[((e & 0x7FF) * 32 + fy * 4 + fx // 2) & 0xFFFF]
        n = np.where(fx & 1, b & 15, b >> 4)
        o = np.zeros((0x1000, 8, 8), int)
        for k in np.unique(e & 0xFFF):              # (mixed as drawn: after the horizontal flip)
            b = v[(k & 0x7FF) * 32:][:32]
            flip = np.s_[:, ::-1 if k & 0x800 else 1]
            o[k] = mixed(np.stack((b >> 4, b & 15), 1).reshape(8, 8)[flip])[flip]
        pal, o = ((e >> 13) & 3) * 16, o[e & 0xFFF, fy, fx]
        layers.append((n, pal + n + np.where(o > 0, (pal + o) * 64, 0), e >> 15))
    spr = [np.zeros((h, w), int) for _ in range(3)]
    sat = (regs[5] & (0x7E if w == 320 else 0x7F)) << 9
    links, l = [], 0
    for _ in range(80):
        links.append(sat + l * 8)
        l = int(v[sat + l * 8 + 3]) & 0x7F
        if not l:
            break
    for e in links[::-1]:
        y0, size, at, x0 = (word(e) & 0x3FF) - 128, int(v[e + 2]), int(word(e + 4)), (word(e + 6) & 0x1FF) - 128
        wc, hc = (size >> 2 & 3) + 1, (size & 3) + 1
        s = np.s_[max(0, y0):max(0, min(h, y0 + hc * 8)), max(0, x0):max(0, min(w, x0 + wc * 8))]
        sx, sy = x[s] - x0, y[s] - y0
        if not sx.size:
            continue
        sx = wc * 8 - 1 - sx if at & 0x800 else sx
        sy = hc * 8 - 1 - sy if at & 0x1000 else sy
        t = (at + (sx // 8) * hc + sy // 8) & 0x7FF
        b = v[t * 32 + (sy & 7) * 4 + (sx & 7) // 2]
        n = np.where(sx & 1, b & 15, b >> 4)
        for a, val in zip(spr, (n, (at >> 13 & 3) * 16 + n, at >> 15)):
            a[s] = np.where(n > 0, val, a[s])
    layers.append(spr)
    out = np.full((h, w), regs[7] & 63)
    for pri in (0, 1):
        for n, c, p in layers:
            out = np.where((p == pri) & (n > 0), c, out)
    return out


def play(case, rom, mapfile, out):
    s = symbols(mapfile)
    start, step, count, pads, least = CASES[case]
    p = subprocess.Popen([JAGRUN, rom, "--agent", "--dirty-start", "7"], cwd=out, text=True,
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    def c(x):
        p.stdin.write(x + "\n")
        p.stdin.flush()
        r = json.loads(p.stdout.readline())
        if not r.get("ok"):
            raise RuntimeError((x, r))
        return r

    def rd(a, n):
        return b"".join(bytes.fromhex(c("mem %X %d" % (a + i, min(4096, n - i)))["hex"]) for i in range(0, n, 4096))

    def num(name, n):
        return int.from_bytes(rd(s[name], n), "big")

    def state():
        return rd(VRAM, 65536), rd(s["vdp_regs"], 24), rd(s["vsram"], 80), rd(s["clut_cur"], 128)

    def frame_start():
        c("step 68k 1")
        c("until 68k %X 4" % s["frame_start"])

    def shown(st):                                  # -> wrong pixels, picture shown, picture expected
        nonlocal at
        clut = np.frombuffer(st[3], ">u2").astype(int)
        want = ref(*st[:3])
        a, b = clut[want & 63], clut[np.where(want > 63, want >> 6, want)]
        mean = (a & b) + (((a ^ b) & 0xF7BE) >> 1)
        want = np.stack(((mean >> 11) * 255 // 31, (mean & 63) * 255 // 63, (mean >> 6 & 31) * 255 // 31), -1)
        c("shot %s.png border" % case)
        with Image.open(os.path.join(out, case + ".png")) as im:
            im = np.asarray(im.convert("RGB")).astype(int)
        cut = lambda o: im[o[0]:o[0] + 224, o[1]:o[1] + 320]
        wrong = lambda o: abs(cut(o) - want).max(-1) > 9 if cut(o).shape == want.shape else np.ones((224, 320), bool)
        if at is None and len(np.unique(want.reshape(-1, 3), axis=0)) > 3:
            at = min(((y, x) for y in range(41) for x in range(37)), key=lambda o: wrong(o).mean())
        return (None, None, None) if at is None else (wrong(at), cut(at), want)

    at, seen, bad = None, 0, 0
    try:
        p.stdout.readline()
        if case != "boot":                          # straight to the title: the game's entry, its stack
            c("until 68k %X 900" % s["zt_01CDEE"])
            c("set 68k a7=%X" % (int(c("regs 68k")["regs"]["a7"], 16) + 4))
            c("set 68k pc=%X" % s["zt_000D98"])
        if start:
            c("run %d" % start)
        for i in range(count):
            c("pad " + pads.get(i, "none"))
            c("run %d" % step)
            if num("fatal_code", 4):
                print("%s %d: FATAL %X" % (case, i, num("fatal_code", 4)))
                bad += 1
                break
            if num("gpu_prog", 2):
                continue                            # 3D
            if num("disp_mode", 2) == 3:
                frame_start()
                if num("gpu_busy", 2):
                    continue
                st, f0 = state(), num("frames_done", 2)
                frame_start()
                frame_start()
                if num("frames_done", 2) - f0 != 2 or num("disp_mode", 2) != 3:
                    continue
            else:
                st = state()
                c("run 6")
                if state() != st or num("disp_mode", 2):
                    continue
            if not st[1][1] & 0x40 or not st[1][12] & 0x81 or not any(st[3]):
                continue                            # display off, 256 columns, black
            e, got, want = shown(st)
            if e is None:
                continue
            seen += 1
            if e.any():
                bad += 1
                print("%s %d: %.2f %% of the pixels differ" % (case, i, e.mean() * 100))
                Image.fromarray(np.concatenate((got, want, np.repeat(e[..., None] * 255, 3, 2)), 1).astype("u1")).save(
                    os.path.join(out, "%s_%02d.png" % (case, i)))
    finally:
        p.kill()
    print("%s: %d pictures compared, %d wrong" % (case, seen, bad))
    return not bad and seen >= least


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--rom", default="build/zt.j64")
    a.add_argument("--map", default="build/main.map")
    a.add_argument("--out", default="build/check2d")
    a.add_argument("--case", choices=CASES, help="this run only")
    a = a.parse_args()
    rom, mapfile, out = map(os.path.abspath, (a.rom, a.map, a.out))
    os.makedirs(out, exist_ok=True)
    if a.case:
        sys.exit(not play(a.case, rom, mapfile, out))
    runs = [subprocess.Popen([sys.executable, __file__, "--rom", rom, "--map", mapfile, "--out", out, "--case", k])
            for k in CASES]
    ok = not any([r.wait() for r in runs])
    print("2D screens: " + ("OK" if ok else "WRONG"))
    sys.exit(not ok)


if __name__ == "__main__":
    main()
