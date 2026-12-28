"""bench.py FILE.s: times GPU routines on an idle machine. The file holds blocks '@name n' + code; each runs once
(r14=$F03800 local table, r15=$F03A00, r6=$100000 DRAM, r19=640, r12=$8000, r7=n, r29 = end); prints ticks / n"""
import sys,os,json,subprocess,re
HERE=os.path.dirname(os.path.abspath(__file__));PROJ=os.path.dirname(HERE);sys.path.insert(0,PROJ)
from build import RMAC as rmac
from emucheck import JAGRUN as R
rom=os.path.join(PROJ,"build","zt.j64");S=os.path.join(PROJ,"work")
blocks=re.split(r"^@",open(sys.argv[1]).read(),flags=re.M)[1:]
p=subprocess.Popen([R,rom,"--agent"],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True)
def c(x):
    p.stdin.write(x+"\n");p.stdin.flush();r=json.loads(p.stdout.readline())
    if not r.get("ok"): print(x[:80],r);sys.exit(1)
    return r
p.stdout.readline();c("run 30")
K="46FC2700"+"23FC00000000"+"00F02114"+"4E71"*40+"23FC00F0300000F02110"+"23FC0000000100F02114"+"60FE" 
pre="""	.org $F03000
	.gpu
	.org $F03000
	movei #20000,r7
dly:	subq #1,r7
	jr ne,dly
	nop
	movei #$F03800,r14
	movei #$F03A00,r15
	movei #$100000,r6
	movei #$100000,r1
	movei #640,r19
	movei #$8000,r12
	movei #$3C3C3C3C,r28
	moveq #0,r13
	moveq #0,r0
	moveq #0,r30
	movei #%s,r7
	movei #fin,r29
bgin:
"""
post="""
fin:	nop
	nop
fin2:	jr t,fin2
	nop
"""
for b in blocks:
    h,code=b.split("\n",1);nm,n=h.split()[:2]
    f=os.path.join(S,"_b.s");open(f,"w").write(pre%n+code+post)
    r=subprocess.run([rmac,"-fr","-o",f+".bin","-l"+f+".lst",f],capture_output=True,text=True)
    if r.returncode: print(nm,(r.stdout+r.stderr)[-300:]);continue
    d=open(f+".bin","rb").read();d+=b"\0"*(-len(d)%4)
    l=open(f+".lst").read()
    ad={k:int(re.search(r"\b%s\s+([0-9A-F]{8,16})\b"%k,l).group(1),16) for k in("bgin","fin")}
    c("write 1000 60FE60FE");c("set 68k pc=1000");c("run 1")
    c("write F03000 "+d.hex());c("write 1000 "+K);c("set 68k pc=1000");c("until 68k 1072 5")
    if "-d" in sys.argv: print(c("regs 68k"),c("mem F03000 16"),c("mem F02110 8"));c("run 1");print(c("regs gpu"))
    a=c("until gpu %X 5"%ad["bgin"]);e=c("until gpu %X 5"%ad["fin"])
    print("%-14s %7.2f ticks each (%d)"%(nm,(e["tick"]-a["tick"])/int(n),e["tick"]-a["tick"]))
p.kill()
