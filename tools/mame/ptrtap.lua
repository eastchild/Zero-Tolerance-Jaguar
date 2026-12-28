-- MAME (genesis) autoboot script: log the data reads of the ROM by instruction.
--   W pc addr   word (or byte) read
--   L pc addr   long read (two consecutive word reads by the same instruction)
-- Runs trace.lua's schedule too (ZT_TRACELUA). Output appended to ZT_PTRLOG at exit.
local cpu = manager.machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local seen = {}
local curpc = cpu.state["CURPC"]
local ppc, poff = -1, -1
ZT_PTRTAP = space:install_read_tap(0x000200, 0x1FFFFF, "ptrtap", function(offset, data, mask)
    local pc = curpc.value
    if pc == ppc and offset == poff + 2 then
        seen["L" .. (pc * 0x1000000 + poff)] = true
        ppc = -1
    else
        seen["W" .. (pc * 0x1000000 + offset)] = true
        ppc, poff = pc, offset
    end
end)
ZT_PTRSTOP = emu.add_machine_stop_notifier(function()
    local f = io.open(os.getenv("ZT_PTRLOG") or "ptrlog.txt", "a")
    for k, _ in pairs(seen) do
        local v = tonumber(string.sub(k, 2))
        f:write(string.format("%s %06X %06X\n", string.sub(k, 1, 1), math.floor(v / 0x1000000), v % 0x1000000))
    end
    f:close()
end)
dofile(os.getenv("ZT_TRACELUA"))
