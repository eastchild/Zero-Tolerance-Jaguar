"""Offline GPU cycle estimate from a MAME instruction trace (atari-jaguar-game-dev SKILL.md,
"Pipeline, wait states and interleaving"). MAME runs the GPU at about one cycle per instruction;
this replays the trace with the console's wait states and reports where the cycles go.

usage: python tools/gpuprof.py TRACE [--lst build/gpu3d.lst] [--ext work/prof3d/gpuext.txt]
                               [--extlat 10] [--top 25] [--idle g3_idle]

TRACE: `trace file,gpu,noloop` output ("F03408: move    r13,r0" per line).
--ext: GPU PCs that read main RAM (jag.lua gpuext=on; the PC recorded is the one after the load):
  those loads are external (result after --extlat ticks), the other loads are internal.
Model (per instruction, one tick when nothing waits):
  +1 reading a register written by the previous instruction (ALU result, internal load)
  +1 conditional jump / addc / subc using flags set by the previous instruction
  +1 write-back port clash: instruction i+2 reads two registers, none written by i, and i is a
     two-register ALU instruction (SKILL.md: two after a load, a store or a one-register
     instruction is fine)
  +1 two results to write back at once (ALU + a load or divide completing)
  +1 after an indexed store
  +3 taken jump / jr
  div result 16 ticks after the div; external load result --extlat ticks after the load
The figures are estimates: their use is to compare routines and versions, not to predict fps.
"""
import argparse
import collections
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(HERE)

FLAGS_SET = {"add", "addc", "addq", "sub", "subc", "subq", "neg", "and", "or", "xor", "not",
             "btst", "cmp", "cmpq", "mult", "imult", "imultn", "sh", "shlq", "shrq", "sha", "sharq",
             "ror", "rorq", "abs", "sat8", "sat16", "sat24", "normi"}
NO_WRITE = {"cmp", "cmpq", "btst", "nop", "jump", "jr", "store", "storeb", "storew", "storep"}
IMM_FIRST = {"addq", "addqt", "subq", "subqt", "shlq", "shrq", "sharq", "rorq", "cmpq", "btst",
             "bset", "bclr", "moveq", "movei"}
READS_DST = {"add", "addc", "addq", "addqt", "sub", "subc", "subq", "subqt", "and", "or", "xor",
             "mult", "imult", "imultn", "imacn", "sh", "sha", "ror", "shlq", "shrq", "sharq", "rorq",
             "cmp", "cmpq", "btst", "bset", "bclr", "neg", "not", "abs", "sat8", "sat16", "sat24",
             "div", "normi"}


def labels(lst):
    out = []
    pending = []
    glob = ""
    for ln in open(lst, encoding="utf-8", errors="replace"):
        ln = ln.rstrip("\n")
        addr = ln[7:15].strip() if len(ln) > 15 else ""
        src = ln[40:] if len(ln) > 40 else ""
        m = re.match(r"(\.?[A-Za-z_]\w*):", src)
        if m:
            name = m.group(1)
            if name.startswith("."):
                name = glob + name
            else:
                glob = name
            pending.append(name)
        if re.fullmatch(r"[0-9A-F]{8}", addr) and pending:
            a = 0xF03000 + int(addr, 16)
            for n in pending:
                out.append((a, n))
            pending = []
    out.sort()
    return out


def parse(line):
    m = re.match(r"([0-9A-F]{6}):\s+(\S+)\s*(.*)", line)
    if not m:
        return None
    return int(m.group(1), 16), m.group(2), m.group(3).strip()


def regs_of(mn, ops):
    """-> (reads, writes, indexed_store)"""
    rs = [int(x) for x in re.findall(r"\br(\d+)\b", ops)]
    if mn in ("nop",):
        return [], [], False
    if mn == "jump":
        return rs, [], False
    if mn == "jr":
        return [], [], False
    if mn.startswith("store"):
        return rs, [], "+" in ops
    if mn.startswith("load"):
        return rs[:-1], rs[-1:], False
    if mn == "move" and ops.startswith("pc"):
        return [], rs, False
    if mn in IMM_FIRST:
        dst = rs[-1:] if rs else []
        rd = dst if mn in READS_DST else []
        return rd, ([] if mn in NO_WRITE else dst), False
    if len(rs) >= 2:
        src, dst = rs[0], rs[-1]
        rd = [src, dst] if mn in READS_DST else [src]
        return rd, ([] if mn in NO_WRITE else [dst]), False
    if len(rs) == 1:
        return (rs if mn in READS_DST else []), ([] if mn in NO_WRITE else rs), False
    return [], [], False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("trace")
    ap.add_argument("--lst", default=os.path.join(PROJ, "build", "gpu3d.lst"))
    ap.add_argument("--ext", default="")
    ap.add_argument("--extlat", type=int, default=10)
    ap.add_argument("--top", type=int, default=25)
    ap.add_argument("--idle", default="g3_idle", help="label prefix excluded from the totals")
    ap.add_argument("--frame", default="", help="label starting a frame: ticks per frame are listed")
    args = ap.parse_args()

    labs = labels(args.lst)
    lab_addr = [a for a, _ in labs]
    import bisect

    def label_of(pc):
        i = bisect.bisect_right(lab_addr, pc) - 1
        return labs[i][1] if i >= 0 else "?"

    ext = set()
    if args.ext:
        for ln in open(args.ext):
            p = ln.split()
            if p:
                ext.add(int(p[0], 16) - 2)          # recorded PC = the instruction after the load

    insns = []
    with open(args.trace, encoding="utf-8", errors="replace") as f:
        for ln in f:
            p = parse(ln)
            if p:
                insns.append(p)

    ready = [0] * 32                                # tick when each register can be read
    flags_ready = 0
    t = 0
    pending_wb = collections.Counter()              # tick -> results completing then (load/div)
    prev_writes = [[], []]                          # writes of instructions i-1, i-2
    after_indexed_store = False
    frame_pc = None
    if args.frame:
        frame_pc = [a for a, n in labs if n == args.frame][0]
    per_frame = []                                  # [instructions, ticks] of each frame
    cyc = collections.Counter()
    cnt = collections.Counter()
    why = collections.defaultdict(collections.Counter)
    total_waits = collections.Counter()
    for k, (pc, mn, ops) in enumerate(insns):
        lab = label_of(pc)
        reads, writes, idx_store = regs_of(mn, ops)
        start = t
        waits = collections.Counter()
        # operands
        need = max([ready[r] for r in reads] + [t])
        if need > t:
            kind = "div" if mn != "div" and any(ready[r] - t > args.extlat for r in reads) else "data"
            waits[kind] += need - t
            t = need
        # flags
        conditional = (mn == "jr" or mn == "jump") and not ops.startswith("t,") or mn in ("addc", "subc")
        if conditional and flags_ready > t:
            waits["flags"] += flags_ready - t
            t = flags_ready
        # write-back port clash (two-register readers after a two-register ALU instruction)
        if len(set(reads)) >= 2 and prev_writes[1] and not (set(prev_writes[1]) & set(reads)):
            waits["port"] += 1
            t += 1
        if after_indexed_store:
            waits["istore"] += 1
            t += 1
        # two results at once: this ALU result and a load/div completing on the same tick
        if writes and not mn.startswith("load") and mn != "div" and pending_wb[t + 2]:
            waits["wb2"] += 1
            t += 1
        issue = t
        t += 1
        # results
        for r in writes:
            if mn.startswith("load"):
                lat = args.extlat if pc in ext else 2
                ready[r] = issue + lat
                if lat > 2:
                    pending_wb[issue + lat] += 1
            elif mn == "div":
                ready[r] = issue + 17
                pending_wb[issue + 17] += 1
            else:
                ready[r] = issue + 2
        if mn in FLAGS_SET:
            flags_ready = issue + 2
        # taken jump: the instruction after the delay slot is not the next one in memory
        if mn in ("jump", "jr") and k + 2 < len(insns) and insns[k + 2][0] != pc + 4:
            waits["jump"] += 3
            t += 3
        after_indexed_store = idx_store
        alu2 = len(set(reads)) >= 2 and not mn.startswith(("load", "store")) and mn not in ("jump", "jr")
        prev_writes = [writes if alu2 else [], prev_writes[0]]
        cyc[lab] += t - start
        cnt[lab] += 1
        if frame_pc is not None:
            if pc == frame_pc:
                per_frame.append([0, 0])
            if per_frame and not lab.startswith(args.idle):
                per_frame[-1][0] += 1
                per_frame[-1][1] += t - start
        for w, n in waits.items():
            why[lab][w] += n
            if not lab.startswith(args.idle):
                total_waits[w] += n

    work = [l for l in cyc if not l.startswith(args.idle)]
    tot_c = sum(cyc[l] for l in work)
    tot_i = sum(cnt[l] for l in work)
    print("instructions %d, estimated ticks %d (%.2f per instruction), idle loop excluded"
          % (tot_i, tot_c, tot_c / max(tot_i, 1)))
    print("waits: " + ", ".join("%s %d" % kv for kv in total_waits.most_common()))
    if per_frame:
        print("frames (the last one may be cut by the end of the trace):")
        for k, (n, c) in enumerate(per_frame):
            print("  frame %d: %d instructions, %d ticks (%.1f VBlanks NTSC at 26.59 MHz)"
                  % (k, n, c, c / (26.59e6 / 60)))
    print("%-28s %9s %9s %6s  waits" % ("label", "insns", "ticks", "t/i"))
    for l in sorted(work, key=lambda x: -cyc[x])[:args.top]:
        print("%-28s %9d %9d %6.2f  %s" % (l, cnt[l], cyc[l], cyc[l] / cnt[l],
                                         " ".join("%s:%d" % kv for kv in why[l].most_common())))


if __name__ == "__main__":
    main()
