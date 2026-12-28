"""Bit-exact check of the 2D (VDP) renderer. (The 3D one: tools/r3dcheck.py.)

usage: python tools/fbcmp.py [--frames N] [--tile [--control]]

A test build (ZT_TEST=1, work/zt_gputest.j64; the normal build is restored afterwards) draws every line
twice (reference pixel by pixel, then the fast paths) and the GPU compares them (gpu.s, G2T_LINES /
G2T_BAD); default frames 4300 (logos, title, intro, menus, briefing). The game waits while a 2D frame
is drawn (gpuctl.s frame_start), so the VRAM does not change under it: no line may differ. The last
differing line is kept (gpu.s G2T_SCR: fast paths +320, reference +640) with a log of the others
(G2T_LOG: frame << 16 | y, first long << 8 | last long, destination, reference OR).
--control: also the reference against itself (ZT_REFREF), which must give 0 as well.
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
WORK = os.path.join(PROJ, "work")
OUT = os.path.join(WORK, "fbcmp")


def test_build(env, rom):
    """Build with env, copy the ROM and its map to rom; build/ holds the normal build again, whatever happens."""
    build = [sys.executable, os.path.join(PROJ, "build.py"), "--norecomp"]
    try:
        subprocess.run(build, env=env, check=True, stdout=subprocess.DEVNULL)
        shutil.copy(os.path.join(PROJ, "build", "zt.j64"), rom)
        shutil.copy(os.path.join(PROJ, "build", "main.map"), rom[:-4] + ".map")
    finally:
        subprocess.run(build, check=True, stdout=subprocess.DEVNULL)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frames", type=int, default=4300)
    ap.add_argument("--2d", action="store_true", help="(the only mode left)")
    ap.add_argument("--control", action="store_true", help="--tile: also the reference against itself")
    ap.add_argument("--tile", action="store_true", help="the tile renderer's own test (ZT_REFTILE)")
    args = ap.parse_args()
    env = dict(os.environ, ZT_TEST="1")
    if args.tile:
        env["ZT_REFTILE"] = "1"
    rom = os.path.join(WORK, "zt_gputest.j64")
    test_build(env, rom)
    script = open(os.path.join(HERE, "explore_script.txt")).read().strip()
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    def run2d(romfile, out):
        subprocess.run([sys.executable, os.path.join(HERE, "jagrun.py"), "--rom", romfile,
                        "--map", romfile[:-4] + ".map", "--frames", str(args.frames), "--script", script,
                        "--peek", "fatal_code", "--dump", "F03FE0:10,1C0000:1400", "--out", out], check=True,
                       stdout=subprocess.DEVNULL)
        lines, bad, y, nlay = struct.unpack(">IIII", open(os.path.join(out, "dump_F03FE0.bin"), "rb").read())
        fatal = struct.unpack(">I", open(os.path.join(out, "fatal_code.bin"), "rb").read())[0]
        return lines, bad, y, fatal, nlay
    lines, bad, y, fatal, nlay = run2d(rom, OUT)
    ok = lines and not bad and not fatal
    what = "tile renderer, pixel by pixel vs fast paths" if args.tile else \
        "layers vs tiles, %d frames from the layers" % (lines // 224)
    print("2D (%s) lines compared: %d, differing: %d%s: %s" % (
        what, lines, bad, ("; FATAL %08X" % fatal) if fatal else "", "OK" if ok else "DIFFER"))
    if bad and not args.tile:
        print("last differing line: %d" % y)
    if bad and args.tile:           # last differing line: fast paths, then reference; the log
        sc = open(os.path.join(OUT, "dump_1C0000.bin"), "rb").read()
        fast, ref = sc[320:640], sc[640:960]
        xs = [x for x in range(320) if ref[x] != fast[x]]
        print("last difference: line %d, x %s, ref %s, fast %s" % (
            y, xs[:12], ref[xs[0]:xs[0] + 8].hex() if xs else "", fast[xs[0]:xs[0] + 8].hex() if xs else ""))
        n = struct.unpack(">I", sc[1020:1024])[0]
        for k in range(max(0, n - 256), n)[-8:]:
            fy, fl, _, _ = struct.unpack(">4I", sc[1024 + (k & 255) * 16:1040 + (k & 255) * 16])
            print("  frame %d line %d longs %d-%d" % (fy >> 16, fy & 0xFFFF, fl >> 8, fl & 255))
    if args.control and args.tile:  # the reference against itself
        env = dict(os.environ, ZT_TEST="1", ZT_REFREF="1")
        crom = os.path.join(WORK, "zt_refref.j64")
        test_build(env, crom)
        clines, cbad, _, _, _ = run2d(crom, OUT + "_control")
        print("control (reference against itself): %d lines, %d differing" % (clines, cbad))
        ok = ok and not cbad
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
