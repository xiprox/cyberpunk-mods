-- sight.log in the mod's folder: what enemies saw of each player, and every
-- hit on a player, a line at a time. Choom Collector collects *.log files from
-- each player's mod folder, so the crew's three logs come back together.
--
-- A through-wall moment has to be matched across three machines and against
-- nightcoop.log, so each line starts with the wall clock to the millisecond
-- (nightcoop.log's format) and NightCoop's shared session clock, which is the
-- same on every machine. The file is flushed at every line, since CET writes
-- the mod's own log out only now and then.

local SightLog = {}

local FILE = "sight.log"
local MAX_BYTES = 32 * 1024 * 1024 -- past this, the file starts over at the next load

local file
local second, secondStart = nil, 0 -- the wall clock's current second, and os.clock when we saw it begin
local shared = 0                    -- NightCoop's shared time this frame, in ms; 0 out of a session

-- os.time has whole seconds, so the milliseconds count from the frame we saw
-- the second change in: right to within a frame, as Tick runs every frame.
function SightLog.Tick()
    local now = os.time()
    if now ~= second then
        second = now
        secondStart = os.clock()
    end
    local ok, value = pcall(function() return NightCoopSdk.SharedTimeMs() end)
    shared = ok and tonumber((tostring(value):gsub("U?LL$", ""))) or 0
end

-- NightCoop's shared clock this frame, in ms; 0 when there's no session.
function SightLog.Shared()
    return shared
end

local function stamp()
    local now = second or os.time()
    local ms = math.floor((os.clock() - secondStart) * 1000)
    ms = math.max(0, math.min(999, ms))
    return os.date("%H:%M:%S", now) .. string.format(".%03d", ms)
end

function SightLog.Open(header)
    if file then
        return
    end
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
    SightLog.Line("LOAD", header)
end

-- tag is a fixed word to grep by (HIT, FIRE, SEES, ...); text is the rest.
function SightLog.Line(tag, text)
    if not file then
        return
    end
    file:write(string.format("%s st=%d %-7s %s\n", stamp(), shared, tag, text))
    file:flush()
end

function SightLog.Close()
    if file then
        SightLog.Line("CLOSE", "the mod unloads")
        file:close()
        file = nil
    end
end

function SightLog.IsOpen()
    return file ~= nil
end

return SightLog
