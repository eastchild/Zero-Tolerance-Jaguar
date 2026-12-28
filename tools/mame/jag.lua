-- MAME autoboot script for the Jaguar build: inputs, snapshots, memory dumps on a schedule.
-- ZT_SCRIPT: "frame:action;..."  actions:
--   snap | exit | press=<field> | release=<field>
--   dump=<hexaddr>:<hexlen>:<file>   (main CPU space)
--   watchrom                         (log writes to $800000-$DFFFFF with the PC: rule 8)
--   gputrace=<file> | gputraceoff    (GPU instruction trace, every instruction: needs -debug)
--   gpuext=on | gpuext=off           (count GPU reads/writes of main RAM $000000-$0EFFFF per GPU
--                                     PC; written to $ZT_OUT/gpuext.txt when the machine stops)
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
local cpu = manager.machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local held = {}
local frame = 0
local romtap = nil
local gpudev = manager.machine.devices[":gpu"]
GPU_EXT = {}                                -- [pc] = {reads, writes}
GPU_TAPS = nil
local function gpuext_count(kind)
    return function(offset, data, mask)
        local pc = gpudev.state["PC"].value
        local e = GPU_EXT[pc]
        if not e then e = {0, 0}; GPU_EXT[pc] = e end
        e[kind] = e[kind] + 1
    end
end
-- ZT_DUMPS: "hexaddr:hexlen:file|..." dumped when the machine stops
local dumps = os.getenv("ZT_DUMPS") or ""
ZT_STOP_SUB = emu.add_machine_stop_notifier(function()
    if next(GPU_EXT) then
        local f = io.open((os.getenv("ZT_OUT") or ".") .. "/gpuext.txt", "w")
        for pc, e in pairs(GPU_EXT) do f:write(string.format("%06X %d %d\n", pc, e[1], e[2])) end
        f:close()
    end
    for ad, ln, fn in string.gmatch(dumps, "(%x+):(%x+):([^|]+)") do
        local a = tonumber(ad, 16)
        local f = io.open(fn, "wb")
        for i = 0, tonumber(ln, 16) - 1 do f:write(string.char(space:read_u8(a + i))) end
        f:close()
    end
    local f = io.open((os.getenv("ZT_OUT") or ".") .. "/state.txt", "w")
    f:write(string.format("frames %d pc %06X sr %04X\n", frame, cpu.state["PC"].value, cpu.state["SR"].value))
    for i = 0, 7 do
        local d, a = cpu.state["D" .. i], cpu.state["A" .. i] or cpu.state["SP"]
        f:write(string.format("d%d %08X a%d %08X\n", i, d and d.value or 0, i, a and a.value or 0))
    end
    local gpu = manager.machine.devices[":gpu"]
    if gpu then
        f:write(string.format("gpu pc %08X\n", gpu.state["PC"].value))
        for i = 0, 31 do
            local r = gpu.state["R" .. i]
            if r then f:write(string.format("r%d %08X%s", i, r.value, (i % 4 == 3) and "\n" or "  ")) end
        end
    end
    local dsp = manager.machine.devices[":dsp"]
    if dsp then
        f:write(string.format("dsp pc %08X\n", dsp.state["PC"].value))
        for i = 0, 31 do
            local r = dsp.state["R" .. i]
            if r then f:write(string.format("r%d %08X%s", i, r.value, (i % 4 == 3) and "\n" or "  ")) end
        end
    end
    f:close()
end)
emu.register_frame_done(function()
    frame = frame + 1
    for name, field in pairs(held) do field:set_value(1) end
    if FBSIG then
        local fb = space:read_u32(FBSIG[1])
        local n = 0
        for i = 0, 320 * 224 - 1, 64 do
            if space:read_u8(fb + i) ~= 0 then n = n + 1 end
        end
        FBSIG[2]:write(string.format("%d %06X %d\n", frame, fb, n))
        FBSIG[2]:flush()
    end
    for _, e in ipairs(sched) do
        if e[1] == frame then
            local a = e[2]
            local k, v = string.match(a, "(%w+)=(.+)")
            if a == "snap" then
                manager.machine.video:snapshot()
            elseif a == "exit" then
                manager.machine:exit()
            elseif a == "listinputs" then         -- input field names (for press=/release=)
                for pname, port in pairs(manager.machine.ioport.ports) do
                    for fname, _ in pairs(port.fields) do print(pname .. " | " .. fname) end
                end
            elseif a == "watchrom" then
                romtap = space:install_write_tap(0x800000, 0xDFFFFF, "romw", function(offset, data, mask)
                    print(string.format("ROM WRITE %06X <- %08X (pc %06X) frame %d", offset, data,
                        cpu.state["PC"].value, frame))
                end)
            elseif k == "watchw" then          -- watchw=<hexaddr>:<hexlen>: log 68000 writes (PC, stack)
                local ad, ln = string.match(v, "(%x+):(%x+)")
                ad = tonumber(ad, 16); ln = tonumber(ln, 16)
                WATCH_TAPS = WATCH_TAPS or {}
                table.insert(WATCH_TAPS, space:install_write_tap(ad, ad + ln - 1, "watchw" .. ad,
                    function(offset, data, mask)
                        local sp = cpu.state["A7"].value
                        local st = ""
                        for i = 0, 7 do st = st .. string.format(" %08X", space:read_u32(sp + i * 4)) end
                        WATCH_LOG = WATCH_LOG or io.open((os.getenv("ZT_OUT") or ".") .. "/watch.txt", "w")
                        WATCH_LOG:write(string.format("WRITE %06X <- %08X pc %06X frame %d stack%s\n", offset,
                            data, cpu.state["PC"].value, frame, st))
                        WATCH_LOG:flush()
                    end))
            elseif k == "gputrace" then
                manager.machine.debugger:command("trace " .. v .. ",gpu,noloop")
            elseif a == "gputraceoff" then
                manager.machine.debugger:command("trace off,gpu")
            elseif k == "cputrace" then       -- 68000 trace (jagrun --debug), e.g. for a PC histogram
                manager.machine.debugger:command("trace " .. v .. ",maincpu,noloop")
            elseif k == "dbg" then            -- dbg=<debugger command> (needs jagrun --debug)
                manager.machine.debugger:command((v:gsub("~", ";")))
            elseif a == "cputraceoff" then
                manager.machine.debugger:command("trace off,maincpu")
            elseif k == "gpuext" then
                if v == "on" then
                    local gs = gpudev.spaces["program"]
                    -- not $0F0000 and above: the OP reads its list and bitmaps there through
                    -- direct pointers, which a tap breaks (MAME crashes in process_object_list)
                    GPU_TAPS = {gs:install_read_tap(0x000000, 0x0EFFFF, "gpur", gpuext_count(1)),
                                gs:install_write_tap(0x000000, 0x0EFFFF, "gpuw", gpuext_count(2))}
                elseif GPU_TAPS then
                    for _, t in ipairs(GPU_TAPS) do t:remove() end
                    GPU_TAPS = nil
                end
            elseif k == "load" then           -- load=<hexaddr>:<file>: file bytes into memory
                local ad, fn = string.match(v, "(%x+):(.+)")
                ad = tonumber(ad, 16)
                local f = io.open(fn, "rb")
                local data = f:read("*a")
                f:close()
                for i = 1, #data do space:write_u8(ad + i - 1, string.byte(data, i)) end
            elseif k == "poke32" then         -- poke32=<hexaddr>:<hexvalue> (as a 68000 move.l)
                local ad, val = string.match(v, "(%x+):(%x+)")
                space:write_u32(tonumber(ad, 16), tonumber(val, 16))
            elseif k == "poke8" then          -- poke8=<hexaddr>:<hexvalue> (e.g. 1F28FD: level, as
                local ad, val = string.match(v, "(%x+):(%x+)")   -- tools/mame/covrun.py on the MD)
                space:write_u8(tonumber(ad, 16), tonumber(val, 16))
            elseif k == "fbsig" then          -- fbsig=<hex fb_shown address>:<file>: every frame from
                local ad, fn = string.match(v, "(%x+):(.+)")   -- now on, the share of non-zero
                FBSIG = {tonumber(ad, 16), io.open(fn, "w")}    -- bytes (1 in 64) of the frame shown
            elseif k == "dump" then
                local ad, ln, fn = string.match(v, "(%x+):(%x+):(.+)")
                ad = tonumber(ad, 16); ln = tonumber(ln, 16)
                local f = io.open(fn, "wb")
                for i = 0, ln - 1 do f:write(string.char(space:read_u8(ad + i))) end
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
