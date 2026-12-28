"""Preview of texture smoothing filters on the wall strips (tools/assets/textures.py format).

usage: python tools/assets/smooth_preview.py rom.md cram.bin used.bin out.png [n]
cram.bin: 64 MD colours (jagrun --dump cram:80); used.bin: 256 bytes, non-zero = strip used
(the ZT_STRIPLOG table). Rows: nearest, Scale2x, Scale4x (Scale2x twice), each shown at 4x the
original size; n strips (default 12).
"""
import sys

from PIL import Image

sys.path.insert(0, __import__("os").path.dirname(__file__))
import textures  # noqa: E402


def scale2x(img, w, h):
    """EPX / Scale2x on a list of rows of palette indices: 2w x 2h, same colours."""
    out = [[0] * (2 * w) for _ in range(2 * h)]
    for y in range(h):
        for x in range(w):
            p = img[y][x]
            a = img[y - 1][x] if y > 0 else p
            b = img[y][x + 1] if x < w - 1 else p
            c = img[y][x - 1] if x > 0 else p
            d = img[y + 1][x] if y < h - 1 else p
            e0 = e1 = e2 = e3 = p
            if c == a and c != d and a != b:
                e0 = a
            if a == b and a != c and b != d:
                e1 = b
            if d == c and d != b and c != a:
                e2 = c
            if b == d and b != a and d != c:
                e3 = d
            out[2 * y][2 * x], out[2 * y][2 * x + 1] = e0, e1
            out[2 * y + 1][2 * x], out[2 * y + 1][2 * x + 1] = e2, e3
    return out


def strip_rows(tex, s):
    """strip s as 32 rows of 32 indices (texture bank is column-major)"""
    return [[tex[s * 1024 + x * 32 + r] for x in range(32)] for r in range(32)]


def to_img(rows, pal, scale):
    h, w = len(rows), len(rows[0])
    img = Image.new("RGB", (w, h))
    img.putdata([pal[v] for row in rows for v in row])
    return img.resize((w * scale, h * scale), Image.NEAREST)


def main():
    rom = open(sys.argv[1], "rb").read()
    cram = open(sys.argv[2], "rb").read()
    used = open(sys.argv[3], "rb").read()
    n = int(sys.argv[5]) if len(sys.argv) > 5 else 12
    pal = []
    for i in range(16):
        c = (cram[2 * i] << 8) | cram[2 * i + 1]
        pal.append((((c >> 1) & 7) * 36, ((c >> 5) & 7) * 36, ((c >> 9) & 7) * 36))
    tex = textures.convert(rom)
    strips = [s for s in range(256) if used[s]][:n]
    cell = 32 * 4
    sheet = Image.new("RGB", (len(strips) * (cell + 4), 3 * (cell + 4)), (40, 40, 40))
    for i, s in enumerate(strips):
        r1 = strip_rows(tex, s)
        r2 = scale2x(r1, 32, 32)
        r4 = scale2x(r2, 64, 64)
        for j, (rows, sc) in enumerate(((r1, 4), (r2, 2), (r4, 1))):
            sheet.paste(to_img(rows, pal, sc), (i * (cell + 4), j * (cell + 4)))
    sheet.save(sys.argv[4])
    print("%d strips -> %s" % (len(strips), sys.argv[4]))


if __name__ == "__main__":
    main()
