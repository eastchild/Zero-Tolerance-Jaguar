"""Per-subroutine profile of a full (noloop) MAME trace, with call-graph inclusive counts.

usage: python -I profile.py rom.md trace.tr [coverage.txt ...]
Counts instructions (not cycles). 'self' = in the routine body, 'incl' = including callees,
computed from the call stack reconstructed from the trace (jsr/bsr push, rts pop).
"""
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import zdis  # noqa: E402

LINE = re.compile(r"^([0-9A-F]{6}): (\S+)")


def main():
    rom = open(sys.argv[1], "rb").read()
    trace = sys.argv[2]
    pcs, edges = zdis.load_cov(sys.argv[3:])
    # executed pcs of this trace too
    for ln in open(trace, errors="replace"):
        m = LINE.match(ln)
        if m:
            pcs.add(int(m.group(1), 16))
    prog = zdis.Program(rom)
    prog.ijumps = edges
    import struct
    vec = struct.unpack(">64I", rom[:256])
    seeds = [(v, "sub") for v in vec[1:] if v < len(rom)] + [(a, None) for a in sorted(pcs, reverse=True)]
    prog.trace(seeds)
    subs = sorted(a for a, n in prog.labels.items() if n.startswith("sub_"))
    import bisect

    def owner(a):
        i = bisect.bisect_right(subs, a) - 1
        return subs[i] if i >= 0 else 0

    selfc = collections.Counter()
    incl = collections.Counter()
    stack = []      # list of callee entry addresses
    total = 0
    pending_call = False
    for ln in open(trace, errors="replace"):
        m = LINE.match(ln)
        if not m:
            if "interrupted" in ln:
                stack.append(("irq",))
            continue
        a = int(m.group(1), 16)
        mn = m.group(2)
        total += 1
        if pending_call:
            stack.append(a)
            pending_call = False
        selfc[owner(a)] += 1
        seen = set()
        for e in stack:
            if e != ("irq",) and e not in seen:
                incl[e] += 1
                seen.add(e)
        if mn in ("jsr", "bsr", "bsr.w", "bsr.s") or mn.startswith("bsr"):
            pending_call = True
        elif mn in ("rts", "rte", "rtr"):
            while stack:
                e = stack.pop()
                if (e == ("irq",)) == (mn == "rte"):
                    break
    print("total %d instructions" % total)
    print("\n-- self --")
    for a, k in selfc.most_common(40):
        print("%06X %8d %5.1f%%" % (a, k, 100.0 * k / total))
    print("\n-- inclusive --")
    for a, k in incl.most_common(40):
        print("%06X %8d %5.1f%%" % (a, k, 100.0 * k / total))


if __name__ == "__main__":
    main()
