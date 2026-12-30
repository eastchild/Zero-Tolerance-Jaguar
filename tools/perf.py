"""Speed of the 3D view with the console's timing (jagrun exact): frames/s, game iterations/s, pictures.

usage: python tools/perf.py ROM MAP OUTDIR [--fields 600] [--warm 600] [--level N] [--pal] [--super] [--advise]
--level: MD level byte (bits 4-5 zone, 0-3 level). --advise: jagrun's profile and hints as JSON in OUTDIR.
"""
import os,json,argparse
from jagrun import Session,symbols
ap=argparse.ArgumentParser();ap.add_argument("rom");ap.add_argument("map");ap.add_argument("out")
ap.add_argument("--fields",type=int,default=240);ap.add_argument("--super",action="store_true");ap.add_argument("--pal",action="store_true")
ap.add_argument("--advise",action="store_true");ap.add_argument("--level",type=int,default=0);ap.add_argument("--warm",type=int,default=120)
a=ap.parse_args();s=symbols(a.map);os.makedirs(a.out,exist_ok=True)
j=Session(a.rom,"--dirty-start","7",*["--super"]*a.super,*["--pal"]*a.pal,cwd=a.out,log=os.path.join(a.out,"err.txt"))
c=j.cmd
def pk(n,k): return j.num(s[n],k)
j.to_view(s,a.level)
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
j.p.kill()
