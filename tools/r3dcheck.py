"""Check of the 3D renderer (gpu3d.s): draws its frames again in Python and compares them.

usage: python tools/r3dcheck.py [--rom build/zt.j64] [--map build/main.map] [--frames 12] [--levels 0,3,7,12]
Default: the 44 levels, four at a time (about ten minutes).

The game is played in jagrun (Super Fast mode) on several levels at once. Each time the GPU reaches the
end of a frame, its parameter block, face lists, textures and sprites are read, the frame is drawn
again in floating point and compared: a pixel is wrong if its colour is nowhere in the reference within
1 pixel (a wider margin hides stairs along the walls). A frame passes with less than 1.5 % of them.
Pictures of the worst frame per level (GPU | reference | wrong pixels): work/r3dcheck/.
At the same time, on level 0: a door is opened and closed (it must slide, one copy of each half, without a
jump), a lift is taken (walls still for the player, floors hidden when the level changes), a zone is ended
(short black).
"""
import argparse
import json
import os
import random
import re
import struct
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from jagrun import symbols                                                  # noqa: E402
from sndeq import JAGRUN                                                    # noqa: E402

OUT = os.path.join(PROJ, "work", "r3dcheck")
W, H, NEAR, G_ARG, MD_LEVEL, A6 = 320, 224, 24, 0xF03FFC, 0x1F28FD, 0x1F8000


def sdiv(a, b):
    q = abs(a) // abs(b)
    return q if (a < 0) == (b < 0) else -q


def render(rd):
    """rd(address, length) -> bytes. The frame of the block at G_ARG: the GPU's, ours, faces, columns with an opening, sprites"""
    long = lambda ad, n=1: np.frombuffer(rd(ad, 4 * n), ">u4").astype(np.int64)
    word = lambda ad, n: np.frombuffer(rd(ad, 2 * n), ">i2").astype(np.int64)
    q = [int(x) for x in long(int(long(G_ARG)[0]), 27)]
    cx, cy, cc, cs, eye = (x - (x >> 31 << 32) for x in q[3:8])
    pal = long(q[12], 32) & 0xFFFF
    ref = np.zeros((H, W), np.int64)
    y, ad = 0, q[15]
    while True:                                                             # background
        col, rows = (int(x) for x in long(ad, 2))
        if not rows:
            break
        ref[y:y + rows] = col & 0xFFFF
        y, ad = y + rows, ad + 8
    cols = [[(0, 0, None)] * W, [(0, 0, None)] * W]                         # solid, opening: iz, uz, face
    nfaces = nsee = 0
    for ad, n in ((q[1], q[2]), (q[13], q[14]), (q[25], q[26])):            # two views, doors
        recs = word(ad, 16 * n).reshape(n, 16) if n else []
        for r in recs:
            r = [int(x) for x in r]
            p = []
            for x, yy, u in ((r[0], r[1], (r[5] & 4) << 8), (r[2], r[3], 2048 - ((r[5] & 2) << 9))):
                dx, dy = x - cx, yy - cy
                p.append([(dx * cc + dy * cs) >> 8, (dy * cc - dx * cs) >> 8, u])
            for plane in (lambda c: c[0] - NEAR, lambda c: c[0] + c[1], lambda c: c[0] - c[1]):
                a, b = plane(p[0]), plane(p[1])
                if a < 0 and b < 0:
                    break
                for i, (s, t) in enumerate(((a, b), (b, a))):
                    if s < 0:
                        p[i] = [v + sdiv((w - v) * s, s - t) for v, w in zip(p[i], p[1 - i])]
            else:
                nfaces += 1
                e = sorted((sdiv(c[1] * 160 << 8, c[0]) + 160 * 256, 0x400000 // c[0], c[2] * (0x400000 // c[0])) for c in p)
                xa, xb = max(0, (e[0][0] + 128) >> 8), min(W, (e[1][0] + 128) >> 8)
                w = max(1, e[1][0] - e[0][0])
                layer = cols[r[5] & 1]
                for x in range(xa, xb):
                    t = (x * 256 + 128 - e[0][0]) / w if w >= 256 else (x - xa) * 256 / w
                    iz = int(e[0][1] + (e[1][1] - e[0][1]) * t)
                    if iz > layer[x][0]:
                        layer[x] = (iz, e[0][2] + (e[1][2] - e[0][2]) * t, r)
    tex = {}

    def strip(slot):
        if slot not in tex:
            tex[slot] = np.frombuffer(rd(q[8] + slot * 4096, 4096), "u1").reshape(64, 64) & 15
        return tex[slot]

    for x in range(W):
        y0, y1 = 0, H                                                       # rows the wall can use
        for layer in (1, 0):
            iz, uz, r = cols[layer][x]
            if not iz or (layer and iz <= cols[0][x][0]):
                continue
            nsee += layer
            h = max(1, iz * 5 / 1024)
            u = min(255, max(0, int(uz / iz) >> 3))
            slope = r[6] + (r[7] - r[6]) * u / 256                          # stairs; lift: not from the eye
            top = H / 2 - h / 2 + h * ((0 if r[5] & 16 else eye / 16) + slope) / 64
            a, b = (min(y1, max(y0, round(v))) for v in (top, max(top + 1, top + h)))
            if r[5] & 8:                                                    # colour 1 above and below it
                ref[y0:a, x] = ref[b:y1, x] = pal[1]
            if layer:
                y0, y1 = a, b
                continue
            up, lo = r[8 + (u >> 6) * 2], r[9 + (u >> 6) * 2]
            column = np.concatenate((strip(up)[u & 63], strip(lo)[u & 63]))
            ys = np.arange(a, b)
            v = np.clip((ys + .5 - top) * 128 / h, 0, 127).astype(int)
            v = v & ~3 | 2 if h < 32 else v | (h < 64)                      # far: one texel of 4 or 2 (expand4, 2)
            ref[ys, x] = pal[column[v]]
    for i in range(q[21]):                                                  # sprites
        x, yy, w, h, z, fl = (int(v) for v in word(q[20] + 16 * i, 6))
        ad = int(long(q[20] + 16 * i + 12)[0])                              # odd: not smoothed yet, 32 x 32
        gfx = np.frombuffer(rd(ad & ~1, 2048), "u1")
        gfx = gfx[:512].reshape(16, 32).repeat(2, 1) if ad & 1 else gfx.reshape(32, 64)
        x0, y0, wp, hp = x, yy, w, h
        for sx in range(max(0, x0), min(W, x0 + wp)):
            if cols[0][sx][0] >= z << 4:
                continue
            c = (sx - x0) * 64 // wp
            c = 63 - c if fl & 1 else c
            c >>= ad & 1
            pix = (gfx[c >> 1] >> (0 if c & 1 else 4)) & 15
            ys = np.arange(max(0, y0), min(H, y0 + hp))
            k = pix[(ys - y0) * 64 // hp]
            ref[ys[k != 0], sx] = pal[k[k != 0] + (16 if fl & 2 else 0)]
    return np.frombuffer(rd(q[0], W * H * 2), ">u2").reshape(H, W).astype(np.int64), ref, nfaces, nsee, q[21]


def compare(fb, ref, r=1):
    ok = np.zeros((H, W), bool)
    pad = np.pad(ref, r, constant_values=-1)
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            ok |= pad[r + dy:r + dy + H, r + dx:r + dx + W] == fb
    return ~ok


def picture(fb, ref, bad, path):
    from PIL import Image
    rgb = lambda a: np.stack(((a >> 11) * 8, (a & 63) * 4, ((a >> 6) & 31) * 8), -1).astype("u1")
    Image.fromarray(np.concatenate((rgb(fb), rgb(ref), np.repeat(bad[..., None] * 255, 3, 2).astype("u1")), 1)).save(path)


def start(rom, s, level):
    """jagrun session in the level, first view shown (s: symbols) -> process, command, memory read"""
    p = subprocess.Popen([JAGRUN, rom, "--agent", "--super", "--dirty-start", "7"], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)

    def c(x):
        p.stdin.write(x + "\n")
        p.stdin.flush()
        r = json.loads(p.stdout.readline())
        if not r.get("ok"):
            raise RuntimeError("%s: %s" % (x, r))
        return r

    def rd(ad, n):
        return b"".join(bytes.fromhex(c("mem %X %d" % (ad + i, min(4096, n - i)))["hex"]) for i in range(0, n, 4096))
    p.stdout.readline()
    c("until 68k %X 900" % s["zt_01CDEE"])                                  # skip the logos: straight to the game
    c("set 68k a7=%X" % (int(c("regs 68k")["regs"]["a7"], 16) + 4))
    c("set 68k pc=%X" % s["zt_000D98"])
    for i in range(80):
        if any(rd(s["r3d_views"], 2)):                                           # (one more Start opens the map)
            break
        if level:
            c("write %X %02X" % (MD_LEVEL, level))
        for k in ("b" if i % 3 == 0 else "pause", "none"):
            c("pad " + k)
            c("run %d" % (20 if k == "none" else 8))
    c("run 130")                                                            # the fade in
    return p, c, rd


def stairs(rd):
    """cells of the level's stairs where the player can stand (types $12-$15)"""
    at, kind = int.from_bytes(rd(A6 - 0x6FDC, 4), "big"), rd(A6 - 0x43A, 256)
    return [(i % 32, i // 32) for i, k in enumerate(rd(at, 1024)) if 0x12 <= kind[k] <= 0x15]


def frame_end(mapfile):
    """address of g3_fend (gpu3d.s)"""
    lst = open(os.path.join(os.path.dirname(mapfile), "gpu3d.lst")).read()
    lines = lst[lst.index("\n", re.search(r"^\s*\d+\s+g3_fend:", lst, re.M).start()):]
    return 0xF03000 + int(next(m.group(1) for m in re.finditer(r"^\s*\d+\s+([0-9A-F]{8})\s+[0-9A-Fx]{4}", lines, re.M)), 16)


def door(rom, mapfile):
    """The door of cell (6, 7) of level 0, entered from the left, then left again: its gap (256 = open) frame by frame"""
    s, fend = symbols(mapfile), frame_end(mapfile)
    p, c, rd = start(rom, s, 0)
    long = lambda ad, n=1: struct.unpack(">%dI" % n, rd(ad, 4 * n))
    east = next(a for a in range(512) if rd(0x8124 + a * 4, 4) == b"\1\0\0\0")
    for off, v in ((0x7214, 5 * 256 + 100), (0x7212, 7 * 256 + 128), (0x71FC, east), (0x7200, 256), (0x71FE, 0)):
        c("write %X %04X" % (A6 - off, v))
    gaps, bad = [], []
    c("run 40")                                                             # (the view follows in a few frames)
    for i in range(110):
        c("pad " + ("down" if 256 in gaps else "none" if any(gaps) else "up"))  # (backwards: the door is still in view)
        c("run 1")                                                          # (another frame than the last one)
        c("until gpu %X 60" % fend)
        q = long(long(G_ARG)[0], 27)
        halves = {}
        for r in (struct.unpack(">16h", rd(q[25] + 32 * j, 32)) for j in range(q[26])):
            if r[0] == r[2] == 6 * 256 + 128 and 6 * 256 < (r[1] + r[3]) / 2 < 9 * 256:
                if r[5] in halves:
                    bad.append("frame %d: a half twice" % i)
                halves[r[5]] = sorted((r[1], r[3]))
        if not halves:
            gaps.append(256)                                                # open: nothing to draw
        elif sorted(halves) != [2, 4]:
            bad.append("frame %d: halves %s" % (i, halves))
        else:
            a, b = sorted(halves.values())
            gaps.append(b[0] - a[1])
        if gaps[-1] == 0 and 256 in gaps:
            break
    p.kill()
    top = gaps.index(256) if 256 in gaps else len(gaps)
    steps = [b - a for a, b in zip(gaps, gaps[1:])]
    if min(steps[:top], default=0) < 0 or max(steps[top:], default=0) > 0 or gaps[0] or gaps[-1] or top == len(gaps):
        bad.append("not opened then closed: %s" % gaps)
    if max(map(abs, steps)) >= 64:                                          # (64: the game's step, both halves)
        bad.append("jumps: %s" % gaps)
    print("door: %d positions between closed and open%s" % (len(set(gaps)) - 2, "".join("; " + b for b in bad)))
    return bad


def lift(rom, mapfile):
    """The lift of level 0: its walls stay still for the player; looking back, frames as the reference, the floors
    hidden (one colour) when the level changes"""
    s, fend = symbols(mapfile), frame_end(mapfile)
    p, c, rd = start(rom, s, 0)
    word = lambda off: struct.unpack(">h", rd(A6 - off, 2))[0]

    def put(y, sin, cos):
        a = next(a for a in range(512) if rd(0x8124 + a * 4, 4) == struct.pack(">2h", sin, cos))
        for off, v in ((0x7214, 0xF80), (0x7212, y), (0x71FC, a), (0x7200, sin), (0x71FE, cos)):
            c("write %X %04X" % (A6 - off, v & 0xFFFF))
        c("run 40")                                                         # (the view follows in a few frames)

    put(0x580, 0, -256)
    c("pad up")
    for _ in range(60):
        if abs(word(0x6E90)) == 1:
            break
        c("run 3")
    c("run 6")
    c("pad none")
    put(0x480, 0, -256)
    bad, first, moved, worst, hidden, level = [], None, 0, 0, False, word(0x6FD8)
    for i in range(48):
        c("run 5")
        c("until gpu %X 60" % fend)
        if abs(word(0x6E90)) != 1:
            break
        fb, ref = render(rd)[:2]
        if i < 6:
            first = fb if first is None else first
            moved = max(moved, compare(fb, first).mean() * 100)             # (they trembled 4 rows: over 20 %)
        elif i == 6:
            put(0x4C0, 0, 256)
        else:
            worst = max(worst, compare(fb, ref).mean() * 100)
            hidden |= len(set(fb[20:180, 160].tolist())) == 1
    if i < 12 or word(0x6FD8) == level:
        bad.append("no ride")
    if moved >= 1:
        bad.append("the walls move: %.2f %%" % moved)
    if worst >= 1 or not hidden:
        bad.append("looking back: worst %.2f %%, floors %shidden" % (worst, "" if hidden else "not "))
    p.kill()
    print("lift: %d frames, worst %.2f %% of the pixels%s" % (i, worst, "".join("; " + b for b in bad)))
    return bad


def zone_end(rom, mapfile):
    """End of a zone: VBlanks of black between the fade out and the next screen (0.7 s; 3.7 s with VRAM cleared
    through the HAL)"""
    from PIL import Image
    p, c, rd = start(rom, symbols(mapfile), 0)
    f = os.path.join(OUT, "zone_end.png")
    c("write %X 0001" % (A6 - 0x58DE))
    c("run 60")
    n = 0
    while n < 300:
        c("shot " + f)
        if Image.open(f).convert("L").crop((0, 60, 320, 200)).getextrema()[1] > 24:                    # (rows above: figures of a DIAG build)
            break
        c("run 5")
        n += 5
    p.kill()
    bad = not 0 < n < 80
    print("end of zone: black for %d VBlanks%s" % (n, " (WRONG)" if bad else ""))
    return bad


def play(rom, mapfile, level, frames):
    s, fend = symbols(mapfile), frame_end(mapfile)
    p, c, rd = start(rom, s, level)
    num = lambda name, n: int.from_bytes(rd(s[name], n), "big")
    rnd, worst = random.Random(level), (-1,)
    done = nbad = nfaces = nspr = nsee = 0
    cells = stairs(rd)
    for i in range(frames):
        if cells and i >= frames * 3 // 4:                                  # the last views: in the stairs (sloped walls)
            x, y, a = *rnd.choice(cells), rnd.randrange(512)
            for off, v in ((0x7214, x * 256 + 128), (0x7212, y * 256 + 128), (0x71FC, a)):
                c("write %X %04X" % (A6 - off, v))
            for off in (0x7200, 0x71FE):
                c("write %X %s" % (A6 - off, rd(0x8124 + a * 4 + 0x7200 - off, 2).hex()))
        c("pad " + rnd.choice(("up", "up", "right", "left", "up+right", "up+b", "down", "a+up", "a+down")))
        c("run %d" % rnd.randrange(25, 70))
        c("until gpu %X 60" % fend)
        if not num("gpu_prog", 2):                                          # the 2D program is loaded: a menu, the map
            continue
        fb, ref, nf, see, ns = render(rd)
        bad = compare(fb, ref)
        done += 1
        share = bad.mean() * 100
        nbad += share >= 1.5                                                # (noisy textures reach 1 %; two rows off: over 6 %)
        nfaces += nf
        nspr += ns
        nsee += see
        if share > worst[0]:
            worst = (share, i, fb, ref, bad)
    fatal = num("fatal_code", 4)
    p.kill()
    picture(*worst[2:], os.path.join(OUT, "level%d.png" % level))
    print("level %d: %d frames, %d wrong, worst %.2f %% of the pixels (frame %d), %d sprites, %d columns with an opening%s" % (
        level, done, nbad, worst[0], worst[1], nspr, nsee, ", FATAL %08X" % fatal if fatal else ""))
    return nfaces and not nbad and not fatal     # (no face: nothing was compared)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"), help="gpu3d.lst is read next to it")
    ap.add_argument("--frames", type=int, default=12)
    ap.add_argument("--levels", default=",".join(map(str, range(44))))
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    lv = [int(x) for x in a.levels.split(",")]
    if len(lv) == 1:
        sys.exit(not play(os.path.abspath(a.rom), os.path.abspath(a.map), lv[0], a.frames))
    one = lambda x: subprocess.run([sys.executable, __file__, "--rom", a.rom, "--map", a.map, "--frames", str(a.frames),
                                    "--levels", str(x)]).returncode
    with ThreadPoolExecutor(4) as pool:                                     # (an emulator per level: one per core)
        d = [pool.submit(f, os.path.abspath(a.rom), os.path.abspath(a.map)) for f in (door, lift, zone_end)]
        bad = sum(r != 0 for r in pool.map(one, lv))
    print("3D frames against the reference:", "OK" if not bad else "%d level(s) DIFFER" % bad)
    sys.exit(bool(bad or any([x.result() for x in d])))


if __name__ == "__main__":
    main()
