-- Sight trace: a witness of enemies seeing or shooting a player through a wall.
--
-- The crew saw enemies see them and shoot them through walls in sessions
-- (2026-11-18). In NightCoop the player who leads an NPC runs its senses and
-- decides its shots, against the other players' bodies as they are in that
-- game, and a hit on a partner's body is forwarded to the partner. So a wall
-- between an NPC and you on your screen says nothing of what the leading game
-- saw. This writes sight.log on every machine (sightlog.lua):
--
--   HIT, HITWALL  every hit event on a player's body here, and whether the
--                 attacker's eyes had sight of it on this machine (hits.lua)
--   DAMAGE, DMGWALL  health we lost with no hit event, which is how a
--                 partner's forwarded hit arrives, with the NPCs shooting our way
--   FIRE, BLIND, SEES, DETECT, KNOWS, COPY  what NPCs near a player do and
--                 sense, against this machine's walls (watch.lua)
--   PEER, LAGWALL, NOSIGHT, PEERHIT  a partner's view of an NPC they lead
--                 fighting our body, put beside where we were at that moment on
--                 the shared clock, and whether their NPC's eyes would have
--                 reached us there
--   MARK, DUMP, STATE  a moment a player marked (a key, the window, a partner's
--                 mark): every nearby NPC's sight of every player at once
--   REPORT        NightCoop's own sense and threat reports at such moments
--   SUMMARY       every 10 s in a fight: counts, the round trip, our place
--
-- record/areas/nightcoop-tweaks/log.md, 2026-11-18, has what we know and what this is to settle.

local Log = require("core/log")
local NightCoop = require("core/nightcoop")
local Ref = require("core/ref")
local Sounds = require("core/sounds")
local Trace = require("core/trace")
local Hits = require("tweaks/sighttrace/hits")
local Los = require("tweaks/sighttrace/los")
local SightLog = require("tweaks/sighttrace/sightlog")
local Watch = require("tweaks/sighttrace/watch")
local Who = require("tweaks/sighttrace/who")

local Tweak = { name = "Sight trace" }

local CHANNEL = 2              -- our channel of the mod's messages for the sight trace (the horn has 1)
local HISTORY_SECONDS = 5      -- how far back we keep our own places, for partners' views
local HISTORY_STEP = 0.05
local VIEW_SECONDS = 0.5       -- between views of one NPC firing at one partner
local REPORT_SECONDS = 10      -- between NightCoop's own reports
local SUMMARY_SECONDS = 10
local RECENT = 8               -- headline lines kept for the window
local MAX_INBOX = 128

local enabled = true
local markWanted                -- nil, or who asked: "key", "window", "console", "peer N"
local history = {}              -- { shared, clock, pos = { x, y, z }, crouched }
local lastHistory = -math.huge
local lastSummary = -math.huge
local lastReport = -math.huge
local lastView = {}             -- "npc hash|peer" -> os.clock
local inbox = {}                -- partners' messages, for Update
local recent = {}
local stats = { hits = 0, through = 0, viewsSent = 0, views = 0, lagWall = 0, noSight = 0, damage = 0, dmgWall = 0 }
local lastLocalHit = -math.huge -- os.clock of the last hit event on our player
local problems = {}
local opened = false

-- CET takes hotkeys only while the mods load, so this runs as the module loads.
registerHotkey("SightTraceMark", "Sight trace: mark this moment", function()
    markWanted = "key"
end)

local function problem(text)
    if not problems[text] then
        problems[text] = true
        Log.Problem("Sight trace: " .. text)
        SightLog.Line("PROBLEM", text)
    end
end

local function headline(tag, text)
    SightLog.Line(tag, text)
    table.insert(recent, os.date("%H:%M:%S") .. " " .. tag .. " " .. text:sub(1, 160))
    if #recent > RECENT then
        table.remove(recent, 1)
    end
end

local function xyz(v)
    if not v then
        return "?"
    end
    return string.format("%.2f,%.2f,%.2f", v.x, v.y, v.z)
end

local function parseXyz(text)
    local x, y, z = (text or ""):match("^([^,]+),([^,]+),([^,]+)$")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if x and y and z then
        return { x = x, y = y, z = z }
    end
    return nil
end

local function rtt()
    local value = NightCoop.Call("NightCoopRtt")
    return type(value) == "number" and string.format("%.0f", value) or "?"
end

local function peerLabel(peer)
    local ok, name = pcall(function() return NightCoopSdk.PeerName(peer) end)
    if ok and type(name) == "string" and name ~= "" then
        return string.format("peer %d (%s)", peer, name)
    end
    return "peer " .. peer
end

-- Partners' bodies come from the SDK (Peers, then PartnerBody for each),
-- refreshed every BODY_SECONDS; a partner farther than about 200 m has none.
local BODY_SECONDS = 1.0
local partners = {}           -- peer -> EntityID
local lastBodies = -math.huge
local sdkSeen                 -- the last SDK self-check line, written again only when it changes

local function sdkPeers()
    local ok, peers = pcall(function() return NightCoopSdk.Peers() end)
    local list = {}
    if ok and type(peers) == "table" then
        for _, peer in ipairs(peers) do
            table.insert(list, peer)
        end
    end
    return list, ok, peers
end

local function findPartners(localPeer)
    partners = {}
    for _, peer in ipairs((sdkPeers())) do
        if peer ~= localPeer then
            local ok, id = pcall(function() return NightCoopSdk.PartnerBody(peer) end)
            if ok and Ref.Defined(id) then
                partners[peer] = id
            end
        end
    end
end

-- On change: what the SDK answers, raw, so "no partner bodies here" or st=0
-- in the log can be told from a failing call. Out of a session both are
-- expected: the shared clock reads 0 and there are no partners.
local function sdkCheck(localPeer)
    local peers, ok, raw = sdkPeers()
    local found = {}
    for peer, id in pairs(partners) do
        table.insert(found, string.format("peer %d -> entity %s", peer, Trace.Hash(id)))
    end
    table.sort(found)
    local okIn, inSession = pcall(function() return NightCoopSdk.InSession() end)
    local okTime, time = pcall(function() return NightCoopSdk.SharedTimeMs() end)
    local timeText = okTime and (Trace.Digits(time) == "0" and "0" or "a time") or ("failed: " .. tostring(time))
    local key = string.format("in session %s, local peer %d; Peers() %s -> %s (%d); SharedTimeMs() -> %s; bodies found: %s",
        okIn and tostring(inSession) or "?", localPeer, ok and "ok" or "failed",
        ok and (type(raw) .. (type(raw) == "table" and "" or (" " .. tostring(raw)))) or tostring(raw), #peers,
        timeText, #found > 0 and table.concat(found, ", ") or "none")
    if key ~= sdkSeen then
        sdkSeen = key
        SightLog.Line("SDK", key .. (okTime and (" (" .. Trace.Digits(time) .. ")") or ""))
    end
end

-- Our player and the partners' bodies in our game, this frame.
local function bodies(player, localPeer, now)
    local crouched, loco = Los.Crouched(player)
    local list = { {
        object = player, id = player:GetEntityID(), key = "you", label = "you", peer = localPeer, isLocal = true,
        pos = Los.Place(player), crouched = crouched, loco = loco,
    } }
    if now - lastBodies >= BODY_SECONDS then
        lastBodies = now
        findPartners(localPeer)
        sdkCheck(localPeer)
    end
    for peer, id in pairs(partners) do
        local body = Game.FindEntityByID(id)
        if body then
            local c, l = Los.Crouched(body)
            table.insert(list, {
                object = body, id = id, key = "peer" .. peer, label = peerLabel(peer) .. "'s body", peer = peer,
                isLocal = false, pos = Los.Place(body), crouched = c, loco = l,
            })
        end
    end
    return list
end

local function remember(list, now)
    if now - lastHistory < HISTORY_STEP then
        return
    end
    lastHistory = now
    local you = list[1]
    if not you.pos then
        return
    end
    table.insert(history, {
        shared = SightLog.Shared(), clock = now, crouched = you.crouched,
        pos = { x = you.pos.x, y = you.pos.y, z = you.pos.z },
    })
    while #history > 0 and now - history[1].clock > HISTORY_SECONDS do
        table.remove(history, 1)
    end
end

-- Our place at a moment, and how many ms our nearest sample is off it: by
-- the shared clock, or by our own os.clock when the shared clock reads 0.
local function placeAt(value, field, scale)
    local best, gap
    for _, sample in ipairs(history) do
        local g = math.abs(sample[field] - value) * scale
        if not best or g < gap then
            best, gap = sample, g
        end
    end
    return best, gap
end

local function nightCoopReports(why)
    local now = os.clock()
    if now - lastReport < REPORT_SECONDS then
        return
    end
    lastReport = now
    for _, name in ipairs({ "NightCoopSenses", "NightCoopThreats", "NightCoopDamageStatus", "NightCoopEnemyStatus" }) do
        local text = NightCoop.Call(name)
        SightLog.Line("REPORT", string.format("%s() for %s: %s", name, why,
            type(text) == "string" and (text:gsub("[\r\n]+", " | ")) or "no answer"))
    end
    SightLog.Line("REPORT", "round trip " .. rtt() .. " (NightCoopRtt); " .. tostring(NightCoop.Call("NightCoopStatus")))
end

-- Watch's hooks: an event worth NightCoop's reports, and our view to a partner.
local hooks = {
    problem = problem,
    event = function(kind)
        if kind == "BLIND" or kind == "SEES" or kind == "KNOWS" then
            Sounds.LogToNightCoop("sight trace: " .. kind .. " (sight.log has it)")
            nightCoopReports(kind)
        end
    end,
    view = function(body, event, npc, eye, check, facts)
        local id = npc:GetEntityID()
        local key = Trace.Hash(id) .. "|" .. body.peer
        local now = os.clock()
        if (event == "FIRE" or event == "AIM") and lastView[key] and now - lastView[key] < VIEW_SECONDS then
            return
        end
        lastView[key] = now
        stats.viewsSent = stats.viewsSent + 1
        Sounds.Send(body.peer, CHANNEL, table.concat({
            "view", event, Who.RefDigits(id), tostring(SightLog.Shared()), xyz(eye), xyz(body.pos),
            body.crouched == nil and "?" or (body.crouched and "1" or "0"), Los.Code(check),
            facts and facts.vis ~= nil and (facts.vis and "1" or "0") or "?",
            facts and string.format("%.0f", facts.det or 0) or "?",
            facts and facts.tsv and string.format("%.1f", facts.tsv) or "?",
            Who.Record(npc),
        }, "\t"), false)
    end,
}

local function attackerText(inst, player)
    if not inst then
        return "no attacker", -7
    end
    local id = inst:GetEntityID()
    if Ref.Same(inst, player) then
        return "you", 1
    elseif inst:IsA("NPCPuppet") then
        return Who.Npc(inst), Who.Mine(id)
    elseif inst:IsA("PlayerPuppet") then
        return peerLabel(Who.Leader(id)) .. "'s body", Who.Mine(id)
    end
    return string.format("'%s' %s", Who.Record(inst), Trace.Id(id, true)), Who.Mine(id)
end

local function nonZero(v)
    return v and (v.x ~= 0 or v.y ~= 0 or v.z ~= 0)
end

local function writeHit(item, player, localPeer)
    local victim = item.victim
    local victimLocal = Ref.Same(victim, player)
    local victimId = victim:GetEntityID()
    local victimPeer = victimLocal and localPeer or Who.Leader(victimId)
    local victimLabel = victimLocal and "you" or (peerLabel(victimPeer) .. "'s body")
    local inst = item.instigator
    local who, mine = attackerText(inst, player)
    if inst and Ref.Same(inst, victim) then
        return -- a body's own fall or blast
    end

    -- the attacker's head and weapon as they were at the hit: where they are
    -- now, moved back by how far it went since
    local origins = {}
    if inst and inst:IsA("NPCPuppet") then
        origins = Watch.Origins(inst)
        local now = Los.Place(inst)
        if now and item.instPos then
            origins = Los.Shift(origins, item.instPos.x - now.x, item.instPos.y - now.y, item.instPos.z - now.z)
        end
    end
    local eye = origins[1] and origins[1].pos or nil
    local eyeFrom = #origins > 0 and origins[1].name .. (origins[2] and (" and " .. origins[2].name) or "") or nil
    local crouched, loco = Los.Crouched(victim)
    local check = item.victimPos and Los.CheckOrigins(origins, item.victimPos, crouched) or nil
    local shotWall
    if nonZero(item.attackPos) and nonZero(item.hitPos) then
        shotWall = Los.Wall(item.attackPos, item.hitPos)
    end
    local health = "?"
    if victimLocal then
        pcall(function()
            health = string.format("%.0f%%", Game.GetStatPoolsSystem():GetStatPoolValue(victimId, gamedataStatPoolType.Health, true))
        end)
    end
    local decided
    if mine == 0 and victimLocal then
        decided = "decided in the leading peer's game against our body there, and forwarded to us"
    elseif mine == 0 then
        decided = "a partner's npc on a partner's body in our game: only their games count it"
    elseif mine == 1 then
        decided = victimLocal and "decided in our game" or "decided in our game against their body here; NightCoop forwards it to them"
    else
        decided = "decided in our game (the attacker isn't synced)"
    end
    -- Only a weapon's shot needs a line: a grenade arcs over cover and a
    -- poison cloud's ticks come from the thrower wherever they stand (the first
    -- run's HITWALLs were all Attacks.PlayerBioGrenadeDoT, type Effect, 2026-11-18).
    local needsSight = item.weapon ~= nil and item.attackType == EnumInt(gamedataAttackType.Ranged)
    local through = needsSight and check ~= nil and check.blocked == 3
    if victimLocal then
        lastLocalHit = os.clock()
    end
    stats.hits = stats.hits + 1
    if through then
        stats.through = stats.through + 1
    end
    local text = string.format(
        "%s hit by %s; attack '%s', %s, type %s, pierced a tech surface %s (penetration %s); %s %s (loco %s) at %s, attacker at %s, %.1f m; sight (rays from its %s) %s; the shot from %s to the hit at %s: %s; %s; health now %s; round trip %s",
        victimLabel, who, item.attack and Who.RecordName(item.attack) or "?", Who.WeaponText(item.weapon),
        Who.Enum("gamedataAttackType", item.attackType), item.pierced and "YES" or "no", tostring(item.penetration),
        victimLabel, crouched == nil and "stance ?" or (crouched and "crouched" or "standing"), tostring(loco),
        Los.Text(item.victimPos), Los.Text(item.instPos),
        (item.victimPos and item.instPos) and Los.Dist(item.victimPos, item.instPos) or -1,
        eyeFrom or "-", Los.Describe(check) .. (needsSight and "" or " (no sight needed for this attack)"),
        Los.Text(item.attackPos), Los.Text(item.hitPos),
        shotWall and string.format("WALL %s '%s' %.1f m from its start", shotWall.group, shotWall.material, shotWall.d) or "no wall",
        decided, health, rtt())
    if through then
        headline("HITWALL", text)
        if victimLocal then
            Sounds.LogToNightCoop("sight trace: HITWALL, a hit on us from an attacker with no sight of us here (sight.log has it)")
            nightCoopReports("a hit through a wall")
        end
    else
        SightLog.Line("HIT", text)
    end

    -- our NPC hit a partner's body here: tell them what our game saw
    if not victimLocal and mine == 1 and victimPeer >= 0 and inst then
        Sounds.Send(victimPeer, CHANNEL, table.concat({
            "hit", item.attack and Who.RecordName(item.attack) or "?", Who.RefDigits(inst:GetEntityID()),
            tostring(SightLog.Shared()), xyz(eye), xyz(item.victimPos),
            crouched == nil and "?" or (crouched and "1" or "0"), Los.Code(check),
            item.pierced and "1" or "0", shotWall and "1" or "0", Who.Record(inst),
        }, "\t"), true)
    end
end

-- Health lost with no hit event. NightCoop writes a partner's forwarded hit
-- straight into our health ("the partner's forwarded hit #{}" and "the health
-- write did not go" in NightCoop.dll's strings): in the second run 124 hits
-- came forwarded while ScriptedPuppet.OnHit saw 24, and NightCoopDamageStatus
-- counted "pool writes 155, inside pipelines 18" (2026-11-18). So each such
-- drop is written with the NPCs shooting our way and their sight of us here.
-- A first window of 1 s and 80 m found no shooter for 7 of 13 drops
-- (2026-11-19), so it takes 3 s and 150 m, and with no shooter it lists the
-- NPCs in combat facing us.
local DAMAGE_GAP = 0.3      -- s: a drop this soon after a hit event on us is that hit's
local SHOOTER_SECONDS = 3.0 -- s: how recently an NPC must have been seen shooting
local SHOOTER_RANGE = 150   -- m
local FACING_US = 20        -- deg: an NPC facing us this closely is taken to aim at us
local SHOOTERS_LISTED = 6
local lastHealth

local function healthOf(player)
    local ok, value = pcall(function()
        return Game.GetStatPoolsSystem():GetStatPoolValue(player:GetEntityID(), gamedataStatPoolType.Health, false)
    end)
    return ok and type(value) == "number" and value or nil
end

local function watchHealth(player, you, now)
    local value = healthOf(player)
    if not value then
        return
    end
    local before = lastHealth
    lastHealth = value
    if not before or before - value < 0.5 or now - lastLocalHit <= DAMAGE_GAP or not you.pos then
        return
    end
    local function near(ids, facingOnly)
        local found = {}
        for _, id in ipairs(ids) do
            local npc = Game.FindEntityByID(id)
            local pos = npc and Los.Place(npc)
            if pos and Los.Dist(pos, you.pos) <= SHOOTER_RANGE then
                local facing = Los.FacingOff(npc, you.pos)
                if not facingOnly or (facing and facing <= FACING_US) then
                    table.insert(found, { npc = npc, d = Los.Dist(pos, you.pos), facing = facing })
                end
            end
        end
        table.sort(found, function(a, b) return a.d < b.d end)
        return found
    end
    local shooters = near(Watch.Shooters(SHOOTER_SECONDS), false)
    local seenShooting = #shooters > 0
    if not seenShooting then
        shooters = near(Watch.Fighting(SHOOTER_SECONDS), true)
    end
    local parts, facingUs, sighted = {}, 0, 0
    for i = 1, math.min(#shooters, SHOOTERS_LISTED) do
        local npc, facing = shooters[i].npc, shooters[i].facing
        local check = Los.CheckOrigins(Watch.Origins(npc), you.pos, you.crouched)
        if facing and facing <= FACING_US then
            facingUs = facingUs + 1
            if check and check.blocked < 3 then
                sighted = sighted + 1
            end
        end
        table.insert(parts, string.format("%s, %s, %.1f m off, facing %s off you, sight %s", Who.Npc(npc),
            Who.WeaponText(Who.Weapon(npc)), shooters[i].d, facing and string.format("%.0f deg", facing) or "?",
            Los.Describe(check)))
    end
    stats.damage = stats.damage + 1
    local text = string.format(
        "you lost %.1f HP (%.0f left) with no hit event in our game, as NightCoop writes a partner's forwarded hit (or a status tick or a fall); you %s at %s; %d npc(s) %s within %d m in the last %.0f s, %d facing you within %d deg, %d of those with sight of you here: %s; round trip %s",
        before - value, value, you.crouched == nil and "stance ?" or (you.crouched and "crouched" or "standing"),
        Los.Text(you.pos), #shooters, seenShooting and "seen shooting" or "fighting and facing you, none seen shooting",
        SHOOTER_RANGE, SHOOTER_SECONDS, facingUs, FACING_US, sighted,
        #parts > 0 and table.concat(parts, " | ") or "none", rtt())
    -- a DMGWALL needs NPCs seen shooting our way, none of them with sight of us
    if seenShooting and facingUs > 0 and sighted == 0 then
        stats.dmgWall = stats.dmgWall + 1
        headline("DMGWALL", text)
        Sounds.LogToNightCoop("sight trace: DMGWALL, health lost while every npc shooting our way has no sight of us here (sight.log has it)")
        nightCoopReports("health lost through a wall")
    else
        SightLog.Line("DAMAGE", text)
    end
end

-- A partner's view of an NPC they lead fighting our body: where they had us,
-- where we were at that moment, and whether their NPC's eyes would have
-- reached us there on our machine's walls.
local function readView(message, player)
    local f = {}
    for field in (message.data .. "\t"):gmatch("([^\t]*)\t") do
        table.insert(f, field)
    end
    local kind = f[1]
    if kind == "mark" then
        markWanted = peerLabel(message.peer)
        return
    end
    if kind ~= "view" and kind ~= "hit" then
        return
    end
    local event, refDigits, shared = f[2], f[3], tonumber(f[4]) or 0
    local eye, theirs = parseXyz(f[5]), parseXyz(f[6])
    local theirCrouch, theirCode = f[7], f[8]
    -- when it happened: on the shared clock, or else half a round trip before the message came
    local sample, gap, how, age
    if shared > 0 and SightLog.Shared() > 0 then
        sample, gap = placeAt(shared, "shared", 1)
        how = "by the shared clock"
        age = SightLog.Shared() - shared
    else
        local trip = tonumber(rtt()) or 0
        local at = message.arrived - trip / 2000
        sample, gap = placeAt(at, "clock", 1000)
        how = string.format("by its arrival less half the round trip of %.0f ms", trip)
        age = (os.clock() - at) * 1000
    end
    local fromTheirEyes = (eye and sample) and Los.CheckAt(eye, sample.pos, sample.crouched) or nil

    local copy
    local ref = Ref.U64(refDigits)
    if ref then
        pcall(function()
            local id = NightCoopSdk.EntityOfRef(ref)
            if Ref.Defined(id) then
                copy = Game.FindEntityByID(id)
            end
        end)
    end
    local copyText = "we have no copy of that npc"
    if copy then
        local copyOrigins = Watch.Origins(copy)
        local copyEye = copyOrigins[1] and copyOrigins[1].pos or nil
        local crouched = Los.Crouched(player)
        copyText = string.format("our copy of it is at %s, its %s %s from where their npc's was; its sight of you now %s",
            Los.Text(Los.Place(copy)), copyOrigins[1] and copyOrigins[1].name or "eyes",
            eye and copyEye and string.format("%.1f m", Los.Dist(copyEye, eye)) or "?",
            Los.Describe(Los.CheckOrigins(copyOrigins, Los.Place(player), crouched)))
    end

    local tag
    if theirCode == "3" then
        tag = "NOSIGHT"
        stats.noSight = stats.noSight + 1
    elseif fromTheirEyes and fromTheirEyes.blocked == 3 then
        tag = "LAGWALL"
        stats.lagWall = stats.lagWall + 1
    else
        tag = kind == "hit" and "PEERHIT" or "PEER"
    end
    stats.views = stats.views + 1
    local text = string.format(
        "%s's npc '%s' net %s: %s you on their screen %.0f ms ago (%s); they had you %s at %s, their sight from its eyes at %s: %s of 3 rays blocked; you were at %s then (%s apart, our sample %s ms off), %s; from their npc's eyes to where you were, on our walls: %s; %s",
        peerLabel(message.peer), f[kind == "hit" and 11 or 12] or "?", refDigits,
        kind == "hit" and ("HIT (attack '" .. tostring(f[2]) .. "')" .. (f[9] == "1" and ", pierced a tech surface" or "") .. (f[10] == "1" and ", a wall between the shot's start and the hit" or ""))
            or (event .. (f[9] and f[9] ~= "?" and (", their senses: visible " .. f[9] .. ", detection " .. tostring(f[10]) .. ", unseen " .. tostring(f[11]) .. " s") or "")),
        age or 0, how,
        theirCrouch == "1" and "crouched" or (theirCrouch == "0" and "standing" or "stance ?"),
        Los.Text(theirs), Los.Text(eye), tostring(theirCode),
        sample and Los.Text(sample.pos) or "(no sample)",
        (sample and theirs) and string.format("%.2f m", Los.Dist(sample.pos, theirs)) or "?",
        gap and string.format("%.0f", gap) or "?",
        sample and (sample.crouched == nil and "stance ?" or (sample.crouched and "crouched" or "standing")) or "?",
        Los.Describe(fromTheirEyes), copyText)
    if tag == "LAGWALL" or tag == "NOSIGHT" then
        headline(tag, text)
    else
        SightLog.Line(tag, text)
    end
end

function Tweak.Init()
    SightLog.Open(string.format("NightCoop Tweaks %s: sight trace on", tostring(Trace.version)))
    opened = true
    Hits.Init(function() return enabled end, problem)
    Sounds.OnEvent(function(event)
        if event.kind == 2 and event.a == CHANNEL and #inbox < MAX_INBOX then
            table.insert(inbox, { peer = event.peer, data = event.data, arrived = os.clock() })
        end
    end)
end

function Tweak.Update()
    SightLog.Tick()
    if not enabled then
        Hits.Take()
        inbox = {}
        return
    end
    local player = Game.GetPlayer()
    if not player then
        Hits.Take()
        return
    end
    local now = os.clock()
    local localPeer = Sounds.LocalPeer()
    local list = bodies(player, localPeer, now)
    remember(list, now)

    local test = Los.SelfTest(player)
    if test then
        SightLog.Line("TEST", test)
        -- the heights the game's own sight takes on a player, beside our rays' 1.65/1.25/0.5 m
        -- (crouched 1.05/0.8/0.4); NightCoop.dll names these flats (2026-11-18)
        local flats = {}
        for _, name in ipairs({ "chestVisibilityZOffset", "crouchVisibilityZOffset", "nearVisibilityDistance",
            "farVisibilityDistance", "extraEvalVisibilityDistance" }) do
            local ok, value = pcall(function() return TweakDB:GetFlat("player.stealth." .. name) end)
            table.insert(flats, string.format("%s %s", name, ok and tostring(value) or "?"))
        end
        SightLog.Line("TEST", "TweakDB player.stealth: " .. table.concat(flats, ", "))
    end

    for _, item in ipairs(Hits.Take()) do
        local ok, err = pcall(writeHit, item, player, localPeer)
        if not ok then
            problem("writing a hit failed: " .. tostring(err))
        end
    end

    local fine, failure = pcall(watchHealth, player, list[1], now)
    if not fine then
        problem("watching our health failed: " .. tostring(failure))
    end

    local messages = inbox
    inbox = {}
    for _, message in ipairs(messages) do
        local ok, err = pcall(readView, message, player)
        if not ok then
            problem("reading a partner's view failed: " .. tostring(err))
        end
    end

    local origins = {}
    for _, body in ipairs(list) do
        table.insert(origins, body.object)
    end
    Watch.Update(origins, list, hooks)

    if markWanted then
        local why = markWanted
        markWanted = nil
        headline("MARK", string.format("marked by %s; you at %s, %s; round trip %s", why, Los.Text(list[1].pos),
            list[1].crouched == nil and "stance ?" or (list[1].crouched and "crouched" or "standing"), rtt()))
        Sounds.LogToNightCoop("sight trace: MARK by " .. why .. " (sight.log has every nearby npc's sight of every player)")
        Watch.Dump(list, hooks)
        lastReport = -math.huge
        nightCoopReports("the mark")
        if not why:find("^peer") then
            Sounds.Send(-2, CHANNEL, "mark\t" .. tostring(SightLog.Shared()), true)
        end
    end

    if Watch.InCombat() and now - lastSummary >= SUMMARY_SECONDS then
        lastSummary = now
        local places = {}
        for i = 2, #list do
            local b = list[i]
            table.insert(places, string.format("%s at %s, %s", b.label, Los.Text(b.pos),
                (b.pos and list[1].pos) and string.format("%.0f m", Los.Dist(b.pos, list[1].pos)) or "?"))
        end
        SightLog.Line("SUMMARY", string.format("%s; round trip %s; you at %s, %s (loco %s); %s; hits %d (%d with no sight), views sent %d, partners' views %d (%d lag-wall, %d no sight there)",
            Watch.Summary(), rtt(), Los.Text(list[1].pos),
            list[1].crouched == nil and "stance ?" or (list[1].crouched and "crouched" or "standing"), tostring(list[1].loco),
            #places > 0 and table.concat(places, "; ") or "no partner bodies here",
            stats.hits, stats.through, stats.viewsSent, stats.views, stats.lagWall, stats.noSight))
    end
end

function Tweak.Shutdown()
    if opened then
        SightLog.Close()
        opened = false
    end
    Watch.Reset()
end

function Tweak.DrawOverlay()
    enabled = ImGui.Checkbox("Write what enemies see of us to sight.log", enabled)
    if ImGui.Button("Mark this moment") then
        markWanted = "the window"
    end
    ImGui.TextWrapped("A mark writes every nearby enemy's sight of every player, here and at each partner with this mod. For a key, bind \"Sight trace: mark this moment\" in CET's Bindings.")
    ImGui.TextWrapped(Watch.Summary())
    ImGui.TextWrapped(string.format("Hits on players here %d, %d with no sight from the attacker; health lost with no hit %d time(s), %d with no sight from the shooters facing you; views sent %d; partners' views %d: %d lag-wall, %d no sight there%s",
        stats.hits, stats.through, stats.damage, stats.dmgWall, stats.viewsSent, stats.views, stats.lagWall, stats.noSight,
        Hits.Dropped() > 0 and string.format("; %d hit(s) dropped in a burst", Hits.Dropped()) or ""))
    local test = Los.SelfTestResult()
    if test then
        ImGui.TextWrapped(test)
    end
    for _, line in ipairs(recent) do
        ImGui.TextWrapped(line)
    end
end

Tweak.api = {
    -- GetMod("NightCoopTweaks").SightMark() in the CET console
    SightMark = function()
        markWanted = "the console"
    end,
}

return Tweak
