"""Hand-written knowledge for the recompiler (addresses are Mega Drive ROM addresses)."""
import os

HERE = os.path.dirname(os.path.abspath(__file__))

# Fixed regions copied to DRAM (code + data islands). Islands of code elsewhere are added
# automatically.
REGIONS = [
    (0x000200, 0x020000),
]

# MD ROM bytes $000400-IDENT_END are copied to the same addresses in Jaguar DRAM, so any MD data
# address below it is valid unchanged. Beyond it, data is read in the cartridge copy (ZROM+x).
IDENT_END = 0x020000
# Data addresses from IDENT_DATA on are read in the cartridge too: a block starting there may run
# past IDENT_END (the Technopop logo map at $1FCBE is $A00 bytes long; in DRAM, the program
# follows $20000).
IDENT_DATA = 0x01C000

# Additional entry points (code reached only through pointers we have not traced yet):
# entries_auto.txt (relocscan.py, jump tables) + entries_manual.txt
EXTRA_ENTRIES = set()
for _name in ("entries_auto.txt", "entries_manual.txt"):
    _p = os.path.join(HERE, _name)
    if os.path.exists(_p):
        for _ln in open(_p):
            _ln = _ln.split("#")[0].strip()
            if _ln:
                EXTRA_ENTRIES.add(int(_ln.split()[0], 16))

# Additional indirect-jump targets: {source insn: {targets}}
EXTRA_EDGES = {}

# Instructions replaced by a jump to a HAL routine: {MD address: HAL label}
# 3D view (see gpu3d.s, r3d.s): the original engine still finds the visible wall faces; their
# rasterisation into the 4 bpp view buffer is replaced by recording them for the GPU.
HOOKS = {
    # (both before the wait for the transfer of the view buffer, which is not used any more)
    0x00CCF2: "r3d_face",           # $CCB6 wall segment, after clipping: record, skip drawing
    0x00D60A: "r3d_face_see",       # $D5CE opening (entrance of stairs, of a lift): same
    0x007F92: "r3d_skip",           # background fill of empty columns: not needed
    0x00BFA2: "ray_xpyp",           # rays through the map, one per quadrant (raywalk.s): same result, faster
    0x00C19E: "ray_xpym",
    0x00C39A: "ray_xmym",
    0x00C596: "ray_xmyp",
    0x00BB00: "ray_view2",
    0x00BB28: "ray_view1",
    0x009226: "ray_spec",           # special cell: its routine
    0x00AD90: "r3d_door_x",         # doors, closed and moving: recorded once, drawn between two steps
    0x00AE2E: "r3d_door_x",
    0x00AF62: "r3d_door_y",
    0x00B000: "r3d_door_y",
    0x00EDA0: "r3d_sprite",         # object sprite (scaled columns, z-tested): record it
}

if os.environ.get("ZT_ORIGRAYS"):   # reference of tools/viewcheck.py
    HOOKS = {a: h for a, h in HOOKS.items() if not h.startswith(("ray_x", "ray_view"))}

# Lines inserted before an instruction (labels stay in front): {MD address: [lines]}
PRE = {
    0x00C9A8: ["move.w\td0,r3d_c1x", "move.w\td1,r3d_c1y"],     # face corner 1 (world, 8.8)
    0x00CA04: ["move.w\td0,r3d_c2x", "move.w\td1,r3d_c2y"],     # face corner 2
    0x00B9D2: ["jsr\tr3d_begin"],                                # view start (camera set)
    0x0113A2: ["jsr\tray_seen"],                                 # object recorded (raywalk.s)
    0x00B9D0: ["jsr\tr3d_end"],                                  # view done (rts of $B9A6)
    0x001442: ["jsr\tr3d_pace"],                                 # game loop: fixed rate
    # the fades around the game loop: no new view for more than r3d_alive VBlanks, the 3D stays (else
    # the original's dashboard shows in 2D)
    **{a: ["jsr\tr3d_enter"] for a in (0x0013F6, 0x001964)},     # first view (new level, next commando)
    # walking sway of the weapon and the view: from a speed of 4, not $28 (nearly the top speed: 2 s
    # after the key is pressed). The branch after the comparison takes this one's result
    0x00EC38: ["cmpi.w\t#4,d0"],
    # ends of the long parts with the interrupts masked (REPLACE below)
    **{a: ["jsr\tvbl_unmask"] for a in (0x0007F4, 0x0015E4, 0x00D7AE, 0x00D7B4)},
    0x001A44: ["st\tr3d_hold"],                                  # end of a zone: fade out
    0x001A48: ["sf\tr3d_hold", "clr.w\tr3d_alive"],              # black: 2D from now on
    # its three waits for a VBlank before it sets the scroll values: not needed in the 3D view
    **{a: ["jsr\tr3d_nowait"] for a in (0x0014BA, 0x001520, 0x0015EC)},
    0x002CF4: ["jsr\tr3d_off"],                                  # map: display off
    # dashboard's radar map: its cells are not drawn while it is hidden (hud.s map_skip)
    0x00EAB0: ["jsr\tmap_skip", "bne\tmap_dots"], 0x00EB3A: ["map_dots:"],
    0x058978: ["jsr\tsave_pw"],                                  # password made: EEPROM (save.s)
    0x0006DA: ["jsr\tsave_restore"],                             # init done: saved password back
    # sound init command: 14 bytes sent in 6 parts, interrupts open in between (snd.s snd_vbl)
    0x0C5D36: ["st\tsnd_part"],
    0x0C5D66: ["sf\tsnd_part"],
}

# loops "move.l (a0)+,VDP data / dbf d7": title (2), files (3), end of zone, level start (5), map (3)
VDP_COPY = (0x01D0D6, 0x01D0EA, 0x0C65CC, 0x0C65EA, 0x0C6644, 0x0CAAA2, 0x002B20, 0x002B44, 0x002B64, 0x002BCE, 0x002BEC, 0x002D4E, 0x002D6C, 0x002D8A)

# Instructions replaced by literal lines: {MD address: [lines]}
REPLACE = {
    # sound driver upload ($188C bytes, then zeros up to $2000): straight into z80ram, by longs. Byte
    # by byte through the HAL it kept the interrupts masked for 27 VBlanks.
    0x0C5C56: ["lea\tz80ram,a1", "lsr.w\t#2,d0"],
    0x0C5C5C: ["move.l\t(a0)+,(a1)+"],
    0x0C5C62: ["clr.l\t(a1)+"],
    0x0C5C66: ["cmpa.l\t#z80ram+$2000,a1"],
    # around each transfer: the Z80 told to keep off the cartridge, then not any more. The translated driver
    # never runs in between: its flags straight, not 9 accesses through the HAL
    0x0C5BB6: ["move.b\t#1,z80ram+$1B20", "move.b\tz80ram+$1B21,d0", "sf\tsnd_held", "rts"],
    0x0C5BF4: ["clr.b\tz80ram+$1B20", "sf\tsnd_held", "rts"],
    # game loop: transfer of the view buffer asked for (and waited for later): nothing to do (r3d.s)
    0x00146A: ["jsr\tr3d_vdma"],
    # the turning sky: scroll value, then 4 columns of 16 cells (vdp.s plane_col)
    **{a: [";"] for a in (0x0014C6, 0x00152C)}, **{a: ["move.w\td2,VRAM+$BC00"] for a in (0x0014D4, 0x00153A)},
    0x001592: ["jsr\tplane_col"], **{a: [";"] for a in (0x001598, *range(0x00159A, 0x0015D4, 4))},
    # start of a ray: 12 bytes to clear, without the reading "clr" does first
    0x00BC90: ["moveq\t#0,d3", "move.l\td3,-$6E8C(a6)"], 0x00BC94: ["move.l\td3,-$6E88(a6)"],
    0x00BC98: ["move.w\td3,-$6E8E(a6)"], 0x00BC9C: ["move.w\td3,-$7184(a6)"], 0x00BCA4: [";"],
    0x00E8BC: ["jsr\tmap_skip", "bne\tzt_00E930", "clr.w\t-$7148(a6)"],     # radar map (PRE above)
    # fade in of a level: its waits for a VBlank are used to build the sky
    0x001C76: ["jsr\tr3d_fade"],
    # 2D screens: VRAM cleared (32768 words through the HAL: 3 s of black), then their tiles (vdp.s)
    0x01F636: ["jsr\tvram_zero"], 0x01F63A: [";"], 0x01F642: [";"],
    0x01F68C: ["jsr\tvram_tiles"], 0x01F692: [";"],
    **{a: ["exg\td1,d7", "jsr\tvram_tiles", "exg\td1,d7"] for a in VDP_COPY}, **{a + 6: [";"] for a in VDP_COPY},
    0x001FEC: ["lsl.w\t#3,d6", "addq.w\t#7,d6", "exg\td1,d6", "jsr\tvram_tiles", "exg\td1,d6"],  # d6 + 1 tiles
    **{a: [";"] for a in (0x001FF2, 0x001FF8, 0x001FFE, 0x002004, 0x00200A, 0x002010, 0x002016, 0x00201C)},
    # random seed: 10000 readings of the H / V counters (40 VBlanks through the HAL)
    0x000A48: ["move.w\tVC,d1", "lsl.w\t#8,d1", "add.w\tHC,d1"],
    0x0009E8: ["jsr\tvram_zero"], 0x0009EC: [";"], 0x0009F6: [";"],     # start, back to the title
    # interrupts masked for long (DMA queue, background rows, sound command): the display's part of the
    # VBlank must still run, only the game's waits (main.s vbl_isr)
    **{a: ["st\tgm_mask"] for a in (0x0007AE, 0x001528, 0x00D796)},
    # pad read ($80C): 8 changes of TH and 9 reads through the HAL to tell a 6-button pad, always the same
    # answer here: the 3-button byte (md_pad), and 0 for the other buttons. No need of the Z80 bus
    0x00080C: ["lea\t-$7FD2(a6),a0", "move.w\t(a0),-$7FCE(a6)", "move.b\tmd_pad+1,(a0)+", "clr.b\t(a0)", "rts"],
    # view: longer rays, enemies shown as far as the walls (r3d.s r3d_begin); position and size of enemies
    # and items 16 times finer (r3d.s spr_xz)
    0x00BA60: ["move.w\tray_far,d0"],
    # items in view: 40 at most, not 20 (longer rays)
    0x00B9EE: ["move.l\t#spr_items,-$6E96(a6)"], 0x011328: ["lea\tspr_items,a3"],
    0x01133C: ["cmpa.l\t#spr_items+(40*10),a3"],
    **{a: ["cmpa.l\t#spr_items,a3"] for a in (0x013328, 0x013344, 0x01339A)},
    0x0132D6: ["cmp.w\tspr_far,d0"],
    0x0132EE: ["jsr\tspr_xz"], 0x011386: ["jsr\tspr_xz"],
    **{a: [";"] for a in (0x0132F8, 0x0132FA, 0x0132FC, 0x013300, 0x013306, 0x013308, 0x011390, 0x011392, 0x011396, 0x01139C)},
    0x01330A: ["cmpi.w\t#$12C0,d5"], 0x013310: ["move.w\t#$12C0,d5"],
    # title screen, too slow for one frame per VBlank: its 3 x 8 colour writes, and the two loops of its
    # scroll table (vdp.s vdp_cram8, title_flat, title_floor)
    **{a + i: ["jsr\tvdp_cram8"] if i == 0 else [";"] for a in (0x01D164, 0x01D178, 0x01D18C) for i in range(0, 16, 2)},
    0x01D260: ["jsr\ttitle_flat"], 0x01D262: [";"],
    0x01D29E: ["jsr\ttitle_floor"],
    **{a: [";"] for a in (0x01D2A0, 0x01D2A2, 0x01D2A4, 0x01D2A6, 0x01D2AA, 0x01D2AC, 0x01D2AE, 0x01D2B0, 0x01D2B4, 0x01D2B6)},
}

# Long immediates: force "keep as is" / "relocate as data address"
IMM_KEEP = set()
IMM_DATA = set()

# Data addresses confirmed as pointer targets (relocscan.py): a long immediate equal to one of
# them is relocated whatever the instruction (cmpi.l #ptr,field / move.l #ptr,d0 ...)
PTR_TARGETS = set()
_p = os.path.join(HERE, "ptrtargets.txt")
if os.path.exists(_p):
    for _ln in open(_p):
        _ln = _ln.split("#")[0].strip()
        if _ln:
            PTR_TARGETS.add(int(_ln, 16))

# Addresses decoded as code but referenced as data by pc-relative lea/pea
DATA_IN_CODE = set()


def load_data_relocs(rom):
    """Pointers stored in ROM data: {address of the long: 'rom' | 'ram' | 'code'}.
    Read from relocs.txt (generated by tools/recomp/relocscan.py, then reviewed)."""
    out = {}
    for name in RELOC_FILES:
        path = os.path.join(HERE, name)
        if os.path.exists(path):
            for ln in open(path):
                ln = ln.split("#")[0].split()
                if len(ln) >= 2:
                    if ln[1] == "none":
                        out.pop(int(ln[0], 16), None)
                    else:
                        out[int(ln[0], 16)] = ln[1]
    return out


# relocs_auto.txt: generated by relocscan.py; relocs_manual.txt: corrections (kind "none" removes)
RELOC_FILES = ("relocs_auto.txt", "relocs_manual.txt")
