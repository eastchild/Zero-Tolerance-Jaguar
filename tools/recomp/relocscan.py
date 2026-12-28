"""Find the pointers stored in the Mega Drive ROM data, from the ROM data-read logs
(tools/mame/ptrtap.lua: 'L pc addr' = long read of addr by the instruction at pc).

usage: python -I relocscan.py rom.md ptrlog.txt [...] [-c coverage.txt ...]
Writes tools/recomp/relocs_auto.txt (address kind  # evidence) and a report on stdout.
Kinds: rom (data pointer into the ROM), ram (pointer into MD RAM), code (code pointer, kept).
"""
import argparse
import collections
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJ = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(PROJ, "analysis"))
sys.path.insert(0, HERE)
import zdis  # noqa: E402

ROM_END = 0x1D0000          # nothing used beyond (last used byte $1CF5FA)

# Structures whose fields are known pointers: (base, stride, count, [field offsets])
TEMPLATE_TABLES = [
    (0x00AB0C, 0x26, 10, [0x14]),       # object templates (copied by $9B96...): sprite data
]


def kind_of(v, insns):
    t = v & 0xFFFFFF
    if v == 0:
        return None
    if (v >> 16) == 0x00FF:
        return "ram"
    if v >> 24:
        return None
    if t in insns:
        return "code"
    if 0x200 <= t < ROM_END and not (t & 1):
        return "rom"
    if 0x200 <= t < ROM_END:
        return "rom"            # byte pointer (strings)
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rom")
    ap.add_argument("logs", nargs="+")
    ap.add_argument("-c", "--cov", nargs="*", default=[])
    ap.add_argument("-o", default=os.path.join(HERE, "relocs_auto.txt"))
    args = ap.parse_args()
    rom = open(args.rom, "rb").read()
    pcs, edges = zdis.load_cov(args.cov)
    prog = zdis.Program(rom)
    prog.ijumps = edges
    vec = struct.unpack(">64I", rom[:256])
    prog.trace([(v, "sub") for v in vec[1:] if v < len(rom)] + [(a, None) for a in sorted(pcs, reverse=True)])
    insns = prog.insns
    longs = collections.defaultdict(set)     # pc -> set(addr)
    allpcs = set()
    for fn in args.logs:
        for ln in open(fn):
            f = ln.split()
            if len(f) == 3:
                allpcs.add(int(f[1], 16))
            if len(f) == 3 and f[0] == "L":
                pc, a = int(f[1], 16), int(f[2], 16)
                if a in prog.owner:          # instruction fetch
                    continue
                longs[pc].add(a)
    # every pc seen executing is code: extra coverage for the recompiler
    covp = os.path.join(PROJ, "analysis", "coverage", "cov_ptrpcs.txt")
    with open(covp, "w") as f:
        for pc in sorted(allpcs):
            if pc < ROM_END:
                f.write("pc %06X\n" % pc)
    if allpcs - set(insns):
        p2 = zdis.Program(rom)
        p2.ijumps = edges
        p2.trace([(v, "sub") for v in vec[1:] if v < len(rom)]
                 + [(a, None) for a in sorted(pcs | allpcs, reverse=True) if a < ROM_END])
        prog, insns = p2, p2.insns
    relocs = {}
    report = collections.Counter()
    notes = []
    jump_tables = set()

    def add(a, why):
        v = struct.unpack(">I", rom[a:a + 4])[0]
        k = kind_of(v, insns)
        if k is None:
            return False
        if a not in relocs:
            relocs[a] = (k, why)
        return True

    for pc, addrs in sorted(longs.items()):
        ins = insns.get(pc)
        if ins is None:
            notes.append("pc %06X not decoded (%d reads)" % (pc, len(addrs)))
            continue
        dst = ins.ops[-1] if ins.ops else None
        cls = None
        src0 = ins.ops[0] if ins.ops else None
        if src0 is not None and src0.kind in ("ind", "disp", "idx", "postinc", "predec") and src0.reg == 7:
            continue        # stack read: the ROM read belongs to a neighbouring instruction
        # the read must be possible for this operand (reads are sometimes attributed to the
        # next instruction)
        if src0 is not None and src0.kind in ("pcdisp", "absw", "absl"):
            ea = src0.value & 0xFFFFFF
            addrs = set(a for a in addrs if ea <= a < ea + 4)
        elif src0 is not None and src0.kind == "pcidx":
            addrs = set(a for a in addrs if src0.value - 0x80 <= a < src0.value + 0x8000)
        if not addrs:
            continue
        if ins.mn == "movea" and ins.size == "l":
            cls = "ptr"
        elif ins.mn == "move" and ins.size == "l" and dst.kind == "dn":
            # does the data register become an address soon after?
            a = ins.addr + ins.length
            for _ in range(10):
                n = insns.get(a)
                if n is None or n.flow in ("jump", "ret", "ijump"):
                    break
                if n.mn in ("movea", "exg") and n.ops[0].kind == "dn" and n.ops[0].reg == dst.reg:
                    cls = "ptr"
                    break
                if n.ops and n.ops[-1].kind == "dn" and n.ops[-1].reg == dst.reg and n.mn not in ("tst", "cmp", "btst"):
                    break
                a += n.length
            cls = cls or "dreg"
        elif ins.mn == "move" and ins.size == "l":
            cls = "copy"
        elif ins.mn == "movem":
            cls = "movem"
        else:
            cls = "data"
        report[cls] += len(addrs)
        # pointer used as a jump/call target soon after -> the whole table is code entries
        if cls == "ptr" and dst is not None and dst.kind == "an":
            a = ins.addr + ins.length
            for _ in range(6):
                n = insns.get(a)
                if n is None:
                    break
                if n.mn in ("jsr", "jmp") and n.ops[0].kind == "ind" and n.ops[0].reg == dst.reg:
                    jump_tables.add(pc)
                    break
                if n.ops and n.ops[-1].kind == "an" and n.ops[-1].reg == dst.reg:
                    break
                a += n.length
        if cls == "ptr":
            for a in addrs:
                add(a, "pc %06X %s" % (pc, ins.text()))
            # indexed table: extend to unread neighbours of the same kind
            src = ins.ops[0]
            if src.kind in ("idx", "pcidx") and len(addrs) >= 1:
                vals = [struct.unpack(">I", rom[a:a + 4])[0] for a in addrs]
                ks = set(kind_of(v, insns) for v in vals) - {None}
                lo, hi = min(vals) - 0x20000, max(vals) + 0x20000
                for step in (4, -4):
                    a = (max(addrs) if step > 0 else min(addrs)) + step
                    while 0 <= a < ROM_END and a not in prog.owner:
                        v = struct.unpack(">I", rom[a:a + 4])[0]
                        k = kind_of(v, insns)
                        if k is None or k not in ks or not (lo <= v <= hi):
                            break
                        if a not in relocs:
                            relocs[a] = (k, "table ext of pc %06X" % pc)
                        a += step
        elif cls in ("dreg", "copy", "movem"):
            plaus = [a for a in addrs if kind_of(struct.unpack(">I", rom[a:a + 4])[0], insns) in ("rom", "ram")]
            if plaus:
                notes.append("%s pc %06X %s: %d/%d plausible pointers (e.g. %06X)"
                             % (cls, pc, ins.text(), len(plaus), len(addrs), min(plaus)))
    # Exact-match pass: values confirmed as data pointers (loaded into an address register, or
    # fields known to hold pointers: object templates) -> any long of the data equal to one of
    # them is a pointer too (animation/state tables copied into objects).
    targets = set()
    for a, (k, why) in relocs.items():
        v = struct.unpack(">I", rom[a:a + 4])[0]
        if k == "rom" and 0x20000 <= v < ROM_END:
            targets.add(v)
    for base, stride, count, offs in TEMPLATE_TABLES:
        for i in range(count):
            for o in offs:
                v = struct.unpack(">I", rom[base + i * stride + o:base + i * stride + o + 4])[0]
                if 0x20000 <= v < ROM_END:
                    targets.add(v)
    nmatch = 0
    for a in range(0x200, ROM_END - 3, 2):
        if a in relocs or a in prog.owner or (a + 2) in prog.owner:
            continue
        v = struct.unpack(">I", rom[a:a + 4])[0]
        if v in targets:
            relocs[a] = ("rom", "matches pointer target %06X" % v)
            nmatch += 1
    with open(os.path.join(HERE, "ptrtargets.txt"), "w") as f:
        f.write("# data addresses confirmed as pointer targets (relocscan.py)\n")
        for v in sorted(targets):
            f.write("%06X\n" % v)
    notes.append("exact-match relocations: %d (targets %d)" % (nmatch, len(targets)))

    # jump tables: every entry is code (kept as an MD address, added to the dispatch table)
    entries = set()
    for a, (k, why) in list(relocs.items()):
        if any(why.startswith("pc %06X" % pc) for pc in jump_tables):
            # observed entries only: table extensions can run into data
            v = struct.unpack(">I", rom[a:a + 4])[0] & 0xFFFFFF
            relocs[a] = ("code", why + " [jump table]")
            if not (v & 1):
                entries.add(v)
        elif any(("of pc %06X" % pc) in why for pc in jump_tables):
            relocs[a] = ("code", why + " [jump table, not an entry]")
    with open(os.path.join(HERE, "entries_auto.txt"), "w") as f:
        f.write("# code entries found in jump tables (relocscan.py)\n")
        for v in sorted(entries):
            f.write("%06X\n" % v)
    with open(args.o, "w") as f:
        f.write("# generated by relocscan.py from %d logs\n" % len(args.logs))
        for a in sorted(relocs):
            k, why = relocs[a]
            v = struct.unpack(">I", rom[a:a + 4])[0]
            f.write("%06X %s\t# -> %08X  %s\n" % (a, k, v, why))
    print("reads by class:", dict(report))
    print("relocations: %d (%s)" % (len(relocs), dict(collections.Counter(k for k, _ in relocs.values()))))
    for n in notes:
        print(n)


if __name__ == "__main__":
    main()
