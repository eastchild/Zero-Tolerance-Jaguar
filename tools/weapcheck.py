"""Check of the weapon over the 3D view (hud.s), in jagrun: the eight weapons, taken in turn with C, then
walking. Each one must have its own picture and cover the last row of the view, and nothing below it.
Then the map (key 1): the same pixels as on the Mega Drive's dashboard, walking and turning; hidden by a second press.
And the portrait, its dithering mixed as on the 2D screens (check2d.py). And in zone 2, turned to the tower in the
sky (sprites behind the 3D view on the Mega Drive): it must not come over the weapon.

usage: python tools/weapcheck.py [--rom build/zt.j64] [--map build/main.map]     (under two minutes)
Pictures: work/weapcheck/. Virtual Jaguar and BigPEmu can lose the last row of a scaled object where jagrun
does not (hud.s OP_CUT): look at the bottom of the view there too after a change of the object.
"""
import argparse
import os
import struct
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

import check2d
from jagrun import PROJ, symbols
from r3dcheck import A6, start

OUT = os.path.join(PROJ, "work", "weapcheck")
SLOTS, SHOWN, LEVEL = A6 - 0x6FCA, A6 - 0x6FB0, 0


def play(rom, mapfile, items):
    """These items in the slots after the first (item number = weapon number); returns the problems and the pictures' bytes."""
    s, name, bad, pics = symbols(mapfile), "w%d" % items[0], [], {}
    p, c, rd = start(rom, s, LEVEL)
    try:
        c("pad none")
        c("run 120")
        for i, it in enumerate(items, 1):
            c("write %X %04X1400" % (SLOTS + 4 * i, it))
        for _ in items:
            c("pad c")
            c("run 12")
            c("pad none")
            c("run 80")
            w = rd(SHOWN, 1)[0]
            pics[w] = rd(s["HUD_W2X1" if rd(s["hud_st"], 2)[1] else "HUD_W2X0"], 256 * 128)
            c("pad up")
            for k in range(4):
                c("run 17")
                f = "%s_%d_%d.png" % (name, w, k)
                c("shot " + f)
                im = Image.open(f).convert("RGB")
                px, (wd, h) = im.load(), im.size
                mid = range(wd * 3 // 8, wd * 3 // 4 + 8)                      # between the two counters
                bot = max(y for y in range(h) if any(px[x, y] != (0, 0, 0) for x in range(wd // 4, wd // 3)))
                n = [len({px[x, y] for x in mid}) for y in (bot, bot + 1)]
                if n[0] < 2 or n[1] > 1:
                    bad.append("weapon %d, %s: %s" % (w, f, "floor under it" if n[0] < 2 else "drawn below the view"))
            c("pad none")
            c("run 30")
    finally:
        p.kill()
    return bad, pics


def radar(rom, mapfile, level):
    """The map shown over the view against the reference VDP -> the problems."""
    s, bad, lit = symbols(mapfile), [], set()
    p, c, rd = start(rom, s, level)
    panel, state = s["hud_panels"] + 5 * s["HP_SIZE"], s["hud_st"] + 5 * s["HS_SIZE"]
    off = int.from_bytes(rd(panel + s["HP_OFF"], 4), "big")
    try:
        for i, k in enumerate(("1", "up", "left", "up", "right", "up", "left", "up")):
            c("pad " + k)
            c("run 24")
            c("until 68k %X 60" % s["hud_map"])                                # its sources as it is drawn...
            cram, regs = rd(s["cram"], 128), rd(s["vdp_regs"], 32)
            ref = check2d.ref(rd(s["VRAM"], 65536), regs, bytes(80))[136:216, 104:184].ravel() & 63
            c("until 68k %X 60" % s["hud_map"])                                # ...shown before the next one
            got = rd((s["HUD_SET1"] if rd(state, 2)[1] else s["HUD_SET0"]) + off, 3200)
            cram = struct.unpack(">64H", cram)                                 # (colours, not numbers: several are the same)
            n = sum(cram[ref[j]] != cram[48 + (got[j // 2] >> (4 - j % 2 * 4) & 15)] for j in range(6400))
            lit.add(got)
            if n:
                bad.append("map, level %d, %d: %d wrong pixels" % (level, i, n))
            if not i:                                                          # the portrait: panel 4, in the mean colours
                want = check2d.ref(rd(s["VRAM"], 65536), regs, bytes(80))[132:196, 196:244]
                cur = rd(s["hud_st"] + 4 * s["HS_SIZE"], 2)[1]
                got = rd((s["HUD_SET1"] if cur else s["HUD_SET0"]) + off - 3072, 3072)
                n = int.from_bytes(rd(s["UND_LIST"], 4), "big")
                pair = [{int.from_bytes(q[:2], "big") // 2, int.from_bytes(q[2:], "big") // 2}
                        for q in (rd(s["UND_LIST"] + 4 + 4 * j, 4) for j in range(n))]
                want = [{int(w)} if w < 64 else {int(w) & 63, int(w) >> 6} for w in want.ravel()]
                bad += ["portrait: %d wrong pixels" % k for k in
                        [sum(w != (pair[g - 64] if g > 63 else {g}) for w, g in zip(want, got))] if k or not n]
        if len(lit) < 4:
            bad.append("map, level %d: it does not follow the player" % level)
        for k in ("none", "1", "none"):
            c("pad " + k)
            c("run 12")
        if rd(s["map_on"], 1) != b"\0":
            bad.append("map, level %d: a second press does not hide it" % level)
    finally:
        p.kill()
    return bad


def tower(rom, mapfile):
    """The weapon with the tower of zone 2 behind it and without -> the problems."""
    s, pics, low = symbols(mapfile), [], []
    p, c, rd = start(rom, s, 16)
    try:
        for a in (384, 128):                                                   # away from it, to it
            c("write %X %04X" % (A6 - 0x71FC, a))
            for off, v in ((0x7200, 0), (0x71FE, 2)):                          # cos, sin
                c("write %X %s" % (A6 - off, rd(0x8124 + a * 4 + v, 2).hex()))
            c("run 60")
            pics.append(rd(s["HUD_W2X1" if rd(s["hud_st"], 2)[1] else "HUD_W2X0"], 256 * 128))
            sat, l, n = s["VRAM"] + ((rd(s["vdp_regs"] + 5, 1)[0] & 0x7E) << 9), 0, 0
            for _ in range(80):
                y, size, l, at, x = struct.unpack(">HBBHH", rd(sat + 8 * l, 8))
                x, y = (x & 511) - 128, (y & 1023) - 128                       # over the panel: 96-223, 56-119
                n += at < 0x8000 and 64 < x < 224 and 24 < y < 120
                l &= 127
                if not l:
                    break
            low.append(n)
    finally:
        p.kill()
    if low[0] or not low[1]:
        return ["tower: not where it was looked for (%d and %d sprites)" % tuple(low)]
    return [] if pics[0] == pics[1] else ["tower: drawn over the weapon"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"))
    a = ap.parse_args()
    a.rom, a.map = os.path.abspath(a.rom), os.path.abspath(a.map)
    os.makedirs(OUT, exist_ok=True)
    os.chdir(OUT)                                       # (shot: no spaces in its path)
    rounds = [(4, 7, 8), (10, 11), (12, 13, 14)]             # (2, the vest, shows nothing)
    with ThreadPoolExecutor(4) as ex:
        maps = [ex.submit(radar, a.rom, a.map, lv) for lv in (0, 21)] + [ex.submit(tower, a.rom, a.map)]
        res = list(ex.map(lambda r: play(a.rom, a.map, r), rounds))
    bad, pics = [b for r, _ in res for b in r], {k: v for _, q in res for k, v in q.items()}
    bad += [b for m in maps for b in m.result()]
    if len(pics) != 8:
        bad.append("only the weapons %s were shown" % sorted(pics))
    if len(set(pics.values())) != len(pics):
        bad.append("same picture for two weapons")
    print("\n".join(bad))
    print("weapons, map, tower: %s" % ("FAIL" if bad else "OK"))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
