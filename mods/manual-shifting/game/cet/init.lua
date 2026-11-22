-- Manual Shifting's CET side: the menu in the game's Settings (through Native Settings), turning the engine off when it
-- stalls and on when the starter catches, stepping aside for autodrive and scenes, and ticking the HUD
-- (game/scripts/ManualShiftingHud.reds) every frame.

local TAB = "/manualshifting"
local MAIN = TAB .. "/main"
local KEYS = TAB .. "/keys"

local GEARBOX_CHOICES = { "Manual", "Automatic", "The game's" }
local GEARBOX_IDS = { "manual", "automatic", "game" }
local CLUTCH_CHOICES = { "Manual", "Automatic" }
local CLUTCH_INDEX = 2 -- the Clutch row's place in the Gearbox subcategory, under the Gearbox row

-- "Shift with": the keys the gearbox uses. The plugin has the same two layouts; under Custom it uses key_up and so on.
local LAYOUT_CHOICES = { "Arrows", "WASD", "Custom" }
local LAYOUT_IDS = { "arrows", "wasd", "custom" }
local LAYOUTS = {
    arrows = { key_clutch = "IK_Left", key_up = "IK_Up", key_down = "IK_Down", key_start = "IK_Right" },
    wasd = { key_clutch = "IK_A", key_up = "IK_W", key_down = "IK_S", key_start = "IK_D" },
}
local KEY_ROWS = {
    { "key_clutch", "Clutch", "Hold to press the clutch. Letting go brings it up over half a second. The automatic doesn't use it." },
    { "key_up", "Shift up", "One gear up: R, N, 1, 2 and on. In the automatic, from R to N to D." },
    { "key_down", "Shift down", "One gear down, to N and then R. In the automatic, from D to N to R. Reverse goes in only when you're nearly stopped." },
    { "key_start", "Starter", "Starts the engine when it's off: with the clutch in or in N, and in the automatic in N." },
}
local HIDDEN = " While you drive, the game doesn't see this key, so if you drive with it too, it stops driving the car."

local native
local hud
local menu
local keyRows = {}
local clutchRow = nil
local suspended = nil

local function setting(key, fallback)
    return native.GetSetting(key, fallback)
end

local function store(key)
    return function(value)
        native.SetSetting(key, tostring(value))
    end
end

-- The four key rows, shown only under Custom. Native Settings can't grey a row out, so they come and go.
local function addKeyRows()
    for _, row in ipairs(KEY_ROWS) do
        local key, label, description = row[1], row[2], row[3]
        local fallback = LAYOUTS.arrows[key]
        keyRows[#keyRows + 1] = menu.addKeyBinding(KEYS, label, description .. HIDDEN, setting(key, fallback), fallback,
            false, store(key))
    end
end

local function removeKeyRows()
    for _, option in ipairs(keyRows) do
        menu.removeOption(option)
    end
    keyRows = {}
end

local function chooseLayout(index)
    local layout = LAYOUT_IDS[index] or "arrows"
    if layout == "custom" and setting("custom_keys", "") ~= "true" then
        -- The first time, Custom starts from the layout the player had; after that it keeps its own keys.
        local from = LAYOUTS[setting("keys", "arrows")] or LAYOUTS.arrows
        for key, value in pairs(from) do
            native.SetSetting(key, value)
        end
        native.SetSetting("custom_keys", "true")
    end
    native.SetSetting("keys", layout)
    if layout == "custom" then
        if #keyRows == 0 then
            addKeyRows()
        end
    else
        removeKeyRows()
    end
end

local function layoutIndex()
    local current = setting("keys", "arrows")
    for index, id in ipairs(LAYOUT_IDS) do
        if id == current then
            return index
        end
    end
    return 1
end

-- Before the automatic there was only the switch "enabled", off for the game's gearbox; the plugin reads it the same way.
local function gearboxSetting()
    return setting("gearbox", setting("enabled", "true") == "false" and "game" or "manual")
end

local function gearboxIndex()
    local current = gearboxSetting()
    for index, id in ipairs(GEARBOX_IDS) do
        if id == current then
            return index
        end
    end
    return 1
end

-- The Clutch row, shown only with the manual gearbox.
local function addClutchRow()
    clutchRow = menu.addSelectorString(MAIN, "Clutch",
        "Manual: hold the clutch key to shift and to pull away, and let it out gently. With the clutch in, the engine stalls if its RPM drops too low; start it again with the clutch in or in neutral. Without the clutch, a gear goes in only when the revs match. Automatic: the clutch works itself, and you only shift.",
        CLUTCH_CHOICES, setting("clutch", "manual") == "automatic" and 2 or 1, 1,
        function(index)
            native.SetSetting("clutch", index == 2 and "automatic" or "manual")
        end, CLUTCH_INDEX)
end

local function chooseGearbox(index)
    local gearbox = GEARBOX_IDS[index] or "manual"
    native.SetSetting("gearbox", gearbox)
    if gearbox == "manual" then
        if not clutchRow then
            addClutchRow()
        end
    elseif clutchRow then
        menu.removeOption(clutchRow)
        clutchRow = nil
    end
end

local function buildMenu()
    menu.addTab(TAB, "Manual Shifting")
    menu.addSubcategory(MAIN, "Gearbox")
    menu.addSelectorString(MAIN, "Gearbox",
        "Manual: you shift every gear yourself, reverse and neutral too. Automatic: you choose R, N or D, and in D the gearbox shifts itself; it creeps at idle and never stalls. In both, S only brakes, and W drives in reverse. The game's: its own automatic, where S also drives you backward.",
        GEARBOX_CHOICES, gearboxIndex(), 1, chooseGearbox)
    if gearboxSetting() == "manual" then
        addClutchRow()
    end
    -- Before the HUD there was a text readout, with the switch "readout"; the plugin reads it the same way.
    menu.addSwitch(MAIN, "Gearbox HUD",
        "The gear, speed, RPM and clutch at the bottom right while you drive, in both cameras, in place of the game's speedometer. Off brings the game's speedometer back.",
        setting("hud", setting("readout", "true")) ~= "false", true, store("hud"))

    menu.addSubcategory(KEYS, "Keys")
    menu.addSelectorString(KEYS, "Shift with",
        "Arrows: Left is the clutch, Up and Down shift, Right is the starter, for driving with WASD. WASD: the same on A, W, S and D, for driving with the arrows. Custom: choose each key. While you drive, the game doesn't see the keys the gearbox uses. The automatic doesn't use the clutch key, so the game keeps it.",
        LAYOUT_CHOICES, layoutIndex(), 1, chooseLayout)
    if setting("keys", "arrows") == "custom" then
        addKeyRows()
    end
end

registerForEvent("onInit", function()
    native = ManualShiftingNative
    if not native then
        print("[ManualShifting] The plugin isn't loaded, so there's no manual gearbox.")
        return
    end
    if not native.Ready() then
        print("[ManualShifting] The plugin couldn't find the game's gearbox code, so it stays off (its log says why).")
    end
    hud = ManualShiftingHud
    if not hud then
        print("[ManualShifting] The HUD's scripts didn't compile, so there's no HUD (the game's redscript log says why).")
    end
    menu = GetMod("nativeSettings")
    if menu then
        buildMenu()
    else
        print("[ManualShifting] Native Settings isn't installed, so the settings have no menu.")
    end
end)

registerForEvent("onUpdate", function()
    if not native then
        return
    end
    if hud then
        hud.Tick()
    end
    local player = Game.GetPlayer()
    if not player then
        return
    end
    local vehicle = Game.GetMountedVehicle(player)

    -- Autodrive and scenes drive the car themselves, and need the game's gearbox for it.
    local nowSuspended = vehicle ~= nil and (vehicle:IsAutoDriveModeEnabled() or vehicle:IsInQuestOrScenePhysicsState())
    if nowSuspended ~= suspended then
        suspended = nowSuspended
        native.SetSuspended(suspended)
    end

    local request = native.TakeEngineRequest()
    if request ~= 0 and vehicle then
        vehicle:TurnEngineOn(request == 2)
    end
end)

registerForEvent("onOverlayOpen", function()
    if native then
        native.SetOverlayOpen(true)
    end
end)

registerForEvent("onOverlayClose", function()
    if native then
        native.SetOverlayOpen(false)
    end
end)
