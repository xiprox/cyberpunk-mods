-- The NPCs near any player, watched twice a second: what they shoot at, what
-- their senses say of each player, and whether this machine's walls stand
-- between them. Lines go to sight.log only when an NPC starts or stops
-- shooting, or when its senses or its shots don't match the walls:
--
--   FIRE    an NPC starts or stops shooting, with its target and the sight to it
--   BLIND   an NPC we lead shoots at a player no ray from its eyes reaches
--   SEES    its senses see a player no ray reaches
--   DETECT  its detection of a player rises while no ray reaches them
--   KNOWS   its threat list has a player's place within 1.5 m while it hasn't
--           seen them for 3 s and no ray reaches them: someone told it
--
-- Only the machine that leads an NPC runs its senses and its aim, so these
-- come from NPCs we lead. A copy (an NPC a partner leads) gets FIRE lines with
-- the sight to our own player, and the partner who leads it sends us its view
-- (tweak.lua, "view" messages). record/areas/nightcoop-tweaks/log.md, 2026-11-18, has why.

local Los = require("tweaks/sighttrace/los")
local SightLog = require("tweaks/sighttrace/sightlog")
local Who = require("tweaks/sighttrace/who")
local Ref = require("core/ref")
local Trace = require("core/trace")

local Watch = {}

local SCAN_SECONDS = 0.5
local RADIUS = 70          -- m from a player's body, for an NPC's senses and sight of it
-- NPCs this far from a player are tracked for when they last shot, since
-- health lost to a forwarded hit came with no NPC seen shooting within 80 m in
-- 7 of 13 cases (2026-11-19).
local SCAN_RADIUS = 150
local PER_FRAME = 5        -- NPCs handled a frame, so a big fight's rays spread over frames
local KNOWS_ERROR = 1.5    -- m
local KNOWS_UNSEEN = 3.0   -- s
local DETECT_STEP = 0.5    -- detection points a check must rise by to count
local REPEAT = { BLIND = 1.5, SEES = 2.0, DETECT = 2.0, KNOWS = 3.0, COPY = 1.5 }
-- A copy facing us within this many degrees while it shoots is taken to shoot
-- at us. The first run wrote 80 COPY lines in 2 min for a copy 60 m off
-- shooting at someone else behind a wall 2 m before it (2026-11-18 22:49).
local COPY_FACING = 20
local FORGET_SECONDS = 20  -- an NPC not seen in a scan this long is forgotten

local list, cursor = {}, 1
local lastScan = -math.huge
local npcs = {}   -- entity hash -> { ub, hl, seen, id, lastShot }
local partsOf = {} -- entity hash -> its targeting components from the last scan, for Los.Origins
local pairsOf = {} -- "npc hash|body key" -> { det, last = { kind -> os.clock } }
local counts = { scanned = 0, combat = 0, ours = 0, copies = 0, shooting = 0, events = {} }
local UB, HL      -- enum numbers by name, filled on first use

local function enums()
    if UB then
        return
    end
    UB, HL = {}, {}
    for _, name in ipairs({ "Aim", "Attack", "ChargedAttack", "Defend", "Equip", "Normal", "Parry", "Reload", "Shoot", "Taunt" }) do
        local ok, v = pcall(function() return EnumInt(gamedataNPCUpperBodyState[name]) end)
        if ok then
            UB[name] = v
        end
    end
    for _, name in ipairs({ "Alerted", "Combat", "Dead", "Fear", "Relaxed", "Stealth", "Unconscious", "Wounded" }) do
        local ok, v = pcall(function() return EnumInt(gamedataNPCHighLevelState[name]) end)
        if ok then
            HL[name] = v
        end
    end
end

local function nameOf(map, value)
    for name, v in pairs(map) do
        if v == value then
            return name
        end
    end
    return tostring(value)
end

-- Every NPC within SCAN_RADIUS of `origin`, with its targeting components
-- (head, chest and the like), which the search returns as its parts.
local function scanFrom(origin, seen, found, parts)
    local ok, success, results = pcall(function()
        local query = Game["TSQ_NPC;"]()
        query.testedSet = gameTargetingSet.Complete -- every NPC in range, not only those in our view
        query.maxDistance = SCAN_RADIUS
        return Game.GetTargetingSystem():GetTargetParts(origin, query)
    end)
    if not ok or not success or type(results) ~= "table" then
        return
    end
    for _, part in ipairs(results) do
        local fine, component = pcall(function() return part:GetComponent(part) end)
        if not fine or not component then
            fine, component = pcall(function() return TS_TargetPartInfo.GetComponent(part) end)
        end
        local entity
        if fine and component then
            pcall(function() entity = component:GetEntity() end)
        end
        if entity and entity:IsA("NPCPuppet") then
            local hash = Trace.Hash(entity:GetEntityID())
            if not seen[hash] then
                seen[hash] = true
                table.insert(found, entity)
                parts[hash] = {}
            end
            table.insert(parts[hash], component)
        end
    end
end

-- Where an NPC looks and shoots from (Los.Origins), with the parts the last scan found.
function Watch.Origins(npc)
    local ok, id = pcall(function() return npc:GetEntityID() end)
    if not ok or not id then
        return {}
    end
    return Los.Origins(npc, partsOf[Trace.Hash(id)], Who.Weapon(npc))
end

local function originNames(origins)
    local names = {}
    for _, o in ipairs(origins) do
        table.insert(names, o.name)
    end
    return #names > 0 and table.concat(names, " and ") or "none"
end

-- What an NPC's senses and threat list say of one body. Each call on its own,
-- so one the game refuses doesn't lose the rest.
local function senseFacts(npc, body)
    local facts = { det = 0 }
    local senses
    pcall(function() senses = npc:GetSensesComponent() end)
    if senses then
        pcall(function() facts.vis = senses:IsAgentVisible(body.object) end)
        pcall(function() facts.det = senses:GetDetection(body.id) or 0 end)
        pcall(function() facts.tsv = senses:GetTimeSinceLastEntityVisible(body.id) end)
        pcall(function() facts.mult = senses:GetDetectionMultiplier(body.id) end)
        pcall(function() facts.traceEnd = senses:GetVisibilityTraceEndToAgentDist(body.object) end)
    end
    local tt
    pcall(function() tt = npc:GetTargetTrackerComponent() end)
    if tt then
        pcall(function()
            local has, tl = tt:ThreatFromEntity(body.object)
            if has and tl then
                facts.threat = {
                    visible = tl.visible, accuracy = tl.accuracy, sharedAccuracy = tl.sharedAccuracy,
                    value = tl.threat, status = Who.EnumInt(tl.status),
                    at = tl.location.position, last = tl.lastKnown.position, shared = tl.sharedLocation.position,
                }
            end
        end)
        pcall(function() facts.persistence = Who.EnumInt(tt:GetThreatPersistence(body.object)) end)
    end
    return facts
end

local function off(p, base)
    if not p or not base then
        return "?"
    end
    if p.x == 0 and p.y == 0 and p.z == 0 then
        return "none"
    end
    local d = Los.Dist(p, base)
    if d ~= d or d > 1e30 then
        return "none" -- an unset place is the float's largest value
    end
    return string.format("%.1f m", d)
end

-- The game gives the float's largest value (3.4e38) for "never seen" and "no trace".
local function amount(value, unit, none)
    if value == nil then
        return "?"
    elseif value > 1e30 then
        return none
    end
    return string.format("%.1f %s", value, unit)
end

local function describeFacts(facts, base)
    if not facts then
        return "senses not ours (a copy)"
    end
    local text = string.format("senses: visible %s, detection %.0f, unseen %s, detection mult %s, the game's sight trace ends %s from the body",
        facts.vis == nil and "?" or (facts.vis and "YES" or "no"), facts.det or 0,
        amount(facts.tsv, "s", "never seen"),
        facts.mult and string.format("%.2f", facts.mult) or "?",
        amount(facts.traceEnd, "m", "nowhere (no trace)"))
    local t = facts.threat
    if t then
        text = text .. string.format("; threat: visible %s, value %.2f, accuracy %.2f, shared accuracy %.2f, status %s, persistence %s; its place %s from the body, last known %s, shared %s",
            t.visible and "YES" or "no", t.value or 0, t.accuracy or 0, t.sharedAccuracy or 0, tostring(t.status),
            tostring(facts.persistence), off(t.at, base), off(t.last, base), off(t.shared, base))
    else
        text = text .. "; not in its threats"
    end
    return text
end

local function due(state, kind, now)
    local last = state.last[kind]
    if last and now - last < (REPEAT[kind] or 1.5) then
        return false
    end
    state.last[kind] = now
    return true
end

local function count(kind)
    counts.events[kind] = (counts.events[kind] or 0) + 1
end

-- One NPC against every body near it. bodies: { object, id, key, label, peer, isLocal, pos, crouched }.
-- hooks: { view = function(body, event, npc, eye, check, facts), event = function(kind) }
local function handle(npc, bodies, now, hooks, full)
    -- an NPC can be gone between the scan and its check ("Function 'GetEntityID'
    -- context must be 'entEntity'", 2026-11-18 23:23)
    local alive, id = pcall(function() return npc:GetEntityID() end)
    if not alive or not id then
        return
    end
    local hash = Trace.Hash(id)
    local dead = false
    pcall(function() dead = npc:IsDead() end)
    if dead then
        npcs[hash] = nil
        return
    end
    local hl, ub = -1, -1
    pcall(function() hl = EnumInt(npc:GetHighLevelStateFromBlackboard()) end)
    pcall(function() ub = EnumInt(npc:GetUpperBodyStateFromBlackboard()) end)
    local prev = npcs[hash] or {}
    local shooting = ub == UB.Shoot
    npcs[hash] = { ub = ub, hl = hl, seen = now, id = id, lastShot = shooting and now or prev.lastShot }

    local inFight = hl == HL.Combat or hl == HL.Alerted or hl == HL.Stealth
    if not inFight and not full then
        return
    end
    local npcPos = Los.Place(npc)
    if not npcPos then
        return
    end
    -- NPCs farther than RADIUS from every player are only tracked for their shots
    local near = full
    for _, body in ipairs(bodies) do
        near = near or (body.pos ~= nil and Los.Dist(body.pos, npcPos) <= RADIUS)
    end
    if not near then
        return
    end
    local mine = Who.Mine(id)
    local aiHere = mine ~= 0
    local wasShooting = prev.ub == UB.Shoot
    if hl == HL.Combat then
        counts.combat = counts.combat + 1
    end
    if mine == 1 then
        counts.ours = counts.ours + 1
    elseif mine == 0 then
        counts.copies = counts.copies + 1
    end
    if shooting then
        counts.shooting = counts.shooting + 1
    end

    local target = aiHere and Who.CombatTarget(npc) or nil
    local origins = Los.Origins(npc, partsOf[hash], Who.Weapon(npc))
    local eye = origins[1] and origins[1].pos or nil
    local eyeFrom = originNames(origins)
    local npcText
    local function npcName()
        npcText = npcText or (Who.Npc(npc) .. ", " .. Who.WeaponText(Who.Weapon(npc)))
        return npcText
    end

    local targetBody, targetCheck, localCheck
    for _, body in ipairs(bodies) do
        if body.pos and Los.Dist(body.pos, npcPos) <= RADIUS then
            local key = hash .. "|" .. body.key
            local state = pairsOf[key] or { det = 0, last = {} }
            pairsOf[key] = state
            local isTarget = target ~= nil and Ref.Same(target, body.object)
            local facts = aiHere and senseFacts(npc, body) or nil
            -- Rays cost frame time, so they go only where a line could come of them.
            local knowsPlace = facts and facts.threat and not facts.threat.visible and (facts.tsv or 0) >= KNOWS_UNSEEN
                and facts.threat.at and Los.Dist(facts.threat.at, body.pos) <= KNOWS_ERROR
            local interesting = full
                or (aiHere and isTarget and (shooting or ub == UB.Aim))
                or (not aiHere and body.isLocal and (shooting or wasShooting))
                or (facts and (facts.vis or knowsPlace
                    or (hl ~= HL.Combat and (facts.det or 0) > state.det + DETECT_STEP)))
            if interesting then
                local check = Los.CheckOrigins(origins, body.pos, body.crouched)
                local noSight = check ~= nil and check.blocked == 3
                local dist = Los.Dist(body.pos, npcPos)
                local facing = Los.FacingOff(npc, body.pos)
                local where = string.format("%s %s at %s, %.1f m from the npc at %s (rays from its %s, facing %s off this body); sight %s",
                    body.label, body.crouched == nil and "stance ?" or (body.crouched and "crouched" or "standing"),
                    Los.Text(body.pos), dist, Los.Text(npcPos), eyeFrom,
                    facing and string.format("%.0f deg", facing) or "?", Los.Describe(check))
                if isTarget then
                    targetBody, targetCheck = body, check
                elseif not aiHere and body.isLocal then
                    localCheck = check
                end

                local event
                if aiHere then
                    if shooting and isTarget and noSight and due(state, "BLIND", now) then
                        event = "BLIND"
                    elseif facts.vis and noSight and due(state, "SEES", now) then
                        event = "SEES"
                    elseif noSight and hl ~= HL.Combat and (facts.det or 0) > state.det + DETECT_STEP and due(state, "DETECT", now) then
                        event = "DETECT"
                    elseif noSight and knowsPlace and due(state, "KNOWS", now) then
                        event = "KNOWS"
                    end
                elseif body.isLocal and shooting and noSight and facing and facing <= COPY_FACING and due(state, "COPY", now) then
                    event = "COPY"
                end
                if event then
                    count(event)
                    SightLog.Line(event, string.format("%s %s; %s; %s; its state %s, upper body %s%s",
                        npcName(), isTarget and "fights" or "near", where, describeFacts(facts, body.pos),
                        nameOf(HL, hl), nameOf(UB, ub), event == "COPY" and " (its shots are decided by the peer leading it)" or ""))
                    hooks.event(event)
                elseif full then
                    SightLog.Line("STATE", string.format("%s; %s; %s; its state %s, upper body %s, %s",
                        npcName(), where, describeFacts(facts, body.pos), nameOf(HL, hl), nameOf(UB, ub),
                        isTarget and "IT FIGHTS THIS ONE" or "fights another"))
                end
                -- our view to the partner whose body it is, for their log
                if mine == 1 and not body.isLocal and body.peer >= 0
                    and ((isTarget and (shooting or ub == UB.Aim)) or event) then
                    hooks.view(body, event or (shooting and "FIRE" or "AIM"), npc, eye, check, facts)
                end
                if facts then
                    state.det = facts.det or 0
                end
            elseif facts then
                state.det = facts.det or 0
            end
        end
    end

    if shooting ~= wasShooting and prev.ub ~= nil then
        count(shooting and "FIRE" or "FIRE_END")
        local aim
        if targetBody then
            aim = string.format("at %s %.1f m away, sight %s", targetBody.label,
                Los.Dist(targetBody.pos, npcPos), Los.Describe(targetCheck))
        elseif target then
            aim = "at " .. (target:IsA("NPCPuppet") and Who.Npc(target) or Who.Record(target))
        elseif aiHere then
            aim = "with no combat target"
        else
            aim = "at whoever its leader's game has it fight; sight of you " .. Los.Describe(localCheck)
        end
        SightLog.Line("FIRE", string.format("%s %s shooting %s; its state %s", npcName(),
            shooting and "starts" or "stops", aim, nameOf(HL, hl)))
    end
end

-- Call every frame with the bodies of this frame. A new list of NPCs comes
-- every half second, and up to PER_FRAME of it are handled each frame.
function Watch.Update(origins, bodies, hooks)
    enums()
    local now = os.clock()
    if now - lastScan >= SCAN_SECONDS and cursor > #list then
        lastScan = now
        local seen, found, parts = {}, {}, {}
        for _, origin in ipairs(origins) do
            scanFrom(origin, seen, found, parts)
        end
        list, cursor, partsOf = found, 1, parts
        counts.scanned = #found
        counts.combat, counts.ours, counts.copies, counts.shooting = 0, 0, 0, 0
        for hash, npc in pairs(npcs) do
            if now - npc.seen > FORGET_SECONDS then
                npcs[hash] = nil
            end
        end
    end
    local last = math.min(#list, cursor + PER_FRAME - 1)
    for i = cursor, last do
        local npc = list[i]
        local ok, err = pcall(handle, npc, bodies, now, hooks, false)
        if not ok then
            hooks.problem("an NPC's check failed: " .. tostring(err))
        end
    end
    cursor = last + 1
end

-- Every NPC of the last scan, every body, at once: for a mark.
function Watch.Dump(bodies, hooks)
    enums()
    local now = os.clock()
    SightLog.Line("DUMP", string.format("%d npc(s) within %d m of a player, all at once", #list, SCAN_RADIUS))
    for _, npc in ipairs(list) do
        local ok, err = pcall(handle, npc, bodies, now, hooks, true)
        if not ok then
            SightLog.Line("DUMP", "an NPC's dump failed: " .. tostring(err))
        end
    end
end

-- "12 npc(s) near, 4 in combat (3 ours, 1 copy), 2 shooting; events: BLIND 3, ..."
function Watch.Summary()
    local events = {}
    for kind, n in pairs(counts.events) do
        table.insert(events, kind .. " " .. n)
    end
    table.sort(events)
    return string.format("%d npc(s) near, %d in combat, %d ours, %d copies, %d shooting; events so far: %s",
        counts.scanned, counts.combat, counts.ours, counts.copies, counts.shooting,
        #events > 0 and table.concat(events, ", ") or "none")
end

-- The EntityIDs of NPCs a check found shooting within the last `seconds`.
-- Each NPC is checked about twice a second and fires in bursts, so a window
-- of a few seconds finds the shooter of a hit its own check came between.
function Watch.Shooters(seconds)
    local now, found = os.clock(), {}
    for _, npc in pairs(npcs) do
        if npc.lastShot and now - npc.lastShot <= seconds then
            table.insert(found, npc.id)
        end
    end
    return found
end

-- The EntityIDs of NPCs fighting now (their last check within `seconds` found them in combat).
function Watch.Fighting(seconds)
    enums()
    local now, found = os.clock(), {}
    for _, npc in pairs(npcs) do
        if npc.hl == HL.Combat and now - npc.seen <= seconds then
            table.insert(found, npc.id)
        end
    end
    return found
end

function Watch.InCombat()
    return counts.combat > 0
end

function Watch.Reset()
    list, cursor = {}, 1
    npcs, pairsOf = {}, {}
end

return Watch
