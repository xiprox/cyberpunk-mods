-- Sounds partners hear from us: NightCoop's SDK plays a game sound event on
-- each partner's copy of one of our entities (our body, the car we drive), as
-- GameObject.PlaySound would. Partners need only NightCoop, which takes such
-- sounds only from a mod registered with "uses effects", so this registers the
-- mod once. Our own game plays the sound for us already.
--
-- Tweaks queue sounds with Sounds.Play from anywhere (a hook, an observer);
-- they go out from Update, CET's onUpdate, since NightCoop takes SDK calls on
-- the game thread only. record/areas/nightcoop-tweaks/log.md has why it's done this way.
--
-- This is also the mod's one registration for everything else of the SDK:
-- messages to partners' copies of the mod (Sounds.Send, Sounds.OnEvent), which
-- the horn uses, and the session's events, all written to the trace.

local Log = require("core/log")
local Trace = require("core/trace")

local Sounds = { name = "Sounds to partners" }

local MOD_ID = "xip.nightcoop-tweaks" -- stable forever: partners' NightCoop knows the mod by it
local MOD_NAME = "NightCoop Tweaks"
-- Partners' copies exchange messages only at the same protocol. 2: the horn
-- goes as messages between copies of the mod, not as NightCoop's sound.
local PROTOCOL = 2
local USES_EFFECTS = 2097152 -- NCSDK_MOD_USES_EFFECTS: the permission for PlaySoundOn
local USES_CHANNELS = 256    -- NCSDK_MOD_USES_CHANNELS: the permission for Send

local REGISTER_SECONDS = 5.0 -- between tries to register
local POLL_PER_FRAME = 64    -- events taken a frame: partners' messages and the session's
local MAX_QUEUED = 64
local MAX_MESSAGES = 256

-- PollEventText's kinds and session events (nightcoop_sdk.h; the vendored
-- cet/nightcoop_sdk.lua has the same numbers).
local EVENT_SESSION, EVENT_MESSAGE = 1, 2
local SESSION_NAMES = {
    [1] = "session started", [2] = "session over", [3] = "joined", [4] = "left", [5] = "came into our world",
    [6] = "left our world", [7] = "has this mod", [8] = "doesn't have this mod (or another protocol)",
    [9] = "down or up", [10] = "everyone down", [11] = "vehicle", [12] = "killed an npc", [13] = "world paused",
    [14] = "host save", [15] = "time skip",
}

-- NightCoop takes 10 sounds a second from a mod, in bursts of 20
-- (NCSDK_FX_PER_S). Ordinary sounds keep to 8 and 16, so a stop always has room.
local RATE, BURST = 8, 16
local RETRY_SECONDS = 2.0    -- how long a sound that must arrive is tried again

local RESULT_NAMES = {
    [-1] = "bad argument", [-2] = "not now", [-3] = "over the limit", [-4] = "unsupported",
    [-5] = "switched off", [-6] = "denied", [-7] = "entity not synced",
}

local version = "?"
local registered, lastRegister = false, -math.huge
local queue = {} -- { entity, event, stop, important, since }
local outbox = {} -- { to, channel, text, reliable, since }: messages to partners' copies of the mod
local listeners = {} -- functions called with each event NightCoop gives the mod
local tokens, lastRefill = BURST, nil
local stats = { sent = 0, reached = 0, dropped = 0, refused = {} }
local lastSent

local function sdkOn()
    local ok, v = pcall(function() return NightCoopSdk.Version() end)
    return ok and type(v) == "number" and v > 0
end

local function register(now)
    if registered or now - lastRegister < REGISTER_SECONDS then
        return registered
    end
    lastRegister = now
    local ok, result = pcall(function()
        return NightCoopSdk.RegisterMod(MOD_ID, MOD_NAME, version, PROTOCOL, USES_EFFECTS + USES_CHANNELS)
    end)
    registered = ok and result == true
    Trace.Line(string.format("registering with NightCoop's SDK, protocol %d: %s", PROTOCOL,
        registered and "done" or ("refused (" .. tostring(result) .. ")")))
    if registered then
        spdlog.info("registered with NightCoop's SDK as " .. MOD_ID)
    elseif ok then
        Log.Problem("NightCoop's SDK refused to register the mod (its log says why); partners won't hear our sounds")
    end
    return registered
end

local function unhex(text)
    return ((text or ""):gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
end

-- A PollEventText line: kind, peer, a, entity hash, ref (decimal), removed,
-- key as hex, payload as hex, value; tab-separated (NightCoopSdkNative.reds).
local function decode(line)
    local fields = {}
    for field in (line:gsub("[\r\n]+$", "") .. "\t"):gmatch("([^\t]*)\t") do
        table.insert(fields, field)
    end
    local kind = tonumber(fields[1])
    if not kind or kind == 0 then
        return nil
    end
    return {
        kind = kind, peer = tonumber(fields[2]) or -1, a = tonumber(fields[3]) or 0,
        entityHash = fields[4] or "0", ref = fields[5] or "0", removed = fields[6] == "1",
        key = unhex(fields[7]), data = unhex(fields[8]), value = tonumber(fields[9]) or 0,
    }
end

-- NightCoop keeps up to 1024 events for a registered mod and drops the oldest,
-- so they're all taken. Session events go to the trace; each event goes to
-- the listeners (the horn takes partners' messages).
local function drainEvents()
    for _ = 1, POLL_PER_FRAME do
        local ok, line = pcall(function() return NightCoopSdk.PollEventText(MOD_ID) end)
        if not ok or line == nil or line == "" then
            return
        end
        local event = decode(line)
        if event then
            if event.kind == EVENT_SESSION then
                Trace.Line(string.format("session event: peer %d %s (%d), value %d%s", event.peer,
                    SESSION_NAMES[event.a] or "?", event.a, event.value,
                    event.ref ~= "0" and (", " .. Trace.Ref(event.ref)) or ""))
            elseif event.kind ~= EVENT_MESSAGE then
                Trace.Line(string.format("SDK event of kind %d from peer %d (a %d)", event.kind, event.peer, event.a))
            end
            for _, listener in ipairs(listeners) do
                local fine, err = pcall(listener, event)
                if not fine then
                    Log.Problem("a listener of NightCoop's events failed: " .. tostring(err))
                    Trace.Line("a listener of NightCoop's events failed: " .. tostring(err))
                end
            end
        end
    end
end

-- Sends the outbox; messages to partners' copies of the mod can't be refused
-- for a rate this mod reaches (120 a second), so a refusal is written and dropped.
local function sendOutbox(now)
    for _, message in ipairs(outbox) do
        local ok, result = pcall(function()
            return NightCoopSdk.Send(MOD_ID, message.to, message.channel, message.text, message.reliable)
        end)
        Trace.Line(string.format("message on channel %d to %s, %.3f s after queued: %s -> %s", message.channel,
            message.to == -2 and "everyone" or ("peer " .. message.to), now - message.since,
            (message.text:gsub("\t", " ")), not ok and ("failed: " .. tostring(result))
                or result >= 0 and string.format("%d partner(s) with the mod", result)
                or ("refused: " .. (RESULT_NAMES[result] or tostring(result)))))
        if ok and result == -6 then
            registered = false
        end
    end
    outbox = {}
end

local function inSession()
    local ok, result = pcall(function() return NightCoopSdk.InSession() end)
    return ok and result == true
end

local function refill(now)
    if lastRefill then
        tokens = math.min(BURST, tokens + (now - lastRefill) * RATE)
    end
    lastRefill = now
end

local function refuse(code)
    local key = RESULT_NAMES[code] or tostring(code)
    stats.refused[key] = (stats.refused[key] or 0) + 1
    if code == -6 then
        -- not declared, or the registration went (a NightCoop restart of the SDK): register again
        registered = false
    end
end

local function label(item)
    return string.format("%s%s on %s", item.stop and "stop of " or "", item.event, Trace.Id(item.entity, true))
end

-- Sends one; true when it's done with (sent, or refused for good).
local function send(item, now)
    if not item.important then
        if tokens < 1 then
            stats.dropped = stats.dropped + 1
            Trace.Line("dropped over our own limit: " .. label(item))
            return true
        end
        tokens = tokens - 1
    end
    local ok, result = pcall(function()
        return NightCoopSdk.PlaySoundOn(MOD_ID, item.entity, item.event, item.stop)
    end)
    if not ok then
        Log.Problem("NightCoopSdk.PlaySoundOn failed: " .. tostring(result))
        Trace.Line("PlaySoundOn failed: " .. label(item) .. ": " .. tostring(result))
        return true
    end
    if result >= 0 then
        stats.sent = stats.sent + 1
        stats.reached = stats.reached + result
        lastSent = string.format("%s%s to %d partner(s)", item.stop and "stop " or "", item.event, result)
        Trace.Line(string.format("sent to %d partner(s), %.3f s after queued: %s", result, now - item.since, label(item)))
        return true
    end
    local reason = RESULT_NAMES[result] or tostring(result)
    if item.important and (result == -2 or result == -3) and now - item.since < RETRY_SECONDS then
        if not item.retrying then
            item.retrying = true
            Trace.Line("NightCoop said " .. reason .. ", trying again for 2 s: " .. label(item))
        end
        return false
    end
    refuse(result)
    Trace.Line("NightCoop refused (" .. reason .. "): " .. label(item))
    return true
end

-- Plays `event` (a game sound event name) on partners' copies of the entity
-- with this EntityID. opts.stop stops it there instead; opts.important keeps
-- trying for a while when NightCoop says "not now" or "over the limit", for a
-- sound whose loss would leave something on, like a horn's stop.
function Sounds.Play(entity, event, opts)
    opts = opts or {}
    if #queue >= MAX_QUEUED then
        stats.dropped = stats.dropped + 1
        Trace.Line(string.format("dropped, %d already queued: %s%s", #queue, opts.stop and "stop of " or "", event))
        return
    end
    table.insert(queue, {
        entity = entity, event = event, stop = opts.stop == true,
        important = opts.important == true, since = os.clock(),
    })
end

-- Queues a message to partners' copies of this mod: to is a peer, 0 the host
-- or -2 everyone; text is the payload. It goes out from Update.
function Sounds.Send(to, channel, text, reliable)
    if #outbox >= MAX_MESSAGES then
        Trace.Line("message dropped, the outbox is full: " .. (text:gsub("\t", " ")))
        return
    end
    table.insert(outbox, { to = to, channel = channel, text = text, reliable = reliable ~= false, since = os.clock() })
end

-- Calls fn(event) for each event NightCoop gives the mod, on the game thread:
-- { kind, peer, a, entityHash, ref (decimal text), removed, key, data, value }.
-- A partner's message is kind 2, peer the sender, a the channel, data the text.
function Sounds.OnEvent(fn)
    table.insert(listeners, fn)
end

-- Writes a line into nightcoop.log under the mod's id ("sdk: [xip.nightcoop-tweaks]"),
-- beside NightCoop's own lines of that moment. Game thread only, as every SDK call.
function Sounds.LogToNightCoop(text)
    pcall(function() NightCoopSdk.Log(MOD_ID, 1, text) end)
end

-- Our peer id in the session, -1 out of one.
function Sounds.LocalPeer()
    local ok, peer = pcall(function() return NightCoopSdk.LocalPeer() end)
    return ok and type(peer) == "number" and peer or -1
end

function Sounds.SetVersion(text)
    version = text
end

local function forget(why)
    if #queue > 0 or #outbox > 0 then
        Trace.Line(string.format("%d queued sound(s) and %d message(s) not sent: %s", #queue, #outbox, why))
    end
    queue = {}
    outbox = {}
end

function Sounds.Update()
    local now = os.clock()
    refill(now)
    if not sdkOn() then
        registered = false
        forget("NightCoop's SDK is off")
        return
    end
    if not register(now) then
        forget("not registered with NightCoop's SDK")
        return
    end
    drainEvents()
    if #queue == 0 and #outbox == 0 then
        return
    end
    if not inSession() then
        forget("not in a session")
        return
    end
    sendOutbox(now)
    local waiting = {}
    for _, item in ipairs(queue) do
        if not send(item, now) then
            table.insert(waiting, item)
        end
    end
    queue = waiting
end

-- On Reload All Mods and when the game closes: what's queued (a horn's or a
-- loop's stop) gets one try, then NightCoop forgets the mod.
function Sounds.Shutdown()
    if registered and inSession() then
        sendOutbox(os.clock())
        for _, item in ipairs(queue) do
            item.important = true
            send(item, math.huge)
        end
    end
    queue = {}
    outbox = {}
    if registered then
        pcall(function() NightCoopSdk.UnregisterMod(MOD_ID) end)
        registered = false
    end
end

function Sounds.Explain()
    local refused = {}
    for reason, count in pairs(stats.refused) do
        table.insert(refused, string.format("%s %d", reason, count))
    end
    table.sort(refused)
    local lines = {
        string.format("Sounds to partners: %s; %d sent, heard %d times, %d dropped over our own limit%s",
            registered and ("registered as " .. MOD_ID) or "not registered with NightCoop's SDK",
            stats.sent, stats.reached, stats.dropped,
            #refused > 0 and ("; refused: " .. table.concat(refused, ", ")) or ""),
    }
    if lastSent then
        table.insert(lines, "  last: " .. lastSent)
    end
    if stats.refused["not now"] then
        table.insert(lines, "  \"not now\" in a session: look in nightcoop.log for \"from another thread\"")
    end
    return lines
end

return Sounds
