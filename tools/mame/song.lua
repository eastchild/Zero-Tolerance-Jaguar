-- MAME autoboot script (genesis), for tools/songcheck.py: once the sound driver is loaded the 68000 is
-- parked, everything stopped, then the commands of the file ZT_EVENTS are sent to the driver (lines "frame
-- byte byte ..."; a frame alone: the end). Prints "start ms", the time of frame 0.
local cpu = manager.machine.devices[":maincpu"]
local ram = cpu.spaces["program"]
local z80 = manager.machine.devices[":genesis_snd_z80"].spaces["program"]
local events, frame, parked = {}, 0, nil
for l in io.lines(os.getenv("ZT_EVENTS")) do
    local e = {}
    for x in string.gmatch(l, "%d+") do e[#e + 1] = tonumber(x) end
    events[#events + 1] = e
end
local function put(e)                           -- the driver's command FIFO: $1B40, write index $0036
    local w = z80:read_u8(0x36) & 63
    for i = 2, #e do
        z80:write_u8(0x1B40 + w, e[i])
        w = (w + 1) & 63
    end
    z80:write_u8(0x36, w)
end
emu.register_frame_done(function()
    frame = frame + 1
    if not parked then
        if frame >= 700 and cpu.state["PC"].value < 0xC5C00 then                -- (not in the sound routines)
            ram:write_u16(0xFFFFF0, 0x60FE)
            cpu.state["SR"].value = 0x2700
            cpu.state["PC"].value = 0xFFFFF0
            parked = frame + 60
            put({0, 255, 22})
        end
        return
    end
    if frame == parked then
        print(string.format("start %d", math.floor(manager.machine.time:as_double() * 1000)))
    end
    while events[1] and frame == parked + events[1][1] do
        if #events[1] == 1 then
            manager.machine:exit()
            return
        end
        put(table.remove(events, 1))
    end
end)
