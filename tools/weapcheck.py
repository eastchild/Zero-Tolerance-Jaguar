"""Check of the weapon over the 3D view (hud.s), in jagrun: the eight weapons, taken in turn with C, then
walking. Each one must have its own picture and cover the last row of the view, and nothing below it.

usage: python tools/weapcheck.py [--rom build/zt.j64] [--map build/main.map]     (about a minute)
Pictures: work/weapcheck/. Virtual Jaguar and BigPEmu can lose the last row of a scaled object where jagrun
does not (hud.s OP_CUT): look at the bottom of the view there too after a change of the object.
"""
import argparse
import os
import sys
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"))
    a = ap.parse_args()
    a.rom, a.map = os.path.abspath(a.rom), os.path.abspath(a.map)
    os.makedirs(OUT, exist_ok=True)
    os.chdir(OUT)                                       # (shot: no spaces in its path)
    rounds = [(4, 7, 8), (10, 11), (12, 13, 14)]             # (2, the vest, shows nothing)
    with ThreadPoolExecutor(3) as ex:
        res = list(ex.map(lambda r: play(a.rom, a.map, r), rounds))
    bad, pics = [b for r, _ in res for b in r], {k: v for _, q in res for k, v in q.items()}
    if len(pics) != 8:
        bad.append("only the weapons %s were shown" % sorted(pics))
    if len(set(pics.values())) != len(pics):
        bad.append("same picture for two weapons")
    print("\n".join(bad))
    print("weapons: %s" % ("FAIL" if bad else "OK"))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
