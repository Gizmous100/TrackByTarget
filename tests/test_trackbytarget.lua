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
    f.kind, f.template = kind, template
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
        { name = "Find Herbs", spellID = 2383, active = true },
        { name = "Find Minerals", spellID = 2580, active = false },
        { name = "Track Beasts", spellID = 1494, active = false },
        { name = "Track Humanoids", spellID = 19883, active = false },
        { name = "Track Undead", spellID = 19884, active = false },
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
        return { name = t.name, spellID = t.spellID, active = t.active, type = kind, subType = t.other and 2 or 1 }
    end,
    -- one tracking at a time, as in Classic
    SetTracking = function(i, on)
        if state.combat or state.refuse then error("ADDON_ACTION_BLOCKED") end
        for _, t in ipairs(tracking) do if not t.other then t.active = false end end
        tracking[i].active = on
        state.sets = state.sets + 1
    end,
}

-- The talent tree: one tree, two nodes. Node 100: Humanoid Slaying (another talent), node 101: Improved Tracking.
-- An entry's definition has the entry's ID.
local TALENT_SPELLS = { [1000] = 19151, [1001] = 24293 }
local realTraits = {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetTreeNodes = function() return { 100, 101 } end,
    GetNodeInfo = function(_, nodeID)
        if nodeID == 100 then return { entryIDs = { 1000 }, ranksPurchased = 1, maxRanks = 1 } end
        if state.talentRank == nil then return { entryIDs = {} } end
        return { entryIDs = { 1001 }, ranksPurchased = state.talentRank, maxRanks = 5 }
    end,
    GetEntryInfo = function(_, entryID) return { definitionID = entryID } end,
    GetDefinitionInfo = function(defID) return { spellID = TALENT_SPELLS[defID] } end,
}
C_Traits = realTraits
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
function UnitClass() return "Hunter", state.class end

-- the talents changed: the addon reads them again
local function talentsChanged() fire("TRAIT_CONFIG_UPDATED") end

function InCombatLockdown() return state.combat end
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

local function load(savedDB)
    frames, objects = {}, {}
    TrackByTargetDB = savedDB
    UIParent, Minimap, GameTooltip, ChatFontNormal = newObj(), newObj(), newObj(), newObj()
    Minimap.w, Minimap.h = 140, 140
    UISpecialFrames = {}
    -- each load must define them again
    for _, g in ipairs({ "TrackByTarget_Now", "TrackByTarget_OnCompartmentClick", "TrackByTargetFrame",
        "TrackByTargetMinimapButton" }) do rawset(_G, g, nil) end
    local ns = {}
    for _, file in ipairs(FILES) do assert(loadfile(addonDir .. "/" .. file))("TrackByTarget", ns) end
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

test("'before' with no gathering on before: the creature tracking stays", function()
    tracking[indexOf("Find Herbs")].active = false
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

------------------------------------------------------------------------------------------------ window
test("/autotrack opens the window, a second time closes it; Escape closes it", function()
    SlashCmdList.TRACKBYTARGET("")
    assert(win() and win():IsShown(), "window not shown")
    assert(UISpecialFrames[1] == "TrackByTargetFrame")
    SlashCmdList.TRACKBYTARGET("")
    assert(not win():IsShown())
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
    assert(logHas("Improved Tracking: yes (talent node 101 in config 1: ranksPurchased 5, activeRank nil, "
        .. "currentRank nil, maxRanks 5)."), table.concat(printed, " | "))
    assert(logHas("on: Find Herbs (type spell, subType 1, spell 2383)"), table.concat(printed, " | "))
    assert(logHas("on: Mailbox (type other, subType 2, spell nil) - not listed"), table.concat(printed, " | "))
    state.talentRank = nil
    resetLog()
    SlashCmdList.TRACKBYTARGET("info")
    assert(logHas("Improved Tracking: unknown (no talent node with spell 24293)."), table.concat(printed, " | "))
end)

test("window: the Humanoid check box turns automatic Track Humanoids off", function()
    SlashCmdList.TRACKBYTARGET("")
    local cb = check("Humanoid")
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
