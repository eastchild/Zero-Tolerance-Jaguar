"""Checks that two builds of the translated sound driver do the same work: in jagrun, the 68000 runs
snd_vbl alone, again and again, with the same command bytes; after each call the YM2612 / PSG
writes and the driver's 8 KB of RAM must be identical. Both builds need ZT_SNDLOG=1.
(Not in unicorn: its 68000 took a wrong branch in the older translation, jagrun did not.)

usage: python tools/sndeq.py OLD_BUILD_DIR NEW_BUILD_DIR [--seed N] [--vbl N] [--stream fifo.json]
stream: [[VBlank, [bytes]], ...] recorded from the game; without it, random commands (songs,
notes, programs, stops) after the game has set the driver up.
"""
import argparse
import json
import os
import random
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emucheck import JAGRUN
from jagrun import symbols


class Drv:
    def __init__(self, d, fields):
        self.s = symbols(os.path.join(d, "main.map"))
        self.p = subprocess.Popen([JAGRUN, os.path.abspath(os.path.join(d, "zt.j64")), "--agent", "--super"],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        self.p.stdout.readline()
        self.cmd("run %d" % fields)     # (the game loads and sets up the driver)
        self.until(self.s["snd_vbl"])
        r = self.cmd("regs 68k")["regs"]
        self.sp = int(r["a7"], 16)
        self.ret = struct.unpack(">I", self.mem(self.sp, 4))[0]
        self.write("snd_part", bytes(1))
        self.write("snd_held", bytes(1))

    def cmd(self, x):
        self.p.stdin.write(x + "\n")
        self.p.stdin.flush()
        r = json.loads(self.p.stdout.readline())
        assert r.get("ok"), (x, r)
        return r

    def until(self, a):
        r = self.cmd("until 68k %X 30" % a)
        assert int(r.get("stop_pc", "0"), 16) == a, "never at %X: %s" % (a, r)

    def mem(self, a, n):
        return b"".join(bytes.fromhex(self.cmd("mem %X %d" % (a + i, min(4096, n - i)))["hex"]) for i in range(0, n, 4096))

    def write(self, name, b, off=0):
        self.cmd("write %X %s" % (self.s[name] + off, b.hex()))

    def put(self, b):
        w = self.mem(self.s["z80ram"] + 0x36, 1)[0] & 63
        for c in b:
            self.write("z80ram", bytes([c]), 0x1B40 + w)
            w = (w + 1) & 63
        self.write("z80ram", bytes([w]), 0x36)

    def vbl(self, busy):
        self.write("snd_dac_left", struct.pack(">I", 1000000 if busy else 0))  # 0: the DSP has played the sample
        self.write("snd_logn", bytes(4))
        self.cmd("set 68k a7=%X" % self.sp)
        self.write_long(self.sp, self.ret)
        self.cmd("set 68k pc=%X" % self.s["snd_vbl"])
        self.until(self.ret)
        n = struct.unpack(">I", self.mem(self.s["snd_logn"], 4))[0]
        log = self.mem(SNDLOG, 8 * n)
        w = [struct.unpack(">I", log[8 * i + 4:8 * i + 8])[0] for i in range(n)]
        ram = bytearray(self.mem(self.s["z80ram"], 0x2000))
        ram[0x1618] = ram[0x15FB] = 0           # displacements the driver writes into its own code: not by zs_fmpatch
        return w, ram, struct.unpack(">H", self.mem(self.s["snd_spbad"], 2))[0]

    def write_long(self, a, v):
        self.cmd("write %X %08X" % (a, v))


def commands(rnd, songs):
    """one random command, as the game writes them"""
    ch, r = rnd.randrange(16), rnd.random()
    if r < .10:
        return [255, 5, rnd.randrange(songs)]
    if r < .13:
        return [255, 18, rnd.randrange(songs)]
    if r < .15:
        return [255, 22]
    if r < .35:
        return [255, 2, ch, rnd.randrange(100)]
    if r < .60:
        return [255, 1, ch, rnd.randrange(20, 90)]
    if r < .64:
        return [255, 4, ch, rnd.randrange(256), rnd.randrange(256)]
    return [255, 0, ch, rnd.randrange(20, 90)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("old")
    ap.add_argument("new")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--vbl", type=int, default=600)
    ap.add_argument("--songs", type=int, default=130)
    ap.add_argument("--stream")
    a = ap.parse_args()
    rnd = random.Random(a.seed)
    at = dict((f, b) for f, b in json.load(open(a.stream))) if a.stream else {}
    if at:                              # the recorded bursts, 60 VBlanks apart at most
        t, last, near = 0, 0, {}
        for f in sorted(at):
            t += min(60, f - last)
            last, near[t] = f, at[f]
        at = near
    d = [Drv(a.old, 300), Drv(a.new, 300)]
    for n, size in (("z80ram", 0x2000), ("zs_regs", 0x16), ("snd_bank", 2), ("snd_ymreg", 1), ("snd_ympart", 1),
                    ("snd_dac_busy", 1)):       # both start from the same state
        m = d[0].mem(d[0].s[n], size)
        for i in range(0, size, 1024):
            d[1].write(n, m[i:i + 1024], i)
    writes = 0
    kinds = set()
    for v in range(a.vbl):
        b = at.get(v, [])
        if not a.stream and v > 5 and rnd.random() < .25:
            b = commands(rnd, a.songs)
        busy = rnd.random() < .97
        r = []
        for x in d:
            if b:
                x.put(b)
            r.append(x.vbl(busy))
        if r[0] != r[1]:
            k = next((i for i in range(0x2000) if r[0][1][i] != r[1][1][i]), None)
            print("DIFFERENT at VBlank %d, commands %s: writes %d / %d, first RAM byte $%s, stack faults %d / %d" % (
                v, b, len(r[0][0]), len(r[1][0]), "%04X" % k if k is not None else "-", r[0][2], r[1][2]))
            print(" old", ["%06X" % w for w in r[0][0][:16]], "\n new", ["%06X" % w for w in r[1][0][:16]])
            return 1
        writes += len(r[0][0])
        kinds.update(w >> 8 for w in r[0][0])
    print("same: %d VBlanks, %d chip writes, %d registers, seed %d, stack faults %d" % (a.vbl, writes, len(kinds), a.seed, r[0][2]))
    for x in d:
        x.p.kill()
    return 0


SNDLOG = 0x68000
for ln in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "mem.inc")):
    if ln.startswith("SNDLOG\t"):
        SNDLOG = int(ln.split("$")[1].split()[0], 16)
if __name__ == "__main__":
    sys.exit(main())
