"""The game's 7 songs, each played alone by the Jaguar's driver and DSP (jagrun) and by the Mega Drive (MAME): distance
of the two sounds (wavcmp.py). Fails above LIMIT.

usage: python tools/songcheck.py [--rom build/zt.j64] [--map build/main.map] [--songs 0,1,2,3,5,7,8]
About a minute, 4 songs at a time. The recordings stay in work/songs (jag_N.wav, md_N.wav: listen to them); those of
the Mega Drive are made once. The test ROMs have a stub in place of the 3D GPU program: it blocks the game's own sound
commands and sends the song's.
"""
import argparse
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
sys.path[:0] = [PROJ, HERE]
from build import CART_PROG, PROG_BASE, RMAC, find_rom                      # noqa: E402
from emucheck import JAGRUN                                                 # noqa: E402
from jagrun import MAME, symbols                                            # noqa: E402
import wavcmp                                                               # noqa: E402

SONGS = {0: 128, 1: 82, 2: 128, 3: 120, 5: 128, 7: 134, 8: 124}             # tempo (the game's table, $C5EB4)
SECS = 16
LIMIT = 5.5         # dB; measured 1.8 to 4.7 (4.0 to 8.7 before the output stage of dsp.s). The same notes a frame
#                     later: 1.7
OUT = os.path.join(PROJ, "work", "songs")
STUB = """	.68000
	.org	{stub}
	movem.l	d0-d2/a0-a2,-(a7)
	lea	count(pc),a0
	addq.w	#1,(a0)
	move.w	(a0),d0
	lea	stop(pc),a1
	cmpi.w	#300,d0
	bne.s	.play
	move.l	#$4E714E71,{index}		; the game's commands: never seen by the driver
	move.l	#$4E714E71,{index}+4
	bra.s	put
.play:	lea	song(pc),a1
	cmpi.w	#360,d0
	bne.s	done
put:	lea	{z80ram},a2
	moveq	#0,d1
	move.b	$36(a2),d1
.byte:	andi.w	#63,d1
	move.w	(a1)+,d2
	bmi.s	.end
	lea	$1B40(a2),a0
	move.b	d2,(a0,d1.w)
	addq.w	#1,d1
	bra.s	.byte
.end:	move.b	d1,$36(a2)
done:	movem.l	(a7)+,d0-d2/a0-a2
	tst.b	{snd_on}
	jmp	{snd_vbl}+6
count:	dc.w	0
stop:	dc.w	255,22,-1
song:	dc.w	255,5,{tempo},255,16,{song},-1
"""


def test_rom(rom, s, n):
    """the ROM with the stub called by snd_vbl (in place of its first instruction: tst.b snd_on)"""
    at = lambda name: s[name] - PROG_BASE + CART_PROG
    r = bytearray(rom)
    i = at("snd_vbl")
    if r[i:i + 6] != b"\x4A\x39" + s["snd_on"].to_bytes(4, "big"):
        sys.exit("snd_vbl does not start with tst.b snd_on")
    idx = rom.index(bytes.fromhex("48504EB9"), at("zt_0C5CF0"), at("zt_0C5CF0") + 60)   # pea (a0), jsr hal_wr_b
    f = os.path.join(OUT, "stub%d" % n)
    open(f + ".s", "w").write(STUB.format(stub=s["gpu3d_image"], index=idx - CART_PROG + PROG_BASE, z80ram=s["z80ram"],
                                          snd_on=s["snd_on"], snd_vbl=s["snd_vbl"], tempo=SONGS[n], song=n))
    subprocess.run([RMAC, "-fr", "-o", f + ".bin", f + ".s"], check=True, stdout=subprocess.DEVNULL)
    code = open(f + ".bin", "rb").read()
    r[i:i + 6] = b"\x4E\xF9" + s["gpu3d_image"].to_bytes(4, "big")
    r[at("gpu3d_image"):at("gpu3d_image") + len(code)] = code
    open(os.path.join(OUT, "jag_%d.j64" % n), "wb").write(r)


def mega_drive(n):
    """-> its recording, where the song starts (seconds)"""
    f = os.path.join(OUT, "md_%d" % n)
    if not os.path.exists(f + ".txt"):
        r = subprocess.run([MAME, "genesis", "-cart", find_rom()[0], "-video", "none", "-sound", "none", "-nothrottle",
                            "-wavwrite", f + ".wav", "-skip_gameinfo", "-seconds_to_run", "120", "-autoboot_delay", "0",
                            "-autoboot_script", os.path.join(HERE, "mame", "song.lua"), "-nvram_directory", f,
                            "-cfg_directory", f], cwd=os.path.dirname(MAME), capture_output=True, text=True,
                           env=dict(os.environ, ZT_SONG="%d %d %d" % (n, SONGS[n], SECS + 2)))
        m = re.search(r"^start \d+", r.stdout, re.M)
        if not m:
            raise RuntimeError("Mega Drive, song %d: %s" % (n, (r.stdout + r.stderr)[-300:]))
        open(f + ".txt", "w").write(m.group())
    return f + ".wav", int(open(f + ".txt").read().split()[1]) / 1000


def check(n):
    wav, start = mega_drive(n)
    jag = os.path.join(OUT, "jag_%d" % n)
    subprocess.run([JAGRUN, jag + ".j64", "--super", "--frames", str(440 + SECS * 60), "--wav", jag + ".wav"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    (j, rj), (m, rm) = wavcmp.load(jag + ".wav"), wavcmp.load(wav)
    d, gain = wavcmp.distance(j, rj, m[int(start * rm):], rm, 7.2, SECS - 1)     # (the stub's 360 VBlanks, from the boot)
    print("song %d: %.1f dB from the Mega Drive%s, louder by %.1f dB" % (n, d, " (WRONG)" if d > LIMIT else "", -gain),
          flush=True)
    return d <= LIMIT


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"))
    ap.add_argument("--songs", default=",".join(map(str, SONGS)))
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    songs, rom, s = [int(x) for x in a.songs.split(",")], open(a.rom, "rb").read(), symbols(a.map)
    for n in songs:
        test_rom(rom, s, n)
    with ThreadPoolExecutor(4) as pool:
        ok = all(list(pool.map(check, songs)))
    print("songs:", "OK" if ok else "WRONG")
    sys.exit(not ok)


if __name__ == "__main__":
    main()
