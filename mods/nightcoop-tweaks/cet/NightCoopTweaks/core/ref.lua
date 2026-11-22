-- Comparing game objects, and holding one without keeping it alive.

local Ref = {}

-- Whether two handles point at the same game object (Lua's == compares the handles).
function Ref.Same(a, b)
    return Game["OperatorEqual;IScriptableIScriptable;Bool"](a, b)
end

-- Whether two EntityIDs name the same entity.
function Ref.SameId(a, b)
    return Game["OperatorEqual;EntityIDEntityID;Bool"](a, b)
end

-- A Uint64 for a native's argument from its decimal digits, as NightCoop's
-- network references travel in text. LuaJIT reads a "123ULL" literal as a
-- 64-bit integer, which a Lua number above 2^53 can't hold; the vendored
-- cet/nightcoop_sdk.lua (Sdk.toU64) does the same.
function Ref.U64(text)
    text = tostring(text):gsub("U?LL$", "")
    if not text:match("^%d+$") then
        return nil
    end
    local ok, chunk = pcall(loadstring, "return " .. text .. "ULL")
    if not ok or not chunk then
        return nil
    end
    local fine, value = pcall(chunk)
    return fine and value or nil
end

-- Whether an EntityID names an entity (its hash isn't 0).
function Ref.Defined(id)
    local ok, defined = pcall(function() return id ~= nil and tostring(id.hash):gsub("U?LL$", "") ~= "0" end)
    return ok and defined
end

-- A slot for one game object that doesn't keep it alive, so a controller or a
-- player from before a save load reads back as nil. Create it in an Init.
function Ref.WeakSlot()
    local map = inkScriptWeakHashMap.new()
    map:Insert(0, nil)
    return {
        Get = function() return map:Get(0) end,
        Set = function(object) map:Set(0, object) end,
    }
end

return Ref
