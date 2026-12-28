"""Reference Mega Drive VDP renderer (planes A/B, window, sprites, priorities) from dumps.

usage: python vdpref.py dumpdir out.png        (dump_E0000.bin = VRAM, dump_cram.bin,
                                                 dump_vdp_regs.bin, dump_vsram.bin)
Also: python vdpref.py --fb fb.bin out.png cram.bin   (show an 8 bpp Jaguar frame)
"""
import struct
import sys

from PIL import Image


def md_rgb(c):
    r, g, b = (c >> 1) & 7, (c >> 5) & 7, (c >> 9) & 7
    return (r * 255 // 7, g * 255 // 7, b * 255 // 7)


def render(vram, cram, regs, vsram):
    w = 320 if regs[12] & 0x81 else 256
    h = 224
    pa = (regs[2] & 0x38) << 10
    pb = (regs[4] & 7) << 13
    win = (regs[3] & (0x3C if w == 320 else 0x3E)) << 10
    hs = (regs[13] & 0x3F) << 10
    sat = (regs[5] & (0x7E if w == 320 else 0x7F)) << 9
    cells = {0: 32, 1: 64, 2: 64, 3: 128}
    pw, ph = cells[regs[16] & 3], cells[(regs[16] >> 4) & 3]
    hsm, vsm = regs[11] & 3, (regs[11] >> 2) & 1
    pal = [md_rgb(struct.unpack(">H", cram[i * 2:i * 2 + 2])[0]) for i in range(64)]
    vs = [struct.unpack(">H", vsram[i * 2:i * 2 + 2])[0] for i in range(40)]
    bg = regs[7] & 63
    img = Image.new("RGB", (w, h))
    px = img.load()

    def tile_px(entry, fx, fy):
        t = entry & 0x7FF
        if entry & 0x1000:
            fy = 7 - fy
        if entry & 0x800:
            fx = 7 - fx
        b = vram[t * 32 + fy * 4 + fx // 2]
        n = (b >> 4) if fx % 2 == 0 else (b & 15)
        return n, ((entry >> 13) & 3) * 16 + n

    def plane(base, y, x, which):
        if hsm == 0:
            e = hs
        elif hsm == 2:
            e = hs + (y & ~7) * 4
        else:
            e = hs + y * 4
        hval = struct.unpack(">H", vram[e + which * 2:e + which * 2 + 2])[0] & 0x3FF
        vval = vs[which] if vsm == 0 else vs[min(39, (x // 16) * 2 + which)]
        X = (x - hval) & (pw * 8 - 1)
        Y = (y + vval) & (ph * 8 - 1)
        ent = struct.unpack(">H", vram[base + ((Y >> 3) * pw + (X >> 3)) * 2:][:2])[0]
        n, c = tile_px(ent, X & 7, Y & 7)
        return n, c, ent >> 15

    sprites = []
    link, cnt = 0, 0
    while cnt < 80:
        e = sat + link * 8
        y0 = (struct.unpack(">H", vram[e:e + 2])[0] & 0x3FF) - 128
        sz = vram[e + 2]
        nxt = vram[e + 3] & 0x7F
        attr = struct.unpack(">H", vram[e + 4:e + 6])[0]
        x0 = (struct.unpack(">H", vram[e + 6:e + 8])[0] & 0x1FF) - 128
        sprites.append((y0, ((sz >> 2) & 3) + 1, (sz & 3) + 1, attr, x0))
        cnt += 1
        if nxt == 0:
            break
        link = nxt
    for y in range(h):
        for x in range(w):
            layers = []
            nb, cb, pb_ = plane(pb, y, x, 1)
            na, ca, pa_ = plane(pa, y, x, 0)
            ns, cs, ps = 0, 0, 0
            for (y0, wc, hc, attr, x0) in sprites:
                if y0 <= y < y0 + hc * 8 and x0 <= x < x0 + wc * 8:
                    sx, sy = x - x0, y - y0
                    if attr & 0x800:
                        sx = wc * 8 - 1 - sx
                    if attr & 0x1000:
                        sy = hc * 8 - 1 - sy
                    t = (attr & 0x7FF) + (sx // 8) * hc + sy // 8
                    b = vram[(t & 0x7FF) * 32 + (sy & 7) * 4 + (sx & 7) // 2]
                    n = (b >> 4) if (sx & 7) % 2 == 0 else (b & 15)
                    if n:
                        ns, cs, ps = n, ((attr >> 13) & 3) * 16 + n, attr >> 15
                        break
            c = bg
            order = [(nb, cb, 0, pb_), (na, ca, 0, pa_), (ns, cs, 0, ps)]
            for pri in (0, 1):
                for n, col, _, p in order:
                    if p == pri and n:
                        c = col
            px[x, y] = pal[c]
    return img


def main():
    if sys.argv[1] == "--fb":
        fb = open(sys.argv[2], "rb").read()
        cram = open(sys.argv[4], "rb").read()
        pal = [md_rgb(struct.unpack(">H", cram[i * 2:i * 2 + 2])[0]) for i in range(64)]
        img = Image.new("RGB", (320, 224))
        img.putdata([pal[b & 63] for b in fb[:320 * 224]])
        img.save(sys.argv[3])
        return
    d = sys.argv[1]
    rd = lambda n: open("%s/dump_%s.bin" % (d, n), "rb").read()  # noqa: E731
    img = render(rd("E0000"), rd("cram"), rd("vdp_regs"), rd("vsram"))
    img.save(sys.argv[2])


if __name__ == "__main__":
    main()
