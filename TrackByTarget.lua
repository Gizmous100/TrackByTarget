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

-- The floating button: floatHide hides it; it shows only in dungeons, raids and battlegrounds unless
-- floatEverywhere. floatPos (no default): where it was dragged to, { point, relativePoint, x, y } on the screen.
local DEFAULTS = { auto = true, announce = true, after = "before", minimapHide = false, minimapAngle = 230,
    needTalent = true, perDungeon = true, floatHide = false, floatEverywhere = false }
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

-- The window and the buttons show the settings and the tracking: tell them something changed.
local function changed()
    if ns.UI then ns.UI.Refresh() end
    if ns.MinimapButton then ns.MinimapButton.Update() end
    if ns.FloatButton then ns.FloatButton.Update() end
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

-- The last gathering this character had on (db.lastGather["Name-Realm"] = key): the way back when none was on
-- before a fight, or as you came into a dungeon. Per character: the settings are the account's, and another
-- character may gather something else.
local function whoAmI()
    local okName, name = pcall(UnitName, "player")
    if not (okName and plain(name) and type(name) == "string" and name ~= "") then return end
    local okRealm, realm = pcall(GetRealmName)
    if not (okRealm and plain(realm) and type(realm) == "string") then realm = "" end
    return name .. "-" .. realm
end

-- Noted each time the tracking changes, and each second.
local function noteGather()
    if type(db.lastGather) ~= "table" then return end
    local key, me = activeGather(), whoAmI()
    if key and me then db.lastGather[me] = key end
end

-- The last gathering, if this character still has it in the menu.
local function lastGather()
    local me = whoAmI()
    local key = me and type(db.lastGather) == "table" and db.lastGather[me]
    if key and GATHER[key] and findGather(key) then return key end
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

-- Feign Death (hunter): a tracking change casts a spell, and that would end it. While it is on, nothing is changed;
-- what waits is done when you stand up (UNIT_AURA). Feign Death also ends the fight, so right after it the way back
-- to gathering would run: the moment this guards.
local FEIGN_DEATH = 5384
local waitFeign = false -- something waited for Feign Death to end

local function feigning()
    local isFeign = rawget(_G, "UnitIsFeignDeath")
    if type(isFeign) == "function" then
        local ok, on = pcall(isFeign, "player")
        if ok and plain(on) and on then return true end
    end
    local A = rawget(_G, "C_UnitAuras")
    if type(A) == "table" and type(A.GetPlayerAuraBySpellID) == "function" then
        local ok, aura = pcall(A.GetPlayerAuraBySpellID, FEIGN_DEATH)
        if ok and plain(aura) and aura ~= nil then return true end
    end
    return false
end

-- The last tracking changes ("02:47:12 Find Minerals (left Dire Maul)"), for /autotrack info: what the addon did,
-- when and why, and a tracking that came on otherwise (by hand, another addon, the game), when a tracking is not
-- what you expected.
local changes = {}
local MAX_CHANGES = 8

local function noteChange(text)
    local clock = rawget(_G, "date")
    changes[#changes + 1] = (type(clock) == "function" and (clock("%H:%M:%S") .. " ") or "") .. text
    if #changes > MAX_CHANGES then table.remove(changes, 1) end
end

local expected -- { name, at }: the tracking the addon has just turned on, so its coming on isn't listed twice

-- why: what made the change, for that list
local function turnOn(index, why)
    if feigning() then return end -- the callers wait for it first; this is the last guard
    local info = readTracking(index)
    local name = info and info.name or ("tracking " .. index)
    expected = { name = name, at = GetTime and GetTime() or 0 }
    local ok = pcall(C_Minimap.SetTracking, index, true)
    noteChange(("%s (%s)%s"):format(name, why or "?", ok and "" or ": refused"))
    if ok then return true end
    say("The game refused the tracking change.")
end

-- Another addon that turns gathering back on by itself undoes each switch. TheSentenced (a guild addon) with its
-- "Automatyczne tropienie" on turns Find Minerals or Find Herbs back on every 15 seconds and after each fight, whatever
-- tracking is on; it steps back only for Paladin Pulse. Its saved settings say whether it is on.
local function addonLoaded(name)
    local A = rawget(_G, "C_AddOns")
    local probe = type(A) == "table" and A.IsAddOnLoaded or rawget(_G, "IsAddOnLoaded")
    if type(probe) ~= "function" then return false end
    local ok, loaded = pcall(probe, name)
    return ok and plain(loaded) and loaded ~= nil and loaded ~= false
end

-- The name of the addon that turns gathering back on, or nil.
local function gatherForcer()
    if not addonLoaded("TheSentenced") then return nil end
    local saved = rawget(_G, "TheSentencedDB")
    if type(saved) ~= "table" then return nil end -- not set up: it does nothing
    local opts = saved.gatherTracking
    if type(opts) == "table" and opts.enabled == false then return nil end -- on unless turned off
    if addonLoaded("PaladinPulse") then
        local pulse = rawget(_G, "PaladinPulseDB")
        if type(pulse) ~= "table" or pulse.trackEnabled ~= false then return nil end
    end
    return "TheSentenced"
end
ns.GatherForcer = gatherForcer

-- Said once a session, after a switch it will undo.
local forcerHinted
local function warnForcer()
    if forcerHinted or not db.announce or not gatherForcer() then return end
    forcerHinted = true
    say("TheSentenced's |cffffffffAutomatyczne tropienie|r is on: every 15 seconds and after each fight it turns "
        .. "Find Minerals or Find Herbs back on, over the tracking this addon turns on. Turn it off in "
        .. "|cffffffff/ts ustawienia|r, Mapa. This addon goes back to gathering after a fight by itself.")
end

-- What the unit is for automatic switching: "enemy" (living, attackable), "other" (none, friendly or dead) or
-- "hidden": the game hides it from addons (secret values), and then nothing is changed either way.
local function targetKind(unit)
    local ok, exists, dead, enemy = pcall(function()
        return UnitExists(unit), UnitIsDead(unit), UnitCanAttack("player", unit)
    end)
    if not ok or not (plain(exists) and plain(dead) and plain(enemy)) then return "hidden" end
    if exists and not dead and enemy then return "enemy" end
    return "other"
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

-- Of two readings of one talent, the surer one: taken before hidden before not taken, then more ranks.
local ORDER = { yes = 3, unknown = 2, no = 1 }
local function better(a, b)
    if not b then return true end
    if ORDER[a.state] ~= ORDER[b.state] then return ORDER[a.state] > ORDER[b.state] end
    return (a.rank or 0) > (b.rank or 0)
end

-- Improved Tracking in the talent tree: { state, rank, max, nodes }. state: "yes", "no", "unknown" (the game doesn't
-- show the talents, or the tree has no such talent) or "class" (not a hunter). Every node with the talent's spell
-- is read and the surest wins: some builds of this client have a talent twice in the hunter's tree, one copy empty
-- (OneForAll's talent planner meets them too).
local function readTalent()
    local ok, _, class = pcall(UnitClass, "player")
    if ok and plain(class) and type(class) == "string" and class ~= "HUNTER" then return { state = "class" } end
    local T = C_Traits
    local configID = T and C_ClassTalents and call(C_ClassTalents.GetActiveConfigID)
    local config = configID and call(T.GetConfigInfo, configID)
    if T and type(config) == "table" and type(config.treeIDs) == "table" then
        local best, nodes = nil, {}
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(call(T.GetTreeNodes, treeID) or {}) do
                local node = call(T.GetNodeInfo, configID, nodeID)
                if type(node) == "table" and isImprovedTracking(T, configID, node) then
                    nodes[#nodes + 1] = { id = nodeID, node = node } -- for /autotrack info
                    local t = nodeRank(node)
                    if better(t, best) then best = t end
                end
            end
        end
        if best then
            best.nodes, best.configID = nodes, configID
            return best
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

-- In dungeons the game hides the creature type from addons (a secret value): no addon can switch by type there.
local TYPE_HIDDEN = "The game hides the target's creature type here."

-- Why the addon can't change the tracking now, whatever the target (a sentence for the chat), or nil.
local function cantSwitch()
    if not hasTrackingAPI() then return "This client has no tracking API." end
    if InCombatLockdown() then return "Tracking can't be changed in combat." end
    if UnitIsDeadOrGhost("player") then return "Tracking can't be changed while you are dead." end
    if feigning() then return "Not during Feign Death: a tracking change would end it." end
end

-- What trackFor would do for the unit: the tracking's index and info and the creature type's name; or nil and
-- why not (a sentence for the chat: /autotrack now and /autotrack info say it).
local function plan(unit, manual)
    local cant = cantSwitch()
    if cant then return nil, nil, nil, cant end
    if not UnitExists(unit) then return nil, nil, nil, "Target something first." end

    local ok, typeName, typeID = pcall(UnitCreatureType, unit)
    if not ok then return nil, nil, nil, "The game gave an error for the target's creature type." end
    if not plain(typeName) or not plain(typeID) then return nil, nil, nil, TYPE_HIDDEN end
    if type(typeName) ~= "string" then return nil, nil, nil, "The target has no creature type." end
    if type(typeID) ~= "number" then
        local t = TYPE_BY_NAME[typeName]
        typeID = t and t.id
    end
    -- automatically only the types turned on in the settings; /autotrack now does any
    if not manual and typeID and db.skip and db.skip[typeID] then
        return nil, nil, nil, ("%s is turned off in the settings."):format(typeName)
    end

    local index, info = findForType(typeID, typeName)
    if not (index and info) then return nil, nil, nil, ("No tracking for creature type: %s."):format(typeName) end
    if info.active then return nil, nil, nil, ("%s is already active."):format(info.name) end
    return index, info, typeName
end

-- Returns why there was no switch (plan's sentence), or nil.
local function trackFor(unit, manual)
    local index, info, typeName, why = plan(unit, manual)
    if not (index and info) then
        if manual and why then say(why) end
        return why
    end
    -- from one enemy to the next the way back stays the first one: the gathering before the first switch (none on:
    -- the last one this character used)
    local chain = not manual and stillHeld()
    local back = chain and held.back or (not manual and (activeGather() or lastGather())) or nil
    if not turnOn(index, manual and "Track target now" or ("target: " .. typeName)) then return end
    if manual then
        held = nil -- you chose it: it stays after the fight
    else
        held = { spellID = info.spellID, name = info.name, back = back }
    end
    if db.announce then say(("%s (%s)."):format(info.name, typeName)) end
    warnForcer()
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
    if not turnOn(index, "after the fight") then return end
    if db.announce then say(("Back to %s."):format(info.name)) end
    changed()
end

------------------------------------------------------------------------------------------------ dungeons
-- In a dungeon or raid the game hides the target's creature type, so the addon can't switch by target there.
-- Instead it remembers the creature tracking you last had on in each one (db.dungeons, by the instance's map ID, as
-- GetInstanceInfo gives it), turns it on when you come in, and when you leave goes back as after a fight.
-- Battlegrounds and arenas are such places too, with Track Humanoids until you pick another one there: the enemies
-- are players, and players are humanoids.
local INSTANCE_TYPES = { party = "dungeon", raid = "dungeon", scenario = "dungeon", pvp = "pvp", arena = "pvp" }

-- The dungeon, raid or battleground you are in: { id, name, pvp }, or nil. pvp: a battleground or arena.
local function currentInstance()
    if type(GetInstanceInfo) ~= "function" then return end
    local ok, name, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
    if not ok or not (plain(name) and plain(kind) and plain(id)) then return end
    if type(kind) ~= "string" or not INSTANCE_TYPES[kind] or type(id) ~= "number" then return end
    return { id = id, name = type(name) == "string" and name or ("instance " .. id),
        pvp = INSTANCE_TYPES[kind] == "pvp" }
end

local CREATURE_SPELLS = {}
for _, t in ipairs(TYPES) do
    for _, spellID in ipairs(t.spells) do CREATURE_SPELLS[spellID] = true end
end

-- A tracking for a creature type (Track Undead, Sense Demons...), not gathering or the town's.
local function isCreatureTracking(info)
    if not (info and isSpellTracking(info)) then return false end
    if info.spellID and CREATURE_SPELLS[info.spellID] then return true end
    if type(info.name) == "string" then
        for _, t in ipairs(TYPES) do
            if info.name:find(t.name, 1, true) then return true end
        end
    end
    return false
end

-- The creature tracking on now: its index and info, or nil.
local function activeCreature()
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info and info.active and isCreatureTracking(info) then return i, info end
    end
end

-- This character has a creature tracking to pick (a hunter; a druid, paladin or warlock has one).
local function knowsCreatureTracking()
    for i = 1, trackingCount() do
        if isCreatureTracking(readTracking(i)) then return true end
    end
    return false
end

-- The place you are in, once the addon has seen you come in: { id, name, done, paused, door }. done: its tracking is
-- settled (turned on, or nothing to turn on); from then on a creature tracking you turn on there is remembered.
-- paused: settled only for now, as switching didn't run as you came in (off, or a hunter's spec without Improved
-- Tracking); it goes on once switching runs, unless you pick a creature tracking first. door: where you stood
-- outside as the loading screen began ({ c, x, y }), or nil.
local inside

-- Wings: a dungeon of several wings (Dire Maul, Scarlet Monastery) is one map ID with a door for each. The game
-- doesn't say which wing you are in, but where you stood outside when you went in does: each door keeps its own
-- tracking (db.dungeons[id].doors), with no list of dungeons in the addon. Came in otherwise (summoned, or a door
-- with nothing remembered yet): the place's last tracking.
local DOOR_YARDS = 60 -- you go in within a few yards of where you did last time; two wings' doors are further apart
local MAX_DOORS = 8 -- the oldest goes (a summon's spot is a "door" too)
local RESTORE_DELAY = 2 -- seconds after the loading screen before the place's tracking goes on
local entrance -- where you stood outside as the last loading screen began; taken by the place you come into
local entranceNote = "none yet" -- what the last loading screen from outside read, for /autotrack info
-- The way back of the place you come into: the gathering on outside, or with a fight's creature tracking on, the
-- gathering before the fight (false: none). Read while you are outside, each second and on each change of the menu:
-- from the start of the loading screen to a moment after it the game shows no tracking on.
local wayBack ---@type string|false|nil
local wayBackRead = false

-- The game shows a spell tracking on (not only the town's): its menu is readable now.
local function trackingShown()
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info and info.active and isSpellTracking(info) then return true end
    end
    return false
end

local function readWayBack()
    if inside or not trackingShown() then return end
    wayBack = activeGather() or (stillHeld() and held.back) or false
    wayBackRead = true
end

-- Your position outside, in yards: { c = continent, x, y }; or nil and why not.
local function outsidePosition()
    if currentInstance() then return nil, "in a dungeon, raid or battleground" end
    local ok, y, x, _, c = pcall(UnitPosition, "player")
    if not ok then return nil, "error" end
    if not (plain(x) and plain(y) and plain(c)) then return nil, "hidden by the game" end
    if type(x) ~= "number" or type(y) ~= "number" or type(c) ~= "number" then return nil, "not given" end
    return { c = c, x = x, y = y }
end

-- Your position outside is also read each second: the game may give none at the very moment the loading screen
-- begins, and then the one from a moment before is the door (running into a portal, a few yards from it).
local SEEN_FOR = 5 -- seconds
local seen, seenAt

local function sampleOutside()
    if inside or not db.perDungeon then return end
    readWayBack()
    local pos = outsidePosition()
    if pos and GetTime then seen, seenAt = pos, GetTime() end
end

local function posText(p)
    return ("%d, %.0f, %.0f"):format(p.c, p.x, p.y)
end

-- PLAYER_LEAVING_WORLD: the door you are going in by (and the way back, if the game still shows it).
local function atLoadingScreen()
    if inside then -- leaving (or a /reload inside): no door; /autotrack info keeps showing how you came in
        entrance, seen = nil, nil
        return
    end
    readWayBack()
    local pos, why = outsidePosition()
    local age = seen and GetTime and (GetTime() - seenAt)
    if pos then
        entrance, entranceNote = pos, "position " .. posText(pos)
    elseif age and age <= SEEN_FOR then
        entrance = seen
        entranceNote = ("position %s, from %.0f s before (at the loading screen: %s)"):format(posText(seen), age, why)
    else
        entrance, entranceNote = nil, "no position: " .. why
    end
    seen = nil
end

local function savedFor(place)
    local saved = place and db.dungeons and db.dungeons[place.id]
    if type(saved) == "table" then return saved end
end

-- The remembered door of a place near pos, and its number.
local function doorOf(saved, pos)
    if not (saved and type(pos) == "table" and type(saved.doors) == "table") then return end
    for i, d in ipairs(saved.doors) do
        if type(d) == "table" and d.c == pos.c and type(d.x) == "number" and type(d.y) == "number"
            and (d.x - pos.x) ^ 2 + (d.y - pos.y) ^ 2 <= DOOR_YARDS ^ 2 then
            return d, i
        end
    end
end

-- The tracking for the place ({ spellID, name }): its entrance's, else the place's last one. A battleground with
-- nothing picked there: Track Humanoids ({ spellID, name, default = true }), if this character has it.
local function trackingFor(place)
    local saved = savedFor(place)
    local door = saved and doorOf(saved, place.door)
    if door and door.name then return door end
    if saved or not (place and place.pvp) then return saved end
    local humanoid = TYPE_BY_ID[7]
    local _, info = findForType(humanoid.id, humanoid.name)
    if info then return { spellID = info.spellID, name = info.name, default = true } end
end

local function isSaved(saved, info)
    if saved.spellID ~= nil and info.spellID ~= nil then return info.spellID == saved.spellID end
    return info.name == saved.name
end

-- After a switch on coming in or leaving: said once the game has switched, 1.5 seconds later (right after a loading
-- screen it may take the call and cast nothing). find() gives the tracking's index and info; result(on) is told
-- whether it is on, after the message.
local function whenSwitched(find, onText, offText, result)
    local function confirm()
        local _, now = find()
        local on = now ~= nil and now.active == true
        if not on then
            say(offText)
        elseif db.announce then
            say(onText)
        end
        if result then result(on) end
        changed()
    end
    if C_Timer and C_Timer.After then C_Timer.After(1.5, confirm) else confirm() end
end

-- Coming in: the tracking remembered for this place goes on (after the fight, if you come in fighting). With
-- switching not running (off, or a spec without Improved Tracking) it is paused: resumeDungeon (below) turns it on
-- once switching runs.
local function restoreDungeon()
    if not inside or inside.done then return end
    if not (db.perDungeon and hasTrackingAPI()) then
        inside.done = true
        return
    end
    if not running() then
        inside.done, inside.paused = true, true
        return
    end
    -- a battleground's Track Humanoids is found in the menu: MINIMAP_UPDATE_TRACKING tries again once it is there
    if inside.pvp and trackingCount() == 0 then return end
    local saved = trackingFor(inside)
    if not saved then
        inside.done = true
        return
    end
    if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED tries again
    if feigning() then
        waitFeign = true -- UNIT_AURA tries again
        return
    end
    if UnitIsDeadOrGhost("player") then return end -- no spell as a ghost: PLAYER_ALIVE / PLAYER_UNGHOST try again
    if inside.notBefore and GetTime() < inside.notBefore then return end -- the timer of dungeonCheck tries again
    if trackingCount() == 0 then return end -- the menu isn't there yet: MINIMAP_UPDATE_TRACKING tries again
    local again = inside.again -- alive again after dying there (aliveAgain, below), not coming in
    inside.done, inside.again = true, nil
    local function find() return findTracking({ saved.spellID }, function(name) return name == saved.name end) end
    local index, info = find()
    if not (index and info) or info.active then return end
    local place, name = inside, info.name
    if not turnOn(index, (again and "alive again in " or "came into ") .. place.name) then
        place.result = "refused"
        return
    end
    held = nil -- no fight's way back: it stays until you leave
    local onText = again and "%s: %s again, after dying." or saved.default
        and "%s: %s, for the players you fight here." or "%s: %s, as last time here."
    whenSwitched(find, onText:format(place.name, name),
        ("%s: the game didn't turn on %s. Turn it on in the minimap's menu; |cffffffff/autotrack info|r shows what "
            .. "the addon sees."):format(place.name, name),
        function(on)
            place.result = on and ("%s on%s"):format(name, again and " again, after dying" or "")
                or ("%s not turned on by the game"):format(name)
            if on then warnForcer() end
        end)
end

-- Died in the place you are in: the place (no loading screen since: a battleground's graveyard, or resurrected where
-- you fell). Dying may take the tracking off; alive again, the place's goes on again, a moment later, as on coming
-- in. Died and released out of a dungeon, the way back in does it as coming in.
local diedIn

local function aliveAgain()
    if not diedIn then return end
    if UnitIsDeadOrGhost("player") then return end -- PLAYER_ALIVE on the release: still a ghost
    local place = diedIn
    diedIn = nil
    if place ~= inside or not inside.done or inside.paused then return end -- not settled yet: it goes on anyway
    inside.done, inside.again = false, true
    if C_Timer and C_Timer.After and GetTime then
        inside.notBefore = GetTime() + RESTORE_DELAY
        C_Timer.After(RESTORE_DELAY + 0.1, restoreDungeon)
    end
    restoreDungeon()
end

-- A creature tracking turned on in the place: the one for next time, for the place and for the door you came in by.
-- Said the first time only (for the place, then for a new door): in a mixed dungeon you switch by hand often, and
-- the last one you pick counts.
local function rememberDungeon()
    if not (inside and inside.done and db.perDungeon and db.dungeons) then return end
    local _, info = activeCreature()
    if not info then return end
    local now = trackingFor(inside)
    if now and isSaved(now, info) then return end
    local saved = savedFor(inside)
    local newPlace = not saved
    saved = saved or {}
    saved.spellID, saved.name, saved.zone = info.spellID, info.name, inside.name
    local newDoor = false
    if inside.door then
        if type(saved.doors) ~= "table" then saved.doors = {} end
        local door = doorOf(saved, inside.door)
        if not door then
            newDoor = true
            door = { c = inside.door.c, x = inside.door.x, y = inside.door.y }
            table.insert(saved.doors, door)
            if #saved.doors > MAX_DOORS then table.remove(saved.doors, 1) end
        end
        door.spellID, door.name = info.spellID, info.name
    end
    db.dungeons[inside.id] = saved
    if ns.UI and ns.UI.HideDungeonReminder then ns.UI.HideDungeonReminder() end -- done what it asked
    if db.announce and newPlace then
        say(("%s: %s remembered. Next time here it goes on by itself; the last one you pick here counts.")
            :format(inside.name, info.name))
    elseif db.announce and newDoor then
        say(("%s, this entrance: %s remembered. Each entrance (wing) keeps its own.")
            :format(inside.name, info.name))
    end
    warnForcer() -- you picked it by hand: the other addon would turn gathering back on over it
    changed()
end

-- Leaving: from the place's tracking back to gathering, as after a fight. A gathering you picked there stays.
-- leaveDungeon does it; tryLeave (below) first waits, as coming in does: a moment after the loading screen (right
-- after it the game may show no tracking on, and cast nothing), and for a fight, Feign Death or being a ghost to end.
-- Going back in (a ghost running back) cancels it.
local lastLeave = "none yet" -- for /autotrack info: what leaving the last place did, or why it did nothing

local function leaveDungeon(old)
    local function note(text) lastLeave = ("left %s: %s"):format(old.name, text) end
    if not old.done then return note("nothing to change back (the addon hadn't switched yet)") end
    local saved = trackingFor(old)
    if not saved then return note("nothing to change back (nothing remembered there)") end
    local _, info = activeCreature()
    if not (info and isSaved(saved, info)) then
        return note(("nothing to change back (%s isn't on now)"):format(saved.name or "its tracking"))
    end
    local key ---@type string?
    local why = "" -- where the way back came from, when not the gathering on as you came in
    if db.after == "before" then
        local back = db.dungeonBack
        if type(back) == "table" and back.id == old.id then key = back.key end
        if not key then -- none was on as you came in: the last one this character used
            key, why = lastGather(), " (none was on as you came in: the last one you used)"
        end
        if not key then return note("it stays (no gathering was on as you came in, nor used before)") end
    elseif db.after == "keep" then
        return note("it stays (after the fight: stay, in the settings)")
    else
        key = db.after
    end
    local index, g = findGather(key)
    if not (index and g) then
        return note(("it stays (this character doesn't know %s)"):format(GATHER[key] and GATHER[key].name or key))
    end
    if g.active then return note(g.name .. " already on") end
    if not turnOn(index, "left " .. old.name) then return note(g.name .. " refused by the game") end
    note("back to " .. g.name .. why .. ", asked the game")
    whenSwitched(function() return findGather(key) end, ("Back to %s."):format(g.name),
        ("Left %s: the game didn't turn on %s. Turn it on in the minimap's menu; |cffffffff/autotrack info|r shows "
            .. "what the addon sees."):format(old.name, g.name),
        function(on) note(g.name .. (on and " on" or " not turned on by the game") .. why) end)
end

-- The place left whose way back is still to do: { old, notBefore, giveUp }.
local leaving
local LEAVE_WAIT = 30 -- seconds after the loading screen it waits for the game to show a tracking on

local function tryLeave()
    local p = leaving
    if not p then return end
    if inside then -- back in
        leaving = nil
        return
    end
    if not (db.perDungeon and running() and hasTrackingAPI()) then
        leaving = nil
        lastLeave = ("left %s: nothing (dungeon tracking or automatic switching off)"):format(p.old.name)
        return
    end
    if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED tries again
    if UnitIsDeadOrGhost("player") then return end -- no spell as a ghost: PLAYER_UNGHOST tries again
    if feigning() then
        waitFeign = true -- UNIT_AURA tries again
        return
    end
    local now = GetTime and GetTime()
    if now and p.notBefore and now < p.notBefore then return end -- the timer tries again
    -- the menu, or the tracking on, not shown yet after the loading screen: MINIMAP_UPDATE_TRACKING tries again
    if trackingCount() == 0 then return end
    if #ns.ActiveNames() == 0 and now and p.giveUp and now < p.giveUp then return end
    leaving = nil
    leaveDungeon(p.old)
end

-- Logged in outside a dungeon, raid or battleground with a creature tracking on: left from the last session (a place
-- you logged out in, or a fight), and the addon can't know who turned it on. It goes back to gathering, as after a
-- fight (the settings say which; "before": the last one this character used), a moment after the loading screen.
-- Not after a /reload: there what is on stays. loginWait: { notBefore, giveUp } until it is done or given up.
local loginWait

local function loginBack()
    local w = loginWait
    if not w then return end
    local now = GetTime and GetTime()
    -- in a place, the addon's own switch for a target since, "stay" in the settings, or waited too long: not this
    if inside or held or db.after == "keep" or (now and w.giveUp and now > w.giveUp) then
        loginWait = nil
        return
    end
    if not (running() and hasTrackingAPI()) then return end -- the talent may be read a moment later
    if InCombatLockdown() or UnitIsDeadOrGhost("player") or feigning() then return end
    if now and w.notBefore and now < w.notBefore then return end -- the timer tries again
    if not trackingShown() then return end -- the menu not there yet: MINIMAP_UPDATE_TRACKING tries again
    loginWait = nil
    if not activeCreature() then return end
    local key = db.after
    if key == "before" then key = lastGather() end
    local index, info = findGather(key)
    if not (index and info) or info.active then return end
    if not turnOn(index, "logged in outside") then return end
    if db.announce then say(("Back to %s."):format(info.name)) end
    changed()
end

-- Coming into a place with nothing remembered for it: a panel at the top of the screen (UI.lua) says to pick the
-- tracking in the minimap's menu, at the moment it is needed. Once a session for each place, a moment after the
-- loading screen; only where the pick would be used (the setting on, automatic switching running) and the character
-- has a creature tracking to pick. Chat messages off: no reminder either.
local REMIND_AFTER = 3 -- seconds after the loading screen
local reminded = {} -- [map ID] = true: reminded this session

local function remindDungeon(place, again)
    -- not in a battleground: Track Humanoids goes on there, and no other tracking finds players
    if inside ~= place or place.pvp or savedFor(place) or reminded[place.id] then return end
    if not (db.perDungeon and db.announce and running() and hasTrackingAPI()) then return end
    if not (ns.UI and ns.UI.ShowDungeonReminder) then return end
    if trackingCount() == 0 then
        -- the tracking menu isn't there yet: once more, a little later
        if not again and C_Timer and C_Timer.After then
            C_Timer.After(REMIND_AFTER, function() remindDungeon(place, true) end)
        end
        return
    end
    if not knowsCreatureTracking() then return end
    reminded[place.id] = true
    ns.UI.ShowDungeonReminder(place.name)
end

-- Switching runs again in a place where it didn't as you came in (a spec with Improved Tracking, or switching turned
-- on): what coming in does, now. The place's tracking goes on, or the reminder shows.
local function resumeDungeon()
    if not (inside and inside.paused and running()) then return end
    inside.paused, inside.done = nil, false
    restoreDungeon()
    remindDungeon(inside, true)
end

-- After a loading screen and on a zone change: leaving a place, coming into one. reloading: after a /reload.
local function dungeonCheck(reloading)
    local here = currentInstance()
    if inside and not (here and here.id == inside.id) then
        local old = inside
        inside = nil
        if ns.UI and ns.UI.HideDungeonReminder then ns.UI.HideDungeonReminder() end
        -- the way back: a little later, as coming in
        local now = GetTime and GetTime()
        leaving = { old = old, giveUp = now and now + LEAVE_WAIT }
        if now and C_Timer and C_Timer.After then
            leaving.notBefore = now + RESTORE_DELAY
            C_Timer.After(RESTORE_DELAY + 0.1, tryLeave)
        end
        tryLeave()
    end
    if here then leaving = nil end -- back in: no way back for the time you were out
    if here and not inside then
        inside = here
        -- the gathering on as you came in (for the way back) and the door; a /reload inside keeps the ones from
        -- before it
        local back = db.dungeonBack
        if reloading and type(back) == "table" and back.id == here.id then
            if type(back.door) == "table" then inside.door = back.door end
        else
            -- the loading screen's door, kept until here: the game may say where you are only after
            -- PLAYER_ENTERING_WORLD, on the zone change. A battleground has no door: you are sent in from anywhere.
            if not here.pvp then inside.door = entrance end
            local key ---@type string?
            if wayBackRead then
                key = wayBack or nil
            else -- never read outside (logged in, or reloaded, inside): what the game shows now
                key = activeGather() or (stillHeld() and held.back) or nil
            end
            -- back in after dying (no gathering on): the way back stays the one from the first time in
            if not key and type(back) == "table" and back.id == here.id then key = back.key end
            db.dungeonBack = { id = here.id, key = key, door = inside.door }
        end
        entrance = nil -- used: the next place needs its own loading screen
        -- right after a loading screen the game may not cast the tracking yet: a little later
        if C_Timer and C_Timer.After and GetTime then
            inside.notBefore = GetTime() + RESTORE_DELAY
            C_Timer.After(RESTORE_DELAY + 0.1, restoreDungeon)
        end
        local place = inside
        if C_Timer and C_Timer.After then
            C_Timer.After(REMIND_AFTER, function() remindDungeon(place) end)
        else
            remindDungeon(place)
        end
    end
    restoreDungeon()
end

-- For /autotrack info: which of the place's remembered entrances you came in by.
local function doorText(place)
    if place.pvp then return "a battleground" end
    if not place.door then return "entrance unknown" end
    local saved = savedFor(place)
    local _, i = doorOf(saved, place.door)
    if not i then return "a new entrance" end
    return ("entrance %d of %d"):format(i, #saved.doors)
end

-- Automatic: on a new target, and when a fight ends. A living enemy gets its tracking; no target, a friend or a
-- dead one means the fight is over.
-- Said once a session, so the silence has a reason: the talent check stopped a switch, or the game hid the type.
local talentHinted, typeHinted

local function autoCheck()
    if not db.auto then return end
    if not running() then
        if not talentHinted and db.announce and targetKind("target") == "enemy" then
            talentHinted = true
            say("No switch: Improved Tracking isn't taken, and automatic switching waits for it. "
                .. "|cffffffff/autotrack talent|r switches without it, |cffffffff/autotrack info|r shows what the "
                .. "addon reads.")
        end
        return
    end
    -- in a battleground its tracking (Track Humanoids) stays: no switch for a target, nor back to gathering after
    if inside and inside.pvp and db.perDungeon and trackingFor(inside) then return end
    if InCombatLockdown() then
        pendingAfterCombat = true
        return
    end
    pendingAfterCombat = false
    if UnitIsDeadOrGhost("player") then return end
    if feigning() then
        waitFeign = true -- after it, for the target you have then
        return
    end
    local kind = targetKind("target")
    if kind == "enemy" then
        local why = trackFor("target", false)
        -- once, and not where the place's tracking already took over
        if why == TYPE_HIDDEN and not typeHinted and db.announce and not savedFor(inside) then
            typeHinted = true
            if inside and db.perDungeon then
                say("No switch: in this place the game hides the target's creature type from addons. Pick "
                    .. "a tracking in the minimap's tracking menu: it is remembered for this place and goes on by "
                    .. "itself when you come back.")
            else
                say("No switch: here the game hides the target's creature type from addons, so no addon can "
                    .. "choose the tracking for it.")
            end
        end
    elseif kind == "other" then
        goBack()
    end -- "hidden": the game doesn't say, so nothing changes
end

function TrackByTarget_Now()
    if not UnitExists("target") then
        say("Target something first.")
        return
    end
    trackFor("target", true)
end
ns.TrackNow = TrackByTarget_Now

------------------------------------------------------------------------------------------------ floating button
-- Float.lua: a button that opens into a plus of the trackings this character knows; a click turns one on.

-- A gathering tracking's key ("herbs"), or nil.
local function gatherKeyOf(info)
    for key, g in pairs(GATHER) do
        if info.spellID == g.spellID or info.name == g.name or info.name == spellName(g.spellID) then return key end
    end
end

-- Where a creature tracking goes in the list: its type's place in TYPES, or nil.
local function typeRank(info)
    for i, t in ipairs(TYPES) do
        for _, spellID in ipairs(t.spells) do
            if info.spellID == spellID then return i end
        end
        if type(info.name) == "string" and info.name:find(t.name, 1, true) then return i end
    end
end

local function textureOf(info)
    local tex = info.textureFileID or info.texture
    if tex ~= nil and plain(tex) then return tex end
    local get = (C_Spell and C_Spell.GetSpellTexture) or rawget(_G, "GetSpellTexture")
    if get and info.spellID then
        local ok, t = pcall(get, info.spellID)
        if ok and t ~= nil and plain(t) then return t end
    end
end

-- The spell trackings in the minimap's menu (not the town's), for the button: { name, spellID, texture, active,
-- gather } each. Gathering first, then the creature types in the window's order, then the rest (Track Hidden...).
function ns.Trackings()
    local out = {}
    for i = 1, trackingCount() do
        local info = readTracking(i)
        if info and type(info.name) == "string" and isSpellTracking(info) then
            local gather = gatherKeyOf(info) ~= nil
            out[#out + 1] = { name = info.name, spellID = info.spellID, texture = textureOf(info),
                active = info.active == true, gather = gather,
                rank = gather and i or (typeRank(info) or (100 + i)) }
        end
    end
    table.sort(out, function(a, b)
        if a.gather ~= b.gather then return a.gather end
        return a.rank < b.rank
    end)
    return out
end

ns.CantSwitch = cantSwitch

-- In a dungeon or raid (once the addon has seen you come in): where the button shows by default.
function ns.InInstance()
    return inside ~= nil
end

-- A click on a tracking of the button (spellID and name as ns.Trackings gave them). It is your pick, as in the
-- minimap's menu: it stays after the fight, and in a dungeon or raid it is remembered. Picked in a place whose
-- tracking hasn't gone on yet (the first seconds after the loading screen), your pick wins. (Leaving changes only
-- the place's own tracking back: another one you pick stays.)
function ns.PickTracking(spellID, name)
    local cant = cantSwitch()
    if cant then return say(cant) end
    local index, info = findTracking(spellID and { spellID } or {}, function(n) return n == name end)
    if not (index and info) then return say(("%s isn't in the minimap's tracking menu now."):format(name)) end
    if info.active then return end -- the button shows it on
    if inside and not inside.done then
        inside.done = true -- the place's own tracking doesn't go on over it
        inside.result = ("you picked %s on the floating button"):format(info.name)
    end
    if inside then inside.paused = nil end -- nor once switching runs again
    if not turnOn(index, "floating button") then return end
    held = nil -- you chose it: it stays after the fight
    if db.announce then say(info.name .. ".") end
    if not gatherKeyOf(info) then warnForcer() end
    changed()
end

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

-- MINIMAP_UPDATE_TRACKING: a spell tracking that came on and the addon didn't just turn on goes in the list of
-- changes. The first look (a moment after the login) only notes what is on; a menu with nothing on (around a loading
-- screen) is no look. True when such a tracking came on.
local EXPECT_FOR = 5 -- seconds the game may take to switch after the addon asked
local seenOn -- { [name] = true }: the spell trackings on at the last look

local function noticeChanges()
    if not trackingShown() then return false end -- a loading screen's empty menu: no "change"
    local now, other = {}, false
    for _, name in ipairs(ns.ActiveNames()) do now[name] = true end
    if seenOn then
        for name in pairs(now) do
            if not seenOn[name] then
                local mine = expected and expected.name == name
                    and (not GetTime or GetTime() - expected.at <= EXPECT_FOR)
                if mine then
                    expected = nil
                else
                    other = true
                    noteChange(name .. " (not this addon: by hand, another addon or the game)")
                end
            end
        end
    end
    seenOn = now
    return other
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

-- The dungeon line: the place you are in (its name) and the tracking remembered for it, and how many are remembered.
function ns.DungeonState()
    local count = 0
    for _ in pairs(db.dungeons or {}) do count = count + 1 end
    local saved = inside and trackingFor(inside)
    return inside and inside.name, saved and saved.name, count
end

function ns.Set(key, value)
    db[key] = value
    resumeDungeon() -- automatic switching or the talent check, in a dungeon: may run now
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
    resumeDungeon()
    changed()
end

------------------------------------------------------------------------------------------------ chat commands
local function shown(v)
    if not plain(v) then return "hidden" end
    if v == "" then return "-" end
    return tostring(v)
end

-- /autotrack info: what the addon reads from the talent tree and the tracking menu, to check it in the game
local function printInfo()
    talent = nil
    local t = ns.Talent()
    if t.nodes then
        say(("Improved Tracking: %s (%d talent %s with spell %d, config %s):"):format(t.state, #t.nodes,
            #t.nodes == 1 and "node" or "nodes", IMPROVED_TRACKING, shown(t.configID)))
        for _, n in ipairs(t.nodes) do
            local parts = {}
            for _, key in ipairs({ "ranksPurchased", "activeRank", "currentRank", "maxRanks", "isVisible" }) do
                parts[#parts + 1] = key .. " " .. shown(n.node[key])
            end
            say(("  node %s: %s"):format(shown(n.id), table.concat(parts, ", ")))
        end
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
    local where, savedName, count = ns.DungeonState()
    if where then
        local placeTracking = trackingFor(inside)
        local which = not savedName and "nothing remembered"
            or (placeTracking.default and (savedName .. ", as in each battleground until you pick another"))
            or ("remembered " .. savedName)
        say(("dungeon: %s (map %s, %s): %s; %d place(s) remembered"):format(where, shown(inside.id),
            doorText(inside), which, count))
        -- what happened as you came in
        local came = inside.result
        if not came and inside.paused then
            came = not db.auto and "nothing yet: automatic switching is off (turned on, the place's tracking goes on)"
                or "nothing yet: Improved Tracking not taken (a spec with it turns the place's tracking on)"
        elseif not came then
            came = not inside.done and "waiting (fight, Feign Death, or the first seconds)"
                or "nothing to switch (nothing remembered, already on, or switching off)"
        end
        say("dungeon, on coming in: " .. came)
    else
        say(("dungeon: not in one; %d place(s) remembered"):format(count))
    end
    if leaving then
        say(("dungeon, on leaving: left %s, the way back waits (a fight, a ghost, Feign Death, or the first "
            .. "seconds)"):format(leaving.old.name))
    else
        say("dungeon, on leaving: " .. lastLeave)
    end
    local last = lastGather()
    say("last gathering used (the way back when none is on): " .. (last and (ns.GatherName(last) or GATHER[last].name)
        or "none yet"))
    say("last loading screen from outside: " .. entranceNote)
    say("last tracking changes: " .. (#changes > 0 and table.concat(changes, "; ") or "none"))
    local forcer = gatherForcer()
    say("other addons: " .. (forcer and (forcer .. " turns gathering back on every 15 s (its Automatyczne "
        .. "tropienie is on)") or "none known that turn gathering back on"))
    -- last, so they stay in sight: what the game says about the target, and what automatic switching does with it
    local function get(f, ...)
        local ok, a, b = pcall(f, ...)
        if not ok then return "error", "error" end
        return shown(a), shown(b)
    end
    local exists = get(UnitExists, "target")
    if exists == "false" or exists == "nil" then
        say("target: none")
    else
        local typeName, typeID = get(UnitCreatureType, "target")
        say(("target: type %s (id %s), dead %s, enemy %s; you: in combat %s"):format(typeName, typeID,
            (get(UnitIsDead, "target")), (get(UnitCanAttack, "player", "target")), shown(InCombatLockdown())))
    end
    local what
    if not db.auto then
        what = "nothing - automatic switching is off."
    elseif not running() then
        what = "nothing - it waits for the Improved Tracking talent."
    elseif InCombatLockdown() then
        what = "nothing now - in combat it waits until the fight is over."
    elseif feigning() then
        what = "nothing now - it waits until Feign Death ends."
    else
        local kind = targetKind("target")
        if kind == "hidden" then
            what = "nothing - the game hides whether the target is a living enemy."
        elseif kind == "other" then
            what = "nothing - no living enemy in target (after a fight it goes back to gathering)."
        else
            local index, info, _, why = plan("target", false)
            what = (index and info) and ("turns on " .. info.name .. ".") or ("nothing - " .. why)
        end
    end
    say("automatic switching now: " .. what)
end

local function help()
    say("Automatic: " .. onOff(db.auto) .. ", messages: " .. onOff(db.announce) .. ".")
    say("/autotrack - open the settings")
    say("/autotrack auto - turn automatic switching on or off")
    say("/autotrack now - track your target's type (friendly or dead targets too)")
    say("/autotrack msg - turn chat messages on or off")
    say("/autotrack minimap - hide or show the minimap button")
    say("/autotrack button - the floating button on or off (in dungeons, raids and battlegrounds; the window can "
        .. "show it everywhere)")
    say("/autotrack talent - hunters: switch only with the Improved Tracking talent, on or off")
    say("/autotrack forget - in a dungeon, raid or battleground: forget the tracking remembered for it")
    say("/autotrack info - what the addon reads: the talent and the trackings that are on")
    say("/autotrack welcome - what the addon does and how to use it")
    say("Key binding: Game Menu > Options > Keybindings > AddOns.")
end

local function forget()
    if not inside then
        say("Not in a dungeon, raid or battleground: nothing to forget here.")
    elseif not savedFor(inside) then
        say(("Nothing is remembered for %s."):format(inside.name))
    else
        db.dungeons[inside.id] = nil
        say(("%s: forgotten. The next creature tracking you turn on here is remembered."):format(inside.name))
        changed()
    end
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
    elseif cmd == "button" and ns.FloatButton then
        ns.FloatButton.Toggle()
    elseif cmd == "talent" then
        db.needTalent = not db.needTalent
        say("Only with the Improved Tracking talent: " .. onOff(db.needTalent) .. ".")
        resumeDungeon()
        changed()
    elseif cmd == "forget" then
        forget()
    elseif cmd == "info" then
        printInfo()
    elseif (cmd == "welcome" or cmd == "intro") and ns.UI then
        ns.UI.ShowWelcome()
    else
        help()
    end
end

-- The welcome window (UI.lua): what the addon does and how to use it. Once, a moment after the first login with the
-- addon; a fight first ends. Raise WELCOME when the window says something new: everyone sees it once again.
local WELCOME = 1
local WELCOME_DELAY = 3 -- seconds after the login: the loading screen gone, the chat settled
local welcomeWaits = false

local function welcomeNow()
    if InCombatLockdown() then
        welcomeWaits = true -- PLAYER_REGEN_ENABLED
        return
    end
    welcomeWaits = false
    db.welcome = WELCOME
    ns.UI.ShowWelcome()
end

local function welcomeOnce()
    if not (ns.UI and ns.UI.ShowWelcome) or (tonumber(db.welcome) or 0) >= WELCOME then return end
    if C_Timer and C_Timer.After then C_Timer.After(WELCOME_DELAY, welcomeNow) else welcomeNow() end
end

------------------------------------------------------------------------------------------------ events
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
-- the window shows the tracking that is on and the ones this character knows; in a dungeon it is remembered
pcall(frame.RegisterEvent, frame, "MINIMAP_UPDATE_TRACKING")
-- coming into a dungeon or raid, leaving it (PLAYER_ENTERING_WORLD is among the talent's events); where you stood
-- as the loading screen began
pcall(frame.RegisterEvent, frame, "ZONE_CHANGED_NEW_AREA")
pcall(frame.RegisterEvent, frame, "PLAYER_LEAVING_WORLD")
-- died, and alive again (a ghost back in the dungeon, or at a battleground's graveyard): the place's tracking
pcall(frame.RegisterEvent, frame, "PLAYER_DEAD")
pcall(frame.RegisterEvent, frame, "PLAYER_ALIVE")
pcall(frame.RegisterEvent, frame, "PLAYER_UNGHOST")
-- your auras: Feign Death ends
if frame.RegisterUnitEvent then
    pcall(frame.RegisterUnitEvent, frame, "UNIT_AURA", "player")
else
    pcall(frame.RegisterEvent, frame, "UNIT_AURA")
end
-- the talent is read again after these (the talent tree is ready only after login)
local TALENT_EVENTS = { PLAYER_ENTERING_WORLD = true, TRAIT_CONFIG_LIST_UPDATED = true, TRAIT_CONFIG_UPDATED = true,
    PLAYER_TALENT_UPDATE = true, CHARACTER_POINTS_CHANGED = true, ACTIVE_TALENT_GROUP_CHANGED = true,
    PLAYER_LEVEL_UP = true, SPELLS_CHANGED = true }
for event in pairs(TALENT_EVENTS) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        TrackByTargetDB = TrackByTargetDB or {}
        for key, value in pairs(DEFAULTS) do
            if TrackByTargetDB[key] == nil then TrackByTargetDB[key] = value end
        end
        if not AFTER[TrackByTargetDB.after] then TrackByTargetDB.after = DEFAULTS.after end
        if type(TrackByTargetDB.minimapAngle) ~= "number" then TrackByTargetDB.minimapAngle = DEFAULTS.minimapAngle end
        if type(TrackByTargetDB.skip) ~= "table" then TrackByTargetDB.skip = {} end
        if type(TrackByTargetDB.dungeons) ~= "table" then TrackByTargetDB.dungeons = {} end
        if type(TrackByTargetDB.dungeonBack) ~= "table" then TrackByTargetDB.dungeonBack = nil end
        if type(TrackByTargetDB.lastGather) ~= "table" then TrackByTargetDB.lastGather = {} end
        for who, key in pairs(TrackByTargetDB.lastGather) do
            if not GATHER[key] then TrackByTargetDB.lastGather[who] = nil end
        end
        local pos = TrackByTargetDB.floatPos
        if not (type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
                and type(pos[3]) == "number" and type(pos[4]) == "number") then
            TrackByTargetDB.floatPos = nil
        end
        db = TrackByTargetDB
        ns.db = db
        frame:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        if ns.MinimapButton then
            local ok, err = pcall(ns.MinimapButton.Init)
            if not ok then say("could not add the minimap button: " .. tostring(err)) end
        end
        if ns.FloatButton then
            local ok, err = pcall(ns.FloatButton.Init)
            if not ok then say("could not add the floating button: " .. tostring(err)) end
        end
        -- each second: your position and the way back outside (the loading screen shows neither), and the first look
        -- at what is on, so a tracking you pick after the login is listed as a change
        -- and the gathering on, the way back when none is on before a fight
        noteGather()
        if C_Timer and C_Timer.NewTicker and GetTime then
            C_Timer.NewTicker(1, function()
                sampleOutside()
                noteGather()
                if not seenOn then noticeChanges() end
                loginBack()
            end)
        end
        welcomeOnce()
    elseif event == "PLAYER_TARGET_CHANGED" then
        autoCheck()
        changed()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingAfterCombat or held then autoCheck() end
        restoreDungeon()
        tryLeave()
        loginBack()
        if welcomeWaits then welcomeNow() end
    elseif event == "PLAYER_DEAD" then
        diedIn = inside
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        -- PLAYER_ALIVE comes on the release too, still a ghost: the dead checks wait for PLAYER_UNGHOST
        tryLeave()
        aliveAgain()
        restoreDungeon()
        loginBack()
        changed()
    elseif event == "PLAYER_LEAVING_WORLD" then
        atLoadingScreen()
    elseif event == "UNIT_AURA" then
        -- you stood up from Feign Death: what waited for it, for the target and the place you have now
        if waitFeign and arg1 == "player" and not feigning() then
            waitFeign = false
            autoCheck()
            restoreDungeon()
            tryLeave()
            loginBack()
            changed()
        end
    elseif event == "MINIMAP_UPDATE_TRACKING" then
        local other = noticeChanges()
        noteGather()
        -- paused (switching didn't run as you came in): only a creature tracking you pick there counts, not the
        -- one still on from outside; and it stays once switching runs again
        if inside and inside.paused and other and activeCreature() then inside.paused = nil end
        if inside and inside.done and not inside.paused then
            rememberDungeon()
        elseif inside and not inside.done then
            restoreDungeon()
        end
        tryLeave() -- the menu is there now, after leaving
        if other then loginWait = nil end -- one you pick right after logging in stays
        loginBack() -- the menu is there now, after logging in
        readWayBack() -- outside: the way back of the next place
        changed()
    else
        if TALENT_EVENTS[event] then talent = nil end
        -- PLAYER_ENTERING_WORLD: arg1 is true after logging in, arg2 after a /reload
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            dungeonCheck(event == "PLAYER_ENTERING_WORLD" and arg2 == true)
        end
        if event == "PLAYER_ENTERING_WORLD" and arg1 == true and not inside then
            -- logged in outside: a creature tracking still on goes back to gathering, a moment later
            local now = GetTime and GetTime()
            loginWait = { notBefore = now and now + RESTORE_DELAY, giveUp = now and now + LEAVE_WAIT }
            if now and C_Timer and C_Timer.After then C_Timer.After(RESTORE_DELAY + 0.1, loginBack) end
            loginBack()
        end
        -- a spec with Improved Tracking, in a dungeon you came into without it: its tracking now
        if TALENT_EVENTS[event] then resumeDungeon() end
        changed()
    end
end)
