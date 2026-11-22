-- Line of sight as this machine's world has it: rays from an NPC's eyes to a
-- player's head, chest, and knees against the world's walls. The heights are
-- ours; the game's own sight traces name knee, hip, and chest points without
-- heights (AdditionalTraceType in senseComponent.script). A player all three
-- rays reach is in plain view; one none reach is behind a wall on this
-- machine. Seen from well below a ledge, a few centimetres of height decide a
-- ray, so there our rays and the game's can disagree (record/areas/nightcoop-tweaks/log.md, 2026-11-18).
--
-- The walls are the collision groups "Static" and "Terrain". Cars, doors and
-- props ("Vehicle", "Dynamic", "Destructible") are cover a bullet can go
-- through or around, so they're reported for the chest ray only. A wrong group
-- name would never hit and read as clear, so SelfTest checks "Static" and
-- "Terrain" against the floor under the player once a load.

local Los = {}

local STAND = { head = 1.65, chest = 1.25, knee = 0.5 }
local CROUCH = { head = 1.05, chest = 0.8, knee = 0.4 }
local POINTS = { "head", "chest", "knee" }
local EYE_HEIGHT = 1.6   -- an NPC's eyes above its feet when its senses component gives no place
local EYE_MAX_OFF = 2.5  -- a senses component farther than this from the feet isn't at the eyes
local NEAR_END = 0.35    -- a hit this close to the target point is the target's own floor or the wall it leans on
local WALLS = { "Static", "Terrain" }
local COVER = { "Vehicle", "Dynamic", "Destructible" }

local selfTest -- nil until run; then a sentence for the log

local function v4(x, y, z)
    return Vector4.new(x, y, z, 1)
end

function Los.Dist(a, b)
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function Los.Place(object)
    local ok, pos = pcall(function() return object:GetWorldPosition() end)
    return ok and pos or nil
end

function Los.Text(pos)
    if not pos then
        return "(?)"
    end
    return string.format("(%.1f, %.1f, %.1f)", pos.x, pos.y, pos.z)
end

-- The nearest hit of one ray against any of the groups, or nil.
local function ray(from, to, groups)
    local sqs = Game.GetSpatialQueriesSystem()
    local best
    for _, group in ipairs(groups) do
        local ok, hit, result = pcall(function()
            return sqs:SyncRaycastByCollisionGroup(from, to, group, false, false)
        end)
        if ok and hit and result then
            local at = result.position
            local d = Los.Dist(from, at)
            if not best or d < best.d then
                local material = "?"
                pcall(function() material = NameToString(result.material) end)
                best = { d = d, at = at, material = material, group = group }
            end
        end
    end
    return best
end

-- Whether a wall stands between two points, as { d, at, material, group } or nil.
function Los.Wall(from, to)
    local hit = ray(from, to, WALLS)
    if hit and hit.d < Los.Dist(from, to) - NEAR_END then
        return hit
    end
    return nil
end

-- An NPC's eyes: its senses component's place when that sits up at its head,
-- else 1.6 m over its feet. The second value says which.
function Los.Eye(npc)
    local root = Los.Place(npc)
    if not root then
        return nil, "no place"
    end
    local ok, pos = pcall(function()
        return Matrix.GetTranslation(npc:GetSensesComponent():GetLocalToWorld())
    end)
    if ok and pos and pos.z > root.z + 0.3 and Los.Dist(pos, root) <= EYE_MAX_OFF then
        return v4(pos.x, pos.y, pos.z), "senses"
    end
    return v4(root.x, root.y, root.z + EYE_HEIGHT), "feet+1.6"
end

-- How far, in degrees across the ground, an NPC faces off the line to `pos`;
-- nil when unknown. A copy's target isn't known in our game, so a copy that
-- shoots while facing us within a few degrees is taken to shoot at us.
function Los.FacingOff(npc, pos)
    local root = Los.Place(npc)
    local ok, forward = pcall(function() return npc:GetWorldForward() end)
    if not root or not ok or not forward or not pos then
        return nil
    end
    local dx, dy = pos.x - root.x, pos.y - root.y
    local a = math.sqrt(dx * dx + dy * dy)
    local b = math.sqrt(forward.x * forward.x + forward.y * forward.y)
    if a < 0.01 or b < 0.01 then
        return nil
    end
    local cos = (dx * forward.x + dy * forward.y) / (a * b)
    return math.deg(math.acos(math.max(-1, math.min(1, cos))))
end

-- A player body's stance from its state machine board: true crouched, false
-- standing, nil unknown, and the raw value. NightCoop makes that board for
-- partners' bodies too ("state blackboard (PlayerStateMachine) made" in
-- nightcoop.log); whether it fills in their stance there is what the raw value
-- shows.
function Los.Crouched(body)
    local ok, loco = pcall(function()
        return body:GetPlayerStateMachineBlackboard():GetInt(Game.GetAllBlackboardDefs().PlayerStateMachine.Locomotion)
    end)
    if not ok or type(loco) ~= "number" then
        return nil, nil
    end
    local crouch = loco == EnumInt(gamePSMLocomotionStates.Crouch)
        or loco == EnumInt(gamePSMLocomotionStates.CrouchSprint)
        or loco == EnumInt(gamePSMLocomotionStates.CrouchDodge)
    return crouch, loco
end

-- Rays from `from` to the head, chest and knees of a body standing at `base`.
-- Returns { blocked = count, rays = { head = hit or false, ... }, cover = hit or nil };
-- noCover skips the ray for cars, doors and props.
function Los.CheckAt(from, base, crouched, noCover)
    local h = crouched and CROUCH or STAND
    local out = { blocked = 0, rays = {} }
    for _, name in ipairs(POINTS) do
        local wall = Los.Wall(from, v4(base.x, base.y, base.z + h[name]))
        out.rays[name] = wall or false
        if wall then
            out.blocked = out.blocked + 1
        end
    end
    if not noCover then
        local chest = v4(base.x, base.y, base.z + h.chest)
        local cover = ray(from, chest, COVER)
        if cover and cover.d < Los.Dist(from, chest) - NEAR_END then
            out.cover = cover
        end
    end
    return out
end

-- Where an NPC looks and shoots from, as { name, pos } with the best first:
-- its head, the highest of its targeting parts (`components`, from the
-- NPC scan), read now; its weapon in hand; else its senses component or its
-- feet + 1.6 m (Los.Eye). The senses component alone put an NPC's eyes below
-- the cover it fired over: in the 2026-11-19 00:08 DMGWALL both shooters' rays
-- stopped 0.5 m before them (record/areas/nightcoop-tweaks/log.md, 2026-11-19).
function Los.Origins(npc, components, weapon)
    local root = Los.Place(npc)
    if not root then
        return {}
    end
    local origins = {}
    local head
    for _, component in ipairs(components or {}) do
        local ok, pos = pcall(function() return Matrix.GetTranslation(component:GetLocalToWorld()) end)
        if ok and pos and pos.z > root.z + 0.3 and Los.Dist(pos, root) <= EYE_MAX_OFF and (not head or pos.z > head.z) then
            head = pos
        end
    end
    if head then
        table.insert(origins, { name = "head", pos = v4(head.x, head.y, head.z) })
    end
    if weapon then
        local ok, pos = pcall(function() return weapon:GetWorldPosition() end)
        if ok and pos and pos.z > root.z + 0.2 and Los.Dist(pos, root) <= EYE_MAX_OFF then
            table.insert(origins, { name = "weapon", pos = v4(pos.x, pos.y, pos.z) })
        end
    end
    if #origins == 0 then
        local eye, from = Los.Eye(npc)
        if eye then
            table.insert(origins, { name = from, pos = eye })
        end
    end
    return origins
end

-- The same origins moved by (dx, dy, dz): where they were when the NPC stood elsewhere.
function Los.Shift(origins, dx, dy, dz)
    local moved = {}
    for _, o in ipairs(origins) do
        table.insert(moved, { name = o.name, pos = v4(o.pos.x + dx, o.pos.y + dy, o.pos.z + dz) })
    end
    return moved
end

-- Rays from every origin; the body counts as seen as far as the best origin
-- sees it. Returns what CheckAt does for the best origin, with `from` its name
-- and `all` every origin's own result.
function Los.CheckOrigins(origins, base, crouched)
    if not base or not origins or #origins == 0 then
        return nil
    end
    local all, best = {}, nil
    for i, origin in ipairs(origins) do
        local check = Los.CheckAt(origin.pos, base, crouched, i > 1)
        check.from = origin.name
        table.insert(all, check)
        if not best or check.blocked < best.blocked then
            best = check
        end
    end
    return { blocked = best.blocked, rays = best.rays, cover = all[1].cover, from = best.from, all = all }
end

local function describeOne(check)
    local parts = {}
    for _, name in ipairs(POINTS) do
        local wall = check.rays[name]
        if wall then
            table.insert(parts, string.format("%s by %s '%s' %.1f m out", name, wall.group, wall.material, wall.d))
        end
    end
    local text
    if check.blocked == 0 then
        text = "clear"
    elseif check.blocked == #POINTS then
        text = "BLOCKED: " .. table.concat(parts, ", ")
    else
        text = "partly blocked: " .. table.concat(parts, ", ")
    end
    if check.cover then
        text = text .. string.format("; chest behind %s '%s' %.1f m out", check.cover.group, check.cover.material, check.cover.d)
    end
    return text
end

-- "clear", "partly blocked: ...", or "BLOCKED: ...", each blocked ray with
-- what it hit (material) and how far from the eyes; for several origins, the
-- overall verdict and then each origin's ("from its head ..., from its weapon ...").
function Los.Describe(check)
    if not check then
        return "sight unknown"
    end
    if not check.all then
        return describeOne(check)
    end
    local verdict = check.blocked == 0 and "clear" or (check.blocked == #POINTS and "BLOCKED" or "partly blocked")
    local parts = {}
    for _, one in ipairs(check.all) do
        table.insert(parts, string.format("from its %s %s", one.from, describeOne(one)))
    end
    return verdict .. " (" .. table.concat(parts, "; ") .. ")"
end

-- A short code for messages: how many of the three rays are blocked.
function Los.Code(check)
    return check and tostring(check.blocked) or "?"
end

-- Once a load: the floor under the player must stop a ray down, or the
-- collision group names are wrong and every "clear" in the log is worthless.
-- Right after a load the floor may not be streamed in yet, so a miss is only
-- reported after it repeats over 30 s; a hit is reported at once.
local TEST_TRIES, TEST_GAP = 4, 10
local tries, nextTry = 0, -math.huge

function Los.SelfTest(player)
    if selfTest or os.clock() < nextTry then
        return nil
    end
    local base = Los.Place(player)
    if not base or (base.x == 0 and base.y == 0 and base.z == 0) then
        return nil
    end
    tries = tries + 1
    nextTry = os.clock() + TEST_GAP
    local results = {}
    local floor = false
    for _, group in ipairs(WALLS) do
        local hit = ray(v4(base.x, base.y, base.z + 1.5), v4(base.x, base.y, base.z - 3), { group })
        floor = floor or hit ~= nil
        table.insert(results, string.format("%s %s", group, hit and string.format("hits '%s' %.2f m down", hit.material, hit.d) or "hits nothing"))
    end
    if not floor and tries < TEST_TRIES then
        return nil
    end
    selfTest = string.format("ray self-test down from 1.5 m over the player at %s, try %d: %s -> %s", Los.Text(base), tries,
        table.concat(results, ", "),
        floor and "the walls' groups work" or "NO GROUP HIT THE FLOOR: sight results are not to be trusted")
    return selfTest
end

function Los.SelfTestResult()
    return selfTest
end

return Los
