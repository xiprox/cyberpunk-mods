-- Horn: partners hear the horn of the car or bike we drive, and no horn sounds
-- on a partner's car that nobody honked.
--
-- NightCoop passes a police AV's horn on, but no car's. Through NightCoop's own
-- sound (PlaySoundOn) a partner's copy of our horn could go on sounding where it
-- started, after quick taps, which nothing on the sender's side could stop
-- (record/areas/nightcoop-tweaks/log.md, 2026-11-15). So the horn goes between copies of this mod:
-- - The driver's copy sends "on" (the car's NightCoop network id and its horn
--   events, from the game's audio metadata, tools/make-sound-tables.py), "hold"
--   every HOLD_SECONDS while the key is held, and "off" on release.
-- - Each partner's copy finds its own copy of the car, plays the horn on it
--   (GameObject.PlaySoundEvent, the game's way for a sound on an entity), and
--   stops it on "off", before the same player's next "on", when no "hold" has
--   come for WATCHDOG_SECONDS, when the car leaves its world, or when the
--   player leaves. Every step goes to trace.log on the machine that does it.
-- Every other way the game sounds a horn is witnessed in witness.lua.

local Log = require("core/log")
local Ref = require("core/ref")
local Sounds = require("core/sounds")
local Trace = require("core/trace")
local Vehicles = require("core/vehicles")
local Horns = require("tweaks/horn/horns")
local Witness = require("tweaks/horn/witness")

local Tweak = { name = "Horn" }

local CHANNEL = 1              -- our channel of the mod's messages for the horn
local HOLD_SECONDS = 0.5       -- the driver says the horn is still held this often
local WATCHDOG_SECONDS = 1.5   -- a partner's horn with no word for this long is stopped
local RESTOP_SECONDS = 0.5     -- a stopped horn is stopped again after this, in case it started late
local CHECK_SECONDS = 0.5      -- how often a horn of ours is checked against our seat
local TEST_LEAD_SECONDS = 3.0  -- HornTest: time to close the overlay and drive off
local TEST_HOLD_SECONDS = 3.0  -- HornTest: how long the test's horn is held
local TEST_TAPS = 5            -- HornTest("burst"): taps 0.1 s long, 0.15 s apart, as Bossun's on 2026-11-15
local TEST_TAP_SECONDS, TEST_GAP_SECONDS = 0.1, 0.15

-- Every event of the horn table: a partner's message may name only these.
local KNOWN = {}
for _, horn in pairs(Horns) do
    for _, event in pairs(horn) do
        KNOWN[event] = true
    end
end

local enabled = true
local seq = 0
local honk       -- our horn while held: { seq, id, on, off, name, police, lastHold }
local outgoing = {} -- from the hook to Update: { what = "on" | "off", honk }
local lastCheck = -math.huge
local heard = {}  -- peer -> a partner's horn playing here: { seq, id, hash, on, off, name, started, lastHeard, place }
local restops = {} -- { id, hash, on, at, why }
local stats = { pressed = 0, played = 0, stopped = 0, watchdog = 0 }
-- How a partner's horn plays here: "event", the game's way for a sound on an
-- entity (it goes with the car), or "system", AudioSystem.Play with the car's
-- EntityID, NightCoop's way, which partners heard on 2026-11-13. Switch with
-- GetMod("NightCoopTweaks").HornPlayWay(way) if one turns out silent.
local playWay = "event"

local function playOn(vehicle, id, event)
    if playWay == "system" then
        Game.GetAudioSystem():Play(CName.new(event), id)
    else
        GameObject.PlaySoundEvent(vehicle, CName.new(event))
    end
end
local report = "no horn yet"
local test       -- HornTest: { way, id, steps = { { after, event, stop } }, step, at }
local stopAll    -- StopHorns: asked for, runs at the next Update

local function fields(text)
    local out = {}
    for field in (text .. "\t"):gmatch("([^\t]*)\t") do
        table.insert(out, field)
    end
    return out
end

local function peerName(peer)
    local ok, name = pcall(function() return NightCoopSdk.PeerName(peer) end)
    return (ok and name and name ~= "") and name or ("peer " .. peer)
end

-- The driver's side ----------------------------------------------------------

local function release(why)
    if honk then
        table.insert(outgoing, { what = "off", honk = honk, why = why })
        honk = nil
    end
end

-- VehicleComponent.ToggleVehicleHorn(state, isPolice): the driver's horn key,
-- and every other honk of the game; the witness writes each.
local function onToggle(component, state, isPolice)
    Witness.Toggled(component, state, isPolice)
    local vehicle = component:GetVehicle()
    if not vehicle then
        return
    end
    local id = vehicle:GetEntityID()
    if not state then
        if honk and Ref.SameId(honk.id, id) then
            release("released")
        end
        return
    end
    if not enabled or vehicle:IsA("vehicleAVBaseObject") or not Vehicles.Drives(vehicle) then
        return
    end
    local name = Vehicles.AudioResource(vehicle, Horns)
    local horn = Horns[name]
    if not horn then
        report = "no horn sound known for this vehicle (" .. tostring(name) .. ")"
        Log.Problem("Horn: no horn sound known for the audio resource '" .. tostring(name) .. "'")
        Trace.Line("horn pressed in " .. Trace.Id(id) .. ", no horn sound known for '" .. tostring(name) .. "'")
        return
    end
    release("pressed in another car")
    local on = isPolice and horn.policeOn or horn.on
    local off = isPolice and horn.policeOff or horn.off
    if isPolice and not horn.policeOn then
        on, off = horn.on, horn.off
    end
    seq = seq + 1
    honk = { seq = seq, id = id, on = on, off = off, name = name, police = isPolice == true,
             place = Trace.Place(vehicle), pressedAt = os.clock() }
    table.insert(outgoing, { what = "on", honk = honk })
    stats.pressed = stats.pressed + 1
    report = string.format("%d press(es); last: %s (%s)", stats.pressed, on, name)
end

-- On the game thread: the messages, with the car's network id (an SDK call).
local function sendOutgoing(now)
    for _, item in ipairs(outgoing) do
        local h = item.honk
        if item.what == "on" then
            local ok, ref = pcall(function() return NightCoopSdk.EntityRef(h.id) end)
            h.ref = ok and Trace.Digits(ref) or "0"
            Trace.Line(string.format("horn #%d pressed in %s at %s (%s%s): %s, stop event %s; telling partners",
                h.seq, Trace.Id(h.id, true), h.place, h.name, h.police and ", police" or "", h.on, tostring(h.off)))
            if h.ref == "0" then
                Trace.Line(string.format("horn #%d: NightCoop doesn't sync this car, partners find it by the car we sit in", h.seq))
            end
            Sounds.Send(-2, CHANNEL, table.concat({ "on", h.seq, h.ref, h.name, h.on, h.off or "-",
                h.police and "1" or "0" }, "\t"), true)
            h.lastHold = now
        else
            local vehicle = Game.FindEntityByID(h.id)
            Trace.Line(string.format("horn #%d %s after %.2f s, in %s at %s; telling partners", h.seq, item.why,
                now - h.pressedAt, Trace.Id(h.id, true), vehicle and Trace.Place(vehicle) or "(the car isn't here)"))
            Sounds.Send(-2, CHANNEL, "off\t" .. h.seq, true)
        end
    end
    outgoing = {}
    if honk and now - honk.lastHold >= HOLD_SECONDS then
        honk.lastHold = now
        Sounds.Send(-2, CHANNEL, "hold\t" .. honk.seq, true)
    end
end

-- The partner's side ---------------------------------------------------------

local function carHere(peer, refText)
    if refText and refText ~= "0" then
        local u64 = Ref.U64(refText)
        local ok, id = pcall(function() return NightCoopSdk.EntityOfRef(u64) end)
        if ok and Ref.Defined(id) then
            return id, "by its network id"
        end
    end
    local ok, ref = pcall(function() return NightCoopSdk.PartnerVehicle(peer) end)
    if ok and ref and Trace.Digits(ref) ~= "0" then
        local fine, id = pcall(function() return NightCoopSdk.EntityOfRef(ref) end)
        if fine and Ref.Defined(id) then
            return id, "by the car NightCoop says they sit in, " .. Trace.Ref(ref)
        end
    end
    return nil, "not in our world"
end

local function stopHeard(peer, why)
    local h = heard[peer]
    if not h then
        return
    end
    heard[peer] = nil
    local vehicle = Game.FindEntityByID(h.id)
    if vehicle then
        if h.off then
            pcall(playOn, vehicle, h.id, h.off)
        end
        pcall(function() GameObject.StopSoundEvent(vehicle, CName.new(h.on)) end)
    end
    pcall(function() Game.GetAudioSystem():Stop(CName.new(h.on), h.id) end)
    table.insert(restops, { id = h.id, hash = h.hash, on = h.on, at = os.clock() + RESTOP_SECONDS,
                            why = string.format("%s's horn #%d", peerName(peer), h.seq) })
    stats.stopped = stats.stopped + 1
    Trace.Line(string.format("stopped %s's horn #%d (%s) after %.2f s: %s, stop event %s; it started at %s, the car is at %s",
        peerName(peer), h.seq, why, os.clock() - h.started, h.on, tostring(h.off), h.place,
        vehicle and Trace.Place(vehicle) or "(gone from our world)"))
end

local function heardOn(peer, f)
    local hornSeq, refText, name, on, off, police = tonumber(f[2]), f[3], f[4], f[5], f[6], f[7]
    if not hornSeq or not KNOWN[on] or (off ~= "-" and not KNOWN[off]) then
        Trace.Line(string.format("%s sent a horn message we don't take: %s", peerName(peer),
            NightCoopSdk.CleanText(table.concat(f, " "), 200)))
        return
    end
    if heard[peer] then
        stopHeard(peer, "their next horn came before this one's stop")
    end
    local id, how = carHere(peer, refText)
    if not id then
        Trace.Line(string.format("%s's horn #%d (%s): their car, %s, is %s; not played", peerName(peer), hornSeq, on,
            Trace.Ref(refText), how))
        return
    end
    local vehicle = Game.FindEntityByID(id)
    if not vehicle then
        Trace.Line(string.format("%s's horn #%d: %s found %s but isn't spawned; not played", peerName(peer), hornSeq,
            Trace.Id(id), how))
        return
    end
    local ok, err = pcall(playOn, vehicle, id, on)
    stats.played = stats.played + 1
    local oneShot = off == "-"
    Trace.Line(string.format("playing %s's horn #%d%s on %s at %s, found %s, the %s way (%s%s): %s%s%s", peerName(peer),
        hornSeq, oneShot and " (a one-shot beep)" or "", Trace.Id(id, true), Trace.Place(vehicle), how, playWay, name,
        police == "1" and ", police" or "", on, oneShot and "" or (", stop event " .. off),
        ok and "" or ("; playing failed: " .. tostring(err))))
    if not oneShot then
        heard[peer] = { seq = hornSeq, id = id, hash = Trace.Hash(id), on = on, off = off, name = name,
                        started = os.clock(), lastHeard = os.clock(), place = Trace.Place(vehicle) }
    end
end

local function onMessage(event)
    if event.kind == 1 and (event.a == 2 or event.a == 4 or event.a == 6) then
        -- the session over, or the player left it or our world
        if event.a == 2 then
            for peer in pairs(heard) do
                stopHeard(peer, "the session is over")
            end
        else
            stopHeard(event.peer, event.a == 4 and "they left the session" or "they left our world")
        end
        return
    end
    if event.kind ~= 2 or event.a ~= CHANNEL then
        return
    end
    local peer = event.peer
    local f = fields(event.data)
    local h = heard[peer]
    if f[1] == "on" then
        heardOn(peer, f)
    elseif f[1] == "hold" then
        if h and tonumber(f[2]) == h.seq then
            h.lastHeard = os.clock()
        else
            Trace.Line(string.format("%s says horn #%s is still held, which isn't playing here", peerName(peer), tostring(f[2])))
        end
    elseif f[1] == "off" then
        if h and tonumber(f[2]) == h.seq then
            stopHeard(peer, "released")
        else
            Trace.Line(string.format("%s released horn #%s, which isn't playing here%s", peerName(peer), tostring(f[2]),
                h and string.format(" (#%d is)", h.seq) or ""))
        end
    else
        Trace.Line(string.format("%s sent a horn message we don't know: %s", peerName(peer),
            NightCoopSdk.CleanText(event.data, 200)))
    end
end

local function watchHeard(now)
    for peer, h in pairs(heard) do
        if now - h.lastHeard > WATCHDOG_SECONDS then
            stats.watchdog = stats.watchdog + 1
            stopHeard(peer, string.format("no word from them for %.1f s", now - h.lastHeard))
        elseif not Game.FindEntityByID(h.id) then
            stopHeard(peer, "their car left our world")
        end
    end
    local waiting = {}
    for _, r in ipairs(restops) do
        if now >= r.at then
            local newer = false
            for _, h in pairs(heard) do
                newer = newer or (h.hash == r.hash and h.on == r.on)
            end
            if newer then
                Trace.Line("second stop of " .. r.why .. " left out: a newer horn plays on that car")
            else
                local vehicle = Game.FindEntityByID(r.id)
                if vehicle then
                    pcall(function() GameObject.StopSoundEvent(vehicle, CName.new(r.on)) end)
                end
                pcall(function() Game.GetAudioSystem():Stop(CName.new(r.on), r.id) end)
                Trace.Line("second stop of " .. r.why .. ": " .. r.on)
            end
        else
            table.insert(waiting, r)
        end
    end
    restops = waiting
end

-- Diagnostics ----------------------------------------------------------------

-- HornTest's sound calls, one of two ways. AudioSystem.Play and Stop with the
-- car's EntityID and no emitter is how NightCoop plays a partner's mod sound:
-- its HandleEffect calls gameGameAudioSystem's Play and Stop by name (record/areas/nightcoop-tweaks/log.md,
-- 2026-11-15). "event" is how the game plays a sound on an entity, and how this
-- tweak plays a partner's horn (GameObject.PlaySoundEvent and StopSoundEvent).
local function testSound(event, stop)
    local vehicle = Game.FindEntityByID(test.id)
    if test.way == "event" then
        if vehicle then
            if stop then
                GameObject.StopSoundEvent(vehicle, CName.new(event))
            else
                GameObject.PlaySoundEvent(vehicle, CName.new(event))
            end
        end
    elseif stop then
        Game.GetAudioSystem():Stop(CName.new(event), test.id)
    else
        Game.GetAudioSystem():Play(CName.new(event), test.id)
    end
    Trace.Line(string.format("HornTest (%s): %s%s on %s at %s", test.way, stop and "stop of " or "", event,
        Trace.Id(test.id), vehicle and Trace.Place(vehicle) or "(the car isn't here)"))
end

-- What each HornTest plays, as { seconds after the step before, event, stop }.
-- "system" and "event": one honk held, then its stop event and 0.4 s later a
-- stop of the horn, as one press and release send. "burst": quick taps, each
-- start and stop event, and one stop of the horn 0.4 s after the last, as
-- 0.1.6 sent a partner's quick taps. "guarded": the same taps with a stop of
-- the horn before each start and right after each stop event.
local function testSteps(way, on, off)
    if way ~= "burst" and way ~= "guarded" then
        return { { 0, on, false }, { TEST_HOLD_SECONDS, off, false }, { 0.4, on, true } }
    end
    local steps = {}
    for i = 1, TEST_TAPS do
        local gap = i == 1 and 0 or TEST_GAP_SECONDS
        if way == "guarded" then
            table.insert(steps, { gap, on, true })
            gap = 0
        end
        table.insert(steps, { gap, on, false })
        table.insert(steps, { TEST_TAP_SECONDS, off, false })
        if way == "guarded" then
            table.insert(steps, { 0, on, true })
        end
    end
    table.insert(steps, { 0.4, on, true })
    return steps
end

local function runTest(now)
    while test and now >= test.at do
        local step = test.steps[test.step]
        testSound(step[2], step[3])
        test.step = test.step + 1
        local nextStep = test.steps[test.step]
        if not nextStep then
            Trace.Line("HornTest (" .. test.way .. ") done")
            test = nil
        else
            test.at = test.at + nextStep[1]
        end
    end
end

-- Every horn sound the table knows stopped with no entity, as the game stops a
-- sound that has none (GameObject.StopSound).
local function runStopAll()
    local audio = Game.GetAudioSystem()
    local seen, count = {}, 0
    for _, horn in pairs(Horns) do
        for _, event in pairs({ horn.on, horn.policeOn }) do
            if not seen[event] then
                seen[event] = true
                audio:Stop(CName.new(event))
                count = count + 1
            end
        end
    end
    Trace.Line(string.format("StopHorns: %d horn event(s) stopped with no entity", count))
    print(string.format("[NightCoop Tweaks] StopHorns: %d horn event(s) stopped with no entity", count))
end

-- CET's events ---------------------------------------------------------------

function Tweak.Init()
    Witness.SetBusy(function(id)
        local hash = Trace.Hash(id)
        for _, h in pairs(heard) do
            if h.hash == hash then
                return true
            end
        end
        return false
    end)
    Witness.Init()
    Sounds.OnEvent(onMessage)
    Observe("VehicleComponent", "ToggleVehicleHorn", function(self, state, isPolice)
        local ok, err = pcall(onToggle, self, state, isPolice)
        if not ok then
            Log.Problem("Horn: " .. tostring(err))
            Trace.Line("Horn failed: " .. tostring(err))
        end
    end)
end

function Tweak.Update()
    local now = os.clock()
    -- out of the seat with the key still held, or a load: the release won't come from that car
    if honk and now - lastCheck >= CHECK_SECONDS then
        lastCheck = now
        local vehicle = Game.FindEntityByID(honk.id)
        if not vehicle then
            release("ended: the car is gone here")
        elseif not Vehicles.Drives(vehicle) then
            release("ended: we're not in its driver seat")
        end
    end
    sendOutgoing(now)
    watchHeard(now)
    Witness.Update()
    runTest(now)
    if stopAll then
        stopAll = nil
        runStopAll()
    end
end

function Tweak.Shutdown()
    release("ended: Reload All Mods or the game closing")
    pcall(sendOutgoing, os.clock())
    for peer in pairs(heard) do
        stopHeard(peer, "Reload All Mods or the game closing")
    end
end

function Tweak.DrawOverlay()
    local was = enabled
    enabled = ImGui.Checkbox("Partners hear your horn", enabled)
    if was and not enabled then
        release("ended: switched off")
    end
    ImGui.TextWrapped(report)
    ImGui.TextWrapped(string.format("Partners' horns here: %d played, %d stopped (%d for lack of word)",
        stats.played, stats.stopped, stats.watchdog))
    ImGui.TextWrapped(Witness.Explain())
end

Tweak.api = {
    -- GetMod("NightCoopTweaks").HornTest(way), sitting in a car: 3 s later it
    -- plays that car's horn on our own machine as NightCoop played partners'
    -- mod sounds ("system", the default) or as this tweak plays a partner's horn
    -- ("event"), in the pattern testSteps gives: one honk held 3 s, or "burst"
    -- and "guarded" for quick taps the NightCoop way. trace.log has each step.
    HornTest = function(way)
        if way ~= "event" and way ~= "burst" and way ~= "guarded" then
            way = "system"
        end
        local vehicle = Vehicles.Mounted()
        if not vehicle then
            return "HornTest: sit in a car first"
        end
        local name = Vehicles.AudioResource(vehicle, Horns)
        local horn = Horns[name]
        if not horn or not horn.off then
            return "HornTest: no horn with a stop event known for '" .. tostring(name) .. "'"
        end
        test = { way = way, id = vehicle:GetEntityID(), steps = testSteps(way, horn.on, horn.off), step = 1,
                 at = os.clock() + TEST_LEAD_SECONDS }
        Trace.Line(string.format("HornTest (%s) asked for in %s (%s)", way, Trace.Id(test.id), name))
        return string.format("HornTest (%s): %s in %.0f s; close the overlay", way, horn.on, TEST_LEAD_SECONDS)
    end,
    -- GetMod("NightCoopTweaks").StopHorns(): every known horn sound stopped
    -- with no entity, for a horn left playing here.
    StopHorns = function()
        stopAll = true
        return "StopHorns: at the next frame"
    end,
    -- GetMod("NightCoopTweaks").HornPlayWay("event" | "system"): how partners'
    -- horns play on this machine from now until Reload All Mods (playWay above).
    HornPlayWay = function(way)
        if way == "event" or way == "system" then
            playWay = way
            Trace.Line("partners' horns play the " .. way .. " way from now on")
        end
        return "partners' horns play the " .. playWay .. " way"
    end,
}

return Tweak
