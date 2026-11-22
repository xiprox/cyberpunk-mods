-- Naming the entities in sight.log: an NPC by its record, its entity and
-- NightCoop's net id, and which player leads it, since the machine that leads
-- an NPC runs its senses and decides its shots (vendor/nightcoop-sdk/docs/
-- npc-effects.md, "Why"). NightCoop's calls go only on the game thread, so
-- these run from Update, never from an observer.

local Trace = require("core/trace")

local Who = {}

-- An enum value's name, as the game spells it ("Shoot"), or its number.
function Who.Enum(enumName, value)
    if value == nil then
        return "?"
    end
    local ok, name = pcall(function() return Game.EnumValueToString(enumName, value) end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return tostring(value)
end

-- An enum value as a plain Lua number (EnumInt gives a 64-bit one, which prints as "3ULL").
function Who.EnumInt(value)
    local ok, number = pcall(EnumInt, value)
    return ok and tonumber(number) or nil
end

-- A TweakDB record's name, as CET resolves it.
function Who.RecordName(tdbid)
    local ok, name = pcall(function() return TDBID.ToStringDEBUG(tdbid) end)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    return "?"
end

function Who.Record(object)
    local ok, id = pcall(function() return object:GetRecordID() end)
    return ok and Who.RecordName(id) or "?"
end

-- 1 we lead it, 0 a partner leads it (ours is a copy), -7 NightCoop doesn't sync it.
function Who.Mine(id)
    local ok, result = pcall(function() return NightCoopSdk.EntityIsMine(id) end)
    return ok and type(result) == "number" and result or -7
end

function Who.Leader(id)
    local ok, peer = pcall(function() return NightCoopSdk.EntityLeader(id) end)
    return ok and type(peer) == "number" and peer or -1
end

function Who.RefDigits(id)
    local ok, ref = pcall(function() return NightCoopSdk.EntityRef(id) end)
    return ok and Trace.Digits(ref) or "0"
end

-- "ours: we run its senses and decide its shots", "a copy: peer 2 leads it", ...
function Who.Lead(id)
    local mine = Who.Mine(id)
    if mine == 1 then
        return "ours: our game runs its senses and decides its shots"
    elseif mine == 0 then
        return string.format("a copy: peer %d leads it, its senses and shots are decided there", Who.Leader(id))
    end
    return "not synced: our game alone has it"
end

-- An NPC as the log names it.
function Who.Npc(npc)
    local ok, id = pcall(function() return npc:GetEntityID() end)
    if not ok or not id then
        return "npc ?"
    end
    return string.format("npc '%s' %s, %s", Who.Record(npc), Trace.Id(id, true), Who.Lead(id))
end

-- The weapon in an NPC's hand, as the game's ScriptedPuppet.GetActiveWeapon
-- finds it: the right hand's slot, else the left's.
function Who.Weapon(object)
    local weapon
    pcall(function()
        local ts = Game.GetTransactionSystem()
        weapon = ts:GetItemInSlot(object, TweakDBID.new("AttachmentSlots.WeaponRight"))
            or ts:GetItemInSlot(object, TweakDBID.new("AttachmentSlots.WeaponLeft"))
    end)
    return weapon
end

-- "weapon 'Items.Preset_Grad_Default' (Power), pierces walls YES". Guns
-- Redone Overhauled sets TechPierceEnabled on the Grad and Kolac sniper rifles,
-- which don't pierce in the game, and an NPC with a weapon that pierces has
-- senses that see through what it pierces (SetHasPierceableWapon in
-- senseComponent.script) (record/areas/nightcoop-tweaks/log.md, 2026-11-18).
function Who.WeaponText(weapon)
    if not weapon then
        return "no weapon"
    end
    local name, evolution, pierce = "?", "?", "?"
    pcall(function() name = Who.RecordName(weapon:GetWeaponRecord():GetID()) end)
    pcall(function() evolution = Who.Enum("gamedataWeaponEvolution", EnumInt(weapon:GetWeaponRecord():Evolution():Type())) end)
    pcall(function()
        local value = Game.GetStatsSystem():GetStatValue(weapon:GetEntityID(), gamedataStatType.TechPierceEnabled)
        pierce = value > 0 and "YES" or "no"
    end)
    return string.format("weapon '%s' (%s), pierces walls %s", name, evolution, pierce)
end

-- What an NPC's AI fights now (its behavior argument CombatTarget), or nil.
-- Only the machine that leads the NPC has one that means anything.
function Who.CombatTarget(npc)
    local ok, target = pcall(function()
        return FromVariant(npc:GetAIControllerComponent():GetBehaviorArgument("CombatTarget"))
    end)
    return ok and target or nil
end

return Who
