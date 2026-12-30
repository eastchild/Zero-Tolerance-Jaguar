-- MAME autoboot script (genesis), for tools/songcheck.py: once the sound driver is loaded the 68000 is
-- parked, everything stopped, then one song alone is played (ZT_SONG="song tempo secs"). Prints "start ms".
local n, t, secs = string.match(os.getenv("ZT_SONG"), "(%d+) (%d+) (%d+)")
local cpu = manager.machine.devices[":maincpu"]
local ram = cpu.spaces["program"]
local z80 = manager.machine.devices[":genesis_snd_z80"].spaces["program"]
local frame, parked = 0, nil
local function put(bytes)                       -- the driver's command FIFO: $1B40, write index $0036
    local w = z80:read_u8(0x36) & 63
    for _, b in ipairs(bytes) do
        z80:write_u8(0x1B40 + w, b)
        w = (w + 1) & 63
    end
    z80:write_u8(0x36, w)
end
emu.register_frame_done(function()
    frame = frame + 1
    if not parked and frame >= 700 and cpu.state["PC"].value < 0xC5C00 then     -- (not in the sound routines)
        ram:write_u16(0xFFFFF0, 0x60FE)
        cpu.state["SR"].value = 0x2700
        cpu.state["PC"].value = 0xFFFFF0
        parked = frame
        put({255, 22})
    elseif parked and frame == parked + 60 then
        put({255, 5, tonumber(t), 255, 16, tonumber(n)})
        print(string.format("start %d", math.floor(manager.machine.time:as_double() * 1000)))
    elseif parked and frame == parked + 60 + 60 * tonumber(secs) then
        manager.machine:exit()
    end
end)
