"""Assemble PNG snapshots into one labelled contact sheet.

usage: python contact.py out.png cols img1.png img2.png ...
"""
import sys
from PIL import Image, ImageDraw


def main():
    out, cols, files = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
    imgs = [Image.open(f).convert("RGB") for f in files]
    w = max(i.width for i in imgs)
    h = max(i.height for i in imgs) + 12
    rows = (len(imgs) + cols - 1) // cols
    sheet = Image.new("RGB", (w * cols, h * rows), (40, 40, 40))
    d = ImageDraw.Draw(sheet)
    for n, (f, im) in enumerate(zip(files, imgs)):
        x, y = (n % cols) * w, (n // cols) * h
        sheet.paste(im, (x, y + 12))
        d.text((x + 2, y), f.replace("\\", "/").split("/")[-1], fill=(255, 255, 0))
    sheet.save(out)


if __name__ == "__main__":
    main()
