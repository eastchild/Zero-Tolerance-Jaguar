"""Coverage run: play Zero Tolerance (Mega Drive) in MAME with scripted pseudo-random inputs,
trace the 68000 in segments and reduce each segment to coverage data as soon as it is complete.

usage: python covrun.py <name> [--frames N] [--seed S] [--seg 600] [--script "f:action;..."]
Output: analysis/coverage/cov_<name>.txt, read by build.py.
"""
import argparse
import os
import random
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
WORK = os.path.join(PROJ, "work")
ROM = os.path.join(os.path.dirname(PROJ), "Zero Tolerance (USA, Europe).md")
MAME = os.environ.get("MAME", r"D:\source_codes\convert_room\Wacky Races\tools\mame\mame.exe")
REDUCE = os.path.join(PROJ, "analysis", "tracecov.py")

PAD = ["P1 Up", "P1 Down", "P1 Left", "P1 Right"]
BUT = ["P1 A", "P1 B", "P1 C"]


def firing(rng, start, end):
    """B pressed every 12-20 frames (combat: enemies hit, killed, weapons used up)."""
    ev = []
    f = start
    while f < end:
        ev += [(f, "press=P1 B"), (f + 4, "release=P1 B")]
        f += rng.randint(12, 20)
    return ev


def gameplay(rng, start, end):
    """Random walk/shoot inputs between frames start and end."""
    ev = []
    f = start
    while f < end:
        d = rng.choice(PAD + PAD[:1] * 3)        # mostly forward
        n = rng.randint(10, 90)
        ev.append((f, "press=" + d))
        if rng.random() < 0.5:
            b = rng.choice(BUT + ["P1 B"] * 3)
            ev.append((f + rng.randint(0, n // 2), "press=" + b))
            ev.append((f + n - 1, "release=" + b))
        ev.append((f + n, "release=" + d))
        f += n + rng.randint(1, 20)
        if rng.random() < 0.02:                  # map screen and back
            ev += [(f, "press=P1 Start"), (f + 6, "release=P1 Start"),
                   (f + 120, "press=P1 Start"), (f + 126, "release=P1 Start")]
            f += 200
    return ev


def schedule(args, rng):
    ev = []
    if args.level:
        for f in (1300, 1600, 1900, 2160):
            ev += [(f, "press=P1 Start"), (f + 10, "release=P1 Start")]
        ev += [(f, "poke8=FF28FD:%s" % args.level) for f in range(1700, 2300, 2)]
    elif args.script:
        for item in args.script.split(";"):
            if item:
                fr, a = item.split(":", 1)
                ev.append((int(fr), a))
    else:
        for f in range(900, args.play_from - 100, 150):
            ev += [(f, "press=P1 Start"), (f + 6, "release=P1 Start")]
    ev += gameplay(rng, args.play_from, args.frames - 50)
    ev.append((args.frames + 1, "exit"))
    return ev


def ptr_run(args):
    """ROM data reads by instruction -> work/ptr_<name>.txt (see tools/mame/ptrtap.lua)."""
    rng = random.Random(args.seed)
    os.makedirs(WORK, exist_ok=True)
    out = os.path.join(WORK, "ptr_%s.txt" % args.name)
    if os.path.exists(out):
        os.remove(out)
    env = dict(os.environ)
    env["ZT_SCRIPT"] = ";".join("%d:%s" % e for e in sorted(schedule(args, rng), key=lambda e: e[0]))
    env["ZT_TRACELUA"] = os.path.join(HERE, "trace.lua")
    env["ZT_PTRLOG"] = out
    cmd = [MAME, "genesis", "-cart", ROM, "-video", "none", "-sound", "none", "-nothrottle",
           "-skip_gameinfo", "-cfg_directory", os.path.join(WORK, "cfg_md"),
           "-autoboot_script", os.path.join(HERE, "ptrtap.lua"), "-autoboot_delay", "0"]
    r = subprocess.run(cmd, env=env, cwd=WORK, capture_output=True, text=True)
    n = sum(1 for _ in open(out)) if os.path.exists(out) else 0
    print("%s: %d entries (exit %d)" % (out, n, r.returncode))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("name")
    ap.add_argument("--frames", type=int, default=9000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--seg", type=int, default=600)
    ap.add_argument("--script", default="", help="extra schedule entries (replaces the default menu mashing)")
    ap.add_argument("--play-from", type=int, default=2600)
    ap.add_argument("--level", help="hex area/level byte poked into $FF28FD (bits 4-5 area, 0-3 level)")
    ap.add_argument("--ptr", action="store_true", help="ROM data-read log instead of traces")
    ap.add_argument("--fire", action="store_true", help="also fire all the time (combat coverage)")
    args = ap.parse_args()
    if args.ptr:
        return ptr_run(args)
    if args.level:
        s = "".join("%d:press=P1 Start;%d:release=P1 Start;" % (f, f + 10) for f in (1300, 1600, 1900, 2160))
        s += "".join("%d:poke8=FF28FD:%s;" % (f, args.level) for f in range(1700, 2300, 2))
        args.script = s
    rng = random.Random(args.seed)
    os.makedirs(WORK, exist_ok=True)
    tdir = os.path.join(WORK, "tr_" + args.name)
    os.makedirs(tdir, exist_ok=True)
    ev = []
    if args.script:
        for item in args.script.split(";"):
            if item:
                fr, a = item.split(":", 1)
                ev.append((int(fr), a))
    else:
        for f in range(900, args.play_from - 100, 150):
            ev += [(f, "press=P1 Start"), (f + 6, "release=P1 Start")]
    ev += gameplay(rng, args.play_from, args.frames - 50)
    if args.fire:
        ev += firing(rng, args.play_from, args.frames - 50)
    nseg = 0
    for f in range(1, args.frames, args.seg):
        ev.append((f, "traceon=" + os.path.join(tdir, "s%04d.tr" % nseg)))
        nseg += 1
    ev.append((args.frames, "traceoff"))
    ev.append((args.frames + 1, "exit"))
    env = dict(os.environ)
    env["ZT_SCRIPT"] = ";".join("%d:%s" % e for e in sorted(ev, key=lambda e: e[0]))
    cfg = os.path.join(WORK, "cfg_md")
    cmd = [MAME, "genesis", "-cart", ROM, "-debug", "-debugger", "none", "-video", "none",
           "-sound", "none", "-nothrottle", "-skip_gameinfo", "-cfg_directory", cfg,
           "-autoboot_script", os.path.join(HERE, "trace.lua"), "-autoboot_delay", "0"]
    out = os.path.join(PROJ, "analysis", "coverage", "cov_%s.txt" % args.name)
    p = subprocess.Popen(cmd, env=env, cwd=WORK, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    done = 0
    t0 = time.time()
    while True:
        running = p.poll() is None
        files = sorted(fn for fn in os.listdir(tdir) if fn.endswith(".tr"))
        # a segment is complete when a later one exists, or when MAME has exited
        ready = files if not running else files[:-1]
        if ready:
            subprocess.run([sys.executable, "-I", REDUCE, out] + [os.path.join(tdir, fn) for fn in ready]
                           + ["--delete"], check=True)
            done += len(ready)
            print("[%4ds] %d/%d segments" % (time.time() - t0, done, nseg), flush=True)
        if not running and not ready:
            break
        time.sleep(5)
    print("MAME exit code", p.returncode)


if __name__ == "__main__":
    main()
