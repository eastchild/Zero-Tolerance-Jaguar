"""Check the build in the emulators that show console-only faults (skill testing.md), all at once:
  jagrun (jaguar-tools) NTSC and PAL, RAM and registers random at power-on: a session (progress,
    pictures) and, without --game, a plain run for --audit --dev (a session does not print them);
  Virtual Jaguar 3.x (misaligned objects, which jagrun draws as if they were aligned).
Prints OK / FAIL per run and writes the pictures (LOOK at them: sheet.png). JagMCP: tools/jmcp.py.

usage: python tools/emucheck.py [--rom build/zt.j64] [--map build/main.map] [--frames 600]
                                [--game] [--seed 7] [--out work/emucheck]
Default: the boot and the first screen, 600 fields (about a minute). --game: the logos skipped, then
title, briefing, 3D view and --frames fields of play (about two minutes, approximate timing: --super);
and the save: written to the EEPROM, read back, refused when damaged, cleared by * + # + Option.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import threading

from jagrun import JAGRUN, PROJ, Session, symbols

VJ = os.environ.get("VJAG", r"D:\source_codes\VirtualJaguar\virtualjaguar.exe")


def late(cmd, peek, syms, fields):
    """In play: object lists copied after the first line of the 3D view (that field is shown shifted down)."""
    def until(s, tries=5):
        try:
            cmd("until 68k %X 4" % syms[s])
        except RuntimeError:                                        # (jagrun refuses while the 68000 is in its stop)
            if not tries or s != "vbl_isr":
                raise
            cmd("run 1")
            return until(s, tries - 1)
        return cmd("state")["tick"]
    t = []
    for i in range(fields):
        if i % 50 == 0:
            cmd("pad " + ("up", "up+b", "c", "left", "up+left", "b")[i // 50 % 6])
        t.append((until("vbl_isr"), until("op_copy")))
    med = lambda v: sorted(v)[len(v) // 2]
    field = med([b[0] - a[0] for a, b in zip(t, t[1:])])            # ticks
    lines = 524 if peek("is_ntsc", 1) else 624                      # half-lines per field
    start = med([(x[0] - t[0][0] + field // 2) % field for x in t]) # the interrupt's usual place
    vdb, vde = peek("a_vdb", 2), peek("a_vde", 2)
    room = (lines - vde + (vdb + vde) // 2 - 224) * field // lines  # up to the view, 224 rows high
    return sum((x[0] - t[0][0] + field // 2 - start) % field + x[1] - x[0] > room for x in t
               if (x[0] - t[0][0] + field // 2 - start) % field < field * 9 // 10)


def session(name, opts, a, rom, out, syms, res):
    """One jagrun --agent session (its docs/agent.md); res[name] = (problems, summary)."""
    if a.game:
        opts = opts + ["--super"]
    j = Session(rom, "--dirty-start", str(a.seed), *opts, cwd=out, log=os.path.join(out, name + ".txt"))
    cmd = j.cmd
    def peek(sym, n):
        return j.num(syms[sym], n)

    bad = []
    try:
        if a.game:
            j.to_view(syms)
        else:
            cmd("until 68k %X 200" % syms["vbl_isr"])           # (the boot clears the random counters)
        vbl, frames, views = peek("jag_vbl", 4), peek("frames_done", 2), peek("r3d_views", 2)
        for i, k in enumerate(("none", "up", "up+b", "right", "up", "left+b")):
            if a.game:
                cmd("pad " + k)
            cmd("run %d" % (a.frames // 6))
            cmd("shot %s_%d.png" % (name, i))
            pc = int(cmd("regs gpu")["pc"], 16)
            if not 0xF03000 <= pc < 0xF04000:
                bad.append("GPU at %06X, out of its RAM" % pc)
                break
        vbl, fatal = peek("jag_vbl", 4) - vbl, peek("fatal_code", 4)
        n = late(cmd, peek, syms, 300) if a.game and not fatal else 0
        if n:
            bad.append("%d pictures of 300 shifted down (list refreshed late)" % n)
        if fatal:
            bad.append("fatal_code %X, fatal_pc %06X" % (fatal, peek("fatal_pc", 4)))
        if vbl < a.frames // 2:                                 # (some are lost while the game loads)
            bad.append("hung")
        frames = (peek("frames_done", 2) - frames) & 0xFFFF
        views = (peek("r3d_views", 2) - views) & 0xFFFF
        if not frames or (a.game and not views):
            bad.append("no picture drawn")
        res[name] = bad, "%d VBlanks in %d fields, %d frames, %d views" % (vbl, a.frames, frames, views)
    except (RuntimeError, ValueError, OSError) as e:            # (ValueError: jagrun ended)
        res[name] = bad + [str(e)], "session stopped"
    finally:
        j.p.kill()


def save(name, a, rom, out, syms, res):
    """The password in the EEPROM (save.s): its routines called one by one, the game stopped."""
    j = Session(rom, "--super", "--dirty-start", str(a.seed), cwd=out, log=os.path.join(out, name + ".txt"))
    bad, text, none = [], b"ABCD12345", b"_________"

    def call(routine, **regs):
        j.cmd("write %X %08X" % (sp - 4, pc))
        for r, v in dict(regs, a7=sp - 4, pc=syms[routine]).items():
            j.cmd("set 68k %s=%X" % (r, v))
        if int(j.cmd("until 68k %X 100" % pc)["stop_pc"], 16) != pc:
            raise RuntimeError(routine + " does not return")

    def expect(want, what):                                     # as at power-on: nothing left in RAM
        for ad, n in ((syms["save_buf"], 10), (syms["save_done"], 1), (0x1F000A, 10)):
            j.cmd("write %X %s" % (ad, "00" * n))
        call("save_restore")
        got = j.mem(0x1F000A, 9)
        if got != want:
            bad.append("%s: %r" % (what, got))
    try:
        pc = syms["zt_01CDEE"]
        j.cmd("until 68k %X 900" % pc)
        sp = int(j.cmd("regs 68k")["regs"]["a7"], 16)
        j.cmd("write 1C0000 " + text.hex())
        call("save_pw", a0=0x1C0009)
        expect(text, "not read back")
        call("ee_write", d0=0, d1=1)
        expect(bytes(9), "damaged, not refused")
        call("save_pw", a0=0x1C0009)
        expect(text, "not saved again")
        call("save_clrkeys", d0=0x10201)                         # (SAVE_KEYS)
        expect(none, "not cleared by the keys")
    except (RuntimeError, ValueError, OSError) as e:
        bad.append(str(e))
    finally:
        j.p.kill()
    res[name] = bad, "written, read back, damaged, cleared"


def audit(name, opts, a, rom, out, res):
    log = os.path.join(out, name + ".txt")
    subprocess.run([JAGRUN, rom, "--frames", str(a.frames), "--audit", "--dev", "50", "--dirty-start", str(a.seed)] + opts,
                   cwd=out, stdout=open(log, "w"), stderr=subprocess.STDOUT)
    said = open(log, errors="replace").read()
    known = len(re.findall(r"Picture off centre: scaled object .* at \$0F0180,", said))   # the DIAG build's line of digits (OP_PERF)
    ok = "Silicon audit: %d kinds" % known in said and " 0 hardware bugs triggered" in said
    res[name] = [] if ok else ["see %s" % log], "%d fields" % a.frames


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"), help="symbols of --rom")
    ap.add_argument("--frames", type=int, default=600)
    ap.add_argument("--game", action="store_true")
    ap.add_argument("--seed", type=int, default=7)
    ap.add_argument("--out", default=os.path.join(PROJ, "work", "emucheck"))
    a = ap.parse_args()
    rom, out, syms = os.path.abspath(a.rom), os.path.abspath(a.out), symbols(a.map)
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(out)
    res = {}
    runs = [threading.Thread(target=session, args=(n, o, a, rom, out, syms, res))
            for n, o in (("ntsc", []), ("pal", ["--pal"]))]
    if not a.game:
        runs += [threading.Thread(target=audit, args=(n, o, a, rom, out, res))
                 for n, o in (("audit-ntsc", []), ("audit-pal", ["--pal"]))]
    if a.game:
        runs.append(threading.Thread(target=save, args=("save", a, rom, out, syms, res)))
    for t in runs:
        t.start()
    # no pad there without a Neuro API server: the logos only
    r = subprocess.run([VJ, "--data-dir", os.path.join(out, "vj_data"), "--headless", "--frames", "1200",
                        "--allow-blank", "--expect-ram", "%X=00" % (syms["fatal_code"] + 3), "--dump-frame", "vj",
                        rom], cwd=out, stdout=open(os.path.join(out, "vj.txt"), "w"), stderr=subprocess.STDOUT)
    res["vj"] = (["exit code %d, see vj.txt" % r.returncode] if r.returncode else []), "1200 frames"
    for t in runs:
        t.join()
    for n, (bad, what) in sorted(res.items()):
        print("%-10s %s (%s)" % (n, "FAIL: " + "; ".join(bad) if bad else "OK", what))
    shots = sorted(f for f in os.listdir(out) if f.endswith(".png"))
    subprocess.run([sys.executable, os.path.join(PROJ, "tools", "contact.py"), os.path.join(out, "sheet.png"),
                    "6"] + [os.path.join(out, f) for f in shots], check=True)
    print("pictures: %s" % os.path.join(out, "sheet.png"))
    sys.exit(1 if any(bad for bad, _ in res.values()) else 0)


if __name__ == "__main__":
    main()
