"""Drive the JagMCP emulator (D:\\source_codes\\JagMCP-v0.1.7-windows-x64, cycle-exact from the
Jaguar's netlists) over its JSON-lines protocol: the Jaguar build is booted with the BIOS, run by
steps of frames; after each step the DSP's PC is checked (it must stay in its local RAM).
When it leaves it, or at the end, the DSP's last instructions and registers and a screenshot are
written. The BIOS logo takes the first ~500 frames: use --frames 900 at least (3-4 minutes).

usage: python tools/jmcp.py [--rom build/zt.j64] [--frames N] [--step 5] [--out work/jmcp]
"""
import argparse
import json
import os
import socket
import subprocess
import time

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)
JMCP = os.environ.get("JAGMCP", r"D:\source_codes\JagMCP-v0.1.7-windows-x64\jagmcp-cli.exe")
BIOS = os.environ.get("JAGBIOS", r"D:\source_codes\convert_room\Wacky Races\tools\jagroms\jaguar\jagboot.rom")


class Client:
    def __init__(self, port):
        for _ in range(100):
            try:
                self.s = socket.create_connection(("127.0.0.1", port))
                break
            except OSError:
                time.sleep(0.1)
        self.f = self.s.makefile("rwb")
        self.n = 0

    def call(self, method, **params):
        self.n += 1
        self.f.write((json.dumps({"id": self.n, "method": method, "params": params}) + "\n").encode())
        self.f.flush()
        r = json.loads(self.f.readline())
        if not r.get("ok", True):
            raise RuntimeError("%s: %s" % (method, r))
        return r.get("result")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", default=os.path.join(PROJ, "build", "zt.j64"))
    ap.add_argument("--frames", type=int, default=1500)
    ap.add_argument("--step", type=int, default=5)
    ap.add_argument("--out", default=os.path.join(PROJ, "work", "jmcp"))
    ap.add_argument("--port", type=int, default=7710)
    ap.add_argument("--wav", default="", help="record the sound from frame --wav-from on")
    ap.add_argument("--wav-from", type=int, default=0)
    ap.add_argument("--fine", type=int, default=0, help="from this frame on, check every --cycles")
    ap.add_argument("--cycles", type=int, default=1000)
    ap.add_argument("--sp", type=lambda x: int(x, 0), default=0,
                    help="expected DSP bank 0 r31 between interrupts (stop when it differs)")
    ap.add_argument("--sp-from", type=int, default=0, help="frame from which --sp is checked")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    p = subprocess.Popen([JMCP, "--server", "tcp:%d" % a.port], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL)
    try:
        c = Client(a.port)
        c.call("emu.load", args=["--m68k", "--bios", BIOS, "--cart", os.path.abspath(a.rom)])
        frame = 0
        rec = False
        bad = None
        while frame < a.frames:
            if a.wav and not rec and frame >= a.wav_from:
                c.call("audio.capture_start", path=os.path.abspath(a.wav))
                rec = True
            if a.fine and frame >= a.fine:      # from there, by steps of a.cycles DSP cycles
                c.call("emu.run_cycles", count=a.cycles)
            else:
                c.call("emu.run_frames", count=a.step, timeout_cycles=2000000000)
                frame += a.step
            st = c.call("cpu.get_state", cpu="dsp")
            pc = st["pc"]
            if (st["control"] & 1) and not (0xF1B000 <= pc < 0xF1D000):
                bad = frame
                break
            sp = st["registers"][31] & 0xFFFFFFFF    # bank 0 r31: the interrupt stack
            if a.sp and (st["control"] & 1) and not (st["flags"] & 8) and sp != a.sp and frame >= a.sp_from:
                print("frame %d: interrupt stack %08X (expected %08X)" % (frame, sp, a.sp))
                bad = frame
                break
            if a.fine and frame >= a.fine and c.call("emu.status")["frame"] >= a.frames:
                break
        if rec:
            print("wav:", c.call("audio.capture_stop"))
        st = c.call("cpu.get_state", cpu="dsp")
        print("frame %d: DSP pc %06X%s" % (frame, st["pc"], "  <-- left its RAM" if bad else ""))
        regs = st["registers"]
        with open(os.path.join(a.out, "dsp_state.txt"), "w") as f:
            f.write("pc %06X flags %08X ctrl %08X\n" % (st["pc"], st["flags"], st["control"]))
            for b in range(2):
                f.write("bank %d\n" % b)
                for i in range(32):
                    f.write("r%-2d %08X%s" % (i, regs[b * 32 + i] & 0xFFFFFFFF, "\n" if i % 4 == 3 else "  "))
            for t in c.call("debug.trace", cpu="dsp", count=1024):
                f.write("%06X %10d %s\n" % (t["pc"], t["cycle"], t["text"]))
        c.call("video.screenshot", path=os.path.abspath(os.path.join(a.out, "shot.png")))
        print("diagnostics:", c.call("debug.diagnostics"))
        print("written: %s" % os.path.join(a.out, "dsp_state.txt"))
    finally:
        p.kill()


if __name__ == "__main__":
    main()
