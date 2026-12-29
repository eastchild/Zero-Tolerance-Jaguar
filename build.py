"""Zero Tolerance (Jaguar) build.

python build.py            recompile the game code + assemble + cartridge -> build/zt.j64
python build.py --norecomp reuse build/gen (Jaguar side only)
python build.py --release  also copy it to ../output (replaces the previous one): once checked

Needs JagStudio (JAGSTUDIO = its buildfiles directory) and the original Mega Drive ROM
"Zero Tolerance (USA, Europe).md" in this directory or its parent (or ZT_MDROM).
"""
import glob
import hashlib
import os
import re
import shutil
import struct
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
JS = os.environ.get("JAGSTUDIO", r"D:\source_codes\jagstudio\buildfiles")
RMAC = os.path.join(JS, "bin", "rmac.exe")
RLN = os.path.join(JS, "bin", "rln.exe")
JINC = os.path.join(JS, "include")
BUILD = os.path.join(HERE, "build")
ROM_SHA1 = "d6d9733a619ba6be0dd76591d8dec621e4fdc17e"

PROG_BASE = 0x020000
IDENT_END = 0x020000
CART_PROG = 0x2100              # offset of the program image in the cartridge
CART_TEX = 0x100000             # wall texels x2 at $900000, 1 MB (mem.inc CART_TEX)
CART_TEXF = 0x0FF800            # their zero flags at $8FF800, 2 KB (mem.inc CART_TEXF)
TEX_BASE = 0x080000             # mem.inc: the program and its bss end below
CART_ZROM = 0x200000            # MD ROM copy at $A00000
CART_SIZE = 0x400000
# sound driver, patches, sequences and samples (read by the Z80 driver, snd.s): the relocation
# scan took some of their longs for pointers (patch bytes changed: wrong instrument levels)
SOUND_DATA = (0x058F78, 0x0AEE0A)


def find_rom():
    cands = [os.environ.get("ZT_MDROM", "")]
    for d in (HERE, os.path.dirname(HERE)):
        cands.append(os.path.join(d, "Zero Tolerance (USA, Europe).md"))
    for c in cands:
        if c and os.path.exists(c):
            data = open(c, "rb").read()
            if hashlib.sha1(data).hexdigest() != ROM_SHA1:
                sys.exit("%s is not the expected ROM (SHA-1 %s): the addresses used here are only valid for it"
                         % (c, ROM_SHA1))
            return c, data
    sys.exit("Mega Drive ROM not found (set ZT_MDROM)")


def run(cmd, cwd=None):
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    out = (r.stdout or "") + (r.stderr or "")
    if r.returncode != 0 or "Error" in out or "error" in out.lower().split("errors: 0")[0]:
        print(" ".join(cmd))
        print(out)
        if r.returncode != 0:
            sys.exit("failed")
    return out


def assemble(src, obj, extra=()):
    run([RMAC, "~oall", "-fb", "-i" + JINC, "-i" + os.path.join(HERE, "src"),
         "-l*" + obj[:-2] + ".lst", "-o", obj] + list(extra) + [src], cwd=os.path.join(HERE, "src"))


# Changes to the Mega Drive ROM data in the cartridge: (MD address, new bytes, why)
_COPYRIGHT = 0x116DBE           # copyright screen picture ($01CDEE -> $1F72): count, tile offset,
_CW = 40                        # width, height (40 x 28 cells), then the cell map
ROM_PATCHES = [
    # "Licensed by Sega Enterprises, Ltd.": map rows 22-24 -> tile 0 (blank)
    (_COPYRIGHT + 8 + (22 * _CW * 2), bytes(3 * _CW * 2), "no Sega licence line on the Jaguar"),
]
# Briefing picture (man in the monitor): the original's last 3 cell columns do not join the rest
_BT, _BMAP = 0xCD47A, 0xD54BA   # tiles (32 bytes each), map (tile - 1, 40 x 28 cells)
_bt = lambda t, row, px: (_BT + t * 32 + row * 4, bytes.fromhex(px), "briefing picture: joint on the right")
_EDGE = "77777777" * 3 + "78787878" + "87878787" + "22222222" * 3     # the desk's edge (lines 168-175)
_FRONT = "22222222" * 2 + "72727272" + "77777777" * 5                 # and below it (176-183)
ROM_PATCHES += [_bt(t, 0, px) for t, px in ((0x31B, _EDGE), (0x31C, _EDGE), (0x338, _FRONT), (0x339, _FRONT))]
ROM_PATCHES += [_bt(t, 0, "77777777" * 2) for t in (0x35F, 0x360, 0x361)]
ROM_PATCHES += [_bt(t, 7, "22222222") for t in (0x2FB, 0x2FC)]        # same height on the left of the joint
ROM_PATCHES += [(_BMAP + (y * 40 + x) * 2, (t - 1).to_bytes(2, "big"), "briefing picture: tiles shared with the left")
                for y, x, t in ((21, 39, 0x31C), (22, 37, 0x338))]
# half a post cut by the joint (cell column 37, rows 3-18, its 4 left pixels)
ROM_PATCHES += [_bt(t, row, "2222") for t in (0x8D, 0xB4, 0xDB, 0x102, 0x128, 0x14E, 0x174, 0x19A, 0x1C1, 0x1E6, 0x20D,
                                              0x234, 0x27D, 0x2A2, 0x2C5) for row in range(8)]


def apply_patches(md):
    rom = bytearray(md)
    for a, data, why in ROM_PATCHES:
        rom[a:a + len(data)] = data
    print("rom patches: %d" % len(ROM_PATCHES))
    return bytes(rom)


def apply_relocs(md):
    """Pointers in MD ROM data (tools/recomp/relocs_*.txt) -> Jaguar addresses."""
    rom = bytearray(md)
    sys.path.insert(0, os.path.join(HERE, "tools", "recomp"))
    import config
    n = 0
    for a, kind in sorted(config.load_data_relocs(md).items()):
        if SOUND_DATA[0] <= a < SOUND_DATA[1]:
            continue                    # the Z80 driver's data: no 68000 pointer there
        v = struct.unpack(">I", rom[a:a + 4])[0]
        t = v & 0xFFFFFF
        if kind == "ram":
            nv = 0x1F0000 + (t & 0xFFFF)
        elif kind == "rom":
            nv = t if t < config.IDENT_DATA else 0xA00000 + t   # (blocks near IDENT_END: cart)
        else:
            continue                    # code pointers stay MD addresses (hal_dispatch)
        rom[a:a + 4] = struct.pack(">I", nv)
        n += 1
    print("data relocations: %d" % n)
    return bytes(rom)


def main():
    os.makedirs(BUILD, exist_ok=True)
    rompath, md = find_rom()
    if "--norecomp" not in sys.argv:
        covs = sorted(glob.glob(os.path.join(HERE, "analysis", "coverage", "*.txt")))
        if not covs:                    # (the recompiler would silently leave code out)
            sys.exit("no execution traces in analysis/coverage (tools/mame/covrun.py)")
        r = subprocess.run([sys.executable, "-I", os.path.join(HERE, "tools", "recomp", "recomp.py"),
                            rompath, os.path.join(BUILD, "gen")] + covs)
        if r.returncode:
            sys.exit("recompiler failed")
    # Z80 sound driver translated to 68000 code (tools/z80recomp.py, needs the z80dis package)
    os.makedirs(os.path.join(BUILD, "gen"), exist_ok=True)
    r = subprocess.run([sys.executable, os.path.join(HERE, "tools", "z80recomp.py"), rompath,
                        os.path.join(BUILD, "gen", "zs_code.s")])
    if r.returncode:
        sys.exit("Z80 translation failed")
    # wall textures (tools/assets/textures.py)
    sys.path.insert(0, os.path.join(HERE, "tools", "assets"))
    import textures
    # smoothed x2 bank (Scale2x, a few seconds): kept in build/ while textures.py does not change
    t2 = os.path.join(BUILD, "tex2.bin")
    if os.path.exists(t2) and os.path.getmtime(t2) > os.path.getmtime(textures.__file__):
        b = open(t2, "rb").read()
        texf, tex = b[:0x800], b[0x800:]
    else:
        texf, tex = textures.bank2(md)
        os.makedirs(BUILD, exist_ok=True)
        open(t2, "wb").write(texf + tex)
    # test build (tools/fbcmp.py): ZT_TEST=1, every 2D line drawn twice (two renderers), no 3D sprites
    test_opts = ["-dZT_TEST=1"] if os.environ.get("ZT_TEST") else []
    if os.environ.get("ZT_TEST") and (os.environ.get("ZT_REFTILE") or os.environ.get("ZT_REFREF")):
        test_opts.append("-dZT_REFTILE=1")      # 2D tile renderer test (tools/fbcmp.py --2d --tile)
    if os.environ.get("ZT_TEST") and os.environ.get("ZT_REFREF"):
        test_opts.append("-dZT_REFREF=1")       # its control run (--tile --control)
    if os.environ.get("ZT_AUTOPLAY"):
        test_opts.append("-dZT_AUTOPLAY=1")     # Start pressed by the program (BigPEmu tests)
    if os.environ.get("ZT_NOLAYERS"):
        test_opts.append("-dZT_NOLAYERS=1")     # 2D tile renderer only (comparisons)
    if os.environ.get("ZT_SPRGPU"):
        test_opts.append("-dZT_SPRGPU=1")       # sprites drawn by the GPU (no sprite cache)
    if os.environ.get("ZT_SNDLOG"):
        test_opts.append("-dZT_SNDLOG=1")       # sound test: YM / PSG writes logged at SNDLOG
    if os.environ.get("ZT_NOSND"):
        test_opts.append("-dZT_NOSND=1")        # the DSP synthesizer not started (its cost)
    if os.environ.get("ZT_SAVETEST"):
        test_opts.append("-dZT_SAVETEST=1")     # EEPROM test: the clear keys save "TESTPASS9"
    if os.environ.get("ZT_SPRPIX"):
        test_opts.append("-dZT_SPRPIX=1")       # sprite blits pixel by pixel
    if os.environ.get("ZT_FILLALL"):
        test_opts.append("-dZT_FILLALL=1")      # background always filled (no opaque layer copy)
    if os.environ.get("ZT_ORIGRAYS"):
        test_opts.append("-dZT_ORIGRAYS=1")     # the game's own ray loop (tools/viewcheck.py; also recomp/config.py)
    if os.environ.get("ZT_NODCOMP"):
        test_opts.append("-dZT_NODCOMP=1")      # transparent layers merged by the GPU
    # diagnostic build for console testers (src/diag.s): ZT_DIAG=1
    diag = bool(os.environ.get("ZT_DIAG"))
    if diag:
        test_opts.append("-dZT_DIAG=1")
    # GPU programs: assembled and linked on their own at $F03000, included with .incbin
    for name in ("gpu2d", "gpu3d"):
        obj = os.path.join(BUILD, name + ".o")
        assemble(name + "_main.s", obj, test_opts)
        run([RLN, "-z", "-n", "-rq", "-a", "f03000", "x", "x", "-o", os.path.join(BUILD, name + ".bin"), obj])
        size = os.path.getsize(os.path.join(BUILD, name + ".bin"))
        if name == "gpu2d":             # resident part + overlays (gpu.s header: resident longs)
            res = struct.unpack(">I", open(os.path.join(BUILD, name + ".bin"), "rb").read()[12:16])[0] * 4
            print("%s: %d bytes resident, %d with the overlays" % (name, res, size))
            size = res
        else:
            print("%s: %d bytes" % (name, size))
        if size > 0xFF8:
            sys.exit("%s does not fit in the GPU local RAM" % name)
    # DSP program (the sound synthesizer), linked at $F1B000, included with .incbin
    subprocess.run([sys.executable, os.path.join(HERE, "tools", "dsptab.py"),
                    os.path.join(BUILD, "gen", "dsp_tab.s"), os.path.join(BUILD, "gen", "dsp_ext.s")], check=True)
    assemble("dsp.s", os.path.join(BUILD, "dsp.o"))
    run([RLN, "-z", "-n", "-rq", "-a", "f1b000", "x", "x", "-o", os.path.join(BUILD, "dsp.bin"),
         os.path.join(BUILD, "dsp.o")])
    size = os.path.getsize(os.path.join(BUILD, "dsp.bin"))
    print("dsp: %d bytes (code and tables; state after them)" % size)
    if size > 0x1F00:
        sys.exit("the DSP program does not fit in its local RAM")
    # program
    assemble("main.s", os.path.join(BUILD, "main.o"), test_opts)
    out = run([RLN, "-z", "-n", "-rq", "-m", "-l", "-a", "%x" % PROG_BASE, "x", "x",
               "-o", os.path.join(BUILD, "main.bin"), os.path.join(BUILD, "main.o")])
    open(os.path.join(BUILD, "main.map"), "w").write(out)
    prog = open(os.path.join(BUILD, "main.bin"), "rb").read()
    print("program: %d bytes at $%06X-$%06X" % (len(prog), PROG_BASE, PROG_BASE + len(prog)))
    m = re.search(r"_BSS_E\s+G\s+([0-9A-Fa-f]{8})", out)
    if not m or int(m.group(1), 16) > TEX_BASE:
        sys.exit("program + bss overlap the texture bank (mem.inc TEX_BASE)")
    print("program + bss end at $%s" % m.group(1)[2:])
    if os.environ.get("ZT_SNDLOG") and int(m.group(1), 16) > 0x070000:
        sys.exit("program + bss overlap the sound log (mem.inc SNDLOG)")
    # boot stub
    assemble("boot.s", os.path.join(BUILD, "boot.o"))
    run([RLN, "-z", "-n", "-rq", "-a", "802000", "x", "x", "-o", os.path.join(BUILD, "boot.bin"),
         os.path.join(BUILD, "boot.o")])
    boot = bytearray(open(os.path.join(BUILD, "boot.bin"), "rb").read())
    i = boot.find(b"ZTIM")
    assert i > 0 and boot.count(b"ZTIM") == 1, "img_size marker"
    boot[i:i + 4] = struct.pack(">I", len(prog))
    assert len(boot) <= CART_PROG - 0x2000
    # cartridge
    cart = bytearray(b"\xff" * CART_SIZE)
    univ = open(os.path.join(JINC, "Univ.bin"), "rb").read()
    cart[0:len(univ)] = univ
    cart[0x2000:0x2000 + len(boot)] = boot
    assert CART_PROG + len(prog) <= CART_ZROM
    cart[CART_PROG:CART_PROG + len(prog)] = prog
    assert CART_PROG + len(prog) <= CART_TEXF and len(texf) == 0x800 and len(tex) == 0x100000
    cart[CART_TEXF:CART_TEXF + len(texf)] = texf
    cart[CART_TEX:CART_TEX + len(tex)] = tex
    zrom = apply_relocs(apply_patches(md))
    cart[CART_ZROM:CART_ZROM + len(zrom)] = zrom
    j64 = os.path.join(BUILD, "zt.j64")
    open(j64, "wb").write(cart)
    print("cartridge: %s" % j64)
    if "--release" in sys.argv:
        if [o for o in test_opts if "ZT_DIAG" not in o]:
            sys.exit("not released: test build (%s)" % " ".join(test_opts))
        outdir = os.path.join(os.path.dirname(HERE), "output")
        os.makedirs(outdir, exist_ok=True)
        name = "Zero Tolerance (Jaguar)%s.j64" % (" DIAG" if diag else "")
        shutil.copy(j64, os.path.join(outdir, name))
        print("released: %s" % name)


if __name__ == "__main__":
    main()
