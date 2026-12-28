"""Recursive-descent disassembly of the Zero Tolerance Z80 sound driver (MD ROM $58F78, $188C
bytes, loaded at Z80 $0000 by $0C5C30).

usage: python tools/z80dis_drv.py rom.md out.asm
Needs the z80dis package (pip install z80dis). Code is followed from $0000 and the IM 1
interrupt ($0038); jump tables (JP (HL)) are reported for manual entries (EXTRA below).
"""
import re
import sys

from z80dis import z80

BASE = 0x58F78
SIZE = 0x188C
EXTRA = []          # code addresses found by hand (jump tables)


def main():
    rom = open(sys.argv[1], "rb").read()
    drv = rom[BASE:BASE + SIZE]
    code = {}
    todo = [0x0000, 0x0038] + EXTRA
    while todo:
        pc = todo.pop()
        while 0 <= pc < SIZE and pc not in code:
            d = z80.decode(drv[pc:pc + 4], pc)
            if d.len == 0:
                break
            text = z80.disasm(d)
            code[pc] = (d.len, text)
            m = text.split()
            op = m[0]
            tgt = re.findall(r"0x([0-9a-f]+)", text)
            if op in ("JP", "JR", "CALL", "DJNZ", "RST") and tgt and "(" not in text.split(None, 1)[1]:
                t = int(tgt[-1], 16)
                todo.append(t)
            pc += d.len
            if op in ("RET", "RETI", "RETN") and len(m) == 1:
                break
            if op in ("JP", "JR") and ("," not in text):
                break
    labels = set()
    for pc, (ln, text) in code.items():
        if text.split()[0] in ("JP", "JR", "CALL", "DJNZ"):
            for t in re.findall(r"0x([0-9a-f]+)", text):
                labels.add(int(t, 16))
    out = []
    pc = 0
    while pc < SIZE:
        if pc in code:
            ln, text = code[pc]
            lab = "L%04X:" % pc if pc in labels else ""
            out.append("%-7s %04X  %-10s %s" % (lab, pc, drv[pc:pc + ln].hex(), text))
            pc += ln
        else:
            s = pc
            while pc < SIZE and pc not in code and pc - s < 16:
                pc += 1
            out.append("        %04X  db %s" % (s, " ".join("%02X" % b for b in drv[s:pc])))
    open(sys.argv[2], "w").write("\n".join(out) + "\n")
    print("%d instructions, %d bytes of code" % (len(code), sum(v[0] for v in code.values())))


if __name__ == "__main__":
    main()
