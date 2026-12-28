-- MAME autoboot script: press inputs on a schedule and save snapshots.
-- Schedule from env ZT_SCRIPT: "frame:action;frame:action..." where action is
--   snap            save a snapshot
--   press=<field>   hold an input field (by name, any port) until release
--   release=<field>
--   exit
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
emu.register_frame_done(function()
    frame = frame + 1
    for name, field in pairs(held) do field:set_value(1) end
    for _, e in ipairs(sched) do
        if e[1] == frame then
            local a = e[2]
            if a == "snap" then
                manager.machine.video:snapshot()
            elseif a == "exit" then
                manager.machine:exit()
            elseif a == "listinputs" then
                for pname, port in pairs(manager.machine.ioport.ports) do
                    for fname, _ in pairs(port.fields) do print(pname .. " | " .. fname) end
                end
            else
                local k, v = string.match(a, "(%w+)=(.+)")
                if k == "press" then
                    held[v] = find_field(v)
                elseif k == "release" and held[v] then
                    held[v]:set_value(0)
                    held[v] = nil
                elseif k == "poke8" then        -- poke8=FF28FD:12 (hex address, hex value)
                    local ad, va = string.match(v, "(%x+):(%x+)")
                    manager.machine.devices[":maincpu"].spaces["program"]:write_u8(tonumber(ad, 16), tonumber(va, 16))
                end
            end
        end
    end
end)
