-- Runs the addon (every .lua file of the .toc, in its order) against a fake WoW API. The game does not load this
-- file: it is not in the .toc.
-- Usage: luajit tests/test_trackbytarget.lua [path to the addon's folder]
local testDir = (arg[0] or ""):match("^(.*)[/\\]") or "."
local addonDir = arg[1] or (testDir .. "/..")
local realPrint = print
-- Standard Lua outside the game; WoW's sandbox (and the WoW API annotations) have neither.
---@diagnostic disable-next-line: undefined-global
local loadfile, exit, openFile = loadfile, os.exit, io.open

local printed = {}
local function resetLog() printed = {} end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(parts, " ")
end
local function logHas(text)
    for _, line in ipairs(printed) do if line:find(text, 1, true) then return true end end
    return false
end

strlower = string.lower
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert = table.insert
SlashCmdList = {}

------------------------------------------------------------------------------------------------ fake widgets
-- Every widget method the addon uses that matters here is below; any other one does nothing.
local frames, objects = {}, {}
local Obj = {}
Obj.__index = function(_, key)
    local m = rawget(Obj, key)
    if m ~= nil then return m end
    return function() end
end
local function newObj(parent)
    local o = setmetatable({ parent = parent, scripts = {}, events = {}, shown = true, checked = false,
        w = 100, h = 20, lines = {} }, Obj)
    objects[#objects + 1] = o
    return o
end
function Obj:RegisterEvent(e) self.events[e] = true end
function Obj:RegisterUnitEvent(e) self.events[e] = true end
function Obj:UnregisterEvent(e) self.events[e] = nil end
function Obj:SetScript(name, fn) self.scripts[name] = fn end
function Obj:GetScript(name) return self.scripts[name] end
function Obj:Show()
    if self.shown then return end
    self.shown = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Obj:Hide() self.shown = false end
function Obj:IsShown() return self.shown end
function Obj:SetChecked(v) self.checked = v and true or false end
function Obj:GetChecked() return self.checked end
function Obj:SetText(t) self.text = t end
function Obj:GetText() return self.text end
function Obj:GetStringHeight() return 14 end
function Obj:GetStringWidth() return 120 end
function Obj:SetSize(w, h) self.w, self.h = w, h end
function Obj:SetWidth(w) self.w = w end
function Obj:SetHeight(h) self.h = h end
function Obj:GetWidth() return self.w end
function Obj:GetHeight() return self.h end
function Obj:GetCenter() return 500, 400 end
function Obj:GetEffectiveScale() return 1 end
function Obj:GetParent() return self.parent end
function Obj:SetPoint(...) self.point = { ... } end
function Obj:GetPoint()
    if self.point then return unpack(self.point) end
end
function Obj:SetTexture(t) self.texture = t end
function Obj:IsMouseOver() return self.mouseOver == true end
function Obj:CreateFontString() return newObj(self) end
function Obj:CreateTexture() return newObj(self) end
function Obj:SetDesaturated(v) self.desaturated = v end
function Obj:SetFont() return true end
function Obj:GetFont() return "Fonts\\ARIALN.TTF", 14, "" end
-- the tooltip: its owner and its lines
function Obj:SetOwner(owner) self.owner, self.lines = owner, {} end
function Obj:IsOwned(owner) return self.owner == owner end
function Obj:AddLine(t) self.lines[#self.lines + 1] = t end
function Obj:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. ": " .. r end

function CreateFrame(kind, name, parent, template)
    local f = newObj(parent)
    f.kind, f.template, f.globalName = kind, template, name
    if template == "UICheckButtonTemplate" then f.Text = newObj(f) end
    if name then _G[name] = f end
    frames[#frames + 1] = f
    return f
end
function CreateFont() return newObj() end
function GetCursorPosition() return 600, 450 end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] then f.scripts.OnEvent(f, event, ...) end
    end
end

-- a click as the game does it: a check box changes first, then OnClick runs
local function click(b, mouse)
    if b.kind == "CheckButton" then b.checked = not b.checked end
    b.scripts.OnClick(b, mouse or "LeftButton")
end

-- the window's check box whose label has `text`
local function check(text)
    for _, f in ipairs(frames) do
        if f.kind == "CheckButton" and f.Text.text and f.Text.text:find(text, 1, true) then return f end
    end
    error("no check box: " .. text)
end

-- the button of the welcome window, the settings window or its bosses panel with this text
local function button(text)
    for _, f in ipairs(frames) do
        if f.kind == "Button" and f.text == text then return f end
    end
    error("no button: " .. text)
end

-- a shown text of the window that has `text`
local function shownText(text)
    for _, o in ipairs(objects) do
        if type(o.text) == "string" and o.text:find(text, 1, true) then return o.text end
    end
end

------------------------------------------------------------------------------------------------ fake world
local state
local function resetState()
    state = { combat = false, target = nil, playerDead = false, withTypeID = true, sets = 0, secret = nil, refuse = false,
        class = "HUNTER", talentRank = 5 } -- talentRank: Improved Tracking (nil: the tree has no such talent)
end
resetState()
local tracking

local function resetTracking()
    tracking = {
        { name = "Find Herbs", spellID = 2383, active = true, icon = 133939 },
        { name = "Find Minerals", spellID = 2580, active = false },
        { name = "Track Beasts", spellID = 1494, active = false },
        { name = "Track Humanoids", spellID = 19883, active = false },
        { name = "Track Undead", spellID = 19884, active = false, icon = 136142 },
        { name = "Track Hidden", spellID = 19885, active = false },
        { name = "Track Mechanicals", spellID = 999999, active = false }, -- unknown ID: matched by name
        -- the town's and the map's trackings: type "other", some of them on (as in the game)
        { name = "Flight Master", spellID = nil, active = false, other = true },
        { name = "Mailbox", spellID = nil, active = true, other = true },
        { name = "Track Quest POIs", spellID = nil, active = true, other = true },
    }
end

local function active()
    for _, t in ipairs(tracking) do if t.active and not t.other then return t.name end end
end

local function indexOf(name)
    for i, t in ipairs(tracking) do if t.name == name then return i end end
end

local function without(name)
    table.remove(tracking, indexOf(name))
end

issecretvalue = function(v) return state.secret ~= nil and v == state.secret end

C_Minimap = {
    GetNumTrackingTypes = function() return #tracking end,
    GetTrackingInfo = function(i)
        local t = tracking[i]
        if not t then return nil end
        local kind = not state.noType and (t.other and "other" or "spell") or nil
        return { name = t.name, spellID = t.spellID, active = t.active, type = kind, subType = t.other and 2 or 1,
            textureFileID = t.icon }
    end,
    -- one tracking at a time, as in Classic
    SetTracking = function(i, on)
        if state.combat or state.refuse then error("ADDON_ACTION_BLOCKED") end
        state.sets = state.sets + 1
        if state.ignore then -- the game takes the call and casts nothing (state.says: its red message)
            if state.says then fire("UI_ERROR_MESSAGE", 50, state.says) end
            return
        end
        state.sets = state.sets - 1
        for _, t in ipairs(tracking) do if not t.other then t.active = false end end
        tracking[i].active = on
        state.sets = state.sets + 1
        fire("MINIMAP_UPDATE_TRACKING") -- the game says so after a change
    end,
}

-- Time and timers, for the tests that turn them on (useTimers); the others run without them, as a client without
-- C_Timer: everything at once.
local now, timers = 0, {}
local function useTimers()
    now, timers = 100, {}
    GetTime = function() return now end
    C_Timer = {
        After = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn } end,
        NewTicker = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn, every = seconds } end,
    }
end
-- time goes on: the timers due by then run (a ticker once, then again a period later)
local function wait(seconds)
    now = now + seconds
    local due = {}
    for i = #timers, 1, -1 do
        if timers[i].at <= now then table.insert(due, 1, table.remove(timers, i)) end
    end
    for _, t in ipairs(due) do
        if t.every then timers[#timers + 1] = { at = now + t.every, fn = t.fn, every = t.every } end
        t.fn()
    end
end

-- You pick a tracking in the minimap's menu (not the addon: state.sets doesn't count it).
local function pickByHand(name)
    for _, t in ipairs(tracking) do if not t.other then t.active = false end end
    tracking[indexOf(name)].active = true
    fire("MINIMAP_UPDATE_TRACKING")
end

-- The place you are in: GetInstanceInfo's name, type, map ID (8th value) and the Dungeon Finder's ID (10th: lfg, in
-- a group it made). nil: the open world.
local RUINS = { name = "Ruins of Lordaeron", id = 2999 }
local HALL = { name = "Hall of Thanes", id = 2998 }
function GetInstanceInfo()
    local i = state.instance
    if not i then return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0, 0, nil end
    return i.name, i.type or "party", 1, "Normal", 5, 0, false, i.id, 5, i.lfg
end

-- a loading screen into a place (nil: out of it); reload: after a /reload
local function enter(place, reload)
    state.instance = place
    fire("PLAYER_ENTERING_WORLD", false, reload == true)
end

-- Your position outside (state.pos: { c, x, y }, yards), as UnitPosition gives it: y, x, z, continent.
function UnitPosition()
    local p = not state.instance and state.pos
    if p then return p.y, p.x, 0, p.c end
end
-- going into a place by a door: you stand at pos outside as the loading screen begins
local function enterBy(place, pos)
    state.pos = pos
    fire("PLAYER_LEAVING_WORLD")
    state.pos = nil
    enter(place)
end

-- The talent tree: one tree, two nodes. Node 100: Humanoid Slaying (another talent), node 101: Improved Tracking.
-- An entry's definition has the entry's ID.
-- state.dupRank: a second Improved Tracking node (102) after the first, as some builds of the client have.
local TALENT_SPELLS = { [1000] = 19151, [1001] = 24293, [1002] = 24293 }
local realTraits = {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetTreeNodes = function() return state.dupRank and { 100, 101, 102 } or { 100, 101 } end,
    GetNodeInfo = function(_, nodeID)
        if nodeID == 100 then return { entryIDs = { 1000 }, ranksPurchased = 1, maxRanks = 1 } end
        if nodeID == 102 then
            return { entryIDs = { 1002 }, ranksPurchased = state.dupRank, maxRanks = 5, isVisible = true }
        end
        if state.talentRank == nil then return { entryIDs = {} } end
        return { entryIDs = { 1001 }, ranksPurchased = state.talentRank, maxRanks = 5 }
    end,
    GetEntryInfo = function(_, entryID) return { definitionID = entryID } end,
    GetDefinitionInfo = function(defID) return { spellID = TALENT_SPELLS[defID] } end,
}
C_Traits = realTraits
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
function UnitClass() return "Hunter", state.class end
-- who you play (state.name: another character of the account)
function UnitName(u) if u == "player" then return state.name or "Tester" end end
function GetRealmName() return "Forever" end

-- The other addons loaded (state.addons: name = true), their saved settings in their own globals.
C_AddOns = { IsAddOnLoaded = function(name) return state.addons ~= nil and state.addons[name] == true, true end }

-- the talents changed: the addon reads them again
local function talentsChanged() fire("TRAIT_CONFIG_UPDATED") end

function InCombatLockdown() return state.combat end
function IsShiftKeyDown() return state.shift == true end
-- The fake world has a single unit besides the player: "target".
local function unitData(u)
    if u == "target" then return state.target end
end
function UnitExists(u) return unitData(u) ~= nil end
function UnitIsDead(u)
    local t = unitData(u)
    return t ~= nil and t.dead == true
end
function UnitCanAttack(_, u)
    local t = unitData(u)
    return t ~= nil and t.hostile == true
end
function UnitIsDeadOrGhost(u) return u == "player" and state.playerDead end
function UnitIsFeignDeath(u) return u == "player" and state.feign == true end
-- Feign Death ends: you stand up, the aura goes
local function standUp()
    state.feign = false
    fire("UNIT_AURA", "player")
end
local TYPE_IDS = { Beast = 1, Humanoid = 7, Undead = 6, Critter = 8, Mechanical = 9 }
function UnitCreatureType(u)
    local t = unitData(u)
    if not t then return nil end
    local name = t.type
    if state.withTypeID then return name, TYPE_IDS[name] end
    return name
end

local function target(t)
    state.target = t
    fire("PLAYER_TARGET_CHANGED")
end

-- a fight with the target: it dies, the fight ends
local function killTarget()
    state.combat = true
    state.target.dead = true
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
end

------------------------------------------------------------------------------------------------ loading
local function tocFiles()
    local f = assert(openFile(addonDir .. "/TrackByTarget.toc", "r"))
    local out = {}
    for line in f:lines() do
        line = line:gsub("%s+$", "")
        if line:match("%.lua$") and not line:match("^#") then out[#out + 1] = line end
    end
    f:close()
    return out
end
local FILES = tocFiles()

-- The built-in places and bosses: Data.lua's (realBuiltIn, for its own test), or what the test gives (useBuiltIn); none
-- unless it does, so the other tests see only what they remember.
local realBuiltIn, testBuiltIn, addonNS

local function load(savedDB)
    frames, objects = {}, {}
    TrackByTargetDB = savedDB
    UIParent, Minimap, GameTooltip, ChatFontNormal = newObj(), newObj(), newObj(), newObj()
    Minimap.w, Minimap.h = 140, 140
    UISpecialFrames = {}
    -- each load must define them again
    for _, g in ipairs({ "TrackByTarget_Now", "TrackByTarget_OnCompartmentClick", "TrackByTargetFrame",
        "TrackByTargetMinimapButton", "TrackByTargetWelcome", "TrackByTargetReminder", "TrackByTargetFloat",
        "TrackByTargetBosses" }) do
        rawset(_G, g, nil)
    end
    local ns = {}
    for _, file in ipairs(FILES) do assert(loadfile(addonDir .. "/" .. file))("TrackByTarget", ns) end
    realBuiltIn, ns.BUILT_IN, addonNS = ns.BUILT_IN, testBuiltIn, ns
    fire("ADDON_LOADED", "SomeOtherAddon")
    fire("ADDON_LOADED", "TrackByTarget")
    fire("PLAYER_LOGIN")
end

-- the window and the minimap button: named when they are made
local function win() return rawget(_G, "TrackByTargetFrame") end
local function mmButton() return rawget(_G, "TrackByTargetMinimapButton") end

local passed, failed = 0, 0
local function test(name, fn)
    resetTracking(); resetLog(); resetState()
    rawset(_G, "GetTime", nil); rawset(_G, "C_Timer", nil) -- no timers unless the test asks (useTimers)
    -- DungeonNav not loaded unless the test asks (navLoaded, overlayLoaded)
    for _, g in ipairs({ "DungeonNavLocator", "DungeonNavDB", "DungeonNavData", "DungeonNav_Overlay" }) do
        rawset(_G, g, nil)
    end
    testBuiltIn = nil
    load(nil)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("PASS  " .. name)
    else failed = failed + 1; realPrint("FAIL  " .. name .. "\n      " .. tostring(err)) end
end

------------------------------------------------------------------------------------------------ switching
test("hostile Beast turns on Track Beasts and says so", function()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    assert(logHas("Track Beasts (Beast)."), table.concat(printed, " | "))
end)

test("friendly Humanoid (quest giver) changes nothing", function()
    target({ type = "Humanoid", hostile = false })
    assert(active() == "Find Herbs", active())
    assert(state.sets == 0)
end)

test("dead target changes nothing automatically", function()
    target({ type = "Undead", hostile = true, dead = true })
    assert(active() == "Find Herbs", active())
end)

test("no target does nothing", function()
    target(nil)
    assert(state.sets == 0 and #printed == 0)
end)

test("in combat it waits, after combat it tracks a living target", function()
    tracking[indexOf("Find Herbs")].active = false
    state.combat = true
    target({ type = "Humanoid", hostile = true })
    assert(active() == nil, "changed tracking in combat")
    assert(#printed == 0, "chat message in combat")
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Track Humanoids", active())
end)

test("after combat with a dead target nothing happens", function()
    state.combat = true
    target({ type = "Beast", hostile = true })
    state.target.dead = true
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Find Herbs", active())
    assert(state.sets == 0)
end)

test("PLAYER_REGEN_ENABLED without a pending change does nothing", function()
    state.target = { type = "Beast", hostile = true } -- targeted without the event
    fire("PLAYER_REGEN_ENABLED")
    assert(state.sets == 0)
end)

test("active tracking is not turned on again", function()
    target({ type = "Beast", hostile = true })
    target({ type = "Beast", hostile = true })
    assert(state.sets == 1, state.sets)
end)

test("Critter: no tracking, automatic mode stays quiet", function()
    target({ type = "Critter", hostile = true })
    assert(state.sets == 0 and #printed == 0)
end)

test("manual: dead Undead works", function()
    state.target = { type = "Undead", hostile = true, dead = true }
    TrackByTarget_Now()
    assert(active() == "Track Undead", active())
end)

test("manual: friendly Humanoid works", function()
    state.target = { type = "Humanoid", hostile = false }
    SlashCmdList.TRACKBYTARGET("now")
    assert(active() == "Track Humanoids", active())
end)

test("manual: Critter says there is no tracking", function()
    state.target = { type = "Critter", hostile = true }
    TrackByTarget_Now()
    assert(logHas("No tracking for creature type: Critter."), table.concat(printed, " | "))
end)

test("manual: no target asks to target something", function()
    TrackByTarget_Now()
    assert(logHas("Target something first."))
end)

test("manual: already active says so", function()
    target({ type = "Beast", hostile = true })
    resetLog()
    TrackByTarget_Now()
    assert(logHas("Track Beasts is already active."), table.concat(printed, " | "))
end)

test("manual in combat: message, no SetTracking call", function()
    state.combat = true
    state.target = { type = "Beast", hostile = true }
    TrackByTarget_Now()
    assert(logHas("Tracking can't be changed in combat."))
    assert(state.sets == 0)
end)

test("client without a type ID: works from the English name", function()
    state.withTypeID = false
    target({ type = "Undead", hostile = true })
    assert(active() == "Track Undead", active())
end)

test("unknown spell ID: works by name (Track Mechanicals)", function()
    target({ type = "Mechanical", hostile = true })
    assert(active() == "Track Mechanicals", active())
end)

test("secret value from UnitCreatureType: no error, no change", function()
    state.secret = "Beast"
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
end)

test("the game hides a living enemy's type: no switch, one chat message a session, why", function()
    state.secret = "Beast"
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
    assert(logHas("No switch: here the game hides the target's creature type from addons"),
        table.concat(printed, " | "))
    resetLog()
    target({ type = "Beast", hostile = true })
    assert(#printed == 0, "said it twice: " .. table.concat(printed, " | "))
    SlashCmdList.TRACKBYTARGET("")
    local t = shownText("Target:")
    assert(t:find("type hidden by the game|r, enemy", 1, true), t)
    SlashCmdList.TRACKBYTARGET("now")
    assert(logHas("The game hides the target's creature type here."), table.concat(printed, " | "))
end)

test("the hidden-type message: not on a friendly target, not with chat messages off", function()
    state.secret = "Humanoid"
    target({ type = "Humanoid", hostile = false })
    assert(#printed == 0, table.concat(printed, " | "))
    TrackByTargetDB.announce = false
    target({ type = "Humanoid", hostile = true })
    assert(#printed == 0, table.concat(printed, " | "))
end)

------------------------------------------------------------------------------------------------ dungeons
local function said() return table.concat(printed, " | ") end
local UNDEAD = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }

test("dungeon: the creature tracking you turn on there is remembered and goes on next time", function()
    enter(RUINS)
    assert(state.sets == 0 and active() == "Find Herbs", active())
    pickByHand("Track Undead")
    assert(logHas("Ruins of Lordaeron: Track Undead remembered."), said())
    assert(TrackByTargetDB.dungeons[2999].spellID == 19884)
    enter(nil)
    assert(active() == "Find Herbs", active()) -- the gathering on as you came in
    assert(logHas("Back to Find Herbs."), said())
    resetLog()
    enter(RUINS)
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead, as last time here."), said())
end)

test("dungeon: came in with no gathering on: leaving goes back to the last one this character used", function()
    pickByHand("Find Minerals")
    pickByHand("Track Humanoids") -- still on from somewhere else as you go in
    enter(RUINS)
    pickByHand("Track Undead")
    enter(nil)
    assert(active() == "Find Minerals", active())
    assert(logHas("Back to Find Minerals."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("left Ruins of Lordaeron: Find Minerals on (none was on as you came in: the last one you used)"),
        said())
end)

test("dungeon: switching by hand again updates it without a message (a mixed dungeon)", function()
    enter(RUINS)
    pickByHand("Track Undead")
    resetLog()
    pickByHand("Track Humanoids")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Humanoids")
    assert(#printed == 0, said())
end)

-- Dire Maul: one map ID, a door for each wing
local DM = { name = "Dire Maul", id = 429 }
local EAST, NORTH = { c = 1, x = -3800, y = 1250 }, { c = 1, x = -3520, y = 1100 }

test("wings: each entrance keeps its own tracking", function()
    enterBy(DM, EAST)
    pickByHand("Track Beasts")
    assert(logHas("Dire Maul: Track Beasts remembered."), said())
    enter(nil)
    enterBy(DM, NORTH)
    assert(active() == "Track Beasts", active()) -- a new entrance: the place's last tracking
    pickByHand("Track Humanoids")
    assert(logHas("Dire Maul, this entrance: Track Humanoids remembered. Each entrance (wing) keeps its own."),
        said())
    enter(nil)
    enterBy(DM, { c = 1, x = -3805, y = 1246 }) -- the east door again, a few yards off
    assert(active() == "Track Beasts", active())
    enter(nil)
    enterBy(DM, NORTH)
    assert(active() == "Track Humanoids", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Dire Maul (map 429, entrance 2 of 2): remembered Track Humanoids"), said())
end)

test("wings: switching again in a wing is quiet and changes only that wing", function()
    enterBy(DM, EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enterBy(DM, NORTH)
    pickByHand("Track Humanoids")
    resetLog()
    pickByHand("Track Undead")
    assert(#printed == 0, said())
    local doors = TrackByTargetDB.dungeons[429].doors
    assert(doors[1].name == "Track Beasts" and doors[2].name == "Track Undead")
end)

test("wings: summoned in, or no position: the place's last tracking", function()
    enterBy(DM, EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enterBy(DM, { c = 0, x = 1500, y = -4400 }) -- a summon from another continent
    assert(active() == "Track Beasts", active())
    enter(nil)
    enter(DM) -- the game gave no position
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Dire Maul (map 429, entrance unknown)"), said())
end)

test("wings: after a /reload inside, the entrance is still known", function()
    enterBy(DM, EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enterBy(DM, NORTH)
    pickByHand("Track Humanoids")
    load(TrackByTargetDB) -- the /reload
    fire("PLAYER_LEAVING_WORLD") -- the reload's own loading screen: inside, no position
    enter(DM, true)
    assert(active() == "Track Humanoids" and state.sets == 2, active()) -- 2: the way back and the new door's start
    pickByHand("Track Undead")
    local doors = TrackByTargetDB.dungeons[429].doors
    assert(doors[1].name == "Track Beasts" and doors[2].name == "Track Undead")
end)

test("wings: no position as the loading screen begins: the one from a moment before is the door", function()
    useTimers()
    load(nil) -- the position is read each second from the login
    state.pos = EAST
    wait(1)
    state.pos = nil -- the game gives none at the loading screen
    fire("PLAYER_LEAVING_WORLD")
    enter(DM)
    pickByHand("Track Beasts")
    local doors = TrackByTargetDB.dungeons[429].doors
    assert(doors and doors[1] and doors[1].x == EAST.x, "no door")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Dire Maul (map 429, entrance 1 of 1)"), said())
    local wayIn = "last loading screen from outside: position 1, -3800, 1250, from 0 s before (at the loading "
        .. "screen: not given)"
    assert(logHas(wayIn), said())
    -- out again: that loading screen has no position, and the line still says how you came in
    fire("PLAYER_LEAVING_WORLD")
    enter(nil)
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas(wayIn), said())
end)

test("wings: a position older than 5 seconds is no door", function()
    useTimers()
    load(nil)
    state.pos = EAST
    wait(1)
    state.pos = nil
    wait(6)
    fire("PLAYER_LEAVING_WORLD")
    enter(DM)
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("entrance unknown") and logHas("last loading screen from outside: no position: not given"), said())
end)

test("wings: the game says where you are only after PLAYER_ENTERING_WORLD: the door is still known", function()
    state.pos = EAST
    fire("PLAYER_LEAVING_WORLD")
    state.pos = nil
    fire("PLAYER_ENTERING_WORLD", false, false) -- no instance yet, as far as the game says
    state.instance = DM
    fire("ZONE_CHANGED_NEW_AREA")
    pickByHand("Track Beasts")
    local doors = TrackByTargetDB.dungeons[429].doors
    assert(doors and doors[1] and doors[1].x == EAST.x, "no door")
end)

test("wings: no more than 8 entrances are kept, the oldest goes", function()
    for i = 1, 9 do
        enterBy(DM, { c = 1, x = i * 500, y = 0 })
        pickByHand(i % 2 == 0 and "Track Beasts" or "Track Humanoids")
        enter(nil)
    end
    local doors = TrackByTargetDB.dungeons[429].doors
    assert(#doors == 8 and doors[1].x == 1000, #doors)
end)

-- Dire Maul in a group of the Dungeon Finder: it teleports you in (no door), and its ID says the wing
local DM_EAST = { name = "Dire Maul", id = 429, lfg = 33 }
local DM_NORTH = { name = "Dire Maul", id = 429, lfg = 37 }

test("wings by the Dungeon Finder: teleported in, each wing keeps its own tracking", function()
    enter(DM_EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enter(DM_NORTH)
    assert(active() == "Track Beasts", active()) -- a wing with nothing remembered: the place's last tracking
    pickByHand("Track Humanoids")
    enter(nil)
    enter(DM_EAST)
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Dire Maul (map 429, entrance unknown, Dungeon Finder wing 33): remembered Track Beasts"),
        said())
    enter(nil)
    enter(DM_NORTH)
    assert(active() == "Track Humanoids", active())
    local wings = TrackByTargetDB.dungeons[429].wings
    assert(wings[33].name == "Track Beasts" and wings[37].name == "Track Humanoids", "wings not kept")
end)

test("wings by the Dungeon Finder: an entrance you know comes first; a new one, the Dungeon Finder's wing", function()
    enterBy(DM_EAST, EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enter(DM_NORTH)
    pickByHand("Track Humanoids") -- the place's last one now
    enter(nil)
    enterBy(DM_EAST, { c = 1, x = -4028, y = 124 }) -- East's other portal, far from the first
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("(map 429, a new entrance, Dungeon Finder wing 33)"), said())
    enter(nil)
    local door = TrackByTargetDB.dungeons[429].doors[1]
    door.spellID, door.name = 19884, "Track Undead" -- the door's own, not the wing's
    enterBy(DM_EAST, EAST)
    assert(active() == "Track Undead", active())
end)

test("wings by the Dungeon Finder: its ID shown only after the loading screen is used too", function()
    enter(DM_EAST)
    pickByHand("Track Beasts")
    enter(nil)
    enter(DM_NORTH)
    pickByHand("Track Humanoids")
    enter(nil)
    state.instance = { name = "Dire Maul", id = 429 } -- no ID yet
    fire("PLAYER_ENTERING_WORLD", false, false)
    state.instance = DM_EAST
    fire("ZONE_CHANGED_NEW_AREA")
    fire("MINIMAP_UPDATE_TRACKING")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Dungeon Finder wing 33"), said())
end)

test("wings by the Dungeon Finder: a battleground's ID is no wing", function()
    enter({ name = "Warsong Gulch", id = 489, type = "pvp", lfg = 999 })
    pickByHand("Track Beasts")
    assert(TrackByTargetDB.dungeons[489].wings == nil, "a battleground wing")
end)

test("dungeon: its tracking goes on 2 seconds after the loading screen, said once it is on", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    enter(RUINS)
    fire("MINIMAP_UPDATE_TRACKING") -- the menu right after the loading screen: still too early
    assert(active() == "Find Herbs" and state.sets == 0, active())
    wait(1)
    assert(active() == "Find Herbs", active())
    wait(1.2)
    assert(active() == "Track Undead", active())
    assert(not logHas("as last time here"), said()) -- said once the game has switched
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Undead, as last time here."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Undead on"), said())
end)

test("dungeon: the game takes the switch and does nothing: tried 3 times, then the addon says so", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    state.ignore = true
    state.says = "Spell is not ready yet."
    enter(RUINS)
    wait(2.2)
    wait(1.5)
    assert(state.sets == 1 and not logHas("didn't turn on"), said()) -- nothing said yet: it tries again
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Undead not on after try 1 of 3; the game said: Spell is not ready "
        .. "yet.: trying again"), said())
    wait(3.1)
    assert(state.sets == 2, state.sets)
    wait(1.5)
    wait(3.1)
    assert(state.sets == 3, state.sets)
    wait(1.5)
    assert(active() == "Find Herbs", active())
    assert(logHas("Ruins of Lordaeron: the game didn't turn on Track Undead."), said())
    assert(not logHas("as last time here"), said())
    wait(10)
    assert(state.sets == 3, "a 4th try")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Undead not turned on by the game (3 tries; the game said: Spell is "
        .. "not ready yet.)"), said())
    assert(logHas("Track Undead (came into Ruins of Lordaeron, try 3)"), said())
end)

test("dungeon: the game does nothing the first time: the second try turns it on", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    state.ignore = true
    enter(RUINS)
    wait(2.2)
    state.ignore = false
    wait(1.5)
    assert(active() == "Find Herbs", active())
    wait(3.1)
    assert(active() == "Track Undead", active())
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Undead, as last time here."), said())
    assert(not logHas("didn't turn on"), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Undead on, at try 2"), said())
end)

test("dungeon: a tracking you pick by hand before the next try stays, and is remembered", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }
    state.ignore = true
    enter(RUINS)
    fire("MINIMAP_UPDATE_TRACKING") -- the first look
    wait(2.2)
    wait(1.5)
    state.ignore = false
    pickByHand("Track Beasts")
    wait(10)
    assert(active() == "Track Beasts" and state.sets == 1, active())
    assert(TrackByTargetDB.dungeons[2999].name == "Track Beasts", TrackByTargetDB.dungeons[2999].name)
    assert(not logHas("didn't turn on"), said())
end)

test("dungeon: each place keeps its own tracking", function()
    enter(RUINS)
    pickByHand("Track Undead")
    enter(HALL)
    pickByHand("Track Humanoids")
    enter(RUINS)
    assert(active() == "Track Undead", active())
    enter(HALL)
    assert(active() == "Track Humanoids", active())
end)

test("dungeon: a gathering you pick there stays when you leave, and isn't remembered", function()
    enter(RUINS)
    pickByHand("Track Undead")
    pickByHand("Find Minerals")
    state.sets = 0
    enter(nil)
    assert(active() == "Find Minerals" and state.sets == 0, active())
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead")
end)

test("dungeon: coming in fighting, its tracking goes on after the fight", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    state.combat = true
    enter(RUINS)
    assert(active() == "Find Herbs", active())
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Track Undead", active())
end)

test("dungeon: the tracking menu not there yet after the loading screen: it goes on when the menu is", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    local menu = tracking
    tracking = {}
    enter(RUINS)
    tracking = menu
    fire("MINIMAP_UPDATE_TRACKING")
    assert(active() == "Track Undead", active())
end)

test("dungeon: after a /reload inside, leaving still goes back to the gathering from before", function()
    enter(RUINS)
    pickByHand("Track Undead")
    load(TrackByTargetDB) -- the /reload: the addon starts again with its saved settings
    enter(RUINS, true)
    assert(active() == "Track Undead" and state.sets == 0, active())
    enter(nil)
    assert(active() == "Find Herbs", active())
end)

test("dungeon: leaving, the game shows no tracking on right after the loading screen: back once it does", function()
    useTimers()
    enter(RUINS)
    pickByHand("Track Undead")
    -- out: for a moment the game's menu shows nothing on
    local on = {}
    for i, t in ipairs(tracking) do on[i], t.active = t.active, false end
    enter(nil)
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on leaving: left Ruins of Lordaeron, the way back waits"), said())
    wait(2.2)
    assert(state.sets == 0, "switched with nothing shown")
    for i, t in ipairs(tracking) do t.active = on[i] end
    fire("MINIMAP_UPDATE_TRACKING") -- the game shows it now
    assert(active() == "Find Herbs", active())
    wait(1.5)
    assert(logHas("Back to Find Herbs."), said())
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on leaving: left Ruins of Lordaeron: Find Herbs on"), said())
end)

test("dungeon: coming in, the game shows no gathering on after the loading screen: the way back is from before it",
    function()
        fire("PLAYER_LEAVING_WORLD") -- going in, Find Herbs on
        local on = {}
        for i, t in ipairs(tracking) do on[i], t.active = t.active, false end
        enter(RUINS) -- after the loading screen: nothing shown on
        for i, t in ipairs(tracking) do t.active = on[i] end
        pickByHand("Track Undead")
        enter(nil)
        assert(active() == "Find Herbs", active())
    end)

test("dungeon: the game shows nothing on from the loading screen on: the way back is the gathering seen outside",
    function()
        useTimers()
        load(nil) -- the menu is read each second from the login
        pickByHand("Find Minerals")
        wait(1)
        -- from the loading screen's start the game shows nothing on
        local on = {}
        for i, t in ipairs(tracking) do on[i], t.active = t.active, false end
        fire("PLAYER_LEAVING_WORLD")
        enter(RUINS)
        for i, t in ipairs(tracking) do t.active = on[i] end
        wait(2.2)
        pickByHand("Track Undead")
        enter(nil)
        wait(2.2)
        assert(active() == "Find Minerals", active())
    end)

test("dungeon: a fight's creature tracking on as you go in: the way back is the gathering before the fight", function()
    target({ type = "Beast", hostile = true }) -- Track Beasts on, Find Herbs before it
    fire("PLAYER_LEAVING_WORLD")
    enter(RUINS)
    pickByHand("Track Undead")
    enter(nil)
    assert(active() == "Find Herbs", active())
end)

test("/autotrack info: after the login, a tracking picked by hand is listed as a change", function()
    useTimers()
    load(nil)
    wait(1) -- the first look: Find Herbs on
    pickByHand("Find Minerals")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("last tracking changes: Find Minerals (not this addon"), said())
end)

test("dungeon: leaving, the tracking menu not there yet: back when it is", function()
    useTimers()
    enter(RUINS)
    pickByHand("Track Undead")
    local menu = tracking
    tracking = {}
    enter(nil)
    wait(2.2)
    tracking = menu
    fire("MINIMAP_UPDATE_TRACKING")
    assert(active() == "Find Herbs", active())
end)

test("dungeon: leaving in a fight: back to gathering after it", function()
    enter(RUINS)
    pickByHand("Track Undead")
    state.combat = true
    enter(nil)
    assert(active() == "Track Undead", active())
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Find Herbs", active())
end)

test("dungeon: leaving, the game takes the switch and does nothing: the addon says so", function()
    enter(RUINS)
    pickByHand("Track Undead")
    state.ignore = true
    enter(nil)
    assert(logHas("Left Ruins of Lordaeron: the game didn't turn on Find Herbs."), said())
    assert(not logHas("Back to Find Herbs."), said())
end)

test("/autotrack info: why leaving changed nothing", function()
    enter(RUINS)
    pickByHand("Track Undead")
    pickByHand("Find Minerals")
    enter(nil)
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on leaving: left Ruins of Lordaeron: nothing to change back (Track Undead isn't on now)"),
        said())
end)

test("dungeon: with the setting off nothing is remembered, turned on or changed back", function()
    TrackByTargetDB.perDungeon = false
    enter(RUINS)
    pickByHand("Track Undead")
    assert(next(TrackByTargetDB.dungeons) == nil)
    TrackByTargetDB.dungeons[2999] = UNDEAD
    enter(nil)
    assert(active() == "Track Undead", active())
    pickByHand("Find Herbs")
    enter(RUINS)
    assert(active() == "Find Herbs", active())
end)

test("dungeon: automatic off, or Improved Tracking not taken: its tracking doesn't go on", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    TrackByTargetDB.auto = false
    enter(RUINS)
    assert(active() == "Find Herbs", active())
    enter(nil)
    TrackByTargetDB.auto = true
    state.talentRank = 0
    talentsChanged()
    enter(RUINS)
    assert(active() == "Find Herbs", active())
end)

-- came in with a spec without Improved Tracking (the place's tracking doesn't go on), then the game says the talents
-- changed: a spec with it (rank: 5) or without (0)
local function specChanged(rank)
    state.talentRank = rank
    talentsChanged()
end
-- the place's tracking, a new table each time: a pick there changes the saved one in place
local function undeadSaved() return { spellID = UNDEAD.spellID, name = UNDEAD.name, zone = UNDEAD.zone } end

test("dungeon: came in without Improved Tracking, then a spec with it: the place's tracking goes on then", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    specChanged(0)
    enter(RUINS)
    assert(active() == "Find Herbs", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: nothing yet: Improved Tracking not taken (a spec with it turns"), said())
    specChanged(5)
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead, as last time here."), said())
    enter(nil) -- and leaving goes back to the gathering from before
    assert(active() == "Find Herbs", active())
end)

test("dungeon: without Improved Tracking, the creature tracking still on from outside isn't the place's", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    pickByHand("Track Beasts")
    specChanged(0)
    enter(RUINS)
    fire("MINIMAP_UPDATE_TRACKING") -- the game shows the menu again after the loading screen
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", TrackByTargetDB.dungeons[2999].name)
    specChanged(5)
    assert(active() == "Track Undead", active())
end)

test("dungeon: without Improved Tracking, one you pick there is remembered and stays with a spec with it", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    specChanged(0)
    enter(RUINS)
    fire("MINIMAP_UPDATE_TRACKING") -- the game shows the menu again after the loading screen
    pickByHand("Track Humanoids")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Humanoids", TrackByTargetDB.dungeons[2999].name)
    specChanged(5)
    assert(active() == "Track Humanoids", active())
end)

test("dungeon: came in without Improved Tracking, a spec with it in a fight: the place's tracking after it", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    specChanged(0)
    enter(RUINS)
    state.combat = true
    specChanged(5)
    assert(active() == "Find Herbs", active())
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Track Undead", active())
end)

test("dungeon: came in with automatic switching off, turned on there: the place's tracking goes on", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    TrackByTargetDB.auto = false
    enter(RUINS)
    assert(active() == "Find Herbs", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: nothing yet: automatic switching is off"), said())
    SlashCmdList.TRACKBYTARGET("auto")
    assert(active() == "Track Undead", active())
end)

test("dungeon: a spec without Improved Tracking in the place changes nothing back", function()
    TrackByTargetDB.dungeons[2999] = undeadSaved()
    enter(RUINS)
    assert(active() == "Track Undead", active())
    specChanged(0)
    specChanged(5)
    pickByHand("Track Beasts") -- your pick, after the place's tracking went on: remembered, not undone
    specChanged(0)
    specChanged(5)
    assert(active() == "Track Beasts", active())
end)

------------------------------------------------------------------------------------------------ battlegrounds
local GULCH = { name = "Warsong Gulch", id = 489, type = "pvp" }
-- the dungeon reminder panel at the top of the screen is shown
local function reminderShown()
    local r = rawget(_G, "TrackByTargetReminder")
    return r ~= nil and r:IsShown()
end
-- you die: the game says so, and (as it may) takes the tracking off
local function die(keepTracking)
    state.playerDead = true
    fire("PLAYER_DEAD")
    if not keepTracking then
        for _, t in ipairs(tracking) do if not t.other then t.active = false end end
    end
end

test("battleground: Track Humanoids goes on as you come in, and back to gathering as you leave", function()
    enter(GULCH)
    assert(active() == "Track Humanoids", active())
    assert(logHas("Warsong Gulch: Track Humanoids, for the players you fight here."), said())
    assert(not reminderShown(), "a reminder in a battleground")
    assert(next(TrackByTargetDB.dungeons) == nil, "the default was saved")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Warsong Gulch (map 489, a battleground): Track Humanoids, as in each battleground"),
        said())
    enter(nil)
    assert(active() == "Find Herbs", active())
end)

test("arena: Track Humanoids too", function()
    enter({ name = "Nagrand Arena", id = 559, type = "arena" })
    assert(active() == "Track Humanoids", active())
end)

test("battleground without Improved Tracking: Track Humanoids too, back to gathering as you leave; no talent message",
    function()
        state.talentRank = 0
        talentsChanged()
        enter(GULCH)
        assert(active() == "Track Humanoids", active())
        target({ type = "Beast", hostile = true })
        assert(active() == "Track Humanoids", active())
        assert(not logHas("No switch: Improved Tracking isn't taken"), said())
        target(nil)
        enter(nil)
        assert(active() == "Find Herbs", active())
        -- a dungeon still waits for the talent
        TrackByTargetDB.dungeons[2999] = undeadSaved()
        enter(RUINS)
        assert(active() == "Find Herbs", active())
    end)

test("battleground without Improved Tracking, the window's box unticked: nothing; ticked there, it goes on", function()
    state.talentRank = 0
    talentsChanged()
    SlashCmdList.TRACKBYTARGET("")
    local box = check("Battlegrounds: Track Humanoids even without it")
    assert(box.checked, "not on by default")
    click(box)
    assert(TrackByTargetDB.bgNoTalent == false, "not saved")
    enter(GULCH)
    assert(active() == "Find Herbs", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("nothing yet: Improved Tracking not taken (a spec with it, or the window's box for battlegrounds"),
        said())
    click(box)
    assert(active() == "Track Humanoids", active())
    -- automatic off: nothing there either
    enter(nil)
    TrackByTargetDB.auto = false
    enter(GULCH)
    assert(active() == "Find Herbs", active())
end)

test("battleground: no switch by target there, and the tracking stays after the fight", function()
    enter(GULCH)
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Humanoids", active())
    killTarget()
    target(nil)
    assert(active() == "Track Humanoids", active())
end)

test("battleground: another tracking picked there is remembered for it, with no entrance", function()
    enterBy(GULCH, { c = 0, x = 100, y = 100 })
    pickByHand("Track Beasts")
    local saved = TrackByTargetDB.dungeons[489]
    assert(saved and saved.name == "Track Beasts", saved and saved.name)
    assert(saved.doors == nil, "a door was saved")
    assert(logHas("Warsong Gulch: Track Beasts remembered."), said())
    enter(nil)
    assert(active() == "Find Herbs", active())
    enterBy(GULCH, { c = 1, x = 5000, y = 5000 }) -- sent in from somewhere else
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("forget")
    enter(nil)
    enter(GULCH)
    assert(active() == "Track Humanoids", active())
end)

test("battleground: without Track Humanoids nothing changes there, no reminder, switching by target", function()
    without("Track Humanoids")
    enter(GULCH)
    assert(active() == "Find Herbs", active())
    assert(not reminderShown(), "a reminder in a battleground")
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
end)

test("battleground: the tracking menu not there yet after the loading screen: Track Humanoids once it is", function()
    useTimers()
    local menu = tracking
    tracking = {}
    enter(GULCH)
    wait(3)
    assert(state.sets == 0, "switched with no menu")
    tracking = menu
    fire("MINIMAP_UPDATE_TRACKING")
    assert(active() == "Track Humanoids", active())
end)

test("battleground: with the dungeons' setting off, it is as outside", function()
    TrackByTargetDB.perDungeon = false
    enter(GULCH)
    assert(active() == "Find Herbs", active())
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
end)

test("battleground: died, alive again at the graveyard: Track Humanoids again", function()
    enter(GULCH)
    die()
    fire("PLAYER_ALIVE") -- the release: still a ghost
    assert(active() == nil, active())
    state.playerDead = false
    fire("PLAYER_UNGHOST") -- the spirit healer
    assert(active() == "Track Humanoids", active())
    assert(logHas("Warsong Gulch: Track Humanoids again, after dying."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Humanoids on again, after dying"), said())
end)

test("battleground: alive again, a moment later, as after a loading screen", function()
    useTimers()
    load(nil)
    enter(GULCH)
    wait(2.2)
    assert(active() == "Track Humanoids", active())
    die()
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == nil, "switched at once")
    wait(2.2)
    assert(active() == "Track Humanoids", active())
end)

test("battleground: alive again, the game does nothing the first time: Track Humanoids at the next try", function()
    useTimers()
    enter(GULCH)
    wait(2.2)
    wait(1.5)
    die()
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    state.ignore = true -- as in Alterac Valley once
    wait(2.2)
    assert(active() == nil and state.sets == 2, active())
    state.ignore = false
    wait(1.5)
    assert(not logHas("didn't turn on"), said())
    wait(3.1)
    assert(active() == "Track Humanoids", active())
    wait(1.5)
    assert(logHas("Warsong Gulch: Track Humanoids again, after dying."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Humanoids on again, after dying, at try 2"), said())
    assert(logHas("Track Humanoids (alive again in Warsong Gulch, try 2)"), said())
end)

test("battleground: died right after coming in: the check of the first switch says nothing", function()
    useTimers()
    enter(GULCH)
    wait(2.2)
    die()
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    wait(1.5) -- the first switch's check: Track Humanoids is off, but alive again turns it on anew
    assert(not logHas("didn't turn on"), said())
    wait(1)
    assert(active() == "Track Humanoids", active())
end)

test("battleground: the tracking still on after dying: nothing to do", function()
    enter(GULCH)
    die(true)
    state.sets = 0
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Track Humanoids" and state.sets == 0, active())
end)

test("battleground: a tracking picked there comes back after dying, not Track Humanoids", function()
    enter(GULCH)
    pickByHand("Track Beasts")
    die()
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Track Beasts", active())
end)

test("dungeon: resurrected where you fell: the place's tracking again", function()
    TrackByTargetDB.dungeons[2999] = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }
    enter(RUINS)
    assert(active() == "Track Undead", active())
    die()
    state.playerDead = false
    fire("PLAYER_ALIVE") -- a resurrection taken before the release
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead again, after dying."), said())
end)

test("died outside: being alive again in the open world changes nothing", function()
    die()
    state.sets = 0
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(state.sets == 0, "switched")
end)

------------------------------------------------------------------------------------------------ bosses
-- A boss fight in the place you are in: the game says it starts (in the fight) and ends (killed, or a wipe).
local GOREFANG = 3001
local function pull(id, name)
    state.combat = true
    fire("ENCOUNTER_START", id, name or "Gorefang", 1, 5)
end
local function bossEnd(killed, id)
    fire("ENCOUNTER_END", id or GOREFANG, "Gorefang", 1, 5, killed and 1 or 0)
end
local function fightOver()
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
end
local function undeadRuins() return { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" } end

test("boss: picked right before the pull, it is the boss's, not the place's; killed, the place's again", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pickByHand("Track Beasts")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Beasts", "not remembered for the place first")
    pull(GOREFANG)
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", TrackByTargetDB.dungeons[2999].name)
    local b = TrackByTargetDB.bosses[GOREFANG]
    assert(b and b.name == "Track Beasts" and b.boss == "Gorefang" and b.place == 2999, b and b.name)
    assert(logHas("Ruins of Lordaeron: Track Beasts remembered for Gorefang, not for the whole place."), said())
    bossEnd(true)
    assert(active() == "Track Beasts", "switched in combat")
    fightOver()
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead again, after Gorefang."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss: last Gorefang (encounter 3001): killed; remembered here: Gorefang - Track Beasts"), said())
    assert(logHas("Track Undead (killed Gorefang)"), said())
end)

test("boss: picked in the boss fight, it is the boss's; the place keeps its own", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    assert(TrackByTargetDB.bosses[GOREFANG].name == "Track Undead", "the one on at the pull isn't the boss's")
    assert(not logHas("remembered for"), said()) -- the place's: nothing to say
    pickByHand("Track Beasts")
    assert(TrackByTargetDB.bosses[GOREFANG].name == "Track Beasts", TrackByTargetDB.bosses[GOREFANG].name)
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", TrackByTargetDB.dungeons[2999].name)
    assert(logHas("Ruins of Lordaeron: Track Beasts remembered for Gorefang."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss: last Gorefang (encounter 3001): fight on"), said())
end)

test("boss: with its own, pulled with the place's on (you forgot to switch): it keeps its own", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    TrackByTargetDB.bosses[3002] = { spellID = 19883, name = "Track Humanoids", boss = "Maleki the Pallid",
        place = 2999, zone = "Ruins of Lordaeron" }
    enter(RUINS)
    pull(3002, "Maleki the Pallid")
    assert(TrackByTargetDB.bosses[3002].name == "Track Humanoids", TrackByTargetDB.bosses[3002].name)
    assert(logHas("Ruins of Lordaeron: Track Humanoids stays remembered for Maleki the Pallid (Track Undead, on now, "
        .. "is the place's)."), said())
    -- picked in the fight: a choice, the place's too
    pickByHand("Track Beasts")
    assert(TrackByTargetDB.bosses[3002].name == "Track Beasts", TrackByTargetDB.bosses[3002].name)
    pickByHand("Track Undead")
    assert(TrackByTargetDB.bosses[3002].name == "Track Undead", TrackByTargetDB.bosses[3002].name)
end)

test("boss: picked for trash and fought with, it stays the place's at the next boss", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pickByHand("Track Beasts")
    state.combat = true
    fightOver() -- a pack of beasts
    pull(GOREFANG)
    assert(TrackByTargetDB.dungeons[2999].name == "Track Beasts", TrackByTargetDB.dungeons[2999].name)
    bossEnd(true)
    fightOver()
    assert(active() == "Track Beasts", active()) -- the place's: nothing to change back
end)

test("boss: a wipe: alive again, the boss's tracking for the next pull; killed then, the place's", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    wait(3.7)
    pickByHand("Track Beasts")
    pull(GOREFANG)
    die()
    bossEnd(false)
    fightOver()
    assert(active() == nil, active())
    state.playerDead = false
    fire("PLAYER_ALIVE") -- resurrected where you fell
    assert(active() == nil, "switched at once")
    wait(2.2)
    assert(active() == "Track Beasts", active())
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Beasts, for the next pull of Gorefang."), said())
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", "the boss's became the place's")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss: last Gorefang (encounter 3001): wipe: Track Beasts for the next pull"), said())
    assert(logHas("dungeon, on coming in: Track Beasts on, for the next pull of Gorefang"), said())
    pull(GOREFANG)
    bossEnd(true)
    fightOver()
    assert(active() == "Track Undead", active())
end)

test("boss: a wipe, released and ran back in as a ghost: the boss's tracking", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Beasts")
    die()
    bossEnd(false)
    fightOver()
    enter(nil) -- released: the graveyard outside
    enter(RUINS) -- back in as a ghost
    assert(active() == nil, active())
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Track Beasts", active())
end)

test("boss: a wipe with the boss's tracking still on, or the same as the place's: nothing changes", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Beasts")
    state.sets = 0
    bossEnd(false) -- you lived (Feign Death)
    fightOver()
    assert(active() == "Track Beasts" and state.sets == 0, active())
    pull(3002, "Tendris")
    pickByHand("Track Undead") -- Tendris's: the place's own
    assert(TrackByTargetDB.bosses[3002].name == "Track Undead", TrackByTargetDB.bosses[3002].name)
    die()
    bossEnd(false, 3002)
    fightOver()
    state.playerDead = false
    fire("PLAYER_ALIVE")
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead again, after dying."), said())
end)

test("boss: killed with a tracking on that isn't a creature type's: it stays", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Hidden")
    bossEnd(true)
    fightOver()
    assert(active() == "Track Hidden", active())
end)

test("boss: leaving with a boss's tracking on: back to gathering, as with the place's", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Beasts")
    bossEnd(false)
    fightOver()
    enter(nil)
    assert(active() == "Find Herbs", active())
end)

test("boss: /autotrack forget forgets the place's bosses too", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    TrackByTargetDB.bosses[9999] = { spellID = 19883, name = "Track Humanoids", boss = "Elsewhere", place = 2998 }
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Beasts")
    bossEnd(true)
    fightOver()
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Ruins of Lordaeron: forgotten, with 1 boss."), said())
    assert(TrackByTargetDB.bosses[GOREFANG] == nil and TrackByTargetDB.bosses[9999] ~= nil, "wrong bosses forgotten")
    assert(TrackByTargetDB.dungeons[2999] == nil, "the place not forgotten")
end)

-- DungeonNav (another addon) loaded: while its map is open it finds where you are in a dungeon (state.nav:
-- { x, y, z, u }, yards, u: how unsure it is, 5 if not given; nil: its map closed), and lends it as
-- DungeonNavLocator.Get does.
local function navLoaded()
    DungeonNavLocator = {
        Get = function()
            local p = state.nav
            if p then return p.x, p.y, p.z, 0, 0, 0, p.u or 5 end
        end,
        IsRunning = function() return state.nav ~= nil end,
    }
end
-- a run with DungeonNav and the ticker: the first fight with Gorefang, by Track Beasts, pulled at 100, 200, 10, and
-- killed
local SPOT = { x = 100, y = 200, z = 10 }
local function bossRun()
    useTimers()
    load(nil)
    navLoaded()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    wait(3.7)
    state.nav = SPOT
    pickByHand("Track Beasts")
    pull(GOREFANG)
    bossEnd(true)
    fightOver()
end

test("boss room (DungeonNav): the spot of the pull is learned; the next run, near it, the boss's tracking", function()
    bossRun()
    local b = TrackByTargetDB.bosses[GOREFANG]
    assert(b.pos and b.pos.x == 100 and b.pos.y == 200 and b.pos.z == 10, "no spot")
    assert(active() == "Track Undead", active())
    wait(1)
    assert(active() == "Track Undead", "switched near a boss killed in this run")
    state.nav = nil
    enter(nil)
    enter(RUINS) -- a new run
    wait(3.7)
    state.nav = { x = 300, y = 200, z = 10 }
    wait(1)
    assert(active() == "Track Undead", active())
    state.nav = { x = 130, y = 210, z = 11 } -- 32 yards from the spot
    wait(1)
    assert(active() == "Track Beasts", active())
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Beasts, near Gorefang."), said())
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", "the boss's became the place's")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss room (needs DungeonNav, its map open): you are at 130, 210, 11, give or take 5 yards; near "
        .. "Gorefang"), said())
    assert(logHas("remembered here: Gorefang - Track Beasts (room known)"), said())
    state.nav = { x = 150, y = 200, z = 10 } -- 50 yards: still near
    wait(1)
    assert(active() == "Track Beasts", active())
    state.nav = { x = 200, y = 200, z = 10 } -- 100 yards: away
    wait(1)
    assert(active() == "Track Beasts", "switched back within 5 seconds")
    wait(2)
    assert(active() == "Track Undead", active())
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Undead again, away from Gorefang."), said())
end)

test("boss room (DungeonNav): the spot on another floor switches nothing", function()
    bossRun()
    enter(nil)
    enter(RUINS)
    wait(3.7)
    state.nav = { x = 100, y = 200, z = 40 }
    wait(1)
    assert(active() == "Track Undead", active())
end)

test("boss room (DungeonNav): back in as a ghost, a boss killed in this run switches nothing", function()
    bossRun()
    die() -- on the trash after it
    enter(nil) -- released
    enter(RUINS) -- back in as a ghost
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    wait(3.7)
    assert(active() == "Track Undead", active())
    state.nav = SPOT
    wait(1)
    assert(active() == "Track Undead", "switched near a boss killed in this run")
end)

test("boss room (DungeonNav): one you pick near it stays when you go away", function()
    bossRun()
    enter(nil)
    enter(RUINS)
    wait(3.7)
    state.nav = SPOT
    wait(1)
    assert(active() == "Track Beasts", active())
    pickByHand("Track Hidden")
    state.nav = { x = 300, y = 200, z = 10 }
    wait(1)
    assert(active() == "Track Hidden", active())
end)

test("boss room (DungeonNav): a nearer boss not killed yet, with the place's tracking, holds back one further on",
    function()
        bossRun()
        -- as Archivist Galford's room in Stratholme, right before Balnazzar's: Track Undead (the place's), 14 yards on
        TrackByTargetDB.bosses[3007] = { spellID = 19884, name = "Track Undead", boss = "Archivist", place = 2999,
            zone = "Ruins of Lordaeron", pos = { x = 114, y = 200, z = 10 } }
        enter(nil)
        enter(RUINS)
        wait(3.7)
        state.nav = { x = 135, y = 200, z = 10 } -- 21 yards from his room, 35 from Gorefang's
        wait(1)
        assert(active() == "Track Undead", "switched for the boss further on")
        SlashCmdList.TRACKBYTARGET("info")
        assert(logHas("nearest boss not killed: Archivist, 21 yards (the place's tracking: it holds back the bosses "
            .. "further on)"), said())
        pull(3007, "Archivist")
        bossEnd(true, 3007)
        fightOver()
        wait(1)
        assert(active() == "Track Beasts", active())
        SlashCmdList.TRACKBYTARGET("info")
        assert(logHas("give or take 5 yards; near Gorefang"), said())
    end)

test("boss room (DungeonNav): not by a position it is unsure of, nor back and forth within 5 seconds", function()
    bossRun()
    enter(nil)
    enter(RUINS)
    wait(3.7)
    state.nav = SPOT
    wait(1)
    assert(active() == "Track Beasts", active())
    -- after a fight, feared or running: DungeonNav puts you far off, 40 yards unsure of it
    state.nav = { x = 300, y = 200, z = 10, u = 40 }
    wait(6)
    assert(active() == "Track Beasts", "switched by an unsure position")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("you are at 300, 200, 10, give or take 40 yards (too unsure to switch: over 15); near Gorefang"),
        said())
    state.nav = { x = 300, y = 200, z = 10 }
    wait(1)
    assert(active() == "Track Undead", active())
    -- a jump back into the room and out (Stratholme, at Malor the Zealous: a switch each 2 seconds)
    state.nav = SPOT
    wait(2)
    assert(active() == "Track Undead", "switched back within 5 seconds")
    state.nav = { x = 300, y = 200, z = 10 }
    wait(2)
    state.nav = SPOT
    wait(2)
    assert(active() == "Track Beasts", active())
end)

test("boss room (DungeonNav): no room learned at a pull where it is unsure of the position", function()
    useTimers()
    load(nil)
    navLoaded()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    wait(3.7)
    state.nav = { x = 100, y = 200, z = 10, u = 30 }
    pickByHand("Track Beasts")
    pull(GOREFANG)
    bossEnd(true)
    fightOver()
    local b = TrackByTargetDB.bosses[GOREFANG]
    assert(b and b.name == "Track Beasts" and b.pos == nil, "a room learned by an unsure position")
    state.nav = { x = 100, y = 200, z = 10 }
    pull(GOREFANG) -- a later pull, sure of it: the room
    bossEnd(false)
    assert(TrackByTargetDB.bosses[GOREFANG].pos, "no room")
    assert(TrackByTargetDB.bosses[GOREFANG].pos.u == nil, "the unsureness saved")
end)

test("boss room: without DungeonNav, or with its map closed, info says why there is no position", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss room (needs DungeonNav, its map open): no position - DungeonNav isn't loaded"), said())
    navLoaded()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("no position - DungeonNav's map isn't open (its window, or its overlay map: Shift+M; it finds "
        .. "you only then)"), said())
    -- changed in an update of DungeonNav: no position, nothing breaks
    DungeonNavLocator = { Get = function() error("changed") end, IsRunning = function() return true end }
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("no position - DungeonNav hasn't found you yet"), said())
end)

-- DungeonNav's overlay map: its saved setting (DungeonNavDB.overlay.on), its maps (DungeonNavData, by map ID: the
-- Ruins only) and its key's toggle, as DungeonNav has them.
local function overlayLoaded()
    DungeonNavDB = { overlay = { on = false } }
    DungeonNavData = { [2999] = {} }
    DungeonNav_Overlay = function() DungeonNavDB.overlay.on = not DungeonNavDB.overlay.on end
end
local OVERLAY_BOX = "Turn on DungeonNav's overlay map in dungeons"

test("DungeonNav's overlay map: on, coming into a dungeon it has a map of; hidden by hand, till the next time in",
    function()
        overlayLoaded()
        TrackByTargetDB.dungeons[2999] = undeadRuins()
        enter(GULCH)
        assert(not DungeonNavDB.overlay.on, "on in a battleground")
        enter(nil)
        enter(HALL) -- DungeonNav has no map of it
        assert(not DungeonNavDB.overlay.on, "on with no map")
        enter(nil)
        enter(RUINS)
        assert(DungeonNavDB.overlay.on, "not on")
        assert(logHas("DungeonNav's overlay map on: with it the addon knows where you are"), said())
        DungeonNav_Overlay() -- its key: hidden
        enter(RUINS, true) -- a /reload
        assert(not DungeonNavDB.overlay.on, "on again in the same visit")
        enter(nil)
        enter(RUINS)
        assert(DungeonNavDB.overlay.on, "not on the next time in")
    end)

test("DungeonNav's overlay map: the window's box; unticked, the one the addon turned on goes off", function()
    overlayLoaded()
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("")
    assert(check(OVERLAY_BOX).checked and check(OVERLAY_BOX).Text.text:find("|cff5ad75aon|r", 1, true),
        check(OVERLAY_BOX).Text.text)
    click(check(OVERLAY_BOX))
    assert(TrackByTargetDB.navOverlay == false and not DungeonNavDB.overlay.on, "not off")
    enter(nil)
    enter(RUINS)
    assert(not DungeonNavDB.overlay.on, "on though unticked")
    click(check(OVERLAY_BOX)) -- ticked in the dungeon: on now
    assert(DungeonNavDB.overlay.on, "not on when ticked")
    -- turned on by the player: ticking and unticking leaves it on
    click(check(OVERLAY_BOX))
    DungeonNav_Overlay()
    click(check(OVERLAY_BOX))
    click(check(OVERLAY_BOX))
    assert(DungeonNavDB.overlay.on, "the player's own turned off")
end)

test("DungeonNav's overlay map: not loaded, or its locating off: the box says so, nothing breaks", function()
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("")
    assert(check(OVERLAY_BOX).Text.text:find("DungeonNav isn't loaded", 1, true), check(OVERLAY_BOX).Text.text)
    overlayLoaded()
    DungeonNavDB.locate = false
    enter(nil)
    enter(RUINS)
    assert(not DungeonNavDB.overlay.on, "on with its locating off")
    SlashCmdList.TRACKBYTARGET("")
    SlashCmdList.TRACKBYTARGET("")
    assert(check(OVERLAY_BOX).Text.text:find("its locating is off", 1, true), check(OVERLAY_BOX).Text.text)
end)

test("DungeonNav's overlay map in info: its state, who turned it on, whether the addon turns it on", function()
    local function infoSays(text)
        resetLog()
        SlashCmdList.TRACKBYTARGET("info")
        assert(logHas("DungeonNav overlay map: " .. text), said())
    end
    infoSays("DungeonNav isn't loaded")
    overlayLoaded()
    infoSays("off; this addon turns it on as you next come into a dungeon or raid DungeonNav has a map of")
    enter(RUINS)
    infoSays("on (turned on by this addon)")
    enter(nil)
    enter(HALL)
    infoSays("on (turned on by this addon); DungeonNav has no map of this place")
    SlashCmdList.TRACKBYTARGET("")
    click(check(OVERLAY_BOX)) -- unticked outside a mapped place: its setting off
    infoSays("off; DungeonNav has no map of this place; this addon doesn't turn it on "
        .. "(the box in the settings window)")
    click(check(OVERLAY_BOX))
    DungeonNav_Overlay() -- turned on by the player
    infoSays("on (not by this addon); DungeonNav has no map of this place")
    enter(nil)
    TrackByTargetDB.perDungeon = false
    infoSays("on (not by this addon); this addon doesn't turn it on (tracking per dungeon is off)")
    DungeonNavDB.locate = false
    infoSays("left alone: DungeonNav's locating is off (its settings)")
end)

test("boss: none seen yet in info; none in a battleground; a hidden name is the encounter's number", function()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("boss: none seen yet"), said())
    enter(GULCH)
    pull(GOREFANG)
    assert(next(TrackByTargetDB.bosses) == nil, "a battleground's boss")
    state.combat = false
    enter(nil)
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    state.secret = "Gorefang"
    pull(GOREFANG)
    assert(TrackByTargetDB.bosses[GOREFANG].boss == "boss 3001", TrackByTargetDB.bosses[GOREFANG].boss)
end)

test("/autotrack boss: the bosses here; a boss's tracking set by type, without a fight; one forgotten", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    TrackByTargetDB.bosses[9999] = { spellID = 19883, name = "Track Humanoids", boss = "Elsewhere", place = 2998,
        zone = "Other Place" }
    enter(RUINS)
    pull(3002, "Maleki the Pallid") -- forgot to switch before the pull: Track Undead is his
    bossEnd(true, 3002)
    fightOver()
    SlashCmdList.TRACKBYTARGET("boss")
    assert(logHas("Ruins of Lordaeron: Maleki the Pallid - Track Undead."), said())
    assert(not logHas("Elsewhere"), "another place's boss listed")
    state.sets = 0
    SlashCmdList.TRACKBYTARGET("boss Maleki Humanoids")
    local b = TrackByTargetDB.bosses[3002]
    assert(b.name == "Track Humanoids" and b.spellID == 19883 and b.boss == "Maleki the Pallid" and b.place == 2999,
        b.name)
    assert(logHas("Ruins of Lordaeron: Track Humanoids remembered for Maleki the Pallid."), said())
    assert(state.sets == 0 and active() == "Track Undead", "switched")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Undead", "the place's changed")
    SlashCmdList.TRACKBYTARGET("boss maleki the pallid track undead") -- as the menu names it
    assert(TrackByTargetDB.bosses[3002].name == "Track Undead", TrackByTargetDB.bosses[3002].name)
    SlashCmdList.TRACKBYTARGET("boss maleki forget")
    assert(TrackByTargetDB.bosses[3002] == nil, "not forgotten")
    assert(logHas("Ruins of Lordaeron: Maleki the Pallid forgotten."), said())
end)

test("/autotrack boss: outside, all; a name not known; two names alike; a type not in the menu", function()
    local function undead(boss) return { spellID = 19884, name = "Track Undead", boss = boss, place = 2999,
        zone = "Ruins of Lordaeron" } end
    TrackByTargetDB.bosses[3002] = undead("Maleki the Pallid")
    TrackByTargetDB.bosses[3003] = undead("Magistrate Barthilas")
    TrackByTargetDB.bosses[9999] = { spellID = 19883, name = "Track Humanoids", boss = "Elsewhere", place = 2998,
        zone = "Other Place" }
    SlashCmdList.TRACKBYTARGET("boss")
    assert(logHas("Other Place: Elsewhere - Track Humanoids."), said())
    assert(logHas("Ruins of Lordaeron: Magistrate Barthilas - Track Undead; Maleki the Pallid - Track Undead."),
        said())
    SlashCmdList.TRACKBYTARGET("boss nobody humanoids")
    assert(logHas('No boss remembered by the name "nobody".'), said())
    SlashCmdList.TRACKBYTARGET("boss ma humanoids")
    assert(logHas("Which one? Magistrate Barthilas (Ruins of Lordaeron), Maleki the Pallid (Ruins of Lordaeron)."),
        said())
    SlashCmdList.TRACKBYTARGET("boss maleki giants")
    assert(logHas("Track Giants isn't in the minimap's tracking menu now"), said())
    assert(TrackByTargetDB.bosses[3002].name == "Track Undead", TrackByTargetDB.bosses[3002].name)
    SlashCmdList.TRACKBYTARGET("boss maleki")
    assert(logHas("Ruins of Lordaeron, Maleki the Pallid: Track Undead."), said())
end)

test("/autotrack boss: after a wipe, the new one goes on for the next pull; forgotten, the place's", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    enter(RUINS)
    pull(GOREFANG)
    pickByHand("Track Beasts")
    bossEnd(false) -- you lived: Track Beasts stays on for the next pull
    fightOver()
    SlashCmdList.TRACKBYTARGET("boss gorefang humanoids")
    assert(active() == "Track Humanoids", active())
    SlashCmdList.TRACKBYTARGET("boss gorefang forget")
    assert(active() == "Track Undead", active())
end)

-- The settings window's bosses panel: its rows shown now, by the boss's name: { frame, icons = { [tracking] = icon } }
local function bossRows()
    local out = {}
    for _, f in ipairs(frames) do
        if f.kind == "Frame" and rawget(f, "entry") and rawget(f, "icons") and f.shown then
            local r = { frame = f, icons = {} }
            for _, i in ipairs(f.icons) do
                if i.shown then r.icons[i.trackName] = i end
            end
            out[f.entry.boss] = r
        end
    end
    return out
end

-- The bosses panel's tab: "dungeon" or "raid".
local function tab(key)
    for _, f in ipairs(frames) do
        if f.kind == "Button" and rawget(f, "tab") == key then return f end
    end
    error("no tab: " .. key)
end

test("window: Bosses lists them by place, yours first; an icon sets a boss's tracking; Forget forgets it", function()
    TrackByTargetDB.dungeons[2999] = undeadRuins()
    TrackByTargetDB.bosses[9999] = { spellID = 19883, name = "Track Humanoids", boss = "Elsewhere", place = 2998,
        zone = "Another Place" }
    enter(RUINS)
    pull(3002, "Maleki the Pallid") -- forgot to switch before the pull: Track Undead is his
    bossEnd(true, 3002)
    fightOver()
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("2 remembered, 1 here"), "no count beside the button")
    click(button("Bosses"))
    assert(rawget(_G, "TrackByTargetBosses"):IsShown(), "no panel")
    assert(shownText("Ruins of Lordaeron|cff8c8c8c   you are here|r") and shownText("Another Place"), "no places")
    local maleki, other = bossRows()["Maleki the Pallid"], bossRows()["Elsewhere"]
    assert(maleki and other, "a boss missing")
    assert(maleki.frame.point[5] > other.frame.point[5], "the place you are in isn't first")
    -- an icon for each creature tracking this character has (not Track Hidden); the boss's lit
    assert(maleki.icons["Track Beasts"] and maleki.icons["Track Humanoids"] and not maleki.icons["Track Hidden"],
        "wrong icons")
    local undead, humanoids = maleki.icons["Track Undead"], maleki.icons["Track Humanoids"]
    assert(undead.on and not undead.icon.desaturated and not humanoids.on and humanoids.icon.desaturated, "not lit")
    click(humanoids)
    assert(TrackByTargetDB.bosses[3002].name == "Track Humanoids", TrackByTargetDB.bosses[3002].name)
    assert(logHas("Ruins of Lordaeron: Track Humanoids remembered for Maleki the Pallid."), said())
    assert(bossRows()["Maleki the Pallid"].icons["Track Humanoids"].on, "the panel not refreshed")
    assert(active() == "Track Undead", "switched")
    click(bossRows()["Elsewhere"].frame.forget)
    assert(TrackByTargetDB.bosses[9999] == nil, "not forgotten")
    assert(not bossRows()["Elsewhere"], "still listed")
    assert(shownText("1 remembered, 1 here"), "the count not refreshed")
end)

test("window: Bosses with none remembered says how one is; its button closes it again", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("none remembered yet"), "no count")
    click(button("Bosses"))
    -- the list's text, in the tab shown
    local function none(text)
        for _, o in ipairs(objects) do
            if type(o.text) == "string" and o.text:find(text, 1, true) then return o.shown end
        end
    end
    assert(none("No dungeon boss remembered yet."), "nothing says there is none")
    assert(next(bossRows()) == nil, "a row")
    click(tab("raid"))
    assert(none("No raid boss remembered yet."), "nothing says there is no raid boss")
    click(tab("dungeon"))
    local panel = rawget(_G, "TrackByTargetBosses")
    assert(panel.point[1] == "BOTTOMLEFT" and panel.point[3] == "BOTTOMRIGHT", "not on the window's right")
    click(button("Bosses"))
    assert(not panel:IsShown(), "not closed")
    -- the window near the screen's right edge: the panel goes on its left
    win().GetRight = function() return 1000 end
    UIParent.GetRight = function() return 1365 end
    click(button("Bosses"))
    assert(panel.point[1] == "BOTTOMRIGHT" and panel.point[3] == "BOTTOMLEFT", "off the screen")
end)

test("window: Bosses has a tab for raids: as the game says, or a raid known; it opens on the place you are in",
    function()
        TrackByTargetDB.bosses[9999] = { spellID = 19883, name = "Track Humanoids", boss = "Elsewhere", place = 2998,
            zone = "Another Place" }
        -- The Barrow Deeps, one of Forever's raids: known before you have been in it
        TrackByTargetDB.bosses[3484] = { spellID = 19883, name = "Track Humanoids", boss = "Amethrax", place = 3052,
            zone = "The Barrow Deeps" }
        -- a raid the game says is one as you come in
        enter({ name = "Molten Deep", id = 2997, type = "raid" })
        assert(TrackByTargetDB.raids[2997] == true, "not remembered as a raid")
        pickByHand("Track Beasts")
        pull(3010, "Firelord")
        bossEnd(true, 3010)
        fightOver()
        SlashCmdList.TRACKBYTARGET("")
        click(button("Bosses"))
        local rows = bossRows()
        assert(rows["Firelord"] and rows["Amethrax"] and not rows["Elsewhere"], "not the raids' tab")
        assert(tab("raid").label.text == "Raids   |cff8c8c8c2|r", tab("raid").label.text)
        assert(tab("dungeon").label.text == "Dungeons   |cff8c8c8c1|r", tab("dungeon").label.text)
        click(tab("dungeon"))
        rows = bossRows()
        assert(rows["Elsewhere"] and not rows["Firelord"] and not rows["Amethrax"], "not the dungeons' tab")
        -- an icon there changes the boss shown, and the tab stays
        click(rows["Elsewhere"].icons["Track Beasts"])
        assert(TrackByTargetDB.bosses[9999].name == "Track Beasts", TrackByTargetDB.bosses[9999].name)
        assert(bossRows()["Elsewhere"] and not bossRows()["Firelord"], "another tab after the change")
        -- in a dungeon, its tab: opened with the raids' one picked last
        click(tab("raid"))
        click(button("Bosses")) -- closed
        enter(RUINS)
        assert(TrackByTargetDB.raids[2999] == false, "not remembered as no raid")
        click(button("Bosses"))
        assert(bossRows()["Elsewhere"] and not bossRows()["Amethrax"], "not the tab of the place you are in")
        -- outside, the one picked last
        click(tab("raid"))
        click(button("Bosses")) -- closed
        enter(nil)
        click(button("Bosses"))
        assert(bossRows()["Amethrax"] and not bossRows()["Elsewhere"], "not the tab picked last")
        -- what the game says counts first: here The Barrow Deeps were no raid
        click(button("Bosses")) -- closed
        enter({ name = "The Barrow Deeps", id = 3052, type = "party" })
        click(button("Bosses"))
        rows = bossRows()
        assert(rows["Amethrax"] and rows["Elsewhere"] and not rows["Firelord"], "a raid by the list, not the game")
    end)

------------------------------------------------------------------------------------------------ built in
-- Built in, as Data.lua has them: the Ruins with Track Undead; Dire Maul with Track Beasts, its North entrance and
-- Dungeon Finder wing 37 with Track Humanoids; Gorefang with Track Beasts, its room at SPOT. For this test and its
-- loads.
local function useBuiltIn()
    testBuiltIn = {
        dungeons = {
            [2999] = { zone = "Ruins of Lordaeron", type = 6 },
            [429] = { zone = "Dire Maul", type = 1, doors = { { c = 1, x = -3520, y = 1100, type = 7 } },
                wings = { [37] = { type = 7 } } },
        },
        bosses = {
            [GOREFANG] = { boss = "Gorefang", place = 2999, zone = "Ruins of Lordaeron", type = 1,
                pos = { x = 100, y = 200, z = 10 } },
        },
    }
    addonNS.BUILT_IN = testBuiltIn
end

test("built in: the place's tracking goes on the first time, no reminder; yours replaces it, saved apart", function()
    useBuiltIn()
    enter(RUINS)
    assert(active() == "Track Undead", active())
    assert(logHas("Ruins of Lordaeron: Track Undead, built into the addon for this place (one you pick here "
        .. "replaces it)."), said())
    assert(not reminderShown(), "reminded")
    assert(TrackByTargetDB.dungeons[2999] == nil, "saved as yours")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Ruins of Lordaeron (map 2999, entrance unknown): built in Track Undead (until you pick "
        .. "another here); 0 place(s) remembered, 2 more built in"), said())
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("here: Track Undead (built in)"), "the window doesn't say it")
    pickByHand("Track Humanoids")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Humanoids", "yours not saved")
    assert(testBuiltIn.dungeons[2999].type == 6 and testBuiltIn.dungeons[2999].name == nil, "the built-in one changed")
    enter(nil)
    enter(RUINS)
    assert(active() == "Track Humanoids", active())
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Ruins of Lordaeron: forgotten. The next creature tracking you turn on here is remembered. Till "
        .. "then the built-in Track Undead counts here."), said())
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Nothing you picked is remembered for Ruins of Lordaeron. Built into the addon here: Track Undead; "
        .. "a creature tracking you turn on here replaces it."), said())
    enter(nil)
    SlashCmdList.TRACKBYTARGET("")
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("0 places remembered, 2 more built in"), "the window's count")
    enter(RUINS)
    assert(active() == "Track Undead", active())
end)

test("built in: by creature type, so a druid's Track Humanoids (another spell) goes on too", function()
    useBuiltIn()
    tracking[indexOf("Track Humanoids")].spellID = 5225
    enterBy(DM, NORTH)
    assert(active() == "Track Humanoids", active())
end)

test("built in: Dire Maul's North entrance and wing have their own; your pick for the entrance counts first",
    function()
        useBuiltIn()
        enterBy(DM, EAST)
        assert(active() == "Track Beasts", active()) -- the place's
        enter(nil)
        enterBy(DM, NORTH)
        assert(active() == "Track Humanoids", active())
        SlashCmdList.TRACKBYTARGET("info")
        assert(logHas("(map 429, a built-in entrance)"), said())
        enter(nil)
        enter(DM_NORTH) -- teleported in by the Dungeon Finder
        assert(active() == "Track Humanoids", active())
        SlashCmdList.TRACKBYTARGET("info")
        assert(logHas("(map 429, entrance unknown, Dungeon Finder wing 37 (built in))"), said())
        -- yours for the place doesn't beat the built-in entrance; yours for that entrance does
        enter(nil)
        enterBy(DM, EAST)
        pickByHand("Track Undead")
        enter(nil)
        enterBy(DM, NORTH)
        assert(active() == "Track Humanoids", active())
        pickByHand("Track Beasts")
        enter(nil)
        enterBy(DM, NORTH)
        assert(active() == "Track Beasts", active())
    end)

test("built in: a boss's tracking goes on near its room the first time; kept at a pull with the place's on",
    function()
        useTimers()
        useBuiltIn()
        load(nil)
        navLoaded()
        enter(RUINS)
        wait(3.7)
        assert(active() == "Track Undead", active())
        state.nav = { x = 130, y = 210, z = 11 } -- 32 yards from its room
        wait(1)
        assert(active() == "Track Beasts", active())
        wait(1.5)
        assert(logHas("Ruins of Lordaeron: Track Beasts, near Gorefang."), said())
        pickByHand("Track Undead") -- the place's, at the pull
        pull(GOREFANG)
        assert(logHas("Ruins of Lordaeron: Track Beasts stays remembered for Gorefang (Track Undead, on now, is the "
            .. "place's)."), said())
        bossEnd(true)
        fightOver()
        assert(TrackByTargetDB.bosses[GOREFANG] == nil and TrackByTargetDB.dungeons[2999] == nil, "saved as yours")
        local spot = testBuiltIn.bosses[GOREFANG].pos
        assert(spot.x == 100 and spot.y == 200 and spot.z == 10, "the built-in room changed")
    end)

test("built in: a boss of the place's type switches near its room for one who came in by another entrance",
    function()
        -- as Stratholme: the place Track Undead, its main gate Track Humanoids; an undead boss behind the gate
        useTimers()
        testBuiltIn = {
            dungeons = {
                [429] = { zone = "Dire Maul", type = 6, doors = { { c = 1, x = -3520, y = 1100, type = 7 } } },
            },
            bosses = { [3005] = { boss = "Timmy", place = 429, zone = "Dire Maul", type = 6, pos = SPOT } },
        }
        load(nil)
        navLoaded()
        enterBy(DM, NORTH)
        wait(3.7)
        assert(active() == "Track Humanoids", active())
        state.nav = { x = 130, y = 210, z = 11 } -- its room near the entrance: before coming in is checked
        wait(1)
        assert(active() == "Track Undead", active())
        state.nav = { x = 300, y = 200, z = 10 } -- away again (after 5 seconds near): the entrance's
        wait(5.5)
        assert(active() == "Track Humanoids", active())
        SlashCmdList.TRACKBYTARGET("info")
        assert(not logHas("trying again"), "coming in tried again over the switch near the room")
    end)

test("built in: Bosses and /autotrack boss show it; yours replaces it; forgotten, the built-in one again", function()
    useBuiltIn()
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("boss")
    assert(logHas("Ruins of Lordaeron: Gorefang - Track Beasts (built in) (room known)."), said())
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("1 remembered, 1 here"), "no count")
    click(button("Bosses"))
    local row = bossRows()["Gorefang"]
    assert(row and row.icons["Track Beasts"].on, "not lit")
    assert(not row.frame.forget.shown and row.frame.builtIn.shown, "Forget for a built-in one")
    SlashCmdList.TRACKBYTARGET("boss gorefang forget")
    assert(logHas("Ruins of Lordaeron: Track Beasts for Gorefang is built into the addon. It can't be forgotten"),
        said())
    click(row.icons["Track Humanoids"])
    local b = TrackByTargetDB.bosses[GOREFANG]
    assert(b and b.name == "Track Humanoids" and b.pos and b.pos.x == 100, "not yours")
    assert(b.pos ~= testBuiltIn.bosses[GOREFANG].pos, "the built-in room is yours now")
    row = bossRows()["Gorefang"]
    assert(row.frame.forget.shown and not row.frame.builtIn.shown, "no Forget for yours")
    click(row.frame.forget)
    assert(TrackByTargetDB.bosses[GOREFANG] == nil, "not forgotten")
    assert(logHas("Ruins of Lordaeron: yours for Gorefang forgotten; the built-in Track Beasts counts for it again."),
        said())
    -- yours the same as the built-in one: none of yours is kept
    SlashCmdList.TRACKBYTARGET("boss gorefang humanoids")
    SlashCmdList.TRACKBYTARGET("boss gorefang beasts")
    assert(TrackByTargetDB.bosses[GOREFANG] == nil, "a copy of the built-in one kept")
    -- nor at a pull with it on: picked right before, the place gets its own back
    pickByHand("Track Beasts")
    pull(GOREFANG)
    bossEnd(true)
    fightOver()
    assert(TrackByTargetDB.bosses[GOREFANG] == nil, "saved at the pull")
    assert(TrackByTargetDB.dungeons[2999] == nil, "the pick before the pull kept for the place")
end)

test("Data.lua: each built-in place and boss is whole, by creature type; the left-out places aren't there", function()
    local data = realBuiltIn
    assert(type(data) == "table" and type(data.dungeons) == "table" and type(data.bosses) == "table", "no data")
    local types = {}
    for _, t in ipairs(addonNS.TYPES) do types[t.id] = true end
    local places = 0
    for id, p in pairs(data.dungeons) do
        places = places + 1
        assert(type(id) == "number" and type(p.zone) == "string" and types[p.type], "place " .. tostring(id))
        for _, d in ipairs(p.doors or {}) do
            assert(type(d.c) == "number" and type(d.x) == "number" and type(d.y) == "number" and types[d.type]
                and d.type ~= p.type, "an entrance of " .. p.zone)
        end
        for lfg, w in pairs(p.wings or {}) do
            assert(type(lfg) == "number" and types[w.type] and w.type ~= p.type, "a wing of " .. p.zone)
        end
    end
    assert(places > 0, "no place")
    for id, b in pairs(data.bosses) do
        assert(type(id) == "number" and type(b.boss) == "string" and type(b.place) == "number"
            and type(b.zone) == "string" and types[b.type], "boss " .. tostring(id))
        if b.pos then
            assert(type(b.pos.x) == "number" and type(b.pos.y) == "number" and type(b.pos.z) == "number", b.boss)
        end
    end
    assert(not data.dungeons[2959] and not data.dungeons[2974], "a left-out place")
    -- in the game: Scholomance's Track Undead the first time
    testBuiltIn = data
    addonNS.BUILT_IN = data
    enter({ name = "Scholomance", id = 289 })
    assert(active() == "Track Undead", active())
end)

test("/autotrack boss: near its room (DungeonNav), the new one goes on now; forgotten, the place's", function()
    bossRun()
    enter(nil)
    enter(RUINS)
    wait(3.7)
    state.nav = SPOT
    wait(1)
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("boss gorefang humanoids")
    assert(active() == "Track Humanoids", active())
    wait(1)
    assert(active() == "Track Humanoids", active())
    SlashCmdList.TRACKBYTARGET("boss gorefang forget")
    assert(active() == "Track Undead", active())
    wait(1.5)
    assert(logHas("Ruins of Lordaeron: Track Undead again, away from Gorefang."), said())
    wait(1)
    assert(active() == "Track Undead", active())
end)

------------------------------------------------------------------------------------------------ logging in
-- A new session with this tracking on (left from the last one) and these saved settings; then the loading screen
-- of the login (reload: of a /reload instead).
local MINERALS_USED = { ["Tester-Forever"] = "minerals" }
local function logIn(name, savedDB, reload)
    for _, t in ipairs(tracking) do if not t.other then t.active = false end end
    tracking[indexOf(name)].active = true
    load(savedDB)
    fire("PLAYER_ENTERING_WORLD", reload ~= true, reload == true)
end

test("logged in outside with a creature tracking on: back to the last gathering used", function()
    logIn("Track Humanoids", { lastGather = MINERALS_USED })
    assert(active() == "Find Minerals", active())
    assert(logHas("Back to Find Minerals."), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Find Minerals (logged in outside)"), said())
end)

test("logged in outside: a moment after the loading screen, after a fight", function()
    useTimers()
    state.combat = true
    logIn("Track Humanoids", { lastGather = MINERALS_USED })
    wait(2.2)
    assert(active() == "Track Humanoids", "switched in combat")
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Find Minerals", active())
end)

test("logged in outside: with 'always Find Herbs' in the settings, Find Herbs", function()
    logIn("Track Beasts", { lastGather = MINERALS_USED, after = "herbs" })
    assert(active() == "Find Herbs", active())
end)

test("logged in outside: nothing changes with 'stay', after a /reload, or with no gathering used yet", function()
    logIn("Track Humanoids", { lastGather = MINERALS_USED, after = "keep" })
    assert(active() == "Track Humanoids", active())
    logIn("Track Humanoids", { lastGather = MINERALS_USED }, true)
    assert(active() == "Track Humanoids", active())
    logIn("Track Humanoids", nil)
    assert(active() == "Track Humanoids", active())
    logIn("Track Humanoids", { lastGather = MINERALS_USED, auto = false })
    assert(active() == "Track Humanoids", active())
end)

test("logged in inside a dungeon: its own tracking, not gathering", function()
    state.instance = RUINS
    logIn("Track Humanoids", { lastGather = MINERALS_USED })
    assert(active() == "Track Humanoids", active())
end)

test("logged in outside: a tracking you pick in the first seconds stays", function()
    useTimers()
    logIn("Track Humanoids", { lastGather = MINERALS_USED })
    fire("MINIMAP_UPDATE_TRACKING") -- the first look at the menu
    pickByHand("Track Beasts")
    wait(3)
    assert(active() == "Track Beasts", active())
end)

test("dungeon: the hidden-type message says to pick a tracking; not where one is remembered", function()
    state.secret = "Humanoid"
    enter(RUINS)
    target({ type = "Humanoid", hostile = true })
    assert(logHas("Pick a tracking in the minimap's tracking menu"), said())
    load(nil) -- a new session
    TrackByTargetDB.dungeons[2999] = UNDEAD
    enter(RUINS)
    resetLog()
    target({ type = "Humanoid", hostile = true })
    assert(#printed == 0, said())
end)

-- the panel at the top of the screen that says to pick the tracking (nil: never made)
local function reminderWin() return rawget(_G, "TrackByTargetReminder") end
local function reminding() return reminderWin() ~= nil and reminderWin():IsShown() end

test("dungeon reminder: nothing remembered there: a panel says to pick the tracking; gone once it is picked", function()
    enter(RUINS)
    assert(reminding(), "no reminder")
    assert(shownText("Ruins of Lordaeron: pick the tracking yourself"), "no title")
    assert(shownText("Open the minimap's tracking menu and turn on the one you want"), "no text")
    pickByHand("Track Undead")
    assert(not reminding(), "still shown after the pick")
    assert(logHas("Ruins of Lordaeron: Track Undead remembered."), said())
end)

test("dungeon reminder: once a session for each place", function()
    enter(RUINS)
    reminderWin():Hide() -- Escape
    enter(nil)
    enter(RUINS)
    assert(not reminding(), "again the same session")
    enter(nil)
    enter(HALL)
    assert(reminding(), "not for another place")
    load(TrackByTargetDB) -- a new session
    enter(nil)
    enter(RUINS)
    assert(reminding(), "not in a new session")
end)

test("dungeon reminder: not where one is remembered, nor with chat messages, the setting or automatic off", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    enter(RUINS)
    enter(nil)
    TrackByTargetDB.announce = false
    enter(HALL)
    enter(nil)
    TrackByTargetDB.announce, TrackByTargetDB.perDungeon = true, false
    enter(HALL)
    enter(nil)
    TrackByTargetDB.perDungeon, TrackByTargetDB.auto = true, false
    enter(HALL)
    enter(nil)
    TrackByTargetDB.auto = true
    state.talentRank = 0 -- a hunter without Improved Tracking: nothing would switch
    talentsChanged()
    enter(HALL)
    assert(reminderWin() == nil, "a reminder")
end)

test("dungeon reminder: came in without Improved Tracking, then a spec with it: the panel shows then", function()
    state.talentRank = 0
    talentsChanged()
    enter(RUINS)
    assert(reminderWin() == nil, "a reminder without the talent")
    state.talentRank = 5
    talentsChanged()
    assert(reminding(), "no reminder with the talent")
end)

test("dungeon reminder: not for a character with no creature tracking to pick", function()
    for _, name in ipairs({ "Track Beasts", "Track Humanoids", "Track Undead" }) do without(name) end
    enter(RUINS)
    assert(reminderWin() == nil, "a reminder")
end)

test("dungeon reminder: a moment after the loading screen; gone after 20 seconds, and on leaving", function()
    useTimers()
    enter(RUINS)
    assert(not reminding(), "during the loading screen")
    wait(3)
    assert(reminding(), "no reminder")
    wait(20)
    assert(not reminding(), "still there after 20 seconds")
    enter(HALL)
    wait(3)
    assert(reminding(), "no reminder in the next place")
    enter(nil)
    assert(not reminding(), "still there outside")
    wait(20) -- the first show's timer: nothing to hide
end)

test("dungeon reminder: the tracking menu not there yet: once more a little later", function()
    useTimers()
    local menu = tracking
    tracking = {}
    enter(RUINS)
    wait(3)
    assert(not reminding(), "with no menu")
    tracking = menu
    wait(3)
    assert(reminding(), "not when the menu is there")
end)

test("/autotrack forget: the place's tracking is forgotten", function()
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Not in a dungeon, raid or battleground"), said())
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Nothing you picked is remembered for Ruins of Lordaeron."), said())
    pickByHand("Track Undead")
    SlashCmdList.TRACKBYTARGET("forget")
    assert(logHas("Ruins of Lordaeron: forgotten."), said())
    assert(TrackByTargetDB.dungeons[2999] == nil)
end)

test("window and /autotrack info: the place, its tracking and how many are remembered", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("Dungeons, raids, battlegrounds: their own tracking   |cff8c8c8c0 places remembered"),
        "no dungeon line")
    enter(RUINS)
    assert(shownText("here: none yet"), "no 'none yet'")
    pickByHand("Track Undead")
    assert(shownText("here: Track Undead"), "no 'here: Track Undead'")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon: Ruins of Lordaeron (map 2999, entrance unknown): remembered Track Undead; "
        .. "1 place(s) remembered"), said())
    click(check("Dungeons, raids, battlegrounds"))
    assert(TrackByTargetDB.perDungeon == false)
end)

------------------------------------------------------------------------------------------------ Feign Death
test("Feign Death ends the fight: the way back waits until you stand up", function()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    state.combat = true
    state.target.dead = true
    state.feign = true
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Track Beasts" and state.sets == 1, active())
    fire("UNIT_AURA", "target") -- another unit's auras: still waiting
    assert(active() == "Track Beasts", active())
    standUp()
    assert(active() == "Find Herbs", active())
end)

test("Feign Death: a new target gets its tracking only when you stand up", function()
    state.feign = true
    target({ type = "Beast", hostile = true })
    assert(active() == "Find Herbs" and state.sets == 0, active())
    standUp()
    assert(active() == "Track Beasts", active())
end)

test("Feign Death: Track target now says why and changes nothing; /autotrack info says it waits", function()
    state.feign = true
    target({ type = "Humanoid", hostile = false })
    TrackByTarget_Now()
    assert(logHas("Not during Feign Death: a tracking change would end it."), said())
    assert(state.sets == 0)
    state.target = { type = "Beast", hostile = true }
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("automatic switching now: nothing now - it waits until Feign Death ends."), said())
end)

test("Feign Death: no aura change means nothing to do", function()
    fire("UNIT_AURA", "player")
    assert(state.sets == 0)
end)

test("Feign Death in a dungeon: its tracking goes on when you stand up", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    state.combat = true
    enter(RUINS)
    state.feign = true
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Find Herbs" and state.sets == 0, active())
    standUp()
    assert(active() == "Track Undead", active())
end)

------------------------------------------------------------------------------------------------ dead
test("dungeon: a ghost gets no switch; alive again, the place's tracking goes on", function()
    TrackByTargetDB.dungeons[2999] = UNDEAD
    state.playerDead = true
    enter(RUINS)
    fire("PLAYER_ALIVE") -- the release: still a ghost
    assert(active() == "Find Herbs" and state.sets == 0, active())
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Track Undead", active())
end)

test("dungeon: died, ran back in as a ghost: leaving goes back to the gathering from the first time in", function()
    enter(RUINS)
    pickByHand("Track Undead")
    state.sets = 0
    state.playerDead = true
    fire("PLAYER_ALIVE") -- released
    enter(nil) -- the graveyard outside: no going back as a ghost
    assert(active() == "Track Undead" and state.sets == 0, active())
    enter(RUINS) -- the ghost runs back in
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Track Undead" and state.sets == 0, active())
    enter(nil)
    assert(active() == "Find Herbs", active())
end)

test("dungeon: died and came alive outside (spirit healer): the way back goes then", function()
    enter(RUINS)
    pickByHand("Track Undead")
    state.playerDead = true
    enter(nil)
    fire("PLAYER_ALIVE")
    assert(active() == "Track Undead", active())
    state.playerDead = false
    fire("PLAYER_UNGHOST")
    assert(active() == "Find Herbs", active())
    assert(logHas("Back to Find Herbs."), said())
    state.sets = 0
    fire("PLAYER_ALIVE") -- once only
    assert(state.sets == 0)
end)

test("/autotrack info: the addon's last changes and why", function()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("last tracking changes: none"), said())
    target({ type = "Beast", hostile = true })
    target(nil)
    TrackByTargetDB.dungeons[2999] = UNDEAD
    enter(RUINS)
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Track Beasts (target: Beast); Find Herbs (after the fight); "
        .. "Track Undead (came into Ruins of Lordaeron)"), said())
end)

test("/autotrack info: a tracking that came on not by the addon is listed so", function()
    pickByHand("Find Minerals") -- the first look: only notes what is on
    target({ type = "Beast", hostile = true })
    pickByHand("Track Humanoids")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("last tracking changes: Track Beasts (target: Beast); "
        .. "Track Humanoids (not this addon: by hand, another addon or the game)"), said())
end)

------------------------------------------------------------------------------------------------ other addons
local SENTENCED_HINT = "TheSentenced's |cffffffffAutomatyczne tropienie|r is on"

test("TheSentenced turning gathering back on: said once a session, after a switch; /autotrack info says it", function()
    state.addons = { TheSentenced = true }
    rawset(_G, "TheSentencedDB", { gatherTracking = {} }) -- never turned off: on
    SlashCmdList.TRACKBYTARGET("info")
    assert(not logHas(SENTENCED_HINT), said()) -- not before a switch
    assert(logHas("other addons: TheSentenced turns gathering back on every 15 s"), said())
    target({ type = "Beast", hostile = true })
    assert(logHas("Track Beasts (Beast).") and logHas(SENTENCED_HINT), said())
    assert(logHas("/ts ustawienia|r, Mapa."), said())
    resetLog()
    target({ type = "Undead", hostile = true })
    assert(not logHas(SENTENCED_HINT), said())
    rawset(_G, "TheSentencedDB", nil)
end)

test("TheSentenced in a dungeon: said when you pick a tracking there, and when the place's goes on", function()
    state.addons = { TheSentenced = true }
    rawset(_G, "TheSentencedDB", {}) -- set up, its tracking settings not made yet: on
    enter(RUINS)
    pickByHand("Track Undead")
    assert(logHas("Track Undead remembered.") and logHas(SENTENCED_HINT), said())
    load(TrackByTargetDB) -- a new session, out in the world with gathering on
    enter(nil)
    pickByHand("Find Herbs")
    resetLog()
    enter(RUINS)
    assert(logHas("as last time here.") and logHas(SENTENCED_HINT), said())
    rawset(_G, "TheSentencedDB", nil)
end)

test("TheSentenced with Automatyczne tropienie off, not loaded, or leaving it to Paladin Pulse: no warning", function()
    rawset(_G, "TheSentencedDB", { gatherTracking = { enabled = false } })
    state.addons = { TheSentenced = true }
    target({ type = "Beast", hostile = true })
    rawset(_G, "TheSentencedDB", { gatherTracking = {} })
    state.addons = {} -- its saved settings, but not loaded
    target({ type = "Undead", hostile = true })
    state.addons = { TheSentenced = true, PaladinPulse = true }
    target({ type = "Humanoid", hostile = true })
    assert(not logHas("Automatyczne"), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("other addons: none known that turn gathering back on"), said())
    rawset(_G, "TheSentencedDB", nil)
end)

test("TheSentenced warning: not with chat messages off", function()
    state.addons = { TheSentenced = true }
    rawset(_G, "TheSentencedDB", {})
    TrackByTargetDB.announce = false
    target({ type = "Beast", hostile = true })
    assert(#printed == 0, said())
    rawset(_G, "TheSentencedDB", nil)
end)

test("game refuses the change: message instead of a Lua error", function()
    state.refuse = true
    target({ type = "Beast", hostile = true })
    assert(logHas("The game refused the tracking change."))
    assert(active() == "Find Herbs", active())
end)

test("no tracking API: automatic stays quiet, manual explains", function()
    local saved = C_Minimap
    C_Minimap = nil
    target({ type = "Beast", hostile = true })
    assert(#printed == 0)
    TrackByTarget_Now()
    C_Minimap = saved
    assert(logHas("This client has no tracking API."))
end)

------------------------------------------------------------------------------------------------ creature types
test("a type turned off is not tracked automatically, /autotrack now still does it", function()
    TrackByTargetDB.skip[7] = true
    target({ type = "Humanoid", hostile = true })
    assert(active() == "Find Herbs" and state.sets == 0, active())
    TrackByTarget_Now()
    assert(active() == "Track Humanoids", active())
end)

test("a type turned off on a client without type IDs (by its English name)", function()
    state.withTypeID = false
    TrackByTargetDB.skip[1] = true
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
end)

------------------------------------------------------------------------------------------------ after the fight
test("after the fight: back to Find Herbs that was on before", function()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    killTarget()
    assert(active() == "Find Herbs", active())
    assert(logHas("Back to Find Herbs."), table.concat(printed, " | "))
end)

test("clearing the target goes back", function()
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Find Herbs", active())
end)

test("a friendly target goes back too", function()
    target({ type = "Beast", hostile = true })
    target({ type = "Humanoid", hostile = false })
    assert(active() == "Find Herbs", active())
end)

test("from enemy to enemy the way back is the gathering before the first", function()
    target({ type = "Beast", hostile = true })
    target({ type = "Humanoid", hostile = true })
    assert(active() == "Track Humanoids", active())
    target(nil)
    assert(active() == "Find Herbs", active())
end)

test("target lost in combat: back only after the fight", function()
    target({ type = "Beast", hostile = true })
    state.combat = true
    target(nil)
    assert(active() == "Track Beasts", "changed tracking in combat")
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Find Herbs", active())
end)

test("enemy still alive after combat: the creature tracking stays", function()
    target({ type = "Beast", hostile = true })
    state.combat = true
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(active() == "Track Beasts", active())
end)

test("'stay': the creature tracking stays", function()
    TrackByTargetDB.after = "keep"
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Track Beasts", active())
end)

test("'Find Minerals': goes there whatever was on before", function()
    TrackByTargetDB.after = "minerals"
    target({ type = "Beast", hostile = true })
    killTarget()
    assert(active() == "Find Minerals", active())
end)

test("'before' with no gathering on before: back to the last one this character used", function()
    pickByHand("Find Minerals")
    pickByHand("Track Undead") -- your pick: no gathering on as the fight begins
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    killTarget()
    target(nil)
    assert(active() == "Find Minerals", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("last gathering used (the way back when none is on): Find Minerals"), said())
end)

test("'before' with no gathering on before and none used by this character: the creature tracking stays", function()
    -- Tester had Find Herbs on (from the login); Alt, another character of the account, never had a gathering on
    state.name = "Alt"
    tracking[indexOf("Find Herbs")].active = false
    load(TrackByTargetDB)
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Track Beasts", active())
    assert(TrackByTargetDB.lastGather["Tester-Forever"] == "herbs" and TrackByTargetDB.lastGather["Alt-Forever"] == nil)
end)

test("'before': a last gathering this character no longer has in the menu isn't the way back", function()
    tracking[indexOf("Find Herbs")].active = false
    load({ lastGather = { ["Tester-Forever"] = "treasure" } }) -- Find Treasure: not in this menu
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Track Beasts", active())
end)

test("a tracking you changed by hand is not changed back", function()
    target({ type = "Beast", hostile = true })
    C_Minimap.SetTracking(indexOf("Track Hidden"), true)
    target(nil)
    assert(active() == "Track Hidden", active())
end)

test("a tracking turned on with /autotrack now stays after the fight", function()
    state.target = { type = "Humanoid", hostile = false }
    TrackByTarget_Now()
    target(nil)
    assert(active() == "Track Humanoids", active())
end)

test("Find Herbs the character doesn't know: nothing happens", function()
    TrackByTargetDB.after = "herbs"
    without("Find Herbs")
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Track Beasts", active())
end)

test("going back with chat messages off is quiet", function()
    TrackByTargetDB.announce = false
    target({ type = "Beast", hostile = true })
    target(nil)
    assert(active() == "Find Herbs" and #printed == 0, table.concat(printed, " | "))
end)

test("automatic off: no going back either", function()
    target({ type = "Beast", hostile = true })
    TrackByTargetDB.auto = false
    target(nil)
    assert(active() == "Track Beasts", active())
end)

------------------------------------------------------------------------------------------------ Improved Tracking
test("hunter without Improved Tracking: no automatic switching, /autotrack now still works", function()
    state.talentRank = 0
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0 and active() == "Find Herbs", active())
    TrackByTarget_Now()
    assert(active() == "Track Beasts", active())
end)

test("the talent twice in the tree, the first copy empty: the taken one counts", function()
    state.talentRank = 0
    state.dupRank = 3
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Improved Tracking: yes (2 talent nodes with spell 24293, config 1):"), table.concat(printed, " | "))
    assert(logHas("  node 101: ranksPurchased 0") and logHas("  node 102: ranksPurchased 3"),
        table.concat(printed, " | "))
end)

test("the talent twice in the tree, both empty: not taken", function()
    state.talentRank = 0
    state.dupRank = 0
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
end)

test("the talent check stops a switch: one chat message a session, why", function()
    state.talentRank = 0
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(logHas("No switch: Improved Tracking isn't taken"), table.concat(printed, " | "))
    resetLog()
    target({ type = "Humanoid", hostile = true })
    assert(#printed == 0, "said it twice: " .. table.concat(printed, " | "))
end)

test("the talent message: not on a friendly target, not with chat messages off", function()
    state.talentRank = 0
    talentsChanged()
    target({ type = "Humanoid", hostile = false })
    assert(#printed == 0, table.concat(printed, " | "))
    TrackByTargetDB.announce = false
    target({ type = "Beast", hostile = true })
    assert(#printed == 0, table.concat(printed, " | "))
end)

test("learning Improved Tracking turns automatic switching on", function()
    state.talentRank = 0
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
    state.talentRank = 1
    talentsChanged()
    target({ type = "Humanoid", hostile = true })
    assert(active() == "Track Humanoids", active())
end)

test("without the talent the way back after a fight waits too", function()
    target({ type = "Beast", hostile = true })
    state.talentRank = 0
    talentsChanged()
    target(nil)
    assert(active() == "Track Beasts", active())
end)

test("the talent check turned off: switching without the talent", function()
    state.talentRank = 0
    talentsChanged()
    SlashCmdList.TRACKBYTARGET("talent")
    assert(TrackByTargetDB.needTalent == false and logHas("Only with the Improved Tracking talent:"))
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
end)

test("not a hunter: the talent check changes nothing", function()
    state.class = "WARLOCK"
    state.talentRank = nil
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
end)

test("talents the game doesn't show: the addon switches as without the check", function()
    C_Traits = nil
    talentsChanged()
    target({ type = "Beast", hostile = true })
    C_Traits = realTraits
    assert(active() == "Track Beasts", active())
end)

test("no talent tree but the game knows the talent's spell", function()
    C_Traits = nil
    local spells = {}
    C_SpellBook = { IsSpellKnown = function(id) spells[#spells + 1] = id return true end }
    talentsChanged()
    SlashCmdList.TRACKBYTARGET("")
    local s = check("Improved Tracking").Text.text
    C_Traits, C_SpellBook = realTraits, nil
    assert(spells[1] == 24293, tostring(spells[1]))
    assert(s:find("taken", 1, true) and not s:find("not taken", 1, true), s)
end)

test("a secret talent rank: no error, read as unknown", function()
    state.secret = 5
    talentsChanged()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
end)

test("window: the talent line says taken, not taken, or only hunters", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(check("Improved Tracking").Text.text:find("taken (5/5)", 1, true), check("Improved Tracking").Text.text)
    state.talentRank = 0
    talentsChanged()
    assert(check("Improved Tracking").Text.text:find("not taken", 1, true))
    assert(shownText("no Improved Tracking"), "status line")
    state.class = "PALADIN"
    talentsChanged()
    assert(check("Improved Tracking").Text.text:find("only hunters", 1, true))
    click(check("Improved Tracking"))
    assert(TrackByTargetDB.needTalent == false)
end)

test("minimap button: gray icon and tooltip without the talent", function()
    local b = mmButton()
    assert(b.icon.desaturated == false)
    state.talentRank = 0
    talentsChanged()
    assert(b.icon.desaturated == true)
    b.scripts.OnEnter(b)
    local all = table.concat(GameTooltip.lines, " | ")
    assert(all:find("Automatic: no Improved Tracking", 1, true), all)
end)

------------------------------------------------------------------------------------------------ settings, commands
test("/autotrack auto turns automatic off, a second time turns it on", function()
    SlashCmdList.TRACKBYTARGET("auto")
    assert(TrackByTargetDB.auto == false)
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0, "automatic mode ran while off")
    SlashCmdList.TRACKBYTARGET("  AUTO ")
    assert(TrackByTargetDB.auto == true)
end)

test("/autotrack msg silences chat", function()
    SlashCmdList.TRACKBYTARGET("msg")
    assert(TrackByTargetDB.announce == false)
    resetLog()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts" and #printed == 0, table.concat(printed, " | "))
    SlashCmdList.TRACKBYTARGET("messages")
    assert(TrackByTargetDB.announce == true)
end)

test("/autotrack ? shows help", function()
    SlashCmdList.TRACKBYTARGET("?")
    assert(logHas("/autotrack now") and logHas("/autotrack minimap"))
end)

test("saved settings load, missing ones get defaults, a wrong one is fixed", function()
    load({ auto = false, after = "nonsense", minimapAngle = "x" })
    assert(TrackByTargetDB.auto == false and TrackByTargetDB.announce == true)
    assert(TrackByTargetDB.after == "before" and TrackByTargetDB.minimapAngle == 230)
    assert(type(TrackByTargetDB.skip) == "table")
    target({ type = "Beast", hostile = true })
    assert(state.sets == 0)
end)

test("key binding and slash commands have names", function()
    assert(BINDING_HEADER_TRACKBYTARGET and BINDING_NAME_TRACKBYTARGET_NOW)
    assert(SLASH_TRACKBYTARGET1 == "/autotrack" and SLASH_TRACKBYTARGET2 == "/atrack")
end)

------------------------------------------------------------------------------------------------ floating button
local function floatBtn() return rawget(_G, "TrackByTargetFloat") end
-- the mouse on the floating button: its plus opens; the arms shown, by their tracking's name
local function hover()
    local f = floatBtn()
    assert(f:IsShown(), "the floating button isn't shown")
    f.scripts.OnEnter(f)
    local out = {}
    for _, a in ipairs(f.arms) do
        if a:IsShown() then out[a.entry.name] = a end
    end
    return out
end
-- a click on a tracking of the plus
local function pick(name)
    local a = hover()[name]
    assert(a, "no arm: " .. name)
    a.scripts.OnClick(a, "LeftButton")
end
local function tipHas(text)
    for _, line in ipairs(GameTooltip.lines) do
        if line:find(text, 1, true) then return true end
    end
    return false
end
-- the setting "outside dungeons and raids too" on, from the login: for the tests in the open world
local function everywhere() load({ floatEverywhere = true }) end

test("floating button: by default only in dungeons and raids: hidden outside, shown inside", function()
    local f = floatBtn()
    assert(f and not f:IsShown(), "shown outside")
    enter(RUINS)
    assert(f:IsShown(), "not shown in the dungeon")
    enter(nil)
    assert(not f:IsShown(), "still shown after leaving")
end)

test("floating button: outside too: shown from the login, its icon the tracking on, at its first place", function()
    everywhere()
    local f = floatBtn()
    assert(f and f:IsShown(), "no floating button")
    assert(f.icon.texture == 133939, tostring(f.icon.texture)) -- Find Herbs
    local p = f.point -- the middle, a little under the character: away from the quest tracker on the right
    assert(p[1] == "CENTER" and p[2] == UIParent and p[3] == "CENTER" and p[4] == 0 and p[5] < 0,
        "not at its first place")
end)

test("floating button: the window's check box shows it outside dungeons and raids too, and hides it again", function()
    SlashCmdList.TRACKBYTARGET("")
    click(check("Outside dungeons and raids too"))
    assert(floatBtn():IsShown() and TrackByTargetDB.floatEverywhere == true)
    click(check("Outside dungeons and raids too"))
    assert(not floatBtn():IsShown() and TrackByTargetDB.floatEverywhere == false)
end)

test("floating button: hover opens a plus of the trackings: gathering on the left, the rest round it", function()
    everywhere()
    local arms = hover()
    local names = {}
    for name in pairs(arms) do names[#names + 1] = name end
    table.sort(names)
    -- not the town's or the map's (Flight Master, Mailbox, Track Quest POIs)
    assert(table.concat(names, ", ") == "Find Herbs, Find Minerals, Track Beasts, Track Hidden, Track Humanoids, "
        .. "Track Mechanicals, Track Undead", table.concat(names, ", "))
    local function at(name)
        local p = arms[name].point
        return p[4], p[5]
    end
    local x, y = at("Find Herbs")
    assert(x < 0 and y == 0, "Find Herbs not on the left arm")
    assert(at("Find Minerals") < x, "Find Minerals not further out on the left arm")
    -- the creature types in the window's order, round the other arms: up, right, down, then up again
    x, y = at("Track Beasts")
    assert(x == 0 and y > 0, "Track Beasts not up")
    x, y = at("Track Undead")
    assert(x > 0 and y == 0, "Track Undead not right")
    x, y = at("Track Humanoids")
    assert(x == 0 and y < 0, "Track Humanoids not down")
    local hx, hy = at("Track Hidden")
    assert(hx == 0 and hy > select(2, at("Track Beasts")), "Track Hidden not further up")
    assert(arms["Find Herbs"].entry.active and not arms["Track Undead"].entry.active)
end)

test("floating button: a click turns the tracking on; it is your pick, so it stays after the fight", function()
    everywhere()
    pick("Track Undead")
    assert(active() == "Track Undead", active())
    assert(logHas("Track Undead."), said())
    assert(floatBtn().icon.texture == 136142, "the icon isn't the new tracking")
    assert(hover()["Track Undead"].entry.active, "the plus doesn't show it on")
    target({ type = "Undead", hostile = true })
    killTarget()
    target(nil)
    assert(active() == "Track Undead", active())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Track Undead (floating button)"), said())
end)

test("floating button: picked while the addon waits to see the place's switch: no other try over it", function()
    useTimers()
    TrackByTargetDB.dungeons[2999] = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }
    state.ignore = true
    enter(RUINS)
    wait(2.2) -- the place's try: the game does nothing
    state.ignore = false
    pick("Track Hidden")
    wait(10)
    assert(active() == "Track Hidden" and state.sets == 2, active())
    assert(not logHas("didn't turn on"), said())
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: Track Undead not on: you picked another first"), said())
end)

test("floating button: a click on the tracking already on does nothing", function()
    everywhere()
    pick("Find Herbs")
    assert(state.sets == 0 and #printed == 0, said())
end)

test("floating button: in combat, dead or in Feign Death a click says why and changes nothing", function()
    everywhere()
    state.combat = true
    pick("Track Undead")
    assert(logHas("Tracking can't be changed in combat."), said())
    state.combat, state.playerDead = false, true
    pick("Track Undead")
    assert(logHas("Tracking can't be changed while you are dead."), said())
    state.playerDead, state.feign = false, true
    pick("Track Undead")
    assert(logHas("Not during Feign Death"), said())
    assert(state.sets == 0 and active() == "Find Herbs", active())
end)

test("floating button: chat messages off: no message for the switch", function()
    everywhere()
    TrackByTargetDB.announce = false
    pick("Track Undead")
    assert(active() == "Track Undead" and #printed == 0, said())
end)

test("floating button: a tracking's tooltip says what a click does, or why not now", function()
    everywhere()
    local a = hover()["Track Undead"]
    a.scripts.OnEnter(a)
    local title = rawget(GameTooltip, "text") -- the fake tooltip's SetText
    assert(title == "Track Undead" and tipHas("Click: turn it on"), tostring(title))
    state.combat = true
    a.scripts.OnEnter(a)
    assert(tipHas("Tracking can't be changed in combat."), table.concat(GameTooltip.lines, " | "))
    local herbs = hover()["Find Herbs"]
    herbs.scripts.OnEnter(herbs)
    assert(tipHas("On now."), table.concat(GameTooltip.lines, " | "))
end)

test("floating button: in a dungeon your pick is remembered, as one in the menu", function()
    enter(RUINS)
    pick("Track Undead")
    assert(TrackByTargetDB.dungeons[2999] and TrackByTargetDB.dungeons[2999].name == "Track Undead")
    assert(logHas("Ruins of Lordaeron: Track Undead remembered."), said())
    enter(nil)
    assert(active() == "Find Herbs", active()) -- the way back, as after a pick in the menu
end)

test("floating button: picked in the first seconds in a dungeon, it wins over the one remembered", function()
    useTimers()
    load(nil)
    TrackByTargetDB.dungeons[2999] = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }
    enter(RUINS)
    pick("Track Humanoids")
    wait(2.2)
    wait(1.5)
    assert(active() == "Track Humanoids", active())
    assert(TrackByTargetDB.dungeons[2999].name == "Track Humanoids")
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("dungeon, on coming in: you picked Track Humanoids on the floating button"), said())
end)

test("floating button: picked in a dungeon without Improved Tracking, it stays with a spec with it", function()
    TrackByTargetDB.dungeons[2999] = { spellID = 19884, name = "Track Undead", zone = "Ruins of Lordaeron" }
    state.talentRank = 0
    talentsChanged()
    enter(RUINS)
    pick("Track Humanoids")
    assert(TrackByTargetDB.dungeons[2999].name == "Track Humanoids", TrackByTargetDB.dungeons[2999].name)
    state.talentRank = 5
    talentsChanged()
    assert(active() == "Track Humanoids", active())
end)

test("floating button: the plus closes a moment after the mouse leaves it, not while it is on an arm", function()
    useTimers()
    load({ floatEverywhere = true })
    local f = floatBtn()
    local a = hover()["Track Beasts"]
    f.scripts.OnLeave(f)
    a.mouseOver = true -- the mouse crossed on to an arm
    a.scripts.OnEnter(a)
    wait(0.5)
    assert(a:IsShown(), "closed with the mouse on an arm")
    a.mouseOver = false
    a.scripts.OnLeave(a)
    wait(0.5)
    assert(not a:IsShown(), "still open")
end)

test("floating button: a character with no tracking: hover opens nothing, its tooltip says so", function()
    everywhere()
    tracking ={ { name = "Flight Master", spellID = nil, active = false, other = true } }
    assert(next(hover()) == nil, "an arm shown")
    assert(tipHas("This character has no tracking to pick."), table.concat(GameTooltip.lines, " | "))
end)

test("floating button: dragged without Shift it stays put", function()
    everywhere()
    local f = floatBtn()
    local before = f.point
    f.scripts.OnDragStart(f)
    f.scripts.OnDragStop(f)
    assert(TrackByTargetDB.floatPos == nil and f.point == before, "moved without Shift")
end)

test("floating button: Shift+drag moves it; its place is saved and kept next session", function()
    everywhere()
    local f = floatBtn()
    state.shift = true
    f.scripts.OnDragStart(f)
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 500) -- where the game put it
    f.scripts.OnDragStop(f)
    local p = TrackByTargetDB.floatPos
    assert(p and p[1] == "TOPLEFT" and p[2] == "BOTTOMLEFT" and p[3] == 300 and p[4] == 500, "not saved")
    load(TrackByTargetDB)
    p = floatBtn().point
    assert(p[1] == "TOPLEFT" and p[2] == UIParent and p[3] == "BOTTOMLEFT" and p[4] == 300 and p[5] == 500)
    load({ floatPos = { "nonsense" } }) -- a broken saved place: the first one
    assert(TrackByTargetDB.floatPos == nil and floatBtn().point[1] == "CENTER")
end)

test("floating button: /autotrack button turns it off, also next session; the window's check box on again", function()
    enter(RUINS)
    SlashCmdList.TRACKBYTARGET("button")
    assert(not floatBtn():IsShown() and TrackByTargetDB.floatHide == true)
    assert(logHas("floating button off."), said())
    load(TrackByTargetDB)
    enter(RUINS)
    assert(not floatBtn():IsShown(), "shown again")
    SlashCmdList.TRACKBYTARGET("")
    click(check("Floating button"))
    assert(floatBtn():IsShown() and TrackByTargetDB.floatHide == false)
end)

test("floating button: turned on outside a dungeon, /autotrack button says where it shows", function()
    TrackByTargetDB.floatHide = true
    SlashCmdList.TRACKBYTARGET("button")
    assert(not floatBtn():IsShown() and TrackByTargetDB.floatHide == false)
    assert(logHas("floating button on: it shows in dungeons and raids."), said())
end)

------------------------------------------------------------------------------------------------ window
test("/autotrack opens the window, a second time closes it; Escape closes it", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(win() and win():IsShown(), "window not shown")
    local escapes = false
    for _, name in ipairs(UISpecialFrames) do if name == "TrackByTargetFrame" then escapes = true end end
    assert(escapes, "Escape doesn't close it")
    SlashCmdList.TRACKBYTARGET("")
    assert(not win():IsShown())
end)

------------------------------------------------------------------------------------------------ welcome
local function welcomeWin() return rawget(_G, "TrackByTargetWelcome") end

test("first login: the welcome window says what the addon does; once, not again next session", function()
    assert(welcomeWin() and welcomeWin():IsShown(), "no welcome window")
    assert(shownText("TARGET AN ENEMY") and shownText("AFTER THE FIGHT") and shownText("HOW TO USE IT"),
        "a part is missing")
    -- the dungeons: what you must do, in steps
    assert(shownText("IN DUNGEONS AND RAIDS YOU PICK THE TRACKING, ONCE"), "no dungeon part")
    assert(shownText("1.|r  |cffffffffInside, open the minimap's tracking menu and turn on the tracking you want")
        and shownText("Each time you come in, it goes on by itself.") and shownText("pick once in each wing"),
        "the dungeon steps are missing")
    -- in the card, in its orange: DungeonNav, for it all to work
    assert(shownText("|cffffa31fFor it all to work, install the DungeonNav addon|r (Dungeon Maps Navigation)"),
        "no word of DungeonNav")
    assert(TrackByTargetDB.welcome == 2)
    assert(#printed == 0, said()) -- a window, not chat
    load(TrackByTargetDB) -- the next session
    assert(welcomeWin() == nil, "shown again")
end)

test("welcome: saved settings from before it (1.1) get it once too", function()
    load({ auto = true, after = "before" })
    assert(welcomeWin() and welcomeWin():IsShown(), "no welcome window")
end)

test("welcome: seen before DungeonNav was in it (1.4): once again", function()
    load({ auto = true, after = "before", welcome = 1 })
    assert(welcomeWin() and welcomeWin():IsShown(), "no welcome window")
    load(TrackByTargetDB)
    assert(welcomeWin() == nil, "shown again")
end)

test("welcome: a moment after the login, and not in a fight", function()
    useTimers()
    state.combat = true
    load(nil)
    assert(welcomeWin() == nil, "at once")
    wait(3)
    assert(welcomeWin() == nil, "in the fight")
    state.combat = false
    fire("PLAYER_REGEN_ENABLED")
    assert(welcomeWin() and welcomeWin():IsShown(), "not after the fight")
end)

test("welcome: Got it closes it, Settings opens the settings; /autotrack welcome and How it works open it again", function()
    click(button("Got it"))
    assert(not welcomeWin():IsShown())
    SlashCmdList.TRACKBYTARGET("welcome")
    assert(welcomeWin():IsShown())
    click(button("Settings"))
    assert(not welcomeWin():IsShown() and win():IsShown())
    click(button("How it works"))
    assert(welcomeWin():IsShown())
    SlashCmdList.TRACKBYTARGET("help")
    assert(logHas("/autotrack welcome - what the addon does and how to use it"), said())
end)

test("welcome: says what stops the addon for this character (automatic off, the talent, TheSentenced)", function()
    assert(not shownText("Improved Tracking isn't taken") and not shownText("Automatyczne"), "a note with nothing wrong")
    state.talentRank = 0
    talentsChanged()
    state.addons = { TheSentenced = true }
    rawset(_G, "TheSentencedDB", {})
    SlashCmdList.TRACKBYTARGET("welcome")
    assert(shownText("Improved Tracking isn't taken: automatic switching waits for it."), "no talent note")
    assert(shownText("In battlegrounds Track Humanoids goes on without it."), "no battlegrounds' note")
    assert(shownText("TheSentenced's |cffffffffAutomatyczne tropienie|r is on"), "no TheSentenced note")
    TrackByTargetDB.auto = false
    SlashCmdList.TRACKBYTARGET("welcome")
    assert(shownText("Automatic switching is off"), "no automatic note")
    rawset(_G, "TheSentencedDB", nil)
end)

test("the window shows the tracking, the target and the way back", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(shownText("tracking now: |cffffffffFind Herbs|r"), "no tracking line")
    target({ type = "Beast", hostile = true })
    local s = shownText("tracking now:")
    assert(s:find("Automatic: |cff5ad75aon", 1, true) and s:find("Track Beasts", 1, true), s)
    local t = shownText("Target:")
    assert(t:find("Beast|r, enemy", 1, true) and t:find("after the fight: |cffffffffFind Herbs", 1, true), t)
end)

test("the town's and the map's trackings (Mailbox, Track Quest POIs) are not listed", function()
    SlashCmdList.TRACKBYTARGET("")
    local s = shownText("tracking now:")
    assert(s:find("tracking now: |cffffffffFind Herbs|r", 1, true), s)
    assert(not s:find("Mailbox", 1, true) and not s:find("Quest POIs", 1, true), s)
    mmButton().scripts.OnEnter(mmButton())
    local all = table.concat(GameTooltip.lines, " | ")
    assert(not all:find("Mailbox", 1, true), all)
end)

test("a client without tracking types: the spell ID decides what is listed", function()
    state.noType = true
    SlashCmdList.TRACKBYTARGET("")
    local s = shownText("tracking now:")
    assert(s:find("tracking now: |cffffffffFind Herbs|r", 1, true), s)
end)

test("/autotrack info prints the talent node and the trackings that are on", function()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Improved Tracking: yes (1 talent node with spell 24293, config 1):"), table.concat(printed, " | "))
    assert(logHas("  node 101: ranksPurchased 5, activeRank nil, currentRank nil, maxRanks 5, isVisible nil"),
        table.concat(printed, " | "))
    assert(logHas("on: Find Herbs (type spell, subType 1, spell 2383)"), table.concat(printed, " | "))
    assert(logHas("on: Mailbox (type other, subType 2, spell nil) - not listed"), table.concat(printed, " | "))
    state.talentRank = nil
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Improved Tracking: unknown (no talent node with spell 24293)."), table.concat(printed, " | "))
end)

test("/autotrack info says what the game shows of the target and what switching does now", function()
    local function info()
        resetLog()
        SlashCmdList.TRACKBYTARGET("info")
        return table.concat(printed, " | ")
    end
    local log = info()
    assert(logHas("target: none"), log)
    assert(logHas("automatic switching now: nothing - no living enemy in target"), log)
    state.target = { type = "Beast", hostile = true } -- no event: the switch hasn't happened yet
    log = info()
    assert(logHas("target: type Beast (id 1), dead false, enemy true; you: in combat false"), log)
    assert(logHas("automatic switching now: turns on Track Beasts."), log)
    state.combat = true
    log = info()
    assert(logHas("you: in combat true"), log)
    assert(logHas("automatic switching now: nothing now - in combat it waits until the fight is over."), log)
    state.combat = false
    fire("PLAYER_TARGET_CHANGED")
    log = info()
    assert(logHas("automatic switching now: nothing - Track Beasts is already active."), log)
    state.target = { type = "Critter", hostile = true }
    log = info()
    assert(logHas("automatic switching now: nothing - No tracking for creature type: Critter."), log)
    state.talentRank = 0
    talentsChanged()
    log = info()
    assert(logHas("automatic switching now: nothing - it waits for the Improved Tracking talent."), log)
end)

test("/autotrack info: where the type is hidden it says so; the probes of 1.2.0's testing are gone", function()
    state.secret = "Humanoid"
    state.target = { type = "Humanoid", hostile = true }
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("target: type hidden (id 7)"), said())
    assert(not logHas("other sources") and not logHas("tooltip lines") and not logHas("part: "), said())
end)

test("the game hides whether the target is a living enemy: nothing changes, not even the way back", function()
    target({ type = "Beast", hostile = true })
    assert(active() == "Track Beasts", active())
    state.secret = true -- UnitExists, UnitCanAttack, UnitIsDead: hidden
    target({ type = "Beast", hostile = true, dead = true })
    assert(active() == "Track Beasts", active())
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    local log = table.concat(printed, " | ")
    assert(logHas("target: type Beast (id 1), dead hidden, enemy hidden"), log)
    assert(logHas("automatic switching now: nothing - the game hides whether the target is a living enemy."), log)
    state.secret = nil
    fire("PLAYER_TARGET_CHANGED")
    assert(active() == "Find Herbs", active())
end)

test("window: the Humanoid check box turns automatic Track Humanoids off", function()
    SlashCmdList.TRACKBYTARGET("")
    local cb = check("|cffffffffHumanoid|r") -- the creature type's box, not the battlegrounds' one
    assert(cb.checked, "a type starts on")
    click(cb)
    assert(TrackByTargetDB.skip[7] == true)
    target({ type = "Humanoid", hostile = true })
    assert(state.sets == 0)
    click(cb)
    assert(TrackByTargetDB.skip[7] == nil)
end)

test("window: a tracking the character knows is green, one it doesn't is gray", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(check("Beast").Text.text:find("|cff5ad75aTrack Beasts", 1, true), check("Beast").Text.text)
    assert(check("Giant").Text.text:find("|cff8c8c8cTrack Giants", 1, true), check("Giant").Text.text)
end)

test("window: the after-the-fight choices work as one choice", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(check("Back to the gathering").checked and not check("Stay on").checked)
    click(check("Find Minerals"))
    assert(TrackByTargetDB.after == "minerals")
    assert(check("Find Minerals").checked and not check("Back to the gathering").checked)
    click(check("Find Minerals")) -- a second click keeps it
    assert(TrackByTargetDB.after == "minerals" and check("Find Minerals").checked)
end)

test("window: gathering this character doesn't know says so", function()
    without("Find Minerals")
    SlashCmdList.TRACKBYTARGET("")
    assert(check("Find Minerals").Text.text:find("doesn't know it", 1, true))
    assert(not check("Find Herbs").Text.text:find("doesn't know it", 1, true))
end)

test("window: switching and chat check boxes", function()
    SlashCmdList.TRACKBYTARGET("")
    click(check("Switch when you target"))
    assert(TrackByTargetDB.auto == false)
    click(check("Chat message"))
    assert(TrackByTargetDB.announce == false)
    assert(#printed == 0, "the window's check boxes write nothing in chat")
end)

test("window: Track target now works on a friendly target", function()
    SlashCmdList.TRACKBYTARGET("")
    state.target = { type = "Humanoid", hostile = false }
    local btn
    for _, f in ipairs(frames) do if f.text == "Track target now" then btn = f end end
    assert(btn, "no Track target now button")
    click(btn)
    assert(active() == "Track Humanoids", active())
end)

------------------------------------------------------------------------------------------------ minimap button
test("minimap button: left-click opens and closes the window", function()
    local b = mmButton()
    assert(b and b:GetParent() == Minimap and b:IsShown())
    click(b, "LeftButton")
    assert(win():IsShown())
    click(b, "LeftButton")
    assert(not win():IsShown())
end)

test("minimap button: right-click turns automatic off, the icon goes gray", function()
    local b = mmButton()
    assert(b.icon.desaturated == false)
    click(b, "RightButton")
    assert(TrackByTargetDB.auto == false and b.icon.desaturated == true)
    assert(logHas("Automatic switching:"))
end)

test("minimap button: drag moves it round the map and the place is saved", function()
    local b = mmButton()
    b.scripts.OnDragStart(b)
    b.scripts.OnUpdate(b)
    b.scripts.OnDragStop(b)
    assert(math.abs(TrackByTargetDB.minimapAngle - 26.565) < 0.01, TrackByTargetDB.minimapAngle)
end)

test("minimap button: tooltip says automatic, tracking now and after a fight", function()
    local b = mmButton()
    b.scripts.OnEnter(b)
    local all = table.concat(GameTooltip.lines, " | ")
    assert(all:find("Automatic: on", 1, true) and all:find("Tracking now: Find Herbs", 1, true), all)
    assert(all:find("After a fight: back to the gathering before", 1, true), all)
end)

test("/autotrack minimap and the window's check box hide and show the button", function()
    local b = mmButton()
    SlashCmdList.TRACKBYTARGET("minimap")
    assert(TrackByTargetDB.minimapHide == true and not b:IsShown())
    SlashCmdList.TRACKBYTARGET("")
    local cb = check("Minimap button")
    assert(not cb.checked)
    click(cb)
    assert(TrackByTargetDB.minimapHide == false and b:IsShown())
end)

test("a hidden button stays hidden after a reload", function()
    load({ minimapHide = true })
    assert(not mmButton():IsShown())
end)

test("addon menu (compartment): left-click opens the window, right-click toggles automatic", function()
    TrackByTarget_OnCompartmentClick("TrackByTarget", "LeftButton")
    assert(win():IsShown())
    TrackByTarget_OnCompartmentClick("TrackByTarget", "RightButton")
    assert(TrackByTargetDB.auto == false)
end)

realPrint(("\n%d passed, %d failed"):format(passed, failed))
exit(failed == 0 and 0 or 1)
