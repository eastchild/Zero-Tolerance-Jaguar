-- MAME autoboot script (genesis): inputs on a schedule (ZT_SCRIPT, as shots.lua: press=,
-- release=, poke8=, exit) and a log of the Z80's YM2612 / PSG writes in ZT_YMLOG:
-- "frame kind reg value" per line (kind 0/1: YM part, 2: PSG), the register being the last one
-- latched on that part. Compared with the Jaguar's log by tools/sndcmp.py.
local sched = {}
for f, a in string.gmatch(os.getenv("ZT_SCRIPT") or "", "(%d+):([^;]+)") do
    table.insert(sched, {tonumber(f), a})
end
local function find_field(name)
    for _, port in pairs(manager.machine.ioport.ports) do
        for fname, field in pairs(port.fields) do
            if fname == name then return field end
        end
    end
    print("no field " .. name)
end
local held = {}
local frame = 0
local out = io.open(os.getenv("ZT_YMLOG"), "w")
local latch = {0, 0}
EXTRA = os.getenv("ZT_YMEXTRA") and io.open(os.getenv("ZT_YMEXTRA"), "w") or nil
local z80 = manager.machine.devices[":genesis_snd_z80"]
local zs = z80.spaces["program"]
YMTAP = zs:install_write_tap(0x4000, 0x4003, "ymw", function(offset, data, mask)
    local part = (offset >> 1) & 1
    if offset & 1 == 0 then
        latch[part + 1] = data & 0xFF
    else
        out:write(string.format("%d %d %d %d\n", frame, part, latch[part + 1], data & 0xFF))
        local w = tonumber(os.getenv("ZT_YMWATCH") or "-1")
        if latch[part + 1] == w and EXTRA then      -- debugging: state at that write
            local ix = z80.state["IX"].value
            local d = zs:read_u8(0x15FB)
            if d >= 128 then d = d - 256 end
            EXTRA:write(string.format("%d IX=%04X 1207=%02X 15FB=%02X (IX+d)=%02X 15D1=%02X 15D0=%02X val=%02X\n",
                frame, ix, zs:read_u8(0x1207), zs:read_u8(0x15FB), zs:read_u8((ix + d) & 0xFFFF),
                zs:read_u8(0x15D1), zs:read_u8(0x15D0), data & 0xFF))
        end
    end
end)
if os.getenv("ZT_YMRD") then                -- debugging: reads of a Z80 address, with DE / IX
    local ra = tonumber(os.getenv("ZT_YMRD"), 16)
    RDTAP = zs:install_read_tap(ra, ra, "zrd", function(offset, data, mask)
        if EXTRA then
            EXTRA:write(string.format("%d rd %04X=%02X DE=%04X IX=%04X HL=%04X\n", frame, offset,
                data & 0xFF, z80.state["DE"].value, z80.state["IX"].value, z80.state["HL"].value))
        end
    end)
end
PSGTAP = zs:install_write_tap(0x7F11, 0x7F11, "psgw", function(offset, data, mask)
    out:write(string.format("%d 2 0 %d\n", frame, data & 0xFF))
end)
emu.register_frame_done(function()
    frame = frame + 1
    for name, field in pairs(held) do field:set_value(1) end
    for _, e in ipairs(sched) do
        if e[1] == frame then
            local a = e[2]
            local k, v = string.match(a, "(%w+)=(.+)")
            if a == "exit" then
                out:close()
                manager.machine:exit()
            elseif k == "press" then
                held[v] = find_field(v)
            elseif k == "release" and held[v] then
                held[v]:set_value(0)
                held[v] = nil
            elseif k == "zdump" then          -- zdump=<file>: the 8 KB of Z80 RAM
                local f = io.open(v, "wb")
                for addr = 0, 0x1FFF do f:write(string.char(zs:read_u8(addr))) end
                f:close()
            elseif k == "poke8" then
                local ad, va = string.match(v, "(%x+):(%x+)")
                manager.machine.devices[":maincpu"].spaces["program"]:write_u8(tonumber(ad, 16), tonumber(va, 16))
            end
        end
    end
end)
