"""Check of the weapon over the 3D view (hud.s), in jagrun: the eight weapons, taken in turn with C, then
walking. Each one must have its own picture and cover the last row of the view, and nothing below it.
Then the map (key 1): the same pixels as on the Mega Drive's dashboard, walking and turning; hidden by a second press.
And the portrait, its dithering mixed as on the 2D screens (check2d.py). And in zone 2, turned to the tower in the
sky (sprites behind the 3D view on the Mega Drive): it must not come over the weapon.
While firing, the weapon and the inventory as drawn (or kept from before) are compared with the sprites drawn again here.

usage: python tools/weapcheck.py [--rom build/zt.j64] [--map build/main.map]     (two minutes)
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

sys.path.insert(0, os.path.join(PROJ, "tools", "assets"))
from textures import scale2x                                                # noqa: E402

OUT = os.path.join(PROJ, "work", "weapcheck")
SLOTS, SHOWN, LEVEL = A6 - 0x6FCA, A6 - 0x6FB0, 0


def weapon(rd, s, slot):
    """The weapon's picture in this buffer (hud.s hw_buf), as shown: its box, its rows"""
    y0, y1, g0, g1 = struct.unpack(">4h", rd(s["hs2x_bb"] + 8 * slot, 8))
    at = int.from_bytes(rd(s["hw_buf"] + 4 * slot, 4), "big") + 8 * g0
    y0 &= -2
    return (8 * g0, 2 * y0), [rd(at + 256 * y, 8 * (g1 - g0 + 1)) for y in range(2 * y0, 2 * y1 + 2)]


def sprites(vram, regs, x0, y0, w, h, corner):
    """The sprites of high priority over this rectangle, drawn as in hud.s: pixels = palette line * 16 + colour.
    corner: the picture starts at the top left corner of the sprites, 64 rows"""
    sat, l, hits = (regs[5] & 0x7E) << 9, 0, []
    for _ in range(80):
        y, size, l, at, x = struct.unpack(">HBBHH", vram[sat + 8 * l:sat + 8 * l + 8])
        x, y, cw, ch, l = (x & 511) - 128, (y & 1023) - 128, (size >> 2 & 3) + 1, (size & 3) + 1, l & 127
        if at & 0x8000 and x0 - 8 * cw < x < x0 + w and y0 - 8 * ch < y < y0 + h:
            hits.append((x, y, cw, ch, at))
        if not l:
            break
    if corner and hits:
        w, x0, y0 = x0 + w, max(x0, min(q[0] for q in hits)), max(y0, min(q[1] for q in hits))
        w -= x0
    out = [[0] * w for _ in range(h)]
    for x, y, cw, ch, at in hits[::-1]:
        for j in range(8 * ch):
            for i in range(8 * cw):
                a, b = (8 * cw - 1 - i if at & 0x800 else i), (8 * ch - 1 - j if at & 0x1000 else j)
                n = vram[((at + a // 8 * ch + b // 8 & 0x7FF) * 32) + b % 8 * 4 + a % 8 // 2] >> (0 if a & 1 else 4) & 15
                if n and 0 <= x + i - x0 < w and 0 <= y + j - y0 < h:
                    out[y + j - y0][x + i - x0] = (at >> 9 & 0x30) + n
    return out


def fire(rom, mapfile, items):
    """These items in turn, firing: what hud_build draws or finds again, against sprites() -> the problems."""
    s, bad, seen, shots = symbols(mapfile), [], set(), 0
    p, c, rd = start(rom, s, LEVEL)
    inv, state = s["hud_panels"] + s["HP_SIZE"], s["hud_st"]
    try:
        for it in items:
            c("write %X %04X1400" % (SLOTS + 4, it))
            for k in range(70):                                                # (the first ones: C, the inventory turns)
                c("pad " + ("c" if k < 2 else "b" if k % 8 < 4 else "none"))
                c("run 2")
                c("until 68k %X 60" % s["hud_build"])
                pend = [rd(state + i * s["HS_SIZE"] + s["HS_PEND"], 1)[0] for i in range(s["HUD_NP"])]
                if min(pend) < 128:                                            # nothing done this time
                    continue
                vram, ret = rd(s["VRAM"], 65536), int(c("regs 68k")["regs"]["a7"], 16)
                c("until 68k %X 60" % int.from_bytes(rd(ret, 4), "big"))
                if rd(s["VRAM"], 65536) != vram:                               # the game's VBlank wrote meanwhile
                    continue
                regs = rd(s["vdp_regs"], 24)
                cur, pend = struct.unpack(">2h", rd(state, 4))
                slot = cur if pend < 0 else pend
                (x, y), got = weapon(rd, s, slot)
                raw = [[0] + q + [0] for q in sprites(vram, regs, 96, 56, 128, 64, True)]
                big = [bytes(q[2:-2]) for q in scale2x(raw, len(raw[0]), 64)]
                if any(any(q) for q in big):
                    want = [q[x:x + len(got[0])] for q in big[y:y + len(got)]]
                    if got != want or sum(map(sum, want)) != sum(map(sum, big)):
                        bad.append("item %d, %d: the weapon is not its sprites" % (it, k))
                    seen.add(b"".join(got))
                cur, pend = struct.unpack(">2h", rd(state + s["HS_SIZE"], 4))
                got = rd((s["HUD_SET1"] if (cur if pend < 0 else pend) else s["HUD_SET0"]) + 8192, 9600)
                want = sprites(vram, regs, 40, 0, 240, 40, False)
                for i in range(36):                                            # the frame, under the sprites
                    for a, b in ((1, 102 + i), (36, 102 + i), (1 + i, 102), (1 + i, 137)):
                        want[a][b] = want[a][b] or 0x36
                if got != b"".join(map(bytes, want)):
                    bad.append("item %d, %d: the inventory is not its sprites" % (it, k))
                shots += 1
    finally:
        p.kill()
    if shots < 30 * len(items) or len(seen) < 3:
        bad.append("firing: %d pictures compared, %d different" % (shots, len(seen)))
    return bad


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
            pics[w] = b"".join(weapon(rd, s, rd(s["hud_st"], 2)[1])[1])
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
        cells = lambda: b"".join(rd(s["VRAM"] + 0xC89A + 128 * r, 20) for r in range(10))
        old = cells()                                                          # hidden: not drawn...
        for k in ("up", "left", "up", "right", "up"):
            c("pad " + k)
            c("run 40")
        hid = cells()
        for k in ("none", "1", "none"):
            c("pad " + k)
            c("run 20")
        now = cells()                                                          # ...shown: as the game draws it again
        c("write %X 0001" % (A6 - 0x7148))
        c("run 30")
        if hid != old or now == old or cells() != now:
            bad.append("map, level %d: %s" % (level, "drawn while hidden" if hid != old else "old when shown again"))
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
            pics.append(weapon(rd, s, rd(s["hud_st"], 2)[1])[1])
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
        maps += [ex.submit(fire, a.rom, a.map, it) for it in ((4, 7, 8), (10, 11, 14))]
        res = list(ex.map(lambda r: play(a.rom, a.map, r), rounds))
    bad, pics = [b for r, _ in res for b in r], {k: v for _, q in res for k, v in q.items()}
    bad += [b for m in maps for b in m.result()]
    if len(pics) != 8:
        bad.append("only the weapons %s were shown" % sorted(pics))
    if len(set(pics.values())) != len(pics):
        bad.append("same picture for two weapons")
    print("\n".join(bad))
    print("weapons, fire, map, tower: %s" % ("FAIL" if bad else "OK"))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
