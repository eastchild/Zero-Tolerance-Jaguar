"""Run the Jaguar build in MAME (headless) with a schedule, then report symbol values.

usage: python tools/jagrun.py [--rom build/zt.j64] [--frames N] [--snap f1,f2,...]
                              [--script "f:action;..."] [--peek sym,sym,...] [--out dir]
Snapshots go to <out>/jaguar/*.png and a contact sheet <out>/sheet.png.
Session: the other emulator, jagrun of jaguar-tools, driven step by step (used by the checks).
"""
import argparse
import glob
import json
import os
import re
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
MAME = os.environ.get("MAME", r"D:\source_codes\convert_room\Wacky Races\tools\mame\mame.exe")
JAGROMS = os.environ.get("JAGROMS", r"D:\source_codes\convert_room\Wacky Races\tools\jagroms")

JAGRUN = os.environ.get("JAGRUN", r"D:\source_codes\jaguar-tools-20261227\bin\jagrun.exe")


def symbols(mapfile=os.path.join(PROJ, "build", "main.map")):
    syms = {}
    for ln in open(mapfile):
        for m in re.finditer(r"(\S+)\s+[GLA]\s+([0-9A-Fa-f]{8})", ln):
            syms[m.group(1)] = int(m.group(2), 16)
    return syms


class Session:
    """jagrun --agent (its docs/agent.md): one command, one answer. s = symbols() of the ROM."""
    def __init__(self, rom, *opts, cwd=None, log=os.devnull):
        self.p = subprocess.Popen([JAGRUN, os.path.abspath(rom), "--agent", *opts], cwd=cwd, stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, stderr=open(log, "w"), text=True)
        self.p.stdout.readline()                                    # the ready line

    def cmd(self, x):
        self.p.stdin.write(x + "\n")
        self.p.stdin.flush()
        r = json.loads(self.p.stdout.readline())
        if not r.get("ok"):
            raise RuntimeError("%s: %s" % (x[:80], r))
        return r

    def mem(self, a, n):
        return b"".join(bytes.fromhex(self.cmd("mem %X %d" % (a + i, min(4096, n - i)))["hex"]) for i in range(0, n, 4096))

    def num(self, a, n):
        return int.from_bytes(self.mem(a, n), "big")

    def to_title(self, s):
        """the logos ($01CDEE) skipped: the call undone, then the title"""
        if not self.cmd("until 68k %X 900" % s["zt_01CDEE"])["stopped"]:
            raise RuntimeError("the logos ($01CDEE) not reached")
        self.cmd("set 68k a7=%X" % (int(self.cmd("regs 68k")["regs"]["a7"], 16) + 4))
        self.cmd("set 68k pc=%X" % s["zt_000D98"])

    def to_view(self, s, level=0):
        """title, briefing: B / Start in turn up to the first 3D view. level: MD byte, bits 4-5 zone, 0-3 level"""
        self.to_title(s)
        for i in range(80):
            if self.num(s["fatal_code"], 4):
                raise RuntimeError("fatal_code %X at %06X" % (self.num(s["fatal_code"], 4), self.num(s["fatal_pc"], 4)))
            if self.num(s["r3d_views"], 2):                         # (one more Start opens the map)
                return
            if level:
                self.cmd("write 1F28FD %02X" % level)
            for k, n in (("b" if i % 3 == 0 else "pause", 8), ("none", 20)):
                self.cmd("pad " + k)
                self.cmd("run %d" % n)
        raise RuntimeError("3D view not reached")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--frames", type=int, default=600)
    ap.add_argument("--snap", default="")
    ap.add_argument("--script", default="")
    ap.add_argument("--peek", default="fatal_code,fatal_info,jag_vbl")
    ap.add_argument("--out", default=os.path.join(PROJ, "work", "jagrun"))
    ap.add_argument("--pal", action="store_true")
    ap.add_argument("--watchrom", action="store_true")
    ap.add_argument("--dump", default="", help="name_or_hexaddr:hexlen,... dumped at stop")
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"), help="symbols of --rom")
    ap.add_argument("--debug", action="store_true", help="MAME debugger on (traces)")
    ap.add_argument("--wav", default="", help="record the sound into this WAV file")
    ap.add_argument("--nvram", default="", help="EEPROM directory kept across runs (default: a fresh "
                    "one in --out, so that no save from another run changes the game)")
    args = ap.parse_args()
    syms = symbols(args.map)
    if os.path.isdir(args.out):
        shutil.rmtree(args.out)
    os.makedirs(args.out)
    ev = [x for x in args.script.split(";") if x]
    for f in [x for x in args.snap.split(",") if x]:
        ev.append("%s:snap" % f)
    if args.watchrom:
        ev.append("2:watchrom")
    peeks = [p for p in args.peek.split(",") if p]
    ev.append("%d:exit" % args.frames)
    env = dict(os.environ)
    env["ZT_SCRIPT"] = ";".join(ev)
    dumps = ["%X:4:%s" % (syms[p], os.path.join(args.out, p + ".bin")) for p in peeks]
    for d in [x for x in args.dump.split(",") if x]:     # name_or_hexaddr:hexlen
        n, ln = d.split(":")
        ad = syms[n] if n in syms else int(n, 16)
        dumps.append("%X:%s:%s" % (ad, ln, os.path.join(args.out, "dump_%s.bin" % n)))
    env["ZT_DUMPS"] = "|".join(dumps)
    env["ZT_OUT"] = args.out
    cfg = os.path.join(args.out, "cfg")
    os.makedirs(cfg)
    if args.pal:                        # TV system: machine configuration CONFIG bit 4 (0 = PAL)
        open(os.path.join(cfg, "jaguar.cfg"), "w").write(
            '<?xml version="1.0"?>\n<mameconfig version="10">\n<system name="jaguar">\n<input>\n'
            '<port tag=":CONFIG" type="CONFIG" mask="16" defvalue="16" value="0" />\n'
            '</input>\n</system>\n</mameconfig>\n')
    cmd = [MAME, "jaguar", "-rompath", JAGROMS, "-cart", args.rom, "-video", "none", "-sound", "none",
           "-nothrottle", "-skip_gameinfo", "-snapshot_directory", args.out, "-cfg_directory", cfg,
           "-autoboot_script", os.path.join(HERE, "mame", "jag.lua"), "-autoboot_delay", "0", "-seconds_to_run", str(args.frames // 50 + 10),
           "-nvram_directory", args.nvram or os.path.join(args.out, "nvram")]
    if args.debug:
        cmd += ["-debug", "-debugger", "none"]
    if args.wav:                        # sound on, recorded
        cmd[cmd.index("-sound") + 1] = "auto"
        cmd += ["-wavwrite", args.wav]
    r = subprocess.run(cmd, capture_output=True, text=True, env=env)
    for ln in (r.stdout + r.stderr).splitlines():
        if "WRONG CHECKSUMS" in ln or "EXPECTED" in ln or "FOUND" in ln or "might not run" in ln \
                or "-seconds_to_run" in ln:
            continue
        print(ln)
    for p in peeks:
        fn = os.path.join(args.out, p + ".bin")
        if os.path.exists(fn):
            print("%-12s = %08X" % (p, struct.unpack(">I", open(fn, "rb").read())[0]))
    st = os.path.join(args.out, "state.txt")
    if os.path.exists(st):
        print(open(st).read())
    shots = sorted(glob.glob(os.path.join(args.out, "jaguar", "*.png")))
    if shots:
        subprocess.run([sys.executable, os.path.join(HERE, "contact.py"), os.path.join(args.out, "sheet.png"),
                        "3"] + shots)
        print("sheet: %s" % os.path.join(args.out, "sheet.png"))


if __name__ == "__main__":
    main()
