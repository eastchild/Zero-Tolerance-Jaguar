"""Wall texture bank for the GPU renderer, from the Mega Drive ROM.

usage: python textures.py rom.md out.bin [preview.png]

The original strips (ROM $12EF26 + n*512): 16 columns of 32 bytes, one byte per row, two pixels
side by side per byte (high nibble = left), rows top-down. A wall texture (descriptor: 4 pairs
of strip numbers) is 128 x 64 pixels: pair p covers pixel columns 32p-32p+31, its first strip
the upper 32 rows, its second strip the lower 32 rows (see $CCB6).
Output: 256 strips x 32 pixel columns x 32 rows, one byte per pixel (palette index 0-15 of
palette line 0), column-major: pixel (s, x, r) at s*1024 + x*32 + r.
"""
import sys

STRIPS = 0x12EF26
NSTRIPS = 256


def convert(rom):
    out = bytearray(NSTRIPS * 1024)
    for s in range(NSTRIPS):
        src = STRIPS + s * 512
        for x in range(32):
            for r in range(32):
                b = rom[src + (x >> 1) * 32 + r]
                out[s * 1024 + x * 32 + r] = (b >> 4) if x % 2 == 0 else (b & 15)
    return bytes(out)


def zero_flags(tex):
    """1 long per strip (big-endian): bit x set if pixel column x has a texel 0 (transparent on
    the Mega Drive: the GPU then shows the sky there; other columns take the fast loop)."""
    out = bytearray()
    for s in range(NSTRIPS):
        f = 0
        for x in range(32):
            if 0 in tex[s * 1024 + x * 32: s * 1024 + x * 32 + 32]:
                f |= 1 << x
        out += f.to_bytes(4, "big")
    return bytes(out)


def bank(rom):
    """zero flags (1 KB, TEXF_BASE) + textures (256 KB, TEX_BASE): TEX_SIZE in mem.inc (the sky
    is built at run time)"""
    tex = convert(rom)
    return zero_flags(tex) + tex


def scale2x(img, w, h):
    """EPX / Scale2x on rows of palette indices: 2w x 2h with the same colours (diagonal edges
    smoothed, nothing blurred). The strip borders repeat their own pixels."""
    out = [[0] * (2 * w) for _ in range(2 * h)]
    for y in range(h):
        for x in range(w):
            p = img[y][x]
            a = img[y - 1][x] if y > 0 else p
            b = img[y][x + 1] if x < w - 1 else p
            c = img[y][x - 1] if x > 0 else p
            d = img[y + 1][x] if y < h - 1 else p
            e0 = a if (c == a and c != d and a != b) else p
            e1 = b if (a == b and a != c and b != d) else p
            e2 = c if (d == c and d != b and c != a) else p
            e3 = d if (b == d and b != a and d != c) else p
            out[2 * y][2 * x], out[2 * y][2 * x + 1] = e0, e1
            out[2 * y + 1][2 * x], out[2 * y + 1][2 * x + 1] = e2, e3
    return out


def convert2(rom):
    """the bank smoothed x2 (Scale2x): 256 strips x 64 pixel columns x 64 rows, one byte per
    pixel, column-major: pixel (s, x, r) at s*4096 + x*64 + r"""
    tex = convert(rom)
    out = bytearray(NSTRIPS * 4096)
    for s in range(NSTRIPS):
        rows = [[tex[s * 1024 + x * 32 + r] for x in range(32)] for r in range(32)]
        big = scale2x(rows, 32, 32)
        for x in range(64):
            out[s * 4096 + x * 64: s * 4096 + x * 64 + 64] = bytes(big[r][x] for r in range(64))
    return bytes(out)


def zero_flags2(tex2):
    """2 longs per strip (big-endian): bit x of long x >> 5 set if pixel column x has a texel 0"""
    out = bytearray()
    for s in range(NSTRIPS):
        f = [0, 0]
        for x in range(64):
            if 0 in tex2[s * 4096 + x * 64: s * 4096 + x * 64 + 64]:
                f[x >> 5] |= 1 << (x & 31)
        out += f[0].to_bytes(4, "big") + f[1].to_bytes(4, "big")
    return bytes(out)


def bank2(rom):
    """(zero flags 2 KB, smoothed texels 1 MB): the cartridge copies the 68000 loads strip by
    strip into its cache (r3d.s tex_load)"""
    tex2 = convert2(rom)
    return zero_flags2(tex2), tex2


def main():
    rom = open(sys.argv[1], "rb").read()
    data = convert(rom)
    open(sys.argv[2], "wb").write(data)
    if len(sys.argv) > 3:
        from PIL import Image
        img = Image.new("L", (32 * 16, 32 * 16))
        px = img.load()
        for s in range(256):
            for x in range(32):
                for r in range(32):
                    px[(s % 16) * 32 + x, (s // 16) * 32 + r] = data[s * 1024 + x * 32 + r] * 17
        img.save(sys.argv[3])


if __name__ == "__main__":
    main()
