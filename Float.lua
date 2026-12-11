-- Track By Target: the floating button. Its icon is the tracking on now. Hover it and it opens into a plus: the
-- trackings this character knows round it, gathering on the left arm, the creature types (and the rest: Track
-- Hidden...) on the other three. A click on one turns it on, as the minimap's menu does: it stays after the fight,
-- and in a dungeon or raid it is remembered there. A click on the button opens the settings; dragging it with Shift
-- held moves it (its place is saved; without Shift it stays put, so a click can't move it by chance). It shows in
-- dungeons and raids, where you pick the tracking yourself; a check box in the window shows it everywhere.
-- /autotrack button, or the check box above that one, turns it off or on.
local _, ns = ...

local FB = {}
ns.FloatButton = FB

local ACCENT = { 0.2, 0.8, 1 }
local ICON = "Interface\\Icons\\Ability_Tracking" -- nothing on
local UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark" -- a tracking whose icon the game doesn't give
local SIZE = 36 -- the button
local ARM = 30 -- a tracking on an arm
local GAP = 4
local CLOSE_AFTER = 0.3 -- seconds after the mouse leaves the plus before it closes: time to cross a gap
-- { point, relativePoint, x, y } on the screen: the middle, a little under your character (on the right the quest
-- tracker covers it)
local DEFAULT_POS = { "CENTER", "CENTER", 0, -150 }
-- the arms, as { x, y } directions: gathering on the left one, the rest round the other three
local LEFT = { -1, 0 }
local OTHERS = { { 0, 1 }, { 1, 0 }, { 0, -1 } } -- up, right, down

local button
local arms = {} -- the buttons on the arms, made as needed; arm.entry: its tracking (from ns.Trackings)
local open = false
local moving = false -- a Shift+drag is on

-- a dark square with a thin edge and an icon, as the window's look
local function Square(f, size)
    f:SetSize(size, size)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.047, 0.055, 0.075, 0.95)
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.icon = icon
    f:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
end

-- A tooltip goes in the corner between the up and the right arm: it never covers a tracking.
local function TipAt(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("BOTTOMLEFT", button, "TOPRIGHT", GAP, GAP)
end

local function shownArms()
    local n = 0
    for _, a in ipairs(arms) do
        if a:IsShown() then n = n + 1 end
    end
    return n
end

local function ShowTip()
    if not GameTooltip then return end
    TipAt(button)
    GameTooltip:SetText("Track By Target", 1, 1, 1)
    local active = ns.ActiveNames()
    GameTooltip:AddDoubleLine("Tracking now", #active > 0 and table.concat(active, ", ") or "nothing",
        0.85, 0.85, 0.85, 1, 1, 1)
    if open and shownArms() == 0 then
        GameTooltip:AddLine("This character has no tracking to pick.", 1, 0.64, 0.12, true)
    else
        GameTooltip:AddLine("Click a tracking round it to turn it on.", 0.85, 0.85, 0.85, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: settings   ·   Shift+drag: move it", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("/autotrack button: hide it", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function ShowArmTip(arm)
    if not GameTooltip then return end
    local e = arm.entry
    TipAt(arm)
    GameTooltip:SetText(e.name, 1, 1, 1)
    local cant = ns.CantSwitch()
    if e.active then
        GameTooltip:AddLine("On now.", 0.35, 0.84, 0.35)
    elseif cant then
        GameTooltip:AddLine(cant, 1, 0.64, 0.12, true)
    else
        GameTooltip:AddLine("Click: turn it on. It stays after the fight; in a dungeon or raid it is remembered "
            .. "there.", 0.85, 0.85, 0.85, true)
    end
    GameTooltip:Show()
end

local function MouseOnPlus()
    if button:IsMouseOver() then return true end
    for _, a in ipairs(arms) do
        if a:IsShown() and a:IsMouseOver() then return true end
    end
    return false
end

local function Close()
    open = false
    for _, a in ipairs(arms) do a:Hide() end
end

-- the mouse left a part of the plus: it closes unless the mouse is on another part by then
local function CloseLater()
    if C_Timer and C_Timer.After then
        C_Timer.After(CLOSE_AFTER, function()
            if open and not MouseOnPlus() then Close() end
        end)
    else
        Close()
    end
end

local function Arm(i)
    if arms[i] then return arms[i] end
    local a = CreateFrame("Button", nil, button, "BackdropTemplate")
    Square(a, ARM)
    a:RegisterForClicks("LeftButtonUp")
    a:SetScript("OnClick", function(self) ns.PickTracking(self.entry.spellID, self.entry.name) end)
    a:SetScript("OnEnter", ShowArmTip)
    a:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        CloseLater()
    end)
    a:Hide()
    arms[i] = a
    return a
end

-- The arms, from what the tracking menu has now. The plus is kept whole on the screen as you drag the button.
local function Layout()
    local steps, others, n = {}, 0, 0
    for _, e in ipairs(ns.Trackings()) do
        local dir
        if e.gather then
            dir = LEFT
        else
            others = others + 1
            dir = OTHERS[(others - 1) % #OTHERS + 1]
        end
        steps[dir] = (steps[dir] or 0) + 1
        local d = SIZE / 2 + GAP + ARM / 2 + (steps[dir] - 1) * (ARM + GAP)
        n = n + 1
        local a = Arm(n)
        a.entry = e
        a:ClearAllPoints()
        a:SetPoint("CENTER", button, "CENTER", dir[1] * d, dir[2] * d)
        a.icon:SetTexture(e.texture or UNKNOWN)
        if e.active then
            a:SetBackdropBorderColor(0.35, 0.84, 0.35, 1)
        else
            a:SetBackdropBorderColor(0.3, 0.3, 0.35, 0.9)
        end
        a:Show()
        if GameTooltip and GameTooltip:IsOwned(a) then ShowArmTip(a) end
    end
    for i = n + 1, #arms do arms[i]:Hide() end
    local function reach(dir) return steps[dir] and steps[dir] * (ARM + GAP) or 0 end
    button:SetClampRectInsets(-reach(LEFT), reach(OTHERS[2]), reach(OTHERS[1]), -reach(OTHERS[3]))
end

local function Place()
    local p = ns.db.floatPos or DEFAULT_POS
    button:ClearAllPoints()
    button:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

function FB.Init()
    if button or not UIParent then return end
    local b = CreateFrame("Button", "TrackByTargetFloat", UIParent, "BackdropTemplate")
    button = b
    b.arms = arms
    Square(b, SIZE)
    b:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    b:SetFrameStrata("MEDIUM")
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForClicks("LeftButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function() if ns.UI then ns.UI.Toggle() end end)
    b:SetScript("OnEnter", function()
        open = true
        Layout()
        ShowTip()
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
        CloseLater()
    end)
    b:SetScript("OnDragStart", function(self)
        if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
        moving = true
        Close()
        if GameTooltip then GameTooltip:Hide() end
        self:StartMoving()
    end)
    b:SetScript("OnDragStop", function(self)
        if not moving then return end
        moving = false
        self:StopMovingOrSizing()
        if self.SetUserPlaced then self:SetUserPlaced(false) end -- the addon keeps its place, not the game
        local point, _, relativePoint, x, y = self:GetPoint()
        if point then ns.db.floatPos = { point, relativePoint, x, y } end
    end)
    Place()
    FB.Update()
end

-- Shown: on, and in a dungeon or raid (or everywhere, as the window says).
local function wanted()
    local db = ns.db
    return not db.floatHide and (db.floatEverywhere or ns.InInstance())
end

-- Shown or not, for the place you are in. Its icon: the tracking on now (a creature type's before gathering). Open,
-- the arms show what is on.
function FB.Update()
    if not button then return end
    if not wanted() then
        if GameTooltip and GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        for _, a in ipairs(arms) do
            if GameTooltip and GameTooltip:IsOwned(a) then GameTooltip:Hide() end
        end
        Close()
        button:Hide()
        return
    end
    button:Show()
    local on
    for _, e in ipairs(ns.Trackings()) do
        if e.active and (not on or (on.gather and not e.gather)) then on = e end
    end
    button.icon:SetTexture(on and (on.texture or UNKNOWN) or ICON)
    if open then Layout() end
    if GameTooltip and GameTooltip:IsOwned(button) then ShowTip() end
end

-- the check box in the window: on or off (where it shows: FB.Update)
function FB.SetShown(show)
    ns.db.floatHide = not show
    if not button then FB.Init() end
    ns.Changed()
end

-- /autotrack button
function FB.Toggle()
    FB.SetShown(ns.db.floatHide)
    if ns.db.floatHide then
        ns.Say("floating button off. |cffffffff/autotrack button|r turns it on again.")
    elseif ns.db.floatEverywhere or ns.InInstance() then
        ns.Say("floating button on.")
    else
        ns.Say("floating button on: it shows in dungeons and raids. A check box in the window shows it everywhere.")
    end
end
