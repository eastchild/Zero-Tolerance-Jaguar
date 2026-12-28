"""Compare the YM2612 / PSG writes of the Jaguar build (ZT_SNDLOG dump of SNDLOG) with those of
the Mega Drive (tools/mame/ymlog.lua), as sequences of (kind, register, value), timing aside.

usage: python tools/sndcmp.py jag_dump.bin md_ym.txt [--n N] [--ctx 8]
jag_dump.bin: SNDLOG (8 bytes per write: VBlank, kind << 16 | reg << 8 | value), its count in
the first long of nothing: the log ends at the first all-zero entry.
"""
import argparse
import difflib
import struct


def jag(fn):
    d = open(fn, "rb").read()
    out = []
    for i in range(0, len(d) - 7, 8):
        v, w = struct.unpack(">II", d[i:i + 8])
        if v == 0 and w == 0:
            break
        out.append((v, (w >> 16) & 0xFF, (w >> 8) & 0xFF, w & 0xFF))
    return out


def md(fn):
    out = []
    for ln in open(fn):
        f, k, r, v = (int(x) for x in ln.split())
        out.append((f, k, r if k < 2 else 0, v))
    return out


def fmt(e):
    return "k%d %02X %02X" % e[1:]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("jag")
    ap.add_argument("md")
    ap.add_argument("--n", type=int, default=0)
    ap.add_argument("--ctx", type=int, default=6)
    a = ap.parse_args()
    j, m = jag(a.jag), md(a.md)
    if a.n:
        j, m = j[:a.n], m[:a.n]
    js = [e[1:] for e in j]
    ms = [e[1:] for e in m]
    sm = difflib.SequenceMatcher(None, js, ms, autojunk=False)
    print("Jaguar %d writes, Mega Drive %d; matching %.1f%%" % (len(js), len(ms), 100 * sm.ratio()))
    shown = 0
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag == "equal":
            continue
        print("%s jag[%d:%d] (vbl %s) md[%d:%d] (frame %s)" % (
            tag, i1, i2, j[i1][0] if i1 < len(j) else "-", j1, j2, m[j1][0] if j1 < len(m) else "-"))
        print("   jag:", " | ".join(fmt(e) for e in j[i1:min(i2, i1 + a.ctx)]))
        print("   md: ", " | ".join(fmt(e) for e in m[j1:min(j2, j1 + a.ctx)]))
        shown += 1
        if shown >= 12:
            break


if __name__ == "__main__":
    main()
