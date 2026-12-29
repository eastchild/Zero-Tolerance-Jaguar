"""GPU 2D time per overlay (gpu.s): the blocks share OVL_BASE, so the trace is split by the
instruction run at OVL_BASE each time a block starts (its first instruction tells which one).
Ticks from tools/gpuprof.py's model are approximated by instructions here (same weight).

usage: python tools/ovlprof.py TRACE [--lst build/gpu2d.lst]
"""
import argparse
import collections
import re


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("trace")
    ap.add_argument("--lst", default="build/gpu2d.lst")
    args = ap.parse_args()
    lst = open(args.lst, encoding="utf-8", errors="replace").read()
    m = re.search(r"^\s*\d+\s+=([0-9A-F]{8})\s+OVL_BASE\b", lst, re.M)
    base = int(m.group(1), 16)
    first = {}                                   # first instruction text -> overlay name
    names = {"ovt:": "T", "ovl1:": "L1", "ovl2:": "L2", "ovl3:": "L3", "ovl4:": "L4", "ovl5:": "L5", "ovl6:": "L6"}
    lines = lst.split("\n")
    for i, ln in enumerate(lines):
        for lab, nm in names.items():
            if re.search(r"\s%s\s*$" % lab, ln) or re.search(r"\s%s\s" % lab, ln):
                for ln2 in lines[i + 1:i + 40]:
                    mm = re.match(r"\s*\d+\s+[0-9A-F]{8}\s+[0-9A-Fx]+\s+(\w+)\s+([^;]*)", ln2)
                    if mm:
                        first[nm] = mm.group(1)
                        break
    import os, sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import gpuprof
    labs = dict((n, a) for a, n in gpuprof.labels(args.lst))
    idle = [labs["gpu_idle"], labs["vdp_render"]]
    cur = "?"
    cnt = collections.Counter()
    frames = 0
    for ln in open(args.trace, encoding="utf-8", errors="replace"):
        mm = re.match(r"([0-9A-F]{6}):\s+(\S+)\s*(.*)", ln)
        if not mm:
            continue
        pc = int(mm.group(1), 16)
        if pc == base:
            ops = mm.group(3)
            # which block: by the immediate of its first movei / load
            cur = "L1" if "ff00ff" in ops.lower() else "L2" if mm.group(2) == "movei" and "r2" in ops \
                else "L3" if mm.group(2) == "movei" and "r0" in ops else "L4" if mm.group(2) == "load" and "r10" in ops \
                else "L5" if mm.group(2) == "movei" and "r19" in ops else "T"
        if pc == idle[1]:
            frames += 1
        if idle[0] <= pc < idle[1]:
            continue
        if pc >= base:
            cnt[cur] += 1
        else:
            cnt["resident"] += 1
    tot = sum(cnt.values())
    print("frames: %d" % frames)
    for k, v in cnt.most_common():
        print("%-9s %9d instructions  %5.1f%%  %8d per frame" % (k, v, 100.0 * v / tot, v // max(frames, 1)))


if __name__ == "__main__":
    main()
