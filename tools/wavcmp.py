"""Compare two sound recordings (Jaguar build vs Mega Drive, MAME -wavwrite): the Jaguar one is
aligned on the other by its loudness envelope (the boot delay), then per half-second: RMS of
both and their strongest frequencies.

usage: python tools/wavcmp.py jag.wav md.wav [--secs 24] [--off seconds] [--from md_seconds]
"""
import argparse
import wave

import numpy as np


def load(fn):
    w = wave.open(fn)
    r = w.getframerate()
    s = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").reshape(-1, w.getnchannels())
    return s[:, 0].astype(float), r


def env(s, r, step):
    n = int(r * step)
    return np.array([s[i:i + n].std() for i in range(0, len(s) - n, n)])


def peaks(seg, r, k=3):
    f = np.abs(np.fft.rfft(seg - seg.mean()))
    fr = np.fft.rfftfreq(len(seg), 1 / r)
    f[fr < 40] = 0
    out = []
    for t in np.argsort(f)[::-1]:
        if all(abs(fr[t] - o) > 8 for o in out):
            out.append(fr[t])
        if len(out) == k:
            break
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("jag")
    ap.add_argument("md")
    ap.add_argument("--secs", type=float, default=24)
    ap.add_argument("--off", type=float, default=None, help="Jaguar delay (default: found)")
    ap.add_argument("--from", dest="t0", type=float, default=0, help="Mega Drive start (seconds)")
    a = ap.parse_args()
    j, rj = load(a.jag)
    m, rm = load(a.md)
    m = m[int(a.t0 * rm):]
    step = 0.1
    ej, em = env(j, rj, step), env(m, rm, step)
    if a.off is None:
        nm = min(len(em), int(a.secs / step))
        best = None
        for d in range(0, len(ej) - nm):
            x, y = ej[d:d + nm], em[:nm]
            if x.std() == 0:
                continue
            c = np.corrcoef(x, y)[0, 1]
            if best is None or c > best[0]:
                best = (c, d)
        off = best[1] * step
        print("Jaguar delay %.1f s (envelope correlation %.2f)" % (off, best[0]))
    else:
        off = a.off
    t = 0.0
    while t < a.secs:
        sj = j[int((t + off) * rj):int((t + off + 0.5) * rj)]
        sm = m[int(t * rm):int((t + 0.5) * rm)]
        if len(sj) < rj // 4 or len(sm) < rm // 4:
            break
        print("%5.1f  jag %5d %-18s  md %5d %s" % (
            t, sj.std(), " ".join("%d" % f for f in peaks(sj, rj)),
            sm.std(), " ".join("%d" % f for f in peaks(sm, rm))))
        t += 0.5


if __name__ == "__main__":
    main()
