"""The game's sounds, played alone by the Jaguar's driver and DSP (jagrun) and by the Mega Drive (MAME), with the
commands the game sends:
  the 7 songs: distance of the two sounds (wavcmp.py), fails above LIMIT;
  --sounds: the 155 effects and voices of the game's table ($C5EB4): level of each against the Mega Drive's, a song
    being 0 dB; fails when one is too loud, too weak or silent, or when songs, explosions and voices together saturate.

usage: python tools/songcheck.py [--sounds] [--rom build/zt.j64] [--map build/main.map] [--songs 0,1,2,3,5,7,8]
About a minute (--sounds: two), 4 emulators at a time. The recordings stay in work/songs (jag_*.wav, md_*.wav: listen
to them); those of the Mega Drive are made again only when the commands change. The test ROMs have a stub in place
of the 3D GPU program and the commands at the end of the cartridge; the game's own sound commands are blocked.
"""
import argparse
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
sys.path[:0] = [PROJ, HERE]
from build import CART_PROG, PROG_BASE, RMAC, find_rom                      # noqa: E402
from emucheck import JAGRUN                                                 # noqa: E402
from jagrun import MAME, symbols                                            # noqa: E402
import wavcmp                                                               # noqa: E402

SONGS = {0: 128, 1: 82, 2: 128, 3: 120, 5: 128, 7: 134, 8: 124}             # tempo (the game's table)
SECS = 16
LIMIT = 5.5         # dB; measured 1.8 to 4.6 (4.0 to 8.7 before the output stage of dsp.s). The same notes a frame
#                     later: 1.7
SLOT = 100          # frames per sound
VOICE, EFFECT = 1.5, 6.5    # dB; measured: voices -0.6 to 1.2; effects -3.8 to 3.0, two clicks of 10 ms (101, 102) 5.9
START = 7.2         # seconds from the boot to frame 0 in jagrun (VBlank 360)
LIST = 0x3F0000     # free end of the cartridge
OUT = os.path.join(PROJ, "work", "songs")
BUILD = []          # the ROM, its symbols
STUB = """	.68000
	.org	{stub}
	movem.l	d0-d2/a0-a2,-(a7)
	lea	count(pc),a0
	addq.w	#1,(a0)
	move.w	(a0)+,d0
	cmpi.w	#300,d0
	bne.s	.next
	move.l	#$4E714E71,{index}		; the game's commands: never seen by the driver
	move.l	#$4E714E71,{index}+4
.next:	movea.l	(a0),a1
	cmp.w	(a1)+,d0
	bne.s	.done
	lea	{z80ram}+$1B40,a2
	moveq	#0,d1
	move.b	{z80ram}+$36,d1
.byte:	andi.w	#63,d1
	move.w	(a1)+,d2
	bmi.s	.end
	move.b	d2,(a2,d1.w)
	addq.w	#1,d1
	bra.s	.byte
.end:	move.b	d1,{z80ram}+$36
	move.l	a1,(a0)
.done:	movem.l	(a7)+,d0-d2/a0-a2
	tst.b	{snd_on}
	jmp	{snd_vbl}+6
count:	dc.w	0
	dc.l	{list}
"""


def effect(t):
    k, n, p = t                 # as $C615A: 1 an instrument and its note on channel 13; 2, 3 a sample on channel 15
    return [255, 2, 13, n, 255, 0, 13, p] if k == 1 else [255, 26, 15, 4, 255, 0, 15, n]


def song(n):
    return [255, 5, SONGS[n], 255, 16, n]


def test_rom(name, events):
    """the ROM with the stub called by snd_vbl (in place of its first instruction: tst.b snd_on)"""
    rom, s = BUILD
    at = lambda sym: s[sym] - PROG_BASE + CART_PROG
    r = bytearray(rom)
    i = at("snd_vbl")
    if r[i:i + 6] != b"\x4A\x39" + s["snd_on"].to_bytes(4, "big"):
        sys.exit("snd_vbl does not start with tst.b snd_on")
    idx = rom.index(bytes.fromhex("48504EB9"), at("zt_0C5CF0"), at("zt_0C5CF0") + 60)   # pea (a0), jsr hal_wr_b
    f = os.path.join(OUT, "stub_" + name)
    open(f + ".s", "w").write(STUB.format(stub=s["gpu3d_image"], index=idx - CART_PROG + PROG_BASE, z80ram=s["z80ram"],
                                          snd_on=s["snd_on"], snd_vbl=s["snd_vbl"], list=0x800000 + LIST))
    subprocess.run([RMAC, "-fr", "-o", f + ".bin", f + ".s"], check=True, stdout=subprocess.DEVNULL)
    code = open(f + ".bin", "rb").read()
    r[i:i + 6] = b"\x4E\xF9" + s["gpu3d_image"].to_bytes(4, "big")
    r[at("gpu3d_image"):at("gpu3d_image") + len(code)] = code
    data = b"".join(np.array([t] + b + [-1], ">i2").tobytes()
                    for t, b in [(300, [255, 22])] + [(t + 360, b) for t, b in events]) + bytes(2)
    if set(r[LIST:LIST + len(data)]) != {255}:
        sys.exit("the end of the cartridge is not free")
    r[LIST:LIST + len(data)] = data
    open(os.path.join(OUT, "jag_%s.j64" % name), "wb").write(r)


def record(name, events, frames):
    """both machines -> (samples, rate, time of frame 0) for each: Jaguar, Mega Drive"""
    jag, md = os.path.join(OUT, "jag_" + name), os.path.join(OUT, "md_" + name)
    text = "".join("%d %s\n" % (t, " ".join(map(str, b))) for t, b in events) + "%d\n" % frames
    if not os.path.exists(md + ".txt") or open(md + ".txt").read().partition("\n")[2] != text:
        open(md + ".ev", "w").write(text)
        r = subprocess.run([MAME, "genesis", "-cart", find_rom()[0], "-video", "none", "-sound", "none", "-nothrottle",
                            "-wavwrite", md + ".wav", "-skip_gameinfo", "-seconds_to_run", "300", "-autoboot_delay", "0",
                            "-autoboot_script", os.path.join(HERE, "mame", "song.lua"), "-nvram_directory", md,
                            "-cfg_directory", md], cwd=os.path.dirname(MAME), capture_output=True, text=True,
                           env=dict(os.environ, ZT_EVENTS=md + ".ev"))
        m = re.search(r"^start \d+", r.stdout, re.M)
        if not m:
            raise RuntimeError("Mega Drive, %s: %s" % (name, (r.stdout + r.stderr)[-300:]))
        open(md + ".txt", "w").write(m.group() + "\n" + text)
    test_rom(name, events)
    subprocess.run([JAGRUN, jag + ".j64", "--super", "--frames", str(440 + frames), "--wav", jag + ".wav"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    start = int(open(md + ".txt").readline()[6:]) / 1000
    return wavcmp.load(jag + ".wav") + (START,), wavcmp.load(md + ".wav") + (start,)


def check_song(n):
    (j, rj, t), (m, rm, start) = record("%d" % n, [(0, song(n))], SECS * 60)
    d, gain = wavcmp.distance(j, rj, m[int(start * rm):], rm, t, SECS - 1)
    print("song %d: %.1f dB from the Mega Drive%s, louder by %.1f dB" % (n, d, " (WRONG)" if d > LIMIT else "", -gain),
          flush=True)
    return d <= LIMIT


def level(s, r, t, secs):
    """dB, 80 to 9000 Hz"""
    x = s[int(t * r):int((t + secs) * r)]
    f, hz = np.abs(np.fft.rfft(x)) ** 2, np.fft.rfftfreq(len(x), 1 / r)
    return 10 * np.log10(f[(hz > 80) & (hz < 9000)].sum() / len(x) / r + 1e-9)


def sounds_events(part, table):
    """4 s of song 0, then the part's sounds, one per SLOT; the last part ends with everything at once"""
    events, t = [(0, song(0)), (240, [255, 22])], 300
    for i in part:
        events += [(t, effect(table[i])), (t + SLOT - 10, [255, 22])]
        t += SLOT
    return events, t


def check_sounds(k, part, table):
    events, frames = sounds_events(part, table)
    both = record("sounds%d" % k, events, frames)
    ref, ok = [level(s, r, t, 3.5) for s, r, t in both], True
    for q, i in enumerate(part):
        a = [level(s, r, t + (300 + q * SLOT) / hz - .03, (SLOT - 8) / 60) - z
             for (s, r, t), hz, z in zip(both, (60.054, 59.92), ref)]
        d, limit = a[0] - a[1], EFFECT if table[i][0] == 1 else VOICE
        empty = a[1] + ref[1] < 0                               # (2 samples of 0 bytes, on both machines)
        bad = not empty and abs(d) > limit
        ok = ok and not bad
        print("sound %3d (%s): %s" % (i, "effect" if table[i][0] == 1 else "voice",
                                      "empty" if empty else "%+.1f dB%s" % (d, " (WRONG)" if bad else "")))
    return ok


def check_mix(table):
    """each song with the loudest effects and voices on top: hardly any saturation"""
    events, t = [], 0
    for n in SONGS:
        events.append((t, song(n)))
        for u, i in ((60, 117), (75, 24), (120, 118), (125, 28), (180, 125), (182, 24)):
            events.append((t + u, effect(table[i])))
        events.append((t + 290, [255, 22]))
        t += 300
    (j, _, _), _ = record("mix", events, t)
    share = 100 * (np.abs(j) >= 32767).mean()
    print("songs, explosions and voices together: %.2f %% of the samples clipped%s" %
          (share, " (WRONG)" if share > .3 else ""))
    return share <= .3                                          # (measured: 0.08; 1.92 before the clip per channel)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sounds", action="store_true")
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--map", default=os.path.join(PROJ, "build", "main.map"))
    ap.add_argument("--songs", default=",".join(map(str, SONGS)))
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    BUILD[:] = open(a.rom, "rb").read(), symbols(a.map)
    md = open(find_rom()[0], "rb").read()
    table = [tuple(md[x:x + 3]) for x in range(0xC5EB4, 0xC609A, 3)]
    if a.sounds:
        todo = [i for i, x in enumerate(table) if x[0] and x not in table[:i]]
        jobs = [(check_sounds, (k, todo[k::4], table)) for k in range(4)] + [(check_mix, (table,))]
    else:
        jobs = [(check_song, (int(x),)) for x in a.songs.split(",")]
    with ThreadPoolExecutor(4) as pool:
        ok = all(list(pool.map(lambda f: f[0](*f[1]), jobs)))
    print("sounds:" if a.sounds else "songs:", "OK" if ok else "WRONG")
    sys.exit(not ok)


if __name__ == "__main__":
    main()
