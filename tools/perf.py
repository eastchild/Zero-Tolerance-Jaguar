"""Speed of the 3D view with the console's timing (jagrun exact): frames/s, game iterations/s, pictures.

usage: python tools/perf.py ROM MAP OUTDIR [--fields 600] [--warm 600] [--level N] [--pal] [--super] [--advise]
--level: MD level byte (bits 4-5 zone, 0-3 level). --advise: jagrun's profile and hints as JSON in OUTDIR.
"""
import sys,os,json,subprocess,argparse
from jagrun import symbols
from emucheck import JAGRUN as J
ap=argparse.ArgumentParser();ap.add_argument("rom");ap.add_argument("map");ap.add_argument("out")
ap.add_argument("--fields",type=int,default=240);ap.add_argument("--super",action="store_true");ap.add_argument("--pal",action="store_true")
ap.add_argument("--advise",action="store_true");ap.add_argument("--level",type=int,default=-1);ap.add_argument("--warm",type=int,default=120)
a=ap.parse_args();s=symbols(a.map);os.makedirs(a.out,exist_ok=True)
o=[J,os.path.abspath(a.rom),"--agent","--dirty-start","7"]+(["--super"] if a.super else [])+(["--pal"] if a.pal else [])
p=subprocess.Popen(o,cwd=a.out,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=open(os.path.join(a.out,"err.txt"),"w"),text=True)
def c(x):
    p.stdin.write(x+"\n");p.stdin.flush();r=json.loads(p.stdout.readline())
    if not r.get("ok"): print(x,r)
    return r
def pk(n,k): return int(c("mem %X %d"%(s[n],k))["hex"],16)
p.stdout.readline()
c("until 68k %X 900"%s["zt_01CDEE"]);sp=int(c("regs 68k")["regs"]["a7"],16);c("set 68k a7=%X"%(sp+4));c("set 68k pc=%X"%s["zt_000D98"])
for i in range(80):
    if pk("r3d_views",2) or pk("fatal_code",4): break
    if a.level>=0: c("write 1F28FD %02X"%a.level)
    for k in ("b" if i%3==0 else "pause","none"): c("pad "+k);c("run %d"%(20 if k=="none" else 8))
c("run %d"%a.warm)
def m(): return pk("jag_vbl",4),pk("frames_done",2),pk("r3d_views",2)
tot=[0,0,0];hz=50 if a.pal else 60
if a.advise:
    c("pad up");c("run 30");c("frames done %X"%s["r3d_views"])
    json.dump(c("timeline 6"),open(os.path.join(a.out,"timeline.json"),"w"),indent=1)
    r=c("advise %d"%a.fields);json.dump(r,open(os.path.join(a.out,"advise.json"),"w"),indent=1)
    c("profile reset");c("profile start");b=m();c("run %d"%a.fields);e=m()
    for cpu in ("68k","gpu","dsp"): json.dump(c("profile 100 "+cpu),open(os.path.join(a.out,"prof_%s.json"%cpu),"w"),indent=1)
    print("prof window",[y-x for x,y in zip(b,e)])
else:
    for i,k in enumerate(("up","right","up","left","up+b","none")):
        c("pad "+k);b=m();c("run %d"%(a.fields//6));e=m();d=[(y-x)&0xffff for x,y in zip(b,e)];tot=[x+y for x,y in zip(tot,d)]
        c("shot s%d.png"%i);print(k,d)
    print("%s frames/s %.2f views/s %.2f fatal %X"%(os.path.basename(a.out),tot[1]*hz/a.fields,tot[2]*hz/a.fields,pk("fatal_code",4)))
p.stdin.write("quit\n");p.stdin.close();p.wait()
