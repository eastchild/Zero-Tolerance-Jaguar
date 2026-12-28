"""Untranslated code pointers near a ROM data address (object type records hold several handler
pointers: when one of them is found missing at run time, its neighbours are likely missing too).

usage: python tools/recomp/siblings.py <MD ROM> <target hex> [--span 0x80]
Prints, for every data long that holds <target>, the longs within +-span bytes that point to even
addresses in $000200-$01FFFF not translated yet (no instruction there in build/gen/zt_code.s) and
that decode as code (capstone: 4 valid instructions or a short function). Output lines can be
appended to tools/recomp/entries_manual.txt.
"""
import argparse
import os
import re
import struct

from capstone import CS_ARCH_M68K, CS_MODE_M68K_000, Cs

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))


def translated():
    code = open(os.path.join(PROJ, "build", "gen", "zt_code.s"), encoding="utf-8", errors="replace").read()
    return set(int(x, 16) for x in re.findall(r";\s+([0-9A-F]{6})\s*$", code, re.M))


def plausible(rom, v, md):
    n = 0
    for i in md.disasm(rom[v:v + 48], v):
        n += 1
        if i.mnemonic.startswith(("rts", "jmp", "bra")):
            return n >= 2
        if n >= 4:
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rom")
    ap.add_argument("target")
    ap.add_argument("--span", type=lambda s: int(s, 0), default=0x80)
    args = ap.parse_args()
    rom = open(args.rom, "rb").read()
    done = translated()
    md = Cs(CS_ARCH_M68K, CS_MODE_M68K_000)
    t = int(args.target, 16)
    pat = struct.pack(">I", t)
    out = {t}
    i = rom.find(pat)
    while i >= 0:
        for off in range(max(0, i - args.span), min(len(rom) - 4, i + args.span), 2):
            v = struct.unpack(">I", rom[off:off + 4])[0]
            if 0x200 <= v < 0x20000 and not v & 1 and v not in done and plausible(rom, v, md):
                out.add(v)
        i = rom.find(pat, i + 1)
    for v in sorted(out):
        print("%06X\t# near the pointer to %06X (siblings.py)" % (v, t))


if __name__ == "__main__":
    main()
