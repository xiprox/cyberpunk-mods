-- Witness: every way this machine's game can sound a car's horn, written to
-- trace.log with the car and why, and a stray horn on a partner's car stopped.
--
-- The game sounds a car's horn through:
-- - VehicleComponent.ToggleVehicleHorn: the horn key (OnAction), a timed honk
--   (OnVehicleQuestHornEvent: a quest, or PlayDelayedHonk after a collision or
--   melee bump), a car hitting the player (OnVehicleHornProbEvent), and the end
--   of a timed honk (OnVehicleHornOffDelayEvent);
-- - the car alarm, which honks natively: VehicleComponent.OnCarAlarmHonk follows
--   it, and its state is the car's vehicleControllerPS.IsAlarmOn;
-- - the traffic system, whose Horn and HornForced actions reach a car as a
--   TrafficAudioEvent (VehicleObject.OnTrafficAudioEvent) and play natively;
-- - a partner's horn of ours, which tweak.lua plays on our copy of their car.
-- The engine may have a way with none of these marks. A crash of a car a
-- player sat in is written with its speed before and after, so a horn heard
-- after one can be placed.
--
-- NightCoop syncs none of these, so on our copy of a car a partner leads, a
-- horn our own game starts is heard by us alone: the partner never honked. It
-- is stopped (ToggleHorn(false), the car's horn events, its alarm), and after a
-- crash of such a car the stops go three more times. record/areas/nightcoop-tweaks/log.md has why.

local Ref = require("core/ref")
local Trace = require("core/trace")
local Vehicles = require("core/vehicles")
local Horns = require("tweaks/horn/horns")

local Witness = {}

local CARS_SECONDS = 0.5        -- how often the cars players sit in are looked up
local ALARM_SCAN_SECONDS = 1.0  -- how often cars near us are looked at for their alarm
local ALARM_RANGE = 60          -- m
local LOG_RANGE = 150           -- m: a horn farther from us, in no player's car, is only counted
local CRASH_DROP = 8.0          -- m/s of speed lost within CRASH_WINDOW: a crash
local CRASH_WINDOW = 0.4        -- s
local JUMP_SPEED = 120.0        -- m/s: faster than this is a jump of a copy's place, not driving
local SWEEPS = { 0.3, 1.5, 4.0 } -- s after a crash of a partner's car, the stops go again
local BUMP_LOG_IMPACT = 2.0     -- a bump of a player's car this hard or harder is written
local BUMP_CRASH_IMPACT = 6.5   -- AIGeneralSettings.minUnconsciousImpact: the game's own "hard"

-- audioTrafficVehicleAudioAction (audioSystem.script), in order from 0
local TRAFFIC_ACTIONS = { [0] = "StartEngine", "StopEngine", "StartWheel", "StopWheel", "StartRainLoop",
    "StopRainLoop", "Horn", "HornForced", "DisableAbilityToPlayRadio" }
local TRAFFIC_HORN = { Horn = true, HornForced = true }

local cars = {}      -- entity hash -> car a player sat in this session: { id, peer, name, ours, leader, ... }
local seats = {}     -- peer -> entity hash (or "away:<ref>") of the car they sit in, as last written
local pending = {}   -- what the hooks saw; Update writes and acts on it, on the game thread
local context        -- why ToggleVehicleHorn runs now, set by its caller's observer
local busy = function() return false end -- whether a partner's horn of ours plays on a car (tweak.lua)
local lastCars, lastAlarmScan = -math.huge, -math.huge
local alarms = {}    -- entity hash -> place, for each car near us whose alarm is on
local alarmUnreadable = false
local localPeer = -1
local counts = { horns = 0, far = 0, alarms = 0, traffic = 0, crashes = 0, silenced = 0 }

local function call(fn)
    local ok, result = pcall(fn)
    if ok then
        return result
    end
    return nil
end

local function distance(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function distanceToUs(vehicle)
    local player = Game.GetPlayer()
    if not player or not vehicle then
        return nil
    end
    return call(function() return distance(player:GetWorldPosition(), vehicle:GetWorldPosition()) end)
end

local function peerName(peer)
    local name = call(function() return NightCoopSdk.PeerName(peer) end)
    return (name and name ~= "") and name or ("peer " .. peer)
end

-- Who leads the car now, by NightCoop: "we lead it", "<name> leads it" or "not synced".
local function leaderText(id)
    local leader = call(function() return NightCoopSdk.EntityLeader(id) end)
    if leader == nil then
        return "leader unknown", nil
    elseif leader < 0 then
        return "not synced (purely ours)", leader
    elseif leader == localPeer then
        return "we lead it", leader
    end
    return peerName(leader) .. " leads it", leader
end

local function resourceOf(vehicle)
    return call(function() return Vehicles.AudioResource(vehicle, Horns) end) or "?"
end

-- The horn events this car's horn could be sounding: its player resource's,
-- that resource's traffic one, and its own AudioResourceName's, police ones too.
local function hornEventsOf(vehicle)
    local names = {}
    local record = call(function() return vehicle:GetRecord() end)
    if record then
        local player = call(function() return record:Player_audio_resource() end)
        local other = call(function() return NameToString(record:AudioResourceName()) end)
        for _, name in ipairs({ player, player and (player .. "_traffic"), other }) do
            if name and name ~= "" then
                table.insert(names, name)
            end
        end
    end
    local events, seen = {}, {}
    for _, name in ipairs(names) do
        local horn = Horns[name]
        if horn then
            for _, event in ipairs({ horn.on or false, horn.policeOn or false }) do
                if event and not seen[event] then
                    seen[event] = true
                    table.insert(events, event)
                end
            end
        end
    end
    return events
end

local function whose(car)
    if not car then
        return "no player's car"
    end
    local parts = {}
    if car.ours then
        table.insert(parts, "we sit in it")
    end
    if car.peer then
        table.insert(parts, string.format("%s's car (%s)", car.name or ("peer " .. car.peer), car.seat or "sat in it earlier"))
    end
    return #parts > 0 and table.concat(parts, ", ") or "a car a player sat in earlier"
end

-- One line about a car: its ids, sound, whose it is, who leads it, where.
local function describe(id, vehicle)
    vehicle = vehicle or Game.FindEntityByID(id)
    local car = cars[Trace.Hash(id)]
    local dist = distanceToUs(vehicle)
    return string.format("%s [%s; %s; %s] at %s, %s from us", Trace.Id(id, true),
        vehicle and resourceOf(vehicle) or "?", whose(car), (leaderText(id)),
        vehicle and Trace.Place(vehicle) or "(not in our world)", dist and string.format("%.0f m", dist) or "? m")
end

-- A partner's car: one a partner sat in this session, which a partner leads now.
local function partnersCar(id)
    local car = cars[Trace.Hash(id)]
    if not car or not car.peer then
        return false
    end
    local _, leader = leaderText(id)
    return leader ~= nil and leader >= 0 and leader ~= localPeer
end

-- The car's alarm, read as the game reads it: its vehicleControllerPS, from the
-- script function that gives it (private, which CET may not call), else the way
-- that function finds it (VehicleComponentPS.GetVehicleControllerPSConst).
local function alarmOn(vehicle)
    local ok, ps = pcall(function() return vehicle:GetVehiclePS():GetVehicleControllerPSConst() end)
    if not ok or ps == nil then
        local pid = Game.CreatePersistentID(vehicle:GetEntityID(), CName.new("VehicleController"))
        ps = Game.GetPersistencySystem():GetConstAccessToPSObject(pid, CName.new("gamevehicleControllerPS"))
    end
    return ps ~= nil and ps:IsAlarmOn()
end

-- Stops every horn this car could be sounding on our machine, and writes what.
local function silence(id, why)
    local vehicle = Game.FindEntityByID(id)
    if not vehicle then
        Trace.Line(string.format("stray horn not stopped, %s isn't in our world (%s)", Trace.Id(id, true), why))
        return
    end
    if busy(id) then
        Trace.Line(string.format("stray horn on %s left alone, a partner's horn of ours plays on it (%s)",
            describe(id, vehicle), why))
        return
    end
    local done = {}
    if pcall(function() vehicle:ToggleHorn(false, false) end) then
        table.insert(done, "ToggleHorn(false)")
    end
    local events = hornEventsOf(vehicle)
    for _, event in ipairs(events) do
        pcall(function() GameObject.StopSoundEvent(vehicle, CName.new(event)) end)
        pcall(function() Game.GetAudioSystem():Stop(CName.new(event), id) end)
    end
    if #events > 0 then
        table.insert(done, "stopped " .. table.concat(events, ", "))
    end
    local ok, on = pcall(alarmOn, vehicle)
    if ok and on and pcall(function() vehicle:GetVehiclePS():DisableAlarm() end) then
        table.insert(done, "alarm switched off")
    end
    counts.silenced = counts.silenced + 1
    Trace.Line(string.format("stopped a stray horn on %s (%s): %s", describe(id, vehicle), why,
        #done > 0 and table.concat(done, "; ") or "nothing could be done"))
end

local function sweepAfter(car, why)
    local now = os.clock()
    car.sweeps = {}
    for i, after in ipairs(SWEEPS) do
        table.insert(car.sweeps, { at = now + after, why = string.format("%s, stop %d of %d", why, i, #SWEEPS) })
    end
end

-- From the hooks, which may run off the game thread: only noted here.
local function note(item)
    item.t = os.clock()
    item.clock = os.date("%H:%M:%S")
    if #pending < 512 then
        table.insert(pending, item)
    end
end

-- tweak.lua's observer of ToggleVehicleHorn passes every call on here.
function Witness.Toggled(component, state, isPolice)
    local vehicle = component:GetVehicle()
    if not vehicle then
        return
    end
    note({ kind = "toggle", id = vehicle:GetEntityID(), state = state, police = isPolice,
           why = context or "a script with no caller we watch" })
end

-- tweak.lua: whether a partner's horn of ours plays on this car now.
function Witness.SetBusy(fn)
    busy = fn
end

local function handleToggle(item)
    counts.horns = counts.horns + 1
    local vehicle = Game.FindEntityByID(item.id)
    local car = cars[Trace.Hash(item.id)]
    local dist = distanceToUs(vehicle)
    if not car and (dist == nil or dist > LOG_RANGE) then
        counts.far = counts.far + 1
        return
    end
    Trace.Line(string.format("horn %s by the game (%s, at %s): %s%s", item.state and "ON" or "off", item.why,
        item.clock, describe(item.id, vehicle), item.police and ", police horn" or ""))
    if item.state and partnersCar(item.id) then
        silence(item.id, "our game honked a partner's car: " .. item.why)
    end
end

local function handle(item)
    if item.kind == "toggle" then
        handleToggle(item)
        return
    end
    local vehicle = Game.FindEntityByID(item.id)
    local car = cars[Trace.Hash(item.id)]
    local dist = distanceToUs(vehicle)
    local near = car ~= nil or (dist ~= nil and dist <= LOG_RANGE)
    if item.kind == "alarmHonk" then
        counts.alarms = counts.alarms + 1
        if near then
            Trace.Line(string.format("car alarm honk %s (OnCarAlarmHonk, at %s): %s", item.on and "ON" or "off",
                item.clock, describe(item.id, vehicle)))
        end
        if item.on and partnersCar(item.id) then
            silence(item.id, "its alarm honked on our machine")
        end
    elseif item.kind == "alarmEvent" then
        if near then
            Trace.Line(string.format("car alarm %s (at %s): %s", item.what, item.clock, describe(item.id, vehicle)))
        end
    elseif item.kind == "traffic" then
        local action = TRAFFIC_ACTIONS[item.action] or tostring(item.action)
        if TRAFFIC_HORN[action] then
            counts.traffic = counts.traffic + 1
        end
        if (TRAFFIC_HORN[action] and near) or car then
            Trace.Line(string.format("traffic audio action %s (at %s): %s", action, item.clock, describe(item.id, vehicle)))
        end
        if TRAFFIC_HORN[action] and partnersCar(item.id) then
            silence(item.id, "the traffic system's " .. action .. " on our machine")
        end
    elseif item.kind == "bump" then
        Trace.Line(string.format("bump of a player's car, impact %.1f%s%s (at %s): %s", item.impact,
            item.inTraffic and ", in traffic" or "", item.hitVehicle and ", hit a vehicle" or "", item.clock,
            describe(item.id, vehicle)))
        if car and item.impact >= BUMP_CRASH_IMPACT and partnersCar(item.id) then
            sweepAfter(car, string.format("after its bump of %.1f at %s", item.impact, item.clock))
        end
    elseif item.kind == "unconscious" then
        Trace.Line(string.format("the game knocked out the people in a car (TriggerUnconsciousBehaviorForPassengers, at %s): %s",
            item.clock, describe(item.id, vehicle)))
        if partnersCar(item.id) then
            silence(item.id, "the game knocked out its driver on our machine")
            if car then
                sweepAfter(car, "after its driver was knocked out at " .. item.clock)
            end
        end
    elseif item.kind == "destruction" and near then
        Trace.Line(string.format("vehicle destruction event (at %s): %s", item.clock, describe(item.id, vehicle)))
    end
end

-- The cars players sit in, by NightCoop: each partner's (PartnerVehicle) and ours.
local function refreshCars()
    localPeer = call(function() return NightCoopSdk.LocalPeer() end) or -1
    local peers = call(function() return NightCoopSdk.Peers() end) or {}
    for _, peer in ipairs(peers) do
        if peer ~= localPeer then
            local ref = call(function() return NightCoopSdk.PartnerVehicle(peer) end)
            local refText = ref and Trace.Digits(ref) or "0"
            local seat
            if refText ~= "0" then
                local id = call(function() return NightCoopSdk.EntityOfRef(ref) end)
                if Ref.Defined(id) then
                    seat = Trace.Hash(id)
                    local car = cars[seat] or { id = id, since = os.date("%H:%M:%S") }
                    cars[seat] = car
                    car.id, car.peer, car.name, car.ref = id, peer, peerName(peer), refText
                    local flags = call(function() return NightCoopSdk.PartnerFlags(peer) end)
                    car.seat = "sits in it now"
                    if seats[peer] ~= seat then
                        Trace.Line(string.format("%s sits in %s (partner flags %s)", peerName(peer), describe(id),
                            tostring(flags)))
                    end
                else
                    seat = "away:" .. refText
                    if seats[peer] ~= seat then
                        Trace.Line(string.format("%s sits in %s, a car not in our world", peerName(peer), Trace.Ref(refText)))
                    end
                end
            end
            if seat == nil and seats[peer] ~= nil then
                local was = cars[seats[peer]]
                if was then
                    was.seat = "got out"
                end
                Trace.Line(string.format("%s got out of %s", peerName(peer), was and describe(was.id) or seats[peer]))
            end
            seats[peer] = seat
        end
    end
    local ours = Vehicles.Mounted()
    local oursHash = ours and Trace.Hash(ours:GetEntityID()) or nil
    for hash, car in pairs(cars) do
        if car.ours and hash ~= oursHash then
            car.ours = false
            Trace.Line("we got out of " .. describe(car.id))
        end
    end
    if ours then
        local car = cars[oursHash]
        if not car or not car.ours then
            car = car or { id = ours:GetEntityID(), since = os.date("%H:%M:%S") }
            cars[oursHash] = car
            car.ours = true
            Trace.Line("we sit in " .. describe(car.id, ours))
        end
    end
end

-- A crash of a car a player sat in: its speed falls by CRASH_DROP within
-- CRASH_WINDOW. A copy's place can jump, which is no crash, so a speed past
-- JUMP_SPEED starts the count again.
local function watchCrashes(now)
    for _, car in pairs(cars) do
        local vehicle = Game.FindEntityByID(car.id)
        local pos = vehicle and call(function() return vehicle:GetWorldPosition() end)
        if not pos then
            car.lastPos, car.speeds = nil, nil
        elseif not car.lastPos then
            car.lastPos, car.lastT, car.speeds = pos, now, {}
        elseif now - car.lastT >= 0.05 then
            local speed = distance(pos, car.lastPos) / (now - car.lastT)
            car.lastPos, car.lastT = pos, now
            if speed > JUMP_SPEED then
                car.speeds = {}
            else
                local fastest = speed
                local kept = {}
                for _, sample in ipairs(car.speeds) do
                    if now - sample.t <= CRASH_WINDOW then
                        table.insert(kept, sample)
                        fastest = math.max(fastest, sample.speed)
                    end
                end
                table.insert(kept, { t = now, speed = speed })
                car.speeds = kept
                if fastest - speed >= CRASH_DROP and now - (car.lastCrash or -math.huge) > 2.0 then
                    car.lastCrash = now
                    counts.crashes = counts.crashes + 1
                    Trace.Line(string.format("CRASH of %s: %.0f m/s to %.0f m/s within %.1f s", describe(car.id, vehicle),
                        fastest, speed, CRASH_WINDOW))
                    if partnersCar(car.id) then
                        sweepAfter(car, "after its crash at " .. os.date("%H:%M:%S"))
                    end
                end
            end
        end
    end
end

local function runSweeps(now)
    for _, car in pairs(cars) do
        if car.sweeps and #car.sweeps > 0 and now >= car.sweeps[1].at then
            local sweep = table.remove(car.sweeps, 1)
            silence(car.id, sweep.why)
        end
    end
end

-- Every car near us looked at for its alarm, a line when one goes on or off.
local function scanAlarms(now)
    if alarmUnreadable or now - lastAlarmScan < ALARM_SCAN_SECONDS then
        return
    end
    lastAlarmScan = now
    local player = Game.GetPlayer()
    if not player then
        return
    end
    local origin = player:GetWorldPosition()
    local seen = {}
    for _, entity in ipairs(Game.GetEntityList()) do
        if entity:IsA("vehicleBaseObject") then
            local dist = distance(origin, entity:GetWorldPosition())
            if dist <= ALARM_RANGE then
                local ok, on = pcall(alarmOn, entity)
                if not ok then
                    alarmUnreadable = true
                    Trace.Line("car alarms can't be read, so they aren't watched: " .. tostring(on))
                    return
                end
                if on then
                    local id = entity:GetEntityID()
                    local hash = Trace.Hash(id)
                    seen[hash] = true
                    if not alarms[hash] then
                        Trace.Line("car alarm ON: " .. describe(id, entity))
                        if partnersCar(id) then
                            silence(id, "its alarm went on on our machine")
                        end
                    end
                    alarms[hash] = Trace.Place(entity)
                end
            end
        end
    end
    for hash, place in pairs(alarms) do
        if not seen[hash] then
            Trace.Line(string.format("car alarm off, or the car gone or out of %d m: entity %s, last at %s", ALARM_RANGE,
                hash, place))
            alarms[hash] = nil
        end
    end
end

-- Why the horn is toggled, from the caller's observer to ToggleVehicleHorn's.
local function watchCaller(class, fn, why)
    ObserveBefore(class, fn, function() context = why end)
    ObserveAfter(class, fn, function() context = nil end)
end

local function idOfComponent(component)
    local vehicle = component:GetVehicle()
    return vehicle and vehicle:GetEntityID() or nil
end

local function guarded(name, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then
            Trace.Line("witness hook " .. name .. " failed: " .. tostring(err))
        end
    end
end

function Witness.Init()
    watchCaller("VehicleComponent", "OnAction", "the horn key, or another input in a car")
    watchCaller("VehicleComponent", "OnVehicleQuestHornEvent", "a timed honk: a quest's, or the game's after a collision or melee bump")
    watchCaller("VehicleComponent", "OnVehicleHornProbEvent", "a car hit the player, so its driver honks")
    watchCaller("VehicleComponent", "OnVehicleHornOffDelayEvent", "the end of a timed honk")
    Observe("VehicleComponent", "OnCarAlarmHonk", guarded("OnCarAlarmHonk", function(self, on)
        local id = idOfComponent(self)
        if id then
            note({ kind = "alarmHonk", id = id, on = on })
        end
    end))
    Observe("VehicleComponent", "OnForceCarAlarm", guarded("OnForceCarAlarm", function(self)
        local id = idOfComponent(self)
        if id then
            note({ kind = "alarmEvent", id = id, what = "forced on (ForceCarAlarm)" })
        end
    end))
    Observe("VehicleComponent", "OnDisableAlarm", guarded("OnDisableAlarm", function(self)
        local id = idOfComponent(self)
        if id then
            note({ kind = "alarmEvent", id = id, what = "switched off by its timer (DisableAlarmEvent)" })
        end
    end))
    Observe("VehicleObject", "OnTrafficAudioEvent", guarded("OnTrafficAudioEvent", function(self, evt)
        local action = call(function() return EnumInt(evt.audioAction) end)
        note({ kind = "traffic", id = self:GetEntityID(), action = action })
    end))
    Observe("VehicleObject", "OnVehicleBumpEvent", guarded("OnVehicleBumpEvent", function(self, evt)
        local id = self:GetEntityID()
        local impact = evt.impactVelocityChange or 0
        if cars[Trace.Hash(id)] and impact >= BUMP_LOG_IMPACT then
            note({ kind = "bump", id = id, impact = impact, inTraffic = evt.isInTraffic, hitVehicle = evt.hitVehicle })
        end
    end))
    Observe("VehicleObject", "TriggerUnconsciousBehaviorForPassengers", guarded("TriggerUnconsciousBehaviorForPassengers",
        function(self)
            note({ kind = "unconscious", id = self:GetEntityID() })
        end))
    Observe("VehicleObject", "OnVehicleDestructionEvent", guarded("OnVehicleDestructionEvent", function(self)
        note({ kind = "destruction", id = self:GetEntityID() })
    end))
end

function Witness.Update()
    local now = os.clock()
    if now - lastCars >= CARS_SECONDS then
        lastCars = now
        refreshCars()
    end
    local items = pending
    pending = {}
    for _, item in ipairs(items) do
        local ok, err = pcall(handle, item)
        if not ok then
            Trace.Line("witness failed on a " .. tostring(item.kind) .. ": " .. tostring(err))
        end
    end
    watchCrashes(now)
    runSweeps(now)
    local ok, err = pcall(scanAlarms, now)
    if not ok then
        alarmUnreadable = true
        Trace.Line("the car alarm watch failed and is off until Reload All Mods: " .. tostring(err))
    end
end

function Witness.Explain()
    local tracked = 0
    for _ in pairs(cars) do
        tracked = tracked + 1
    end
    return string.format("Horn witness: %d players' car(s) watched; %d horn toggle(s) by the game (%d far off, not written), "
        .. "%d alarm honk(s), %d traffic horn(s), %d crash(es), %d stray horn(s) stopped", tracked, counts.horns,
        counts.far, counts.alarms, counts.traffic, counts.crashes, counts.silenced)
end

return Witness
