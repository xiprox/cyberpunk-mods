-- A trace of the sounds we send partners and why, a line at a time in
-- trace.log in the mod's folder. A sound left playing at a partner's has to be
-- matched to what we sent and when, and CET writes the mod's own log out only
-- now and then, so this file is flushed at every line. Choom Collector collects
-- *.log files from each player's mod folder and never shares them.
--
-- Each line starts with the wall clock, to line it up with nightcoop.log, and
-- os.clock, for the time between lines.

local Trace = {}

local FILE = "trace.log"
local MAX_BYTES = 8 * 1024 * 1024 -- past this, the file starts over at the next load

local file

function Trace.Open(version)
    Trace.version = version -- for the tweaks' own logs' first lines
    local ok, handle = pcall(io.open, FILE, "a")
    if not ok or not handle then
        return
    end
    local size = handle:seek("end") or 0
    if size > MAX_BYTES then
        handle:close()
        handle = io.open(FILE, "w")
        if not handle then
            return
        end
    end
    file = handle
    Trace.Line("NightCoop Tweaks " .. version .. " loaded")
end

function Trace.Line(text)
    if not file then
        return
    end
    file:write(string.format("%s %10.3f  %s\n", os.date("%H:%M:%S"), os.clock(), text))
    file:flush()
end

function Trace.Close()
    if file then
        Trace.Line("closed")
        file:close()
        file = nil
    end
end

local function digits(value)
    return (tostring(value):gsub("U?LL$", ""))
end

-- A Uint64 from CET as its two 32-bit halves. CET hands it over in a form
-- LuaJIT's bit library doesn't take, so this goes by its decimal digits, which
-- a double holds exactly 32 bits at a time.
local function halves(value)
    local high, low = 0, 0
    for d in digits(value):gmatch("%d") do
        low = low * 10 + tonumber(d)
        local carry = math.floor(low / 4294967296)
        low = low - carry * 4294967296
        high = high * 10 + carry
    end
    return high, low
end

-- NightCoop's network reference, packed for scripts as kind 8 | owner 24 |
-- id 32 bits (nightcoop_sdk.h). The id is what nightcoop.log calls the net id
-- on every machine, so it ties our car to partners' mirror of it.
local function netText(ref)
    if ref == nil or ref == 0 or digits(ref) == "0" then
        return "not synced"
    end
    local high, low = halves(ref)
    return string.format("net id %#010x (kind %d, led by peer %d)", low, math.floor(high / 16777216), high % 16777216)
end

-- A Uint64 (or a number) as decimal digits.
function Trace.Digits(value)
    return digits(value)
end

-- NightCoop's network reference as the trace writes it, from the value or its
-- decimal digits (as PollEventText and our messages carry it).
function Trace.Ref(ref)
    return netText(ref)
end

-- An EntityID's hash as decimal digits, the key the horn tweaks keep cars by.
function Trace.Hash(id)
    local hash = "0"
    pcall(function() hash = digits(id.hash) end)
    return hash
end

-- An EntityID as the trace writes it: its hash, and with `net` NightCoop's net
-- id for it. Ask for the net id only on the game thread (CET's onUpdate):
-- NightCoop refuses SDK calls from anywhere else, a game hook's observer
-- included, and logs each refusal.
function Trace.Id(id, net)
    if id == nil then
        return "no entity"
    end
    local hash = "?"
    pcall(function() hash = digits(id.hash) end)
    if not net then
        return "entity " .. hash
    end
    local ok, ref = pcall(function() return NightCoopSdk.EntityRef(id) end)
    return string.format("entity %s, %s", hash, ok and netText(ref) or "net id unknown (no SDK)")
end

-- A game object's place, as nightcoop.log writes places.
function Trace.Place(object)
    local ok, pos = pcall(function() return object:GetWorldPosition() end)
    if ok and pos then
        return string.format("(%.1f, %.1f, %.1f)", pos.x, pos.y, pos.z)
    end
    return "(place unknown)"
end

return Trace
