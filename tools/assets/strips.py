"""Dump Zero Tolerance wall texture strips (ROM $12EF26 + n*512) as images, for analysis.

usage: python strips.py rom.md out.png [first count layout]
layout: "8x64" (8 bytes per row = 16 px, 64 rows) or "4x128"; grey palette.
"""
import sys

from PIL import Image

BASE = 0x12EF26


def main():
    rom = open(sys.argv[1], "rb").read()
    out = sys.argv[2]
    first = int(sys.argv[3], 0) if len(sys.argv) > 3 else 0
    count = int(sys.argv[4], 0) if len(sys.argv) > 4 else 64
    bpr, rows = (8, 64) if (len(sys.argv) <= 5 or sys.argv[5] == "8x64") else (4, 128)
    w = bpr * 2
    cols = 16
    img = Image.new("L", ((w + 2) * cols, (rows + 2) * ((count + cols - 1) // cols)), 40)
    for n in range(count):
        s = BASE + (first + n) * 512
        tile = Image.new("L", (w, rows))
        px = []
        for r in range(rows):
            for b in rom[s + r * bpr:s + r * bpr + bpr]:
                px += [(b >> 4) * 17, (b & 15) * 17]
        tile.putdata(px)
        img.paste(tile, ((n % cols) * (w + 2), (n // cols) * (rows + 2)))
    img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
    img.save(out)


if __name__ == "__main__":
    main()
