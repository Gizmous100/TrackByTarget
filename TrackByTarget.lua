-- Track By Target: turns on the tracking that matches your target's creature type (Track Beasts on a beast...),
-- and after the fight goes back to gathering (Find Herbs, Find Minerals), as the settings say.
-- UI.lua is the settings window, Minimap.lua the button on the minimap.
local ADDON, ns = ...

-- Creature types with a tracking, by type ID (the second value of UnitCreatureType). `spells`: its tracking spells,
-- the hunter's first. `track`: the name the window shows when this character knows none of them.
local TYPES = {
    { id = 1, name = "Beast", track = "Track Beasts", spells = { 1494 } },
    { id = 2, name = "Dragonkin", track = "Track Dragonkin", spells = { 19879 } },
    { id = 3, name = "Demon", track = "Track Demons", spells = { 19878, 5500 } },       -- and Sense Demons (warlock)
    { id = 4, name = "Elemental", track = "Track Elementals", spells = { 19880 } },
    { id = 5, name = "Giant", track = "Track Giants", spells = { 19882 } },
    { id = 6, name = "Undead", track = "Track Undead", spells = { 19884, 5502 } },      -- and Sense Undead (paladin)
    { id = 7, name = "Humanoid", track = "Track Humanoids", spells = { 19883, 5225 } }, -- hunter, druid in Cat Form
}
-- By name: for a client whose UnitCreatureType returns only the English name.
local TYPE_BY_ID, TYPE_BY_NAME = {}, {}
for _, t in ipairs(TYPES) do TYPE_BY_ID[t.id], TYPE_BY_NAME[t.name] = t, t end
ns.TYPES = TYPES

-- Gathering the addon can go back to after a fight.
local GATHER = {
    herbs = { spellID = 2383, name = "Find Herbs" },
    minerals = { spellID = 2580, name = "Find Minerals" },
    treasure = { spellID = 2481, name = "Find Treasure" },
}
-- What to do after a fight (TrackByTargetDB.after), as the minimap tooltip says it.
local AFTER = {
    keep = "stay on it",
    before = "back to the gathering before",
    herbs = "Find Herbs",
    minerals = "Find Minerals",
}
ns.AFTER = AFTER

-- Improved Tracking (hunter, Survival, 5 ranks): the spell of its talent node. With needTalent a hunter's automatic
-- switching runs only while it is taken. Other classes don't have it: for them needTalent changes nothing.
local IMPROVED_TRACKING = 24293

local DEFAULTS = { auto = true, announce = true, after = "before", minimapHide = false, minimapAngle = 230,
    needTalent = true }
local db = DEFAULTS
ns.db = db
local pendingAfterCombat = false
-- The creature tracking the addon turned on by itself, and the gathering that was on before it:
-- { spellID, name, back }. Only this one is changed back after the fight: a tracking you chose stays.
local held

BINDING_HEADER_TRACKBYTARGET = "Track By Target"
BINDING_NAME_TRACKBYTARGET_NOW = "Track target's creature type"

local function say(msg)
    print("|cff33ccffTrack By Target:|r " .. msg)
end
ns.Say = say

local function plain(v)
    return not (issecretvalue and issecretvalue(v))
end
ns.Plain = plain

local function onOff(value)
    return value and "|cff00ff00on|r" or "|cffff5555off|r"
end

-- The window and the minimap button show the settings and the tracking: tell them something changed.
local function changed()
    if ns.UI then ns.UI.Refresh() end
    if ns.MinimapButton then ns.MinimapButton.Update() end
end
ns.Changed = changed

local function hasTrackingAPI()
    return C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo and C_Minimap.SetTracking
end

local function readTracking(index)
    local ok, info = pcall(C_Minimap.GetTrackingInfo, index)
    if not ok or not plain(info) or type(info) ~= "table" then return end
    if not (plain(info.name) and plain(info.spellID) and plain(info.active)) then return end
    return info
end

-- A tracking of a spell (Find Minerals, Track Beasts...), not one of the town's (Flight Master, Mailbox...) or the
-- map's (Track Quest POIs, Target): the game gives those the type "other".
local function isSpellTracking(info)
    local kind = info.type
    if kind ~= nil and plain(kind) then return kind == "spell" end
    return info.spellID ~= nil and info.spellID ~= 0
end

local function trackingCount()
    if not hasTrackingAPI() then return 0 end
    local ok, count = pcall(C_Minimap.GetNumTrackingTypes)
    if not ok or not plain(count) or type(count) ~= "number" then return 0 end
    return count
end

-- The tracking menu index for one of `spells` (spell IDs), or else for the first entry whose name passes `byName`.
local function findTracking(spells, byName)
    local wanted = {}
    for _, spellID in ipairs(spells) do wanted[spellID] = true end
    local byNameIndex, byNameInfo
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info then
            if info.spellID and wanted[info.spellID] then return i, info end
            if not byNameIndex and byName and type(info.name) == "string" and byName(info.name) then
                byNameIndex, byNameInfo = i, info
            end
        end
    end
    return byNameIndex, byNameInfo
end

-- For a creature type: by spell ID first, then by the type's name in the tracking's name ("Track Humanoids").
local function findForType(typeID, typeName)
    local t = TYPE_BY_ID[typeID]
    return findTracking(t and t.spells or {}, function(name) return name:find(typeName, 1, true) ~= nil end)
end

local function spellName(spellID)
    local get = (C_Spell and C_Spell.GetSpellName) or rawget(_G, "GetSpellInfo") -- the older clients have only this
    if not get then return end
    local ok, name = pcall(get, spellID)
    if ok and plain(name) and type(name) == "string" then return name end
end

-- For gathering: by spell ID, then by its name (the client's language, or English).
local function findGather(key)
    local g = GATHER[key]
    if not g then return end
    local localName = spellName(g.spellID)
    return findTracking({ g.spellID }, function(name) return name == g.name or name == localName end)
end

-- The gathering tracking that is on now (its key), if any.
local function activeGather()
    for key in pairs(GATHER) do
        local _, info = findGather(key)
        if info and info.active then return key end
    end
end

-- Is the creature tracking the addon turned on still on? (Not when you changed the tracking since.)
local function stillHeld()
    if not held then return false end
    local _, info = findTracking({ held.spellID }, function(name) return name == held.name end)
    return info ~= nil and info.active == true
end

-- Where the addon goes back after the fight (a gathering key), or nil: it stays.
local function backKey()
    if not held then return end
    if db.after == "before" then return held.back end
    if db.after ~= "keep" then return db.after end
end

local function turnOn(index)
    if pcall(C_Minimap.SetTracking, index, true) then return true end
    say("The game refused the tracking change.")
end

local function livingEnemy(unit)
    return UnitExists(unit) and not UnitIsDead(unit) and UnitCanAttack("player", unit)
end

------------------------------------------------------------------------------------------------ the talent
local function call(f, ...)
    if type(f) ~= "function" then return end
    local ok, v = pcall(f, ...)
    if ok and plain(v) then return v end
end

-- Is this talent node Improved Tracking? (one of its entries is the talent's spell)
local function isImprovedTracking(T, configID, node)
    if type(node.entryIDs) ~= "table" then return false end
    for _, entryID in ipairs(node.entryIDs) do
        local entry = call(T.GetEntryInfo, configID, entryID)
        local defID = type(entry) == "table" and plain(entry.definitionID) and entry.definitionID
        local def = defID and call(T.GetDefinitionInfo, defID)
        if type(def) == "table" and def.spellID == IMPROVED_TRACKING then return true end
    end
    return false
end

-- The ranks taken in a talent node, as readTalent gives them.
local function nodeRank(node)
    local rank, hidden = 0, false
    for _, key in ipairs({ "ranksPurchased", "activeRank", "currentRank" }) do
        local r = node[key]
        if not plain(r) then
            hidden = true
        elseif type(r) == "number" and r > rank then
            rank = r
        end
    end
    -- a rank the game hides from addons is no "not taken"
    if hidden and rank == 0 then return { state = "unknown" } end
    local max = plain(node.maxRanks) and type(node.maxRanks) == "number" and node.maxRanks or nil
    return { state = rank > 0 and "yes" or "no", rank = rank, max = max }
end

-- Improved Tracking in the talent tree: { state, rank, max }. state: "yes", "no", "unknown" (the game doesn't
-- show the talents, or the tree has no such talent) or "class" (not a hunter).
local function readTalent()
    local ok, _, class = pcall(UnitClass, "player")
    if ok and plain(class) and type(class) == "string" and class ~= "HUNTER" then return { state = "class" } end
    local T = C_Traits
    local configID = T and C_ClassTalents and call(C_ClassTalents.GetActiveConfigID)
    local config = configID and call(T.GetConfigInfo, configID)
    if T and type(config) == "table" and type(config.treeIDs) == "table" then
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(call(T.GetTreeNodes, treeID) or {}) do
                local node = call(T.GetNodeInfo, configID, nodeID)
                if type(node) == "table" and isImprovedTracking(T, configID, node) then
                    local t = nodeRank(node)
                    t.nodeID, t.configID, t.node = nodeID, configID, node -- for /autotrack info
                    return t
                end
            end
        end
    end
    -- no talent tree to read (or no such node in it): the game may still know the talent's spell
    if call(C_SpellBook and C_SpellBook.IsSpellKnown, IMPROVED_TRACKING)
        or call(rawget(_G, "IsPlayerSpell"), IMPROVED_TRACKING) then
        return { state = "yes" }
    end
    return { state = "unknown" }
end

local talent -- read once, again after a talent change (the events below)
function ns.Talent()
    if not talent then talent = readTalent() end
    return talent
end

-- Automatic switching may run: it is on, and the talent check lets it (when the game doesn't show the talents,
-- the addon runs as it did without the check).
local function running()
    if not db.auto then return false end
    return not (db.needTalent and ns.Talent().state == "no")
end
ns.Running = running

local function trackFor(unit, manual)
    if not hasTrackingAPI() then
        if manual then say("This client has no tracking API.") end
        return
    end
    if InCombatLockdown() then
        if manual then say("Tracking can't be changed in combat.") end
        return
    end
    if not UnitExists(unit) or UnitIsDeadOrGhost("player") then return end

    local ok, typeName, typeID = pcall(UnitCreatureType, unit)
    if not ok or not plain(typeName) or not plain(typeID) or type(typeName) ~= "string" then return end
    if type(typeID) ~= "number" then
        local t = TYPE_BY_NAME[typeName]
        typeID = t and t.id
    end
    -- automatically only the types turned on in the settings; /autotrack now does any
    if not manual and typeID and db.skip and db.skip[typeID] then return end

    local index, info = findForType(typeID, typeName)
    if not (index and info) then
        if manual then say(("No tracking for creature type: %s."):format(typeName)) end
        return
    end
    if info.active then
        if manual then say(("%s is already active."):format(info.name)) end
        return
    end
    -- from one enemy to the next the way back stays the first one: the gathering before the first switch
    local chain = not manual and stillHeld()
    local back = chain and held.back or (not manual and activeGather()) or nil
    if not turnOn(index) then return end
    if manual then
        held = nil -- you chose it: it stays after the fight
    else
        held = { spellID = info.spellID, name = info.name, back = back }
    end
    if db.announce then say(("%s (%s)."):format(info.name, typeName)) end
    changed()
end

-- After the fight: from the creature tracking the addon turned on back to gathering (the settings say which).
local function goBack()
    if not held or not hasTrackingAPI() then return end
    local key, mine = backKey(), stillHeld()
    held = nil
    if not (key and mine) then return end
    local index, info = findGather(key)
    if not (index and info) or info.active then return end
    if not turnOn(index) then return end
    if db.announce then say(("Back to %s."):format(info.name)) end
    changed()
end

-- Automatic: on a new target, and when a fight ends. A living enemy gets its tracking; no target, a friend or a
-- dead one means the fight is over.
local function autoCheck()
    if not running() then return end
    if InCombatLockdown() then
        pendingAfterCombat = true
        return
    end
    pendingAfterCombat = false
    if UnitIsDeadOrGhost("player") then return end
    if livingEnemy("target") then trackFor("target", false) else goBack() end
end

function TrackByTarget_Now()
    if not UnitExists("target") then
        say("Target something first.")
        return
    end
    trackFor("target", true)
end
ns.TrackNow = TrackByTarget_Now

------------------------------------------------------------------------------------------------ for the window
-- Names of the spell trackings on now (not the town's: Flight Master, Mailbox...).
function ns.ActiveNames()
    local out = {}
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info and info.active and type(info.name) == "string" and isSpellTracking(info) then
            out[#out + 1] = info.name
        end
    end
    return out
end

-- The name of the tracking this character has for a type (TYPES entry), or nil.
function ns.TrackingForType(t)
    local _, info = findForType(t.id, t.name)
    return info and info.name
end

-- The name of a gathering tracking this character has ("herbs", "minerals"), or nil.
function ns.GatherName(key)
    local _, info = findGather(key)
    return info and info.name
end

-- The gathering the addon goes back to after this fight, or nil.
function ns.BackName()
    local key = stillHeld() and backKey()
    if not key then return end
    return ns.GatherName(key) or GATHER[key].name
end

function ns.Set(key, value)
    db[key] = value
    changed()
end

-- Automatic switching for one creature type on (true) or off.
function ns.SetType(typeID, on)
    db.skip[typeID] = (not on) or nil
    changed()
end

function ns.ToggleAuto()
    db.auto = not db.auto
    say("Automatic switching: " .. onOff(db.auto) .. ".")
    changed()
end

------------------------------------------------------------------------------------------------ chat commands
local function shown(v)
    if not plain(v) then return "hidden" end
    return tostring(v)
end

-- /autotrack info: what the addon reads from the talent tree and the tracking menu, to check it in the game
local function printInfo()
    talent = nil
    local t = ns.Talent()
    if t.node then
        local parts = {}
        for _, key in ipairs({ "ranksPurchased", "activeRank", "currentRank", "maxRanks" }) do
            parts[#parts + 1] = key .. " " .. shown(t.node[key])
        end
        say(("Improved Tracking: %s (talent node %s in config %s: %s)."):format(t.state, shown(t.nodeID),
            shown(t.configID), table.concat(parts, ", ")))
    else
        say(("Improved Tracking: %s (no talent node with spell %d)."):format(t.state, IMPROVED_TRACKING))
    end
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info and info.active then
            say(("on: %s (type %s, subType %s, spell %s)%s"):format(shown(info.name), shown(info.type),
                shown(info.subType), shown(info.spellID), isSpellTracking(info) and "" or " - not listed"))
        end
    end
end

local function help()
    say("Automatic: " .. onOff(db.auto) .. ", messages: " .. onOff(db.announce) .. ".")
    say("/autotrack - open the settings")
    say("/autotrack auto - turn automatic switching on or off")
    say("/autotrack now - track your target's type (friendly or dead targets too)")
    say("/autotrack msg - turn chat messages on or off")
    say("/autotrack minimap - hide or show the minimap button")
    say("/autotrack talent - hunters: switch only with the Improved Tracking talent, on or off")
    say("/autotrack info - what the addon reads: the talent and the trackings that are on")
    say("Key binding: Game Menu > Options > Keybindings > AddOns.")
end

SLASH_TRACKBYTARGET1 = "/autotrack"
SLASH_TRACKBYTARGET2 = "/atrack"
SlashCmdList.TRACKBYTARGET = function(msg)
    local cmd = strlower(strtrim(msg or ""))
    if cmd == "" and ns.UI then
        ns.UI.Toggle()
    elseif cmd == "auto" then
        ns.ToggleAuto()
    elseif cmd == "now" then
        TrackByTarget_Now()
    elseif cmd == "msg" or cmd == "messages" then
        db.announce = not db.announce
        say("Chat messages on tracking change: " .. onOff(db.announce) .. ".")
        changed()
    elseif cmd == "minimap" and ns.MinimapButton then
        ns.MinimapButton.Toggle()
    elseif cmd == "talent" then
        db.needTalent = not db.needTalent
        say("Only with the Improved Tracking talent: " .. onOff(db.needTalent) .. ".")
        changed()
    elseif cmd == "info" then
        printInfo()
    else
        help()
    end
end

------------------------------------------------------------------------------------------------ events
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
-- the window shows the tracking that is on and the ones this character knows
pcall(frame.RegisterEvent, frame, "MINIMAP_UPDATE_TRACKING")
-- the talent is read again after these (the talent tree is ready only after login)
local TALENT_EVENTS = { PLAYER_ENTERING_WORLD = true, TRAIT_CONFIG_LIST_UPDATED = true, TRAIT_CONFIG_UPDATED = true,
    PLAYER_TALENT_UPDATE = true, CHARACTER_POINTS_CHANGED = true, ACTIVE_TALENT_GROUP_CHANGED = true,
    PLAYER_LEVEL_UP = true, SPELLS_CHANGED = true }
for event in pairs(TALENT_EVENTS) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        TrackByTargetDB = TrackByTargetDB or {}
        for key, value in pairs(DEFAULTS) do
            if TrackByTargetDB[key] == nil then TrackByTargetDB[key] = value end
        end
        if not AFTER[TrackByTargetDB.after] then TrackByTargetDB.after = DEFAULTS.after end
        if type(TrackByTargetDB.minimapAngle) ~= "number" then TrackByTargetDB.minimapAngle = DEFAULTS.minimapAngle end
        if type(TrackByTargetDB.skip) ~= "table" then TrackByTargetDB.skip = {} end
        db = TrackByTargetDB
        ns.db = db
        frame:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        if ns.MinimapButton then
            local ok, err = pcall(ns.MinimapButton.Init)
            if not ok then say("could not add the minimap button: " .. tostring(err)) end
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        autoCheck()
        changed()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingAfterCombat or held then autoCheck() end
    else
        if TALENT_EVENTS[event] then talent = nil end
        changed()
    end
end)
