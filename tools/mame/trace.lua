-- MAME autoboot script (run with -debug -debugger none): inputs on a schedule + execution
-- traces of the main CPU in numbered segments.
-- ZT_SCRIPT: "frame:action;..." actions: snap, exit, press=<field>, release=<field>,
--   traceon=<file>, traceoff, dump=<file> (writes the 64 KB of MD work RAM)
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
local dbg = manager.machine.debugger
emu.register_frame_done(function()
    frame = frame + 1
    for name, field in pairs(held) do field:set_value(1) end
    for _, e in ipairs(sched) do
        if e[1] == frame then
            local a = e[2]
            local k, v = string.match(a, "(%w+)=(.+)")
            if a == "snap" then
                manager.machine.video:snapshot()
            elseif a == "exit" then
                manager.machine:exit()
            elseif a == "traceoff" then
                dbg:command("trace off," .. (os.getenv("ZT_TRACECPU") or "maincpu"))
            elseif k == "traceon" then          -- loops collapsed (coverage)
                dbg:command("trace " .. v .. "," .. (os.getenv("ZT_TRACECPU") or "maincpu"))
            elseif k == "traceall" then         -- every instruction (profiling)
                dbg:command("trace " .. v .. "," .. (os.getenv("ZT_TRACECPU") or "maincpu") .. ",noloop")
            elseif k == "dbg" then              -- dbg=<debugger command> (e.g. bpset ...,{tracelog ...;g})
                dbg:command((v:gsub("~", ";")))
            elseif k == "poke8" then            -- poke8=FF28FD:12 (hex address, hex value)
                local ad, va = string.match(v, "(%x+):(%x+)")
                manager.machine.devices[":maincpu"].spaces["program"]:write_u8(tonumber(ad, 16), tonumber(va, 16))
            elseif k == "dump" then
                local sp = manager.machine.devices[":maincpu"].spaces["program"]
                local f = io.open(v, "wb")
                for addr = 0xFF0000, 0xFFFFFF do f:write(string.char(sp:read_u8(addr))) end
                f:close()
            elseif k == "press" then
                held[v] = find_field(v)
            elseif k == "release" and held[v] then
                held[v]:set_value(0)
                held[v] = nil
            end
        end
    end
end)
