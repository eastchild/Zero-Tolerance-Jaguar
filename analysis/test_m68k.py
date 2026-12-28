"""Cross-check m68k.decode against capstone (68000 mode) on every even address of a ROM.

usage: python -I test_m68k.py rom.md
"""
import os
import sys
from collections import Counter

import capstone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import m68k  # noqa: E402


def main():
    rom = open(sys.argv[1], "rb").read()
    md = capstone.Cs(capstone.CS_ARCH_M68K, capstone.CS_MODE_BIG_ENDIAN | capstone.CS_MODE_M68K_000)
    stats = Counter()
    shown = Counter()
    for a in range(0x200, len(rom) - 16, 2):
        mine = m68k.decode(rom, a)
        cs = next(md.disasm(rom[a:a + 16], a, 1), None)
        if mine is None and cs is None:
            stats["both invalid"] += 1
            continue
        if mine is None or cs is None:
            key = "only capstone" if mine is None else "only mine"
            name = cs.mnemonic if cs else mine.mn
            stats[key] += 1
            if shown[(key, name)] < 2:
                shown[(key, name)] += 1
                print("%s %06X %04X: mine=%s cs=%s" % (key, a, (rom[a] << 8) | rom[a + 1],
                      mine.text() if mine else None,
                      (cs.mnemonic + " " + cs.op_str) if cs else None))
            continue
        if mine.length != cs.size:
            stats["length differs"] += 1
            if shown[("len", mine.mn)] < 3:
                shown[("len", mine.mn)] += 1
                print("len %06X: mine=%s (%d) cs=%s %s (%d)" % (a, mine.text(), mine.length,
                      cs.mnemonic, cs.op_str, cs.size))
        else:
            stats["agree"] += 1
    print(stats)


if __name__ == "__main__":
    main()
