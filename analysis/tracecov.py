"""Reduce MAME 68000 trace files to coverage data.

usage: python -I tracecov.py coverage.txt trace1.tr [trace2.tr ...] [--delete]

coverage.txt accumulates (merged with its previous content):
  pc <hex>                  executed instruction address
  edge <hex> <hex>          indirect jmp/jsr (or rts-free computed flow) source -> target
"""
import os
import re
import sys

LINE = re.compile(r"^([0-9A-F]{6}): (\S+)\s*(.*)$")


def load(path):
    pcs, edges = set(), set()
    if os.path.exists(path):
        for ln in open(path):
            p = ln.split()
            if p[0] == "pc":
                pcs.add(int(p[1], 16))
            elif p[0] == "edge":
                edges.add((int(p[1], 16), int(p[2], 16)))
    return pcs, edges


def save(path, pcs, edges):
    with open(path + ".tmp", "w") as f:
        for a in sorted(pcs):
            f.write("pc %06X\n" % a)
        for a, b in sorted(edges):
            f.write("edge %06X %06X\n" % (a, b))
    os.replace(path + ".tmp", path)


def is_indirect(mn, ops):
    if mn not in ("jmp", "jsr"):
        return False
    # MAME syntax: "(A0)", "($10,A0)", "($6,PC,D0.w)" ... ; absolute: "$1234.l" / "$1234"
    return "(" in ops


def reduce_file(path, pcs, edges):
    prev_ind = None
    with open(path, "r", errors="replace") as f:
        for ln in f:
            m = LINE.match(ln)
            if not m:
                prev_ind = None
                continue
            pc = int(m.group(1), 16)
            pcs.add(pc)
            if prev_ind is not None:
                edges.add((prev_ind, pc))
            prev_ind = pc if is_indirect(m.group(2), m.group(3)) else None


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    delete = "--delete" in sys.argv
    out, files = args[0], args[1:]
    pcs, edges = load(out)
    n0 = len(pcs)
    for fn in files:
        reduce_file(fn, pcs, edges)
        if delete:
            os.remove(fn)
    save(out, pcs, edges)
    print("%s: %d pcs (+%d), %d indirect edges" % (out, len(pcs), len(pcs) - n0, len(edges)))


if __name__ == "__main__":
    main()
