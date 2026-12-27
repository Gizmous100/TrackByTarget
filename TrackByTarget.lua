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
-- bgNoTalent: in battlegrounds and arenas the place's tracking (Track Humanoids) goes on without it too.
local IMPROVED_TRACKING = 24293

-- The floating button: floatHide hides it; it shows only in dungeons, raids and battlegrounds unless
-- floatEverywhere. floatPos (no default): where it was dragged to, { point, relativePoint, x, y } on the screen.
-- navOverlay: coming into a dungeon, DungeonNav's overlay map goes on (navOverlayOurs: the addon turned it on).
local DEFAULTS = { auto = true, announce = true, after = "before", minimapHide = false, minimapAngle = 230,
    needTalent = true, bgNoTalent = true, perDungeon = true, floatHide = false, floatEverywhere = false,
    navOverlay = true }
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

-- { name, at, said }: the tracking the addon has just turned on, so its coming on isn't listed twice. said: the
-- game's red message right after the call (UI_ERROR_MESSAGE), maybe why nothing came on.
local expected
local SAID_WITHIN = 1 -- seconds after the call a message of the game counts as its answer

-- What the game said right after the addon asked it for this tracking, or nil.
local function gameSaid(name)
    return expected and expected.name == name and expected.said or nil
end

-- You picked a tracking (on the floating button, or one came on not by the addon): counted, so a try of the addon
-- that waits to see if the game switched doesn't try again over your pick.
local picks = 0
-- The addon's own switches, counted: one made since a try (near a boss's room, right after coming in) is what counts
-- now, so that try's check doesn't try again over it.
local switches = 0

-- why: what made the change, for that list
local function turnOn(index, why)
    if feigning() then return end -- the callers wait for it first; this is the last guard
    local info = readTracking(index)
    local name = info and info.name or ("tracking " .. index)
    expected = { name = name, at = GetTime and GetTime() or 0 }
    local ok = pcall(C_Minimap.SetTracking, index, true)
    noteChange(("%s (%s)%s"):format(name, why or "?", ok and "" or ": refused"))
    if ok then
        switches = switches + 1
        return true
    end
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

-- Switching may run for the place (currentInstance's): as running(), and in a battleground or arena with bgNoTalent
-- also without Improved Tracking. There Track Humanoids shows the enemy players on the minimap, talent or not.
local function runsIn(place)
    if running() then return true end
    return db.auto and db.bgNoTalent and place ~= nil and place.pvp == true or false
end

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
-- Raids, by map ID, for the window's Bosses (a tab of their own): Forever's classic ones and its own (Hyjal Summit
-- 2981, The Barrow Deeps 3052), as DBM has them. The game says it too as you come in: what it says is remembered
-- (db.raids[id]: true, or false for another place) and counts first.
local KNOWN_RAIDS = { [249] = true, [309] = true, [409] = true, [469] = true, [509] = true, [531] = true,
    [533] = true, [2981] = true, [3052] = true }

-- The dungeon, raid or battleground you are in: { id, name, pvp, raid, lfg }, or nil. pvp: a battleground or arena.
-- raid: the game says it is a raid. lfg: the Dungeon Finder's ID for it, in a group it made (its 10th value), else
-- nil. Forever gives a wing its own (Dire Maul East 33, West 35, North 37; Lower and Upper Blackrock Spire): the
-- wing, when the entrance is unknown (the Dungeon Finder teleports you in).
local function currentInstance()
    if type(GetInstanceInfo) ~= "function" then return end
    local ok, name, kind, _, _, _, _, _, id, _, lfg = pcall(GetInstanceInfo)
    if not ok or not (plain(name) and plain(kind) and plain(id)) then return end
    if type(kind) ~= "string" or not INSTANCE_TYPES[kind] or type(id) ~= "number" then return end
    local pvp = INSTANCE_TYPES[kind] == "pvp"
    if pvp or not (plain(lfg) and type(lfg) == "number" and lfg > 0) then lfg = nil end
    return { id = id, name = type(name) == "string" and name or ("instance " .. id), pvp = pvp, raid = kind == "raid",
        lfg = lfg }
end

-- The place (map ID) is a raid: as the game said when you were last in it, else by the known ones.
local function isRaid(id)
    local r = db.raids and db.raids[id]
    if r ~= nil then return r == true end
    return KNOWN_RAIDS[id] == true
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

-- The place you are in, once the addon has seen you come in: { id, name, done, paused, door, lfg }. done: its tracking
-- is settled (turned on, or nothing to turn on); from then on a creature tracking you turn on there is remembered.
-- paused: settled only for now, as switching didn't run as you came in (off, or a hunter's spec without Improved
-- Tracking); it goes on once switching runs, unless you pick a creature tracking first. door: where you stood
-- outside as the loading screen began ({ c, x, y }), or nil. lfg: the Dungeon Finder's ID (currentInstance).
local inside

-- Wings: a dungeon of several wings (Dire Maul, Scarlet Monastery) is one map ID with a door for each. The game
-- doesn't say which wing you are in, but where you stood outside when you went in does: each door keeps its own
-- tracking (db.dungeons[id].doors), with no list of dungeons in the addon. In a group of the Dungeon Finder its ID
-- says the wing too (db.dungeons[id].wings), also when it teleported you in. Came in otherwise (summoned, or a door
-- with nothing remembered yet, and no Dungeon Finder wing remembered): the place's last tracking.
local DOOR_YARDS = 60 -- you go in within a few yards of where you did last time; two wings' doors are further apart
local MAX_DOORS = 8 -- the oldest goes (a summon's spot is a "door" too)
local RESTORE_DELAY = 2 -- seconds after the loading screen before the place's tracking goes on
-- The game takes the call and turns nothing on (seen once after dying in a battleground): tries in all, and seconds
-- between them.
local TRIES, TRY_AGAIN = 3, 3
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

-- The remembered wing of a place by its Dungeon Finder ID (db.dungeons[id].wings[lfg]: { spellID, name }), or nil.
local function wingOf(saved, lfg)
    if not (saved and lfg and type(saved.wings) == "table") then return end
    local w = saved.wings[lfg]
    if type(w) == "table" and w.name then return w end
end

-- Built in (Data.lua, ns.BUILT_IN): places and bosses from the author's runs, for players who haven't picked there
-- yet. By map ID and encounter ID, as for every player; by creature type ({ type = type ID }), so each character gets
-- its own tracking of that type (a druid's Track Humanoids is another spell). A pick of yours counts first and is
-- saved apart (db): the built-in ones are never changed, and a new version of the addon brings its new ones.
local NONE = {}
local function builtIn(kind) -- "dungeons" or "bosses": { [ID] = record }
    local b = ns.BUILT_IN
    local t = type(b) == "table" and b[kind]
    return type(t) == "table" and t or NONE
end

-- A built-in record as this character's tracking: { spellID, name, builtIn = true }, or nil (none of its type here).
local function asTracking(r)
    local t = type(r) == "table" and TYPE_BY_ID[r.type]
    if not t then return end
    local _, info = findForType(t.id, t.name)
    if info then return { spellID = info.spellID, name = info.name, builtIn = true } end
end

-- The built-in record of the place (map ID), or nil.
local function builtInPlace(id)
    local r = builtIn("dungeons")[id]
    if type(r) == "table" then return r end
end

-- The tracking for the place ({ spellID, name }): your pick for its entrance, else for its Dungeon Finder wing; the
-- built-in one for them; your pick for the place; the built-in one for it. A battleground with nothing picked there:
-- Track Humanoids ({ spellID, name, default = true }), if this character has it.
local function trackingFor(place)
    if not place then return end
    local saved = savedFor(place)
    local door = saved and doorOf(saved, place.door)
    if door and door.name then return door end
    local wing = saved and wingOf(saved, place.lfg)
    if wing then return wing end
    local built = builtInPlace(place.id)
    local t = built and (asTracking(doorOf(built, place.door))
        or asTracking(place.lfg and type(built.wings) == "table" and built.wings[place.lfg]))
    if t then return t end
    if saved then return saved end
    t = built and asTracking(built)
    if t or not place.pvp then return t end
    local humanoid = TYPE_BY_ID[7]
    local _, info = findForType(humanoid.id, humanoid.name)
    if info then return { spellID = info.spellID, name = info.name, default = true } end
end

local function isSaved(saved, info)
    if saved.spellID ~= nil and info.spellID ~= nil then return info.spellID == saved.spellID end
    return info.name == saved.name
end

-- Bosses: the game says when a boss fight starts and ends (ENCOUNTER_START, ENCOUNTER_END), with the boss's encounter
-- ID; its name and type stay hidden from the target. It says so in the fight, where addons can't switch. So the
-- addon remembers the creature tracking on in a boss's fight (picked before the pull or in it) for that boss
-- (db.bosses[encounterID]: { spellID, name, boss, place, zone }), not for the place. Once a boss has its own, the
-- place's on at its pull doesn't replace it. After a kill the place's goes back on; after a wipe the boss's goes on,
-- for the next pull.
local fight -- the boss fight on now: { id, name, place }
local lastBoss -- for /autotrack info: { id, name, place (map ID), how = "fight", "killed" or "wipe" }
-- After a wipe on a boss whose tracking isn't the place's: { id, name, place (map ID), at }. Its tracking goes on in
-- that place, also after running back in as a ghost, for a while.
local nextPull
local NEXT_PULL_FOR = 15 * 60 -- seconds
-- The place's record before the creature tracking you picked since the last fight ended: { id, saved }. A boss
-- pulled next was what you picked it for, so the place gets its record back.
local undo

local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end

-- A built-in boss (encounter ID) as this character's: { spellID, name, boss, place, zone, pos, builtIn = true }, or
-- nil. Its pos is the built-in table: not to be changed.
local function builtInBoss(id)
    local r = builtIn("bosses")[id]
    local t = asTracking(r)
    if not t then return end
    t.boss, t.place, t.zone = r.boss, r.place, r.zone
    if type(r.pos) == "table" then t.pos = r.pos end
    return t
end

-- The tracking remembered for a boss (encounter ID): yours, else the built-in one; or nil.
local function bossSaved(id)
    local b = db.bosses and db.bosses[id]
    if type(b) == "table" and b.name then return b end
    return builtInBoss(id)
end

-- All the bosses remembered, yours and the built-in ones you haven't replaced: { [encounter ID] = record }.
local function allBosses()
    local out = {}
    for id in pairs(builtIn("bosses")) do out[id] = builtInBoss(id) end
    for id, b in pairs(db.bosses or {}) do
        if type(b) == "table" and b.name then out[id] = b end
    end
    return out
end

-- A boss's spot as a table of your own (a built-in one is never changed).
local function copyPos(p)
    if type(p) == "table" then return { x = p.x, y = p.y, z = p.z } end
end

-- Your record for a boss; none when the built-in one says the same (it may get better in a new version), unless
-- yours knows its room and the built-in one doesn't.
local function keepBoss(id, rec)
    local built = builtInBoss(id)
    if built and isSaved(built, rec) and (built.pos or not rec.pos) then
        db.bosses[id] = nil
    else
        db.bosses[id] = rec
    end
end

-- The wipe whose boss's tracking goes on in the place you are in, or nil.
local function wipedHere()
    local w = nextPull
    if not (w and inside and w.place == inside.id) then return end
    if GetTime and w.at and GetTime() - w.at > NEXT_PULL_FOR then
        nextPull = nil
        return
    end
    return w
end

-- The tracking info is one remembered for a boss of the place (map ID).
local function bossTrackingOf(placeID, info)
    for _, b in pairs(allBosses()) do
        if b.place == placeID and isSaved(b, info) then return true end
    end
    return false
end

-- The boss's room: the game gives addons no position in a dungeon, but DungeonNav (another addon, a map of the
-- dungeons) works one out while its map is open, and lends it (DungeonNavLocator.Get: x, y, z in yards, the
-- instance's own). Where you stood at a boss's pull is remembered with its tracking (db.bosses[id].pos); the next
-- time you come near it, out of a fight, the boss's tracking goes on, and further away the place's again. Without
-- DungeonNav, or with its map closed, none of this happens. Its overlay map (Shift+M in a dungeon, see-through, shown
-- by itself in each dungeon once turned on) is enough: its locator runs while either shows.
local NEAR_BOSS = 40 -- yards from the spot of the pull: the boss's tracking goes on
local AWAY_BOSS = 60 -- yards: further, the place's again (not back and forth at the edge)
local FLOOR_APART, FLOOR_AWAY = 10, 15 -- yards up or down: another floor
local NAV_AGE = 5 -- seconds: an older position is no position
-- DungeonNav lends a position until it is 60 yards unsure of it (its spread, Get's 7th value); in a fight, feared or
-- running, it jumps by many yards. Less sure than this, no switch near a room or away from it, and no room learned.
local NAV_UNSURE = 15 -- yards
local NEAR_HOLD = 5 -- seconds after a switch near a room or away from it before one the other way: not back and forth

-- Your position from DungeonNav ({ x, y, z, u }: u, how many yards it may be off, if DungeonNav says), or nil and why
-- not.
local function navPosition()
    local L = rawget(_G, "DungeonNavLocator")
    if type(L) ~= "table" or type(L.Get) ~= "function" then return nil, "DungeonNav isn't loaded" end
    local ok, x, y, z, _, age, _, unsure = pcall(L.Get)
    if ok and plain(x) and plain(y) and plain(z) and type(x) == "number" and type(y) == "number"
        and type(z) == "number" and not (plain(age) and type(age) == "number" and age > NAV_AGE) then
        return { x = x, y = y, z = z, u = plain(unsure) and type(unsure) == "number" and unsure or nil }
    end
    local locating = type(L.IsRunning) == "function" and select(2, pcall(L.IsRunning))
    if locating == false then
        return nil, "DungeonNav's map isn't open (its window, or its overlay map: Shift+M; it finds you only then)"
    end
    return nil, "DungeonNav hasn't found you yet (it may ask you to turn the camera round)"
end

-- DungeonNav is sure enough of the position to switch by it.
local function navSure(pos)
    return not (pos.u and pos.u > NAV_UNSURE)
end

-- DungeonNav's overlay map, a see-through map over the game: while it shows, DungeonNav's locator runs, so the boss
-- rooms work without its window. With db.navOverlay, coming into a dungeon or raid DungeonNav has a map of, the
-- addon turns it on if it is off (DungeonNav_Overlay, its key's toggle). That is DungeonNav's own setting: it then
-- shows in each dungeon by itself. Hidden there with its key (Shift+M), it stays hidden until the next time in.
-- Turning navOverlay off turns it off again, if the addon turned it on (db.navOverlayOurs).

-- "on", "off", "missing" (DungeonNav not loaded, or changed) or "noLocate" (its finding you turned off).
local function navOverlayState()
    local ndb = rawget(_G, "DungeonNavDB")
    if type(rawget(_G, "DungeonNav_Overlay")) ~= "function" or type(ndb) ~= "table" then return "missing" end
    if ndb.locate == false then return "noLocate" end
    return type(ndb.overlay) == "table" and ndb.overlay.on == true and "on" or "off"
end

-- DungeonNav has a map of the place: its overlay shows only in such a place.
local function navMapOf(place)
    local data = rawget(_G, "DungeonNavData")
    local plan = place and not place.pvp and type(data) == "table" and data[place.id]
    return type(plan) == "table" and not plan.stub
end

local function navOverlayOn()
    if not (db.navOverlay and db.perDungeon and inside and navMapOf(inside)) then return end
    if navOverlayState() ~= "off" then return end
    pcall(rawget(_G, "DungeonNav_Overlay"))
    if navOverlayState() ~= "on" then return end
    db.navOverlayOurs = true
    if db.announce then
        say("DungeonNav's overlay map on: with it the addon knows where you are, for the bosses' rooms. Its key "
            .. "(Shift+M) hides it here; a box in the settings window turns this off.")
    end
    changed()
end

local function navOverlayOff()
    if not db.navOverlayOurs then return end
    db.navOverlayOurs = nil
    if navOverlayState() ~= "on" then return end
    if inside and navMapOf(inside) then
        pcall(rawget(_G, "DungeonNav_Overlay")) -- shown here: hidden, and its setting off
    else
        rawget(_G, "DungeonNavDB").overlay.on = false -- shown nowhere now: its setting off, as its own box does
    end
end

-- pos is within yards of the spot (and on its floor).
local function nearSpot(pos, spot, yards, floor)
    if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then return false end
    if type(spot.z) == "number" and math.abs(pos.z - spot.z) > floor then return false end
    return (pos.x - spot.x) ^ 2 + (pos.y - spot.y) ^ 2 <= yards ^ 2
end

-- Bosses killed in this run of the place you are in (db.dungeonBack.killed, so a /reload keeps it, and running back
-- in as a ghost): their spots switch nothing.
local function killedHere(id)
    local back = db.dungeonBack
    return inside ~= nil and type(back) == "table" and back.id == inside.id and type(back.killed) == "table"
        and back.killed[id] == true
end

local function markKilled(id)
    local back = db.dungeonBack
    if not (inside and type(back) == "table" and back.id == inside.id) then return end
    if type(back.killed) ~= "table" then back.killed = {} end
    back.killed[id] = true
end

-- The creature tracking on in the boss fight (info): the one for that boss. Said when it isn't the place's: the
-- first time, or when the place got its record back (undone).
local function rememberBoss(info, undone)
    local f = fight
    if not (f and db.bosses) then return end
    local old = bossSaved(f.id)
    if old and isSaved(old, info) and not undone then return end
    keepBoss(f.id, { spellID = info.spellID, name = info.name, boss = f.name, place = f.place.id,
        zone = f.place.name, pos = copyPos(old and old.pos) })
    local placeT = trackingFor(f.place)
    if db.announce and not (placeT and isSaved(placeT, info)) then
        say(("%s: %s remembered for %s%s."):format(f.place.name, info.name, f.name,
            undone and ", not for the whole place" or ""))
    end
    changed()
end

-- After a switch on coming in or leaving: said once the game has switched, 1.5 seconds later (right after a loading
-- screen it may take the call and cast nothing). find() gives the tracking's index and info; result(on) is told
-- whether it is on, after the message (offText nil: result says what is to be said).
local function whenSwitched(find, onText, offText, result)
    local function confirm()
        local _, now = find()
        local on = now ~= nil and now.active == true
        if not on then
            if offText then say(offText) end
        elseif db.announce then
            say(onText)
        end
        if result then result(on) end
        changed()
    end
    if C_Timer and C_Timer.After then C_Timer.After(1.5, confirm) else confirm() end
end

-- Coming in: the tracking remembered for this place goes on (after the fight, if you come in fighting). With
-- switching not running (off, or a spec without Improved Tracking, unless bgNoTalent in a battleground) it is
-- paused: resumeDungeon (below) turns it on once switching runs. The game took the call and turned nothing on: tried
-- again a moment later (inside.tries: the tries so far), TRIES in all, unless you picked a tracking since. The same
-- does it for a boss: killed (inside.after: its name), the place's again; a wipe (wipedHere), the boss's; near its
-- room (inside.near: { id, name }, with DungeonNav), the boss's; away from it again (inside.away: its name), the
-- place's.
local function restoreDungeon()
    if not inside or inside.done then return end
    if not (db.perDungeon and hasTrackingAPI()) then
        inside.done = true
        return
    end
    if not runsIn(inside) then
        inside.done, inside.paused = true, true
        return
    end
    -- a battleground's Track Humanoids is found in the menu: MINIMAP_UPDATE_TRACKING tries again once it is there
    if inside.pvp and trackingCount() == 0 then return end
    local placeT = trackingFor(inside)
    local wipe = wipedHere()
    local near = not wipe and inside.near or nil
    local bossT = (wipe or near) and bossSaved((wipe or near).id)
    if bossT and placeT and isSaved(placeT, bossT) then bossT = nil end
    if not bossT then wipe, near = nil, nil end
    local saved = bossT or placeT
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
    local after = inside.after -- a boss killed there
    local away = inside.away -- gone away from a boss's room
    local tries = (inside.tries or 0) + 1
    inside.done, inside.again, inside.after, inside.away, inside.tries = true, nil, nil, nil, nil
    local function find() return findTracking({ saved.spellID }, function(name) return name == saved.name end) end
    local index, info = find()
    if not (index and info) or info.active then return end
    local place, name = inside, info.name
    local why, onText, onResult
    if wipe then
        why = "next pull of " .. wipe.name
        onText = ("%s: %s, for the next pull of %s."):format(place.name, name, wipe.name)
        onResult = ("%s on, for the next pull of %s"):format(name, wipe.name)
    elseif near then
        why = "near " .. near.name
        onText = ("%s: %s, near %s."):format(place.name, name, near.name)
        onResult = ("%s on, near %s"):format(name, near.name)
    elseif away then
        why = "away from " .. away
        onText = ("%s: %s again, away from %s."):format(place.name, name, away)
        onResult = ("%s on again, away from %s"):format(name, away)
    elseif after then
        why = "killed " .. after
        onText = ("%s: %s again, after %s."):format(place.name, name, after)
        onResult = ("%s on again, after %s"):format(name, after)
    elseif again then
        why = "alive again in " .. place.name
        onText = ("%s: %s again, after dying."):format(place.name, name)
        onResult = name .. " on again, after dying"
    else
        why = "came into " .. place.name
        onText = (saved.default and "%s: %s, for the players you fight here."
            or saved.builtIn and "%s: %s, built into the addon for this place (one you pick here replaces it)."
            or "%s: %s, as last time here."):format(place.name, name)
        onResult = name .. (saved.builtIn and " on (built in)" or " on")
    end
    if not turnOn(index, why .. (tries > 1 and (", try %d"):format(tries) or "")) then
        place.result = "refused"
        return
    end
    held = nil -- no fight's way back: it stays until you leave
    local picksBefore, switchesAfter = picks, switches
    local last = tries >= TRIES or not (C_Timer and C_Timer.After and GetTime)
    whenSwitched(find, onText, nil, function(on)
        if on then
            place.result = onResult .. (tries > 1 and (", at try %d"):format(tries) or "")
            warnForcer()
            return
        end
        -- left, or died since (alive again, it goes on anew): not this try's to say
        if place ~= inside or not place.done then return end
        local said = gameSaid(name)
        said = said and ("; the game said: %s"):format(said) or ""
        if picks ~= picksBefore then -- you picked another meanwhile: it stays
            place.result = ("%s not on: you picked another first%s"):format(name, said)
            return
        end
        -- the addon switched again since (near a boss's room): that one counts
        if switches ~= switchesAfter then return end
        if not last then -- a moment later, again
            place.done, place.again, place.after, place.away, place.tries = false, again, after, away, tries
            place.notBefore = GetTime() + TRY_AGAIN
            C_Timer.After(TRY_AGAIN + 0.1, restoreDungeon)
            place.result = ("%s not on after try %d of %d%s: trying again"):format(name, tries, TRIES, said)
            return
        end
        place.result = ("%s not turned on by the game (%d %s%s)"):format(name, tries, tries == 1 and "try" or "tries",
            said)
        say(("%s: the game didn't turn on %s. Turn it on in the minimap's menu; |cffffffff/autotrack info|r shows "
            .. "what the addon sees."):format(place.name, name))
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
    if place ~= inside or inside.paused then return end
    -- settled: the place's goes on again. Not yet (coming in, after a boss): what was to go on goes on, a moment
    -- later too
    if inside.done then inside.done, inside.again, inside.tries = false, true, nil end
    if C_Timer and C_Timer.After and GetTime then
        inside.notBefore = GetTime() + RESTORE_DELAY
        C_Timer.After(RESTORE_DELAY + 0.1, restoreDungeon)
    end
    restoreDungeon()
end

-- A creature tracking turned on in the place: the one for next time, for the place and for the door you came in by.
-- Said the first time only (for the place, then for a new door): in a mixed dungeon you switch by hand often, and
-- the last one you pick counts. In a boss fight: the boss's.
local function rememberDungeon()
    if not (inside and inside.done and db.perDungeon and db.dungeons) then return end
    local _, info = activeCreature()
    if not info then return end
    if fight and fight.place == inside then return rememberBoss(info) end
    local now = trackingFor(inside)
    if now and isSaved(now, info) then return end
    -- the addon's own switch to a boss's tracking (after a wipe, near its room): that boss's, not the place's
    for _, b in pairs({ wipedHere() or false, inside.near or false }) do
        local t = b and bossSaved(b.id)
        if t and isSaved(t, info) then return end
    end
    if not (undo and undo.id == inside.id) then undo = { id = inside.id, saved = copy(savedFor(inside)) } end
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
    if inside.lfg then -- the Dungeon Finder's wing (said nowhere: a dungeon of one wing has an ID too)
        if type(saved.wings) ~= "table" then saved.wings = {} end
        saved.wings[inside.lfg] = { spellID = info.spellID, name = info.name }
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

-- ENCOUNTER_START: a boss pulled in the place you are in (not a battleground). The creature tracking on is the boss's;
-- one you picked since the last fight ended was for it, so the place gets back what it had. A boss with its own
-- keeps it when the place's is on at the pull: you forgot to switch, it isn't a choice (one picked in the fight is).
local function bossPulled(id, name)
    if not (plain(id) and type(id) == "number") then return end
    if not (inside and not inside.pvp and db.perDungeon and db.bosses) then return end
    name = plain(name) and type(name) == "string" and name ~= "" and name or ("boss " .. id)
    fight = { id = id, name = name, place = inside }
    lastBoss = { id = id, name = name, place = inside.id, how = "fight" }
    local undone = false
    if undo and undo.id == inside.id then
        db.dungeons[inside.id] = undo.saved
        undone = true
    end
    undo = nil
    if not inside.paused then
        local _, info = activeCreature()
        local own, placeT = bossSaved(id), trackingFor(inside)
        if info and own and placeT and isSaved(placeT, info) and not isSaved(own, info) then
            if db.announce then
                say(("%s: %s stays remembered for %s (%s, on now, is the place's)."):format(inside.name, own.name,
                    name, info.name))
            end
        elseif info then
            rememberBoss(info, undone)
        end
    end
    -- where you stand: the boss's room, for the next time (with DungeonNav, sure enough of it). A built-in boss keeps
    -- its own; one without a room becomes yours, with it.
    local pos = navPosition()
    pos = pos and navSure(pos) and copyPos(pos) or nil
    local b = bossSaved(id)
    if pos and b and not b.builtIn then
        b.pos = pos
    elseif pos and b and not b.pos then
        db.bosses[id] = { spellID = b.spellID, name = b.name, boss = b.boss, place = b.place, zone = b.zone, pos = pos }
    end
    changed()
end

-- ENCOUNTER_END: killed, the place's tracking goes back on, from a creature tracking that isn't it (one you have on
-- otherwise stays); a wipe, the boss's goes on, if it isn't the place's. Both once the fight is over and you are
-- alive (restoreDungeon waits).
local function bossEnded(id, success)
    if not (plain(id) and type(id) == "number") then return end
    local f = fight
    if not (f and f.id == id) then return end
    fight = nil
    local killed = plain(success) and (success == 1 or success == true)
    lastBoss = { id = id, name = f.name, place = f.place.id, how = killed and "killed" or "wipe" }
    nextPull = nil
    if f.place ~= inside or inside.paused then return changed() end
    inside.near = nil
    if killed then markKilled(id) end -- its room switches nothing more in this run
    local _, info = activeCreature()
    local placeT = trackingFor(inside)
    if killed then
        if not (placeT and info) or isSaved(placeT, info) then return changed() end
        inside.done, inside.again, inside.after, inside.tries = false, nil, f.name, nil
    else
        local bossT = bossSaved(id)
        if not bossT or (placeT and isSaved(placeT, bossT)) then return changed() end
        nextPull = { id = id, name = f.name, place = inside.id, at = GetTime and GetTime() }
        if info and isSaved(bossT, info) then return changed() end -- still on
        inside.done, inside.after, inside.tries = false, nil, nil
    end
    restoreDungeon()
    changed()
end

-- The boss you come to: the nearest one of the place you are in, not killed in this run, with its room within NEAR_BOSS
-- yards on your floor. Its ID, record and distance in yards. One with the place's tracking counts too: till it is
-- killed it holds back a boss further on (in Stratholme, Archivist Galford's room is right before Balnazzar's).
local function nearestBoss(pos)
    local best, bestD, b
    for id, rec in pairs(allBosses()) do
        if rec.place == inside.id and not killedHere(id) and nearSpot(pos, rec.pos, NEAR_BOSS, FLOOR_APART) then
            local d = (pos.x - rec.pos.x) ^ 2 + (pos.y - rec.pos.y) ^ 2
            if not bestD or d < bestD then best, bestD, b = id, d, rec end
        end
    end
    if best then return best, b, math.sqrt(bestD) end
end

-- Each second, with DungeonNav's position, out of a fight: near the spot of a boss's pull (the nearest boss not killed
-- in this run, if its tracking isn't the place's), the boss's tracking goes on; further away, the place's again, if the
-- boss's is still on (one you picked meanwhile stays). Not while DungeonNav is unsure of the position, nor the other
-- way within NEAR_HOLD seconds (inside.nearAt: the time of the last change).
local function bossNearby()
    if not (inside and not inside.pvp and inside.done and not inside.paused and db.perDungeon and db.bosses) then
        return
    end
    if fight or wipedHere() or not running() then return end
    if InCombatLockdown() or UnitIsDeadOrGhost("player") or feigning() then return end
    local pos = navPosition()
    if not (pos and navSure(pos)) then return end
    local now = GetTime and GetTime()
    if now and inside.nearAt and now - inside.nearAt < NEAR_HOLD then return end
    local near = inside.near
    if near then
        local b = bossSaved(near.id)
        if b and nearSpot(pos, b.pos, AWAY_BOSS, FLOOR_AWAY) then return end
        inside.near, inside.nearAt = nil, now
        local _, info = activeCreature()
        if b and info and isSaved(b, info) then
            inside.done, inside.away, inside.tries = false, near.name, nil
            restoreDungeon()
        end
        return
    end
    local best, b = nearestBoss(pos)
    if not best then return end
    local placeT = trackingFor(inside)
    if placeT and isSaved(placeT, b) then return end -- the nearest has the place's tracking: nothing yet
    inside.near, inside.nearAt = { id = best, name = b.boss or ("boss " .. best) }, now
    local _, info = activeCreature()
    if info and isSaved(b, info) then return end -- already on
    inside.done, inside.tries = false, nil
    restoreDungeon()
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
    local _, info = activeCreature()
    -- the place's tracking, or one of its bosses'
    if not (info and ((saved and isSaved(saved, info)) or bossTrackingOf(old.id, info))) then
        if not saved then return note("nothing to change back (nothing remembered there)") end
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
    -- a battleground's Track Humanoids, on without Improved Tracking (bgNoTalent): back from it too
    if not (db.perDungeon and runsIn(p.old) and hasTrackingAPI()) then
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
    if inside ~= place or place.pvp or trackingFor(place) or reminded[place.id] then return end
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

-- Switching runs again in a place where it didn't as you came in (a spec with Improved Tracking, switching turned
-- on, or bgNoTalent ticked in a battleground): what coming in does, now. The place's tracking goes on, or the
-- reminder shows.
local function resumeDungeon()
    if not (inside and inside.paused and runsIn(inside)) then return end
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
        fight = nil -- its end, if the game says it, is no longer the addon's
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
    -- the Dungeon Finder's ID shown only after the loading screen (on the zone change)
    if here and inside and here.id == inside.id and here.lfg and not inside.lfg then inside.lfg = here.lfg end
    if here and not inside then
        inside = here
        -- a raid or not, as the game says: for the window's Bosses
        if not here.pvp and type(db.raids) == "table" then db.raids[here.id] = here.raid end
        if nextPull and nextPull.place ~= here.id then nextPull = nil end -- a wipe counts in its own place only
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
            -- the bosses killed in this run: kept when you run back in as a ghost (a new run otherwise)
            local killed = type(back) == "table" and back.id == here.id and UnitIsDeadOrGhost("player")
                and type(back.killed) == "table" and back.killed or nil
            db.dungeonBack = { id = here.id, key = key, door = inside.door, killed = killed }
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
        -- DungeonNav's overlay map, a moment later (DungeonNav first knows the place); not after a /reload inside,
        -- where you may have hidden it
        if not (reloading and type(back) == "table" and back.id == here.id) then
            if C_Timer and C_Timer.After then C_Timer.After(RESTORE_DELAY + 0.1, navOverlayOn) else navOverlayOn() end
        end
    end
    restoreDungeon()
end

-- For /autotrack info: which of the place's remembered entrances you came in by.
local function doorText(place)
    if place.pvp then return "a battleground" end
    local saved, built = savedFor(place), builtInPlace(place.id)
    local text = "entrance unknown"
    if place.door then
        local _, i = doorOf(saved, place.door)
        text = i and ("entrance %d of %d"):format(i, #saved.doors)
            or doorOf(built, place.door) and "a built-in entrance" or "a new entrance"
    end
    if place.lfg then
        local builtWing = built and type(built.wings) == "table" and built.wings[place.lfg]
        text = text .. (", Dungeon Finder wing %d%s"):format(place.lfg, wingOf(saved, place.lfg) and ""
            or builtWing and " (built in)" or " (new)")
    end
    return text
end

-- Automatic: on a new target, and when a fight ends. A living enemy gets its tracking; no target, a friend or a
-- dead one means the fight is over.
-- Said once a session, so the silence has a reason: the talent check stopped a switch, or the game hid the type.
local talentHinted, typeHinted

local function autoCheck()
    if not db.auto then return end
    -- in a battleground its tracking (Track Humanoids) stays: no switch for a target, nor back to gathering after
    -- (nor the talent's message: the target's tracking isn't what is missing there)
    if inside and inside.pvp and db.perDungeon and trackingFor(inside) then return end
    if not running() then
        if not talentHinted and db.announce and targetKind("target") == "enemy" then
            talentHinted = true
            say("No switch: Improved Tracking isn't taken, and automatic switching waits for it. "
                .. "|cffffffff/autotrack talent|r switches without it, |cffffffff/autotrack info|r shows what the "
                .. "addon reads.")
        end
        return
    end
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
        if why == TYPE_HIDDEN and not typeHinted and db.announce and not trackingFor(inside) then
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
-- tracking hasn't gone on yet (the first seconds after the loading screen, after dying, or before another try), your
-- pick wins. (Leaving changes only the place's own tracking back: another one you pick stays.)
function ns.PickTracking(spellID, name)
    local cant = cantSwitch()
    if cant then return say(cant) end
    local index, info = findTracking(spellID and { spellID } or {}, function(n) return n == name end)
    if not (index and info) then return say(("%s isn't in the minimap's tracking menu now."):format(name)) end
    if info.active then return end -- the button shows it on
    if inside and not inside.done then
        -- the place's (or a boss's) tracking doesn't go on over it
        inside.done, inside.again, inside.after, inside.away, inside.tries = true, nil, nil, nil, nil
        inside.result = ("you picked %s on the floating button"):format(info.name)
    end
    if inside then inside.paused = nil end -- nor once switching runs again
    if not turnOn(index, "floating button") then return end
    picks = picks + 1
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

-- The creature trackings this character has, in the window's order: { typeID, name, spellID, texture } each.
function ns.CreatureTrackings()
    local out = {}
    for _, t in ipairs(TYPES) do
        local _, info = findForType(t.id, t.name)
        if info then
            out[#out + 1] = { typeID = t.id, name = info.name, spellID = info.spellID, texture = textureOf(info) }
        end
    end
    return out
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

-- The dungeon line: the place you are in (its name), the tracking for it, how many places you picked in, whether
-- that tracking is built in, and how many places are built in that you haven't picked in.
function ns.DungeonState()
    local count, built = 0, 0
    for _ in pairs(db.dungeons or {}) do count = count + 1 end
    for id in pairs(builtIn("dungeons")) do
        if not savedFor({ id = id }) then built = built + 1 end
    end
    local saved = inside and trackingFor(inside)
    return inside and inside.name, saved and saved.name, count, saved and saved.builtIn or false, built
end

function ns.Set(key, value)
    db[key] = value
    resumeDungeon() -- automatic switching or the talent check, in a dungeon: may run now
    changed()
end

-- DungeonNav's overlay map for the window: "on", "off", "missing" or "noLocate".
function ns.NavOverlay()
    return navOverlayState()
end

-- The window's box: DungeonNav's overlay map on coming into a dungeon. Ticked in one, it goes on now; unticked, the
-- one the addon turned on goes off.
function ns.SetNavOverlay(on)
    db.navOverlay = on
    if on then navOverlayOn() else navOverlayOff() end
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

-- DungeonNav's overlay map for info: its setting (on shows it in each dungeon it has a map of), who turned it on,
-- and whether the addon turns it on.
local function overlayInfo()
    local state = navOverlayState()
    if state == "missing" then return "DungeonNav isn't loaded" end
    if state == "noLocate" then return "left alone: DungeonNav's locating is off (its settings)" end
    local text = state == "off" and "off"
        or db.navOverlayOurs and "on (turned on by this addon)" or "on (not by this addon)"
    if inside and not inside.pvp and not navMapOf(inside) then
        text = text .. "; DungeonNav has no map of this place"
    end
    if not db.navOverlay then
        text = text .. "; this addon doesn't turn it on (the box in the settings window)"
    elseif not db.perDungeon then
        text = text .. "; this addon doesn't turn it on (tracking per dungeon is off)"
    elseif state == "off" then
        text = text .. "; this addon turns it on as you next come into a dungeon or raid DungeonNav has a map of"
    end
    return text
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
    local where, savedName, count, _, builtCount = ns.DungeonState()
    local places = ("%d place(s) remembered, %d more built in"):format(count, builtCount)
    if where then
        local placeTracking = trackingFor(inside) or NONE
        local which = not savedName and "nothing remembered"
            or (placeTracking.default and (savedName .. ", as in each battleground until you pick another"))
            or (placeTracking.builtIn and ("built in " .. savedName .. " (until you pick another here)"))
            or ("remembered " .. savedName)
        say(("dungeon: %s (map %s, %s): %s; %s"):format(where, shown(inside.id), doorText(inside), which, places))
        -- what happened as you came in
        local came = inside.result
        if not came and inside.paused then
            came = not db.auto and "nothing yet: automatic switching is off (turned on, the place's tracking goes on)"
                or inside.pvp and ("nothing yet: Improved Tracking not taken (a spec with it, or the window's box "
                    .. "for battlegrounds, turns the place's tracking on)")
                or "nothing yet: Improved Tracking not taken (a spec with it turns the place's tracking on)"
        elseif not came then
            came = not inside.done and "waiting (fight, Feign Death, or the first seconds)"
                or "nothing to switch (nothing remembered, already on, or switching off)"
        end
        say("dungeon, on coming in: " .. came)
    else
        say("dungeon: not in one; " .. places)
    end
    -- the last boss fight the game told of, and the bosses remembered in the place you are in
    local boss
    if not lastBoss then
        boss = "none seen yet (the game tells addons when a boss fight starts and ends)"
    else
        local how = lastBoss.how == "fight" and "fight on" or lastBoss.how
        local w = lastBoss.how == "wipe" and nextPull and nextPull.id == lastBoss.id and bossSaved(nextPull.id)
        if w then how = ("wipe: %s for the next pull"):format(w.name) end
        boss = ("last %s (encounter %d): %s"):format(lastBoss.name, lastBoss.id, how)
    end
    if inside and not inside.pvp then
        local here = {}
        for _, b in pairs(allBosses()) do
            if b.place == inside.id then
                here[#here + 1] = ("%s - %s%s%s"):format(tostring(b.boss), b.name,
                    b.builtIn and " (built in)" or "", type(b.pos) == "table" and " (room known)" or "")
            end
        end
        table.sort(here)
        boss = boss .. "; remembered here: " .. (#here > 0 and table.concat(here, ", ") or "none")
    end
    say("boss: " .. boss)
    -- the boss's room: DungeonNav's position, and the boss you are near
    if inside and not inside.pvp then
        local pos, whyNot = navPosition()
        local near = inside.near and ("; near " .. inside.near.name) or ""
        local id, b, yards
        if pos and not inside.near then id, b, yards = nearestBoss(pos) end
        if id then
            local placeT = trackingFor(inside)
            near = ("; nearest boss not killed: %s, %.0f yards%s"):format(b.boss or ("boss " .. id), yards,
                placeT and isSaved(placeT, b) and " (the place's tracking: it holds back the bosses further on)" or "")
        end
        local off = pos and pos.u and (", give or take %.0f yards%s"):format(pos.u, navSure(pos) and ""
            or (" (too unsure to switch: over %d)"):format(NAV_UNSURE)) or ""
        say(pos and ("boss room (needs DungeonNav, its map open): you are at %.0f, %.0f, %.0f%s%s"):format(pos.x,
            pos.y, pos.z, off, near) or ("boss room (needs DungeonNav, its map open): no position - %s"):format(whyNot))
    end
    say("DungeonNav overlay map: " .. overlayInfo())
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
    say("/autotrack forget - in a dungeon, raid or battleground: forget the tracking remembered for it and its "
        .. "bosses")
    say("/autotrack boss - the bosses remembered; /autotrack boss <name> <type> (e.g. maleki humanoids) sets one's "
        .. "tracking, /autotrack boss <name> forget forgets it")
    say("/autotrack info - what the addon reads: the talent and the trackings that are on")
    say("/autotrack welcome - what the addon does and how to use it")
    say("Key binding: Game Menu > Options > Keybindings > AddOns.")
end

local function forget()
    if not inside then return say("Not in a dungeon, raid or battleground: nothing to forget here.") end
    local bosses = 0
    for id, b in pairs(db.bosses or {}) do
        if type(b) == "table" and b.place == inside.id then
            db.bosses[id] = nil
            bosses = bosses + 1
        end
    end
    local had = savedFor(inside) ~= nil
    db.dungeons[inside.id] = nil
    -- the built-in ones stay: only what you picked is forgotten
    local built = trackingFor(inside)
    built = built and built.builtIn and built.name
    if not had and bosses == 0 then
        return say(("Nothing you picked is remembered for %s.%s"):format(inside.name, built
            and (" Built into the addon here: %s; a creature tracking you turn on here replaces it."):format(built)
            or ""))
    end
    if nextPull and nextPull.place == inside.id then nextPull = nil end
    undo = nil
    say(("%s: forgotten%s. The next creature tracking you turn on here is remembered.%s"):format(inside.name,
        bosses > 0 and (", with %d boss%s"):format(bosses, bosses == 1 and "" or "es") or "",
        built and (" Till then the built-in %s counts here."):format(built) or ""))
    changed()
end

-- /autotrack boss: the bosses remembered (those of the place you are in, else all). With a boss's name and a creature
-- type ("maleki humanoids"), that type's tracking becomes the boss's, without a fight: for one you forgot to switch
-- before the pull. With "forget", the boss has none (its next pull remembers it anew).
local function bossLabel(id, b) return tostring(b.boss or ("boss " .. id)) end

-- The creature type a word names: "humanoid" or "humanoids", "undead", "beasts"...
local function typeOfWord(word)
    for _, t in ipairs(TYPES) do
        local n = strlower(t.name)
        if word == n or word == n .. "s" then return t end
    end
end

-- The remembered bosses whose name has `words` in it: those of the place you are in, if any; one named just that.
local function findBosses(words)
    local all, here = {}, {}
    for id, b in pairs(allBosses()) do
        local label = strlower(bossLabel(id, b))
        if label:find(words, 1, true) then
            if label == words then return { id } end
            all[#all + 1] = id
            if inside and b.place == inside.id then here[#here + 1] = id end
        end
    end
    return #here > 0 and here or all
end

-- A boss's tracking set to the one of a creature type (t: a TYPES entry), or the boss forgotten (t nil): by the
-- command and the window. In its place, out of its fight, what the addon turned on for it (near its room, for the
-- next pull after a wipe) follows at once. False when this character has no tracking for t.
local function changeBoss(id, t)
    local b = bossSaved(id)
    if not b then return false end
    local label, zone = bossLabel(id, b), tostring(b.zone or b.place)
    local info
    if t then
        info = select(2, findForType(t.id, t.name))
        if not info then
            say(("%s isn't in the minimap's tracking menu now, so it can't be remembered."):format(t.track))
            return false
        end
    end
    local here = inside and inside.done and b.place == inside.id and not (fight and fight.id == id)
    local near = here and inside.near and inside.near.id == id
    local wipe = here and wipedHere()
    wipe = wipe and wipe.id == id
    if info then
        keepBoss(id, { spellID = info.spellID, name = info.name, boss = b.boss, place = b.place, zone = b.zone,
            pos = copyPos(b.pos) })
        say(("%s: %s remembered for %s."):format(zone, info.name, label))
    elseif b.builtIn then -- nothing of yours to forget
        say(("%s: %s for %s is built into the addon. It can't be forgotten, only replaced: pick another tracking for "
            .. "it."):format(zone, b.name, label))
        return false
    else
        db.bosses[id] = nil
        local built = builtInBoss(id)
        if built then -- the built-in one again: its tracking, as yours was
            say(("%s: yours for %s forgotten; the built-in %s counts for it again."):format(zone, label, built.name))
        else
            if nextPull and nextPull.id == id then nextPull = nil end
            if near then inside.near, inside.away = nil, label end -- the place's again, as going away from it
            say(("%s: %s forgotten. At its next pull the creature tracking on is remembered for it."):format(zone,
                label))
        end
    end
    if near or wipe then
        inside.done, inside.tries = false, nil
        restoreDungeon()
    end
    changed()
    return true
end

local BOSS_USAGE = "Change one: |cffffffff/autotrack boss <name> <type>|r (e.g. |cffffffff/autotrack boss maleki "
    .. "humanoids|r); forget one: |cffffffff/autotrack boss <name> forget|r. The settings window has them too "
    .. "(Bosses)."

local function listBosses()
    local zones, names = {}, {}
    for id, b in pairs(allBosses()) do
        if not (inside and b.place ~= inside.id) then
            local zone = tostring(b.zone or b.place)
            if not zones[zone] then
                zones[zone] = {}
                names[#names + 1] = zone
            end
            table.insert(zones[zone], ("%s - %s%s%s"):format(bossLabel(id, b), b.name,
                b.builtIn and " (built in)" or "", type(b.pos) == "table" and " (room known)" or ""))
        end
    end
    if #names == 0 then
        return say(("No boss remembered%s yet: a boss is remembered at its pull, with the creature tracking on in its "
            .. "fight."):format(inside and (" for " .. inside.name) or ""))
    end
    table.sort(names)
    for _, zone in ipairs(names) do
        table.sort(zones[zone])
        say(("%s: %s."):format(zone, table.concat(zones[zone], "; ")))
    end
    say(BOSS_USAGE)
end

local function bossCommand(rest)
    if rest == "" then return listBosses() end
    local name, last = rest:match("^(.-)%s+(%S+)$")
    local t = last and typeOfWord(last)
    local forgetIt = last == "forget"
    if not (t or forgetIt) then name = rest end
    if t then name = name:gsub("%s+track$", "") end -- "maleki track humanoids", as the menu names it
    local ids, all = findBosses(name), allBosses()
    if #ids == 0 then
        return say(("No boss remembered by the name \"%s\". |cffffffff/autotrack boss|r lists them; a boss is "
            .. "remembered at its pull."):format(name))
    end
    if #ids > 1 then
        local which = {}
        for _, id in ipairs(ids) do
            which[#which + 1] = ("%s (%s)"):format(bossLabel(id, all[id]), tostring(all[id].zone))
        end
        table.sort(which)
        return say("Which one? " .. table.concat(which, ", ") .. ".")
    end
    local id = ids[1]
    local b = all[id]
    if not (t or forgetIt) then
        say(("%s, %s: %s%s%s."):format(tostring(b.zone or b.place), bossLabel(id, b), b.name,
            b.builtIn and " (built in)" or "", type(b.pos) == "table" and " (room known)" or ""))
        return say(BOSS_USAGE)
    end
    changeBoss(id, t)
end

-- For the window's list of bosses: { id, boss, zone, tracking, spellID, room, here, raid, builtIn, base } each
-- (here: of the place you are in; raid: of a raid; builtIn: the addon's, not yours; base: the built-in tracking yours
-- replaces, or nil). The place you are in first, then by place and name.
function ns.Bosses()
    local out = {}
    for id, b in pairs(allBosses()) do
        local base = not b.builtIn and builtInBoss(id)
        out[#out + 1] = { id = id, boss = bossLabel(id, b), zone = tostring(b.zone or b.place), tracking = b.name,
            spellID = b.spellID, room = type(b.pos) == "table", here = inside ~= nil and b.place == inside.id,
            raid = isRaid(b.place), builtIn = b.builtIn == true, base = base and base.name or nil }
    end
    table.sort(out, function(a, c)
        if a.here ~= c.here then return a.here end
        if a.zone ~= c.zone then return a.zone < c.zone end
        return a.boss < c.boss
    end)
    return out
end

-- The window: "raid" in a raid, "dungeon" in another dungeon (or a scenario); nil outside and in a battleground.
function ns.PlaceKind()
    if not inside or inside.pvp then return end
    return isRaid(inside.id) and "raid" or "dungeon"
end

-- The window: the tracking of a creature type (its ID) becomes the boss's; or the boss forgotten.
function ns.SetBoss(id, typeID)
    local t = TYPE_BY_ID[typeID]
    if t then return changeBoss(id, t) end
end

function ns.ForgetBoss(id)
    return changeBoss(id, nil)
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
    elseif cmd == "boss" or cmd:find("^boss%s") then
        bossCommand(strtrim(cmd:sub(5)))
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
-- 2: the dungeons' card says that DungeonNav is needed for it all to work.
local WELCOME = 2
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
-- the game's red message: right after the addon asked for a tracking, maybe why nothing came on
pcall(frame.RegisterEvent, frame, "UI_ERROR_MESSAGE")
-- a boss fight starts and ends: the boss's tracking
pcall(frame.RegisterEvent, frame, "ENCOUNTER_START")
pcall(frame.RegisterEvent, frame, "ENCOUNTER_END")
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
frame:SetScript("OnEvent", function(_, event, arg1, arg2, _, _, arg5)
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
        if type(TrackByTargetDB.bosses) ~= "table" then TrackByTargetDB.bosses = {} end
        if type(TrackByTargetDB.raids) ~= "table" then TrackByTargetDB.raids = {} end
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
                bossNearby() -- with DungeonNav: near a boss's room
            end)
        end
        welcomeOnce()
    elseif event == "PLAYER_TARGET_CHANGED" then
        autoCheck()
        changed()
    elseif event == "PLAYER_REGEN_ENABLED" then
        undo = nil -- a tracking picked before this fight was for it: it stays the place's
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
    elseif event == "UI_ERROR_MESSAGE" then
        -- the message is the second value (the first is its number); in older clients the first
        local text = type(arg2) == "string" and arg2 or type(arg1) == "string" and arg1 or nil
        if text and plain(text) and expected and GetTime and GetTime() - expected.at <= SAID_WITHIN then
            expected.said = text
        end
    elseif event == "ENCOUNTER_START" then
        bossPulled(arg1, arg2) -- encounter ID, name
    elseif event == "ENCOUNTER_END" then
        bossEnded(arg1, arg5) -- encounter ID, success (1: killed)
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
        if other then picks = picks + 1 end
        noteGather()
        -- paused (switching didn't run as you came in): only a creature tracking you pick there counts, not the
        -- one still on from outside; and it stays once switching runs again
        if inside and inside.paused and other and activeCreature() then inside.paused = nil end
        -- one you pick while the place's waits (another try, after dying, after a boss): yours stays
        if inside and not inside.done and other
            and (inside.tries or inside.again or inside.after or inside.away or inside.near or wipedHere()) then
            inside.done, inside.again, inside.after, inside.away, inside.tries = true, nil, nil, nil, nil
            inside.result = "you picked another tracking before the addon switched"
        end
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
