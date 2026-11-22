-- Every hit on a player's body in this game: on our player, and on partners'
-- bodies, which NPCs we lead shoot at here. The observer only notes what the
-- hit event carries, since NightCoop refuses its calls from a hook's observer
-- and the rays are better cast from Update; tweak.lua writes each hit a frame
-- later, when the walls are the same and the attacker has barely moved.
--
-- A hit on our player from an NPC a partner leads was decided in that
-- partner's game, against our body as it was there, and NightCoop forwarded
-- it to us from our copy of the NPC ("damage to our player: forwarded" in
-- nightcoop.log). So a forwarded hit whose attacker has no sight of us here is
-- the partner's view of us, not ours: the partner's own sight.log has their
-- side, and the "hit" message below brings it into ours.

local Hits = {}

local MAX_PENDING = 64

local pending = {}
local dropped = 0

local function copy(v)
    if not v then
        return nil
    end
    return { x = v.x, y = v.y, z = v.z }
end

local function note(self, evt)
    if not self:IsA("PlayerPuppet") then
        return
    end
    if #pending >= MAX_PENDING then
        dropped = dropped + 1
        return
    end
    local data = evt.attackData
    local item = { clock = os.clock(), victim = self, victimPos = copy(self:GetWorldPosition()) }
    pcall(function() item.hitPos = copy(evt.hitPosition) end)
    pcall(function() item.pierced = evt.hasPiercedTechSurface end)
    pcall(function() item.penetration = evt.attackPentration end)
    if data then
        pcall(function() item.instigator = data:GetInstigator() end)
        pcall(function() item.instPos = item.instigator and copy(item.instigator:GetWorldPosition()) or nil end)
        pcall(function() item.attackType = EnumInt(data:GetAttackType()) end)
        pcall(function() item.attackPos = copy(data:GetAttackPosition()) end)
        pcall(function() item.weapon = data:GetWeapon() end)
        pcall(function() item.attack = data:GetAttackDefinition():GetRecord():GetID() end)
    end
    table.insert(pending, item)
end

-- isEnabled() says whether to note hits now; problem(text) reports a failure once.
function Hits.Init(isEnabled, problem)
    Observe("ScriptedPuppet", "OnHit", function(self, evt)
        if not isEnabled() then
            return
        end
        local ok, err = pcall(note, self, evt)
        if not ok then
            problem("noting a hit failed: " .. tostring(err))
        end
    end)
end

-- The hits noted since the last call, oldest first.
function Hits.Take()
    local taken = pending
    pending = {}
    return taken
end

function Hits.Dropped()
    return dropped
end

return Hits
