-- Track By Target: the settings window (/autotrack, the minimap button). It looks like Addon Overlap's window: a dark
-- field with a thin blue edge, blue section titles, each group of options in a card with a blue stripe.
local _, ns = ...

local UI = {}
ns.UI = UI

local W = 580
local ACCENT = { 0.2, 0.8, 1 }
local GRAY = "|cff8c8c8c"
local GREEN = "|cff5ad75a"
local ORANGE = "|cffffa31f"
local RED = "|cffff5c5c"
local frame, statusFS
local checks = {} -- every check box: { cb, fs, get, text } (text: a function when the label changes)

------------------------------------------------------------------------------------------------ fonts
-- The chat font, one size scale for the window: 13 small, 14 body, 16 section, 20 title.
local fonts = {}
local function FontFile()
    local file = ChatFontNormal and ChatFontNormal:GetFont()
    return file or "Fonts\\ARIALN.TTF"
end

local function Font(name, size, r, g, b)
    local fo = fonts[name]
    if fo then return fo end
    fo = CreateFont("TrackByTargetFont" .. name)
    fo:SetFont(FontFile(), size, "")
    fo:SetTextColor(r, g, b)
    fo:SetShadowColor(0, 0, 0, 1)
    fo:SetShadowOffset(1, -1)
    fonts[name] = fo
    return fo
end

local FONT = {
    Title = function() return Font("Title", 20, ACCENT[1], ACCENT[2], ACCENT[3]) end,
    Section = function() return Font("Section", 16, ACCENT[1], ACCENT[2], ACCENT[3]) end,
    Body = function() return Font("Body", 14, 0.92, 0.92, 0.92) end,
    Small = function() return Font("Small", 13, 0.72, 0.72, 0.72) end,
    -- the one thing the player must do: the welcome window's dungeon card
    Hot = function() return Font("Hot", 16, 1, 0.64, 0.12) end,
}

------------------------------------------------------------------------------------------------ parts
local function MakeButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetNormalFontObject(Font("Btn", 13, 1, 0.82, 0))
    b:SetHighlightFontObject(Font("BtnHi", 13, 1, 1, 1))
    b:SetDisabledFontObject(Font("BtnDis", 13, 0.5, 0.5, 0.5))
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Tip(owner, title, text)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:SetText(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, 0.85, 0.85, 0.85, true) end
    GameTooltip:Show()
end

-- A check box at x, y (from the window's top left). `get` reads the setting, `set` gets the new state. `text` is the
-- label, or a function giving it (refreshed with the window). `tip`: { title, text }, or a function giving them.
local function MakeCheck(x, y, text, tip, get, set)
    local cb = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    local fs = cb.Text or cb.text
    if not fs then fs = cb:CreateFontString(nil, "OVERLAY") end
    fs:SetFontObject(FONT.Body())
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    if tip then
        cb:SetScript("OnEnter", function(self)
            local t = type(tip) == "function" and tip() or tip
            Tip(self, t[1], t[2])
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    checks[#checks + 1] = { cb = cb, fs = fs, get = get, text = text }
    return cb
end

-- Two lines: automatic and what is tracked now; the target, and where the addon goes back after this fight.
-- The short, sure part first: a line too long for the window is cut at its end.
local function StatusText()
    local db = ns.db
    local active = ns.ActiveNames()
    local now = #active > 0 and ("|cffffffff%s|r"):format(table.concat(active, ", ")) or (GRAY .. "nothing|r")
    local auto = GREEN .. "on|r"
    if not db.auto then
        auto = RED .. "off|r"
    elseif not ns.Running() then
        auto = ORANGE .. "no Improved Tracking|r"
    end
    local target = GRAY .. "none|r"
    if UnitExists("target") then
        local ok, kind = pcall(UnitCreatureType, "target")
        if ok and not ns.Plain(kind) then
            kind = "type hidden by the game"
        elseif not (ok and type(kind) == "string") then
            kind = "no type"
        end
        local dead, enemy = UnitIsDead("target"), UnitCanAttack("player", "target")
        local state = "hidden"
        if ns.Plain(dead) and ns.Plain(enemy) then
            state = dead and "dead" or (enemy and "enemy" or "friendly")
        end
        target = ("|cffffffff%s|r, %s"):format(kind, state)
    end
    local line2 = "Target: " .. target
    local back = ns.BackName()
    if back then line2 = line2 .. ("   ·   after the fight: |cffffffff%s|r"):format(back) end
    return ("Automatic: %s   ·   tracking now: %s"):format(auto, now), line2
end

------------------------------------------------------------------------------------------------ window
local function Create()
    if frame then return frame end
    local f = CreateFrame("Frame", "TrackByTargetFrame", UIParent, "BackdropTemplate")
    frame = f
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.047, 0.055, 0.075, 0.97)
    f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    tinsert(UISpecialFrames, "TrackByTargetFrame")

    local title = f:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(FONT.Title())
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("Track By Target")
    local sub = f:CreateFontString(nil, "OVERLAY")
    sub:SetFontObject(FONT.Small())
    sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 10, 2)
    sub:SetText("tracking that follows your target")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- the state now: two lines of the whole width; each stays one line (cut at the end, never wrapped)
    local y = 50
    statusFS = {}
    for i = 1, 2 do
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(FONT.Body())
        fs:SetPoint("TOPLEFT", 18, -(y + (i - 1) * 20))
        fs:SetWidth(W - 36)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        statusFS[i] = fs
    end
    y = y + 46

    local function Section(text, subText)
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetFontObject(FONT.Section())
        fs:SetPoint("TOPLEFT", 18, -y)
        fs:SetText(text)
        y = y + 20
        local s = f:CreateFontString(nil, "OVERLAY")
        s:SetFontObject(FONT.Small())
        s:SetPoint("TOPLEFT", 18, -y)
        s:SetWidth(W - 36)
        s:SetJustifyH("LEFT")
        s:SetText(subText)
        y = y + s:GetStringHeight() + 6
        local line = f:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
        line:SetPoint("TOPLEFT", 18, -y)
        line:SetSize(W - 36, 1)
        y = y + 10
    end
    -- a card: a light field with the blue stripe on its left, round the rows between Start and End
    local cardTop
    local function CardStart()
        cardTop = y
        y = y + 8
    end
    local function CardEnd()
        y = y + 8
        local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        bg:SetColorTexture(1, 1, 1, 0.045)
        bg:SetPoint("TOPLEFT", 16, -cardTop)
        bg:SetSize(W - 32, y - cardTop)
        local stripe = f:CreateTexture(nil, "BORDER")
        stripe:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.9)
        stripe:SetPoint("TOPLEFT", 16, -cardTop)
        stripe:SetSize(3, y - cardTop)
        y = y + 16
    end
    local ROW = 28

    Section("SWITCHING", "What the addon does on its own, and how it tells you.")
    CardStart()
    MakeCheck(28, y, "Switch when you target a living enemy",
        { "Automatic switching", "On a new target that is a living enemy, turn on the tracking for its creature "
            .. "type. In combat it waits until the fight is over, and during Feign Death until you stand up (a "
            .. "tracking change would end it).\n\nAlso: right-click on the minimap button, /autotrack auto." },
        function() return ns.db.auto end, function(v) ns.Set("auto", v) end)
    y = y + ROW
    -- under it, pushed in: it narrows the one above
    MakeCheck(48, y,
        function()
            local t = ns.Talent()
            local s = GRAY .. "can't read it: no check|r"
            if t.state == "yes" then
                s = GREEN .. (t.max and ("taken (%d/%d)"):format(t.rank, t.max) or "taken") .. "|r"
            elseif t.state == "no" then
                s = RED .. "not taken|r"
            elseif t.state == "class" then
                s = GRAY .. "only hunters have it|r"
            end
            return "Only with the Improved Tracking talent   " .. s
        end,
        { "Improved Tracking", "Hunters: switch by itself only while the Improved Tracking talent (Survival) is "
            .. "taken. Other classes don't have it: this changes nothing for them. When the game doesn't show your "
            .. "talents, the addon switches as without this check.\n\nTrack target now works either way." },
        function() return ns.db.needTalent end, function(v) ns.Set("needTalent", v) end)
    y = y + ROW
    -- dungeons: no switching by target there (the game hides the type), the place's own tracking instead
    MakeCheck(48, y,
        function()
            local where, saved, count = ns.DungeonState()
            local s
            if where then
                s = saved and (GREEN .. "here: " .. saved .. "|r") or (GRAY .. "here: none yet|r")
            else
                s = GRAY .. (count == 1 and "1 place remembered" or (count .. " places remembered")) .. "|r"
            end
            return "Dungeons, raids, battlegrounds: their own tracking   " .. s
        end,
        { "Dungeons, raids and battlegrounds", "There the game hides the target's creature type from addons, so "
            .. "switching by target can't work. Instead: turn on a creature tracking in the minimap's tracking menu "
            .. "(or on the floating button), and the "
            .. "addon remembers it for that dungeon or raid and turns it on each time you come in, and again when "
            .. "you are alive after dying there. When you leave, "
            .. "it goes back as after a fight (below).\n\nA dungeon with wings (Dire Maul, Scarlet Monastery): "
            .. "each entrance keeps its own, known by where you went in.\n\nBattlegrounds and arenas: Track "
            .. "Humanoids goes on by itself, as the enemies are players. Pick another one there and it is "
            .. "remembered for that battleground.\n\n/autotrack forget: forget the tracking of the place you are in." },
        function() return ns.db.perDungeon end, function(v) ns.Set("perDungeon", v) end)
    y = y + ROW
    MakeCheck(28, y, "Chat message when the tracking changes", nil,
        function() return ns.db.announce end, function(v) ns.Set("announce", v) end)
    y = y + ROW
    MakeCheck(28, y, "Minimap button",
        { "Minimap button", "Left-click: this window. Right-click: automatic on or off. Drag: move it round the map." },
        function() return not ns.db.minimapHide end, function(v) ns.MinimapButton.SetShown(v) end)
    y = y + ROW
    MakeCheck(28, y, "Floating button: hover it to pick a tracking",
        { "Floating button", "In dungeons, raids and battlegrounds. Its icon is the tracking "
            .. "on now. Hover it and the trackings this character knows open round it in a plus: gathering on the "
            .. "left, the creature types on the other arms. A click on one turns it on, as the minimap's menu does: "
            .. "it stays after the fight, and in a dungeon or raid it is remembered there.\n\nClick the button: this "
            .. "window. Shift+drag it: move it.\n/autotrack button turns it off or on." },
        function() return not ns.db.floatHide end, function(v) ns.FloatButton.SetShown(v) end)
    y = y + ROW
    -- under it, pushed in: where it shows
    MakeCheck(48, y, "Outside dungeons and raids too",
        { "Floating button everywhere", "Show the floating button in the open world and in towns too, not only in "
            .. "dungeons, raids and battlegrounds." },
        function() return ns.db.floatEverywhere end, function(v) ns.Set("floatEverywhere", v) end)
    y = y + 24
    CardEnd()

    Section("CREATURE TYPES", "Which tracking it may turn on by itself. Gray: this character doesn't know it.")
    CardStart()
    local colW = math.floor((W - 56) / 2)
    for i, t in ipairs(ns.TYPES) do
        local row, col = (i - 1) % 4, math.floor((i - 1) / 4)
        MakeCheck(28 + col * colW, y + row * ROW,
            function()
                local known = ns.TrackingForType(t)
                return ("|cffffffff%s|r   %s%s|r"):format(t.name, known and GREEN or GRAY, known or t.track)
            end,
            function()
                local known = ns.TrackingForType(t)
                return { t.name, ("On a living %s enemy, turn on %s by itself.%s"):format(t.name:lower(),
                    known or t.track, known and "" or "\n\nThis character doesn't know that tracking.") }
            end,
            function() return not ns.db.skip[t.id] end, function(v) ns.SetType(t.id, v) end)
    end
    y = y + 3 * ROW + 24
    CardEnd()

    Section("AFTER THE FIGHT", "No living enemy in target, out of combat; and when you leave a dungeon or raid "
        .. "with its tracking on. After a fight only a tracking the addon turned on is changed back.")
    CardStart()
    -- { setting, label, tooltip, gathering: the label says when this character doesn't know it }
    local AFTER_ROWS = {
        { "keep", "Stay on the creature tracking", "The tracking for the last enemy stays on until the next one." },
        { "before", "Back to the gathering that was on before", "Find Herbs, Find Minerals or Find Treasure: the one "
            .. "that was on when the addon switched, or when you came into the dungeon. If none was on, the last one "
            .. "this character used." },
        { "herbs", "Find Herbs", "After every fight, turn on Find Herbs.", true },
        { "minerals", "Find Minerals", "After every fight, turn on Find Minerals.", true },
    }
    for i, r in ipairs(AFTER_ROWS) do
        local key, name, gather = r[1], r[2], r[4]
        local function label()
            if not gather or ns.GatherName(key) then return name end
            return name .. "   " .. GRAY .. "this character doesn't know it|r"
        end
        -- one choice of four: a click always picks this one (the window then checks only it)
        MakeCheck(28, y, label, { name, r[3] },
            function() return ns.db.after == key end, function() ns.Set("after", key) end)
        y = y + (i < #AFTER_ROWS and ROW or 24)
    end
    CardEnd()

    -- the foot: the chat commands on the left, the manual switch on the right
    local foot = f:CreateFontString(nil, "OVERLAY")
    foot:SetFontObject(FONT.Small())
    foot:SetPoint("TOPLEFT", 18, -(y + 1))
    foot:SetText("|cffffffff/autotrack help|r: all chat commands")
    local nowBtn = MakeButton(f, "Track target now", 150, function() ns.TrackNow() end)
    nowBtn:SetPoint("TOPRIGHT", -16, -(y - 4))
    nowBtn:SetScript("OnEnter", function(self)
        Tip(self, "Track target now", "Turns on the tracking for your target's type: friendly and dead targets "
            .. "too, and the types turned off above. It stays after the fight.\n\nAlso a key binding: Game Menu > "
            .. "Options > Keybindings > AddOns.")
    end)
    nowBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local howBtn = MakeButton(f, "How it works", 120, function() UI.ShowWelcome() end)
    howBtn:SetPoint("RIGHT", nowBtn, "LEFT", -8, 0)
    y = y + 20 + 14

    f:SetSize(W, y)
    f:SetScript("OnShow", function() UI.Refresh() end)
    f:Hide()
    return f
end

------------------------------------------------------------------------------------------------ refresh
function UI.Refresh()
    if not frame or not frame:IsShown() then return end
    local line1, line2 = StatusText()
    statusFS[1]:SetText(line1)
    statusFS[2]:SetText(line2)
    for _, c in ipairs(checks) do
        c.cb:SetChecked(c.get() and true or false)
        c.fs:SetText(type(c.text) == "function" and c.text() or c.text)
        -- the label is part of the box: a click on the text checks it too
        c.cb:SetHitRectInsets(0, -(math.ceil(c.fs:GetStringWidth() or 0) + 4), 0, 0)
    end
end

function UI.Show()
    Create()
    frame:Show()
    UI.Refresh()
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide() else UI.Show() end
end

------------------------------------------------------------------------------------------------ welcome
-- The first time the addon runs, and /autotrack welcome: what it does and how to use it, on one page. Under it, in
-- orange, what stops it for this character now (automatic off, the talent, another addon), when something does.
-- The dungeons' part is the one thing the player must do, so it stands out: an orange card, in steps, right after
-- the first part (a page is read from the top, and skimmed after that).
local welcome, welcomeNotes, welcomeTop
local WW = 560
local HOT = "|cffffa31f" -- the card's orange, for its step numbers

local WELCOME_PARTS = {
    { "TARGET AN ENEMY", "Target a living enemy and the addon turns on the tracking for its creature type: Track "
        .. "Beasts on a beast, Track Undead on an undead, and so on. In combat it waits until the fight is over, and "
        .. "during Feign Death until you stand up.\nHunters: only while the Improved Tracking talent (Survival) is "
        .. "taken. |cffffffff/autotrack talent|r turns that check off." },
    { "IN DUNGEONS AND RAIDS YOU PICK THE TRACKING, ONCE",
        "Inside, the game hides every target's creature type from addons, so no addon can switch by target there. "
        .. "Instead:\n"
        .. HOT .. "1.|r  |cffffffffInside, open the minimap's tracking menu and turn on the tracking you want|r "
        .. "(Track Undead, Track Humanoids...), or pick it on the floating button (below).\n"
        .. HOT .. "2.|r  The addon remembers it for that dungeon or raid. |cffffffffEach time you come in, it goes "
        .. "on by itself.|r\n"
        .. HOT .. "3.|r  When you leave, it goes back to your gathering.\n"
        .. "A dungeon with wings (Dire Maul, Scarlet Monastery): pick once in each wing. Each entrance keeps its "
        .. "own.", hot = true },
    { "AFTER THE FIGHT", "No living enemy in target and out of combat: back to the gathering that was on before, "
        .. "Find Herbs or Find Minerals. Only a tracking the addon turned on is changed back: one you pick yourself "
        .. "stays." },
    { "HOW TO USE IT", "Nothing to set up: it already works.\n"
        .. "|cffffffffMinimap button|r: left-click the settings, right-click automatic on or off.\n"
        .. "|cffffffffTrack target now|r (in the settings, or a key binding): any target, friendly or dead too. It "
        .. "stays after the fight.\n"
        .. "|cffffffffFloating button|r (in dungeons and raids; its icon: the tracking on now): hover it and the "
        .. "trackings open round it in a plus; click one to turn it on. Shift+drag it to move it. The settings can "
        .. "show it everywhere.\n"
        .. "|cffffffff/autotrack info|r: what the addon sees, when something doesn't switch." },
}

-- What stops the addon for this character now, a line each; "" when nothing does.
local function WelcomeNotes()
    local db, out = ns.db, {}
    if not db.auto then
        out[#out + 1] = "Automatic switching is off: right-click the minimap button, or |cffffffff/autotrack auto|r, "
            .. "turns it on."
    elseif db.needTalent and ns.Talent().state == "no" then
        out[#out + 1] = "Improved Tracking isn't taken: automatic switching waits for it. Take it (Survival), or "
            .. "turn the check off in the settings."
    end
    if ns.GatherForcer and ns.GatherForcer() then
        out[#out + 1] = "TheSentenced's |cffffffffAutomatyczne tropienie|r is on: every 15 seconds it turns Find "
            .. "Minerals or Find Herbs back on, over this addon's tracking. Turn it off in |cffffffff/ts ustawienia|r, "
            .. "Mapa."
    end
    return table.concat(out, "\n")
end

local function CreateWelcome()
    if welcome then return welcome end
    local f = CreateFrame("Frame", "TrackByTargetWelcome", UIParent, "BackdropTemplate")
    welcome = f
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.047, 0.055, 0.075, 0.97)
    f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    tinsert(UISpecialFrames, "TrackByTargetWelcome")

    local title = f:CreateFontString(nil, "OVERLAY")
    title:SetFontObject(FONT.Title())
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("Track By Target")
    local sub = f:CreateFontString(nil, "OVERLAY")
    sub:SetFontObject(FONT.Small())
    sub:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 10, 2)
    sub:SetText("what it does and how to use it")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    local y = 52
    for _, part in ipairs(WELCOME_PARTS) do
        -- a part: its title over a thin blue line; the hot one in an orange card instead, its text pushed in
        local top, x, w = y, 18, WW - 36
        if part.hot then
            x, w = 30, WW - 60
            y = y + 10
        end
        local head = f:CreateFontString(nil, "OVERLAY")
        head:SetFontObject(part.hot and FONT.Hot() or FONT.Section())
        head:SetPoint("TOPLEFT", x, -y)
        head:SetWidth(w)
        head:SetJustifyH("LEFT")
        head:SetText(part[1])
        y = y + math.max(22, math.ceil(head:GetStringHeight() or 0) + 6) -- a long title may take two lines
        if not part.hot then
            local line = f:CreateTexture(nil, "ARTWORK")
            line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
            line:SetPoint("TOPLEFT", x, -(y - 3))
            line:SetSize(w, 1)
        end
        local body = f:CreateFontString(nil, "OVERLAY")
        body:SetFontObject(FONT.Body())
        body:SetPoint("TOPLEFT", x, -(y + 2))
        body:SetWidth(w)
        body:SetJustifyH("LEFT")
        body:SetSpacing(part.hot and 4 or 2)
        -- in the card the explanation is dimmer, so its white words (what to do) stand out
        if part.hot then body:SetTextColor(0.76, 0.76, 0.76) end
        body:SetText(part[2])
        y = y + 2 + body:GetStringHeight()
        if part.hot then
            y = y + 12
            local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
            bg:SetColorTexture(1, 0.64, 0.12, 0.09)
            bg:SetPoint("TOPLEFT", 16, -top)
            bg:SetSize(WW - 32, y - top)
            local stripe = f:CreateTexture(nil, "BORDER")
            stripe:SetColorTexture(1, 0.64, 0.12, 0.9)
            stripe:SetPoint("TOPLEFT", 16, -top)
            stripe:SetSize(3, y - top)
        end
        y = y + 16
    end
    -- what stops it now: filled on each show, the window's height with it
    welcomeNotes = f:CreateFontString(nil, "OVERLAY")
    welcomeNotes:SetFontObject(FONT.Body())
    welcomeNotes:SetPoint("TOPLEFT", 18, -y)
    welcomeNotes:SetWidth(WW - 36)
    welcomeNotes:SetJustifyH("LEFT")
    welcomeNotes:SetSpacing(2)
    welcomeNotes:SetTextColor(1, 0.64, 0.12)
    welcomeTop = y

    local foot = f:CreateFontString(nil, "OVERLAY")
    foot:SetFontObject(FONT.Small())
    foot:SetPoint("BOTTOMLEFT", 18, 20)
    foot:SetText("|cffffffff/autotrack welcome|r: this page again")
    local ok = MakeButton(f, "Got it", 100, function() f:Hide() end)
    ok:SetPoint("BOTTOMRIGHT", -16, 14)
    local settings = MakeButton(f, "Settings", 110, function()
        f:Hide()
        UI.Show()
    end)
    settings:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    f:Hide()
    return f
end

function UI.ShowWelcome()
    CreateWelcome()
    local notes = WelcomeNotes()
    welcomeNotes:SetText(notes)
    local h = welcomeTop + (notes ~= "" and (welcomeNotes:GetStringHeight() + 16) or 0) + 46
    welcome:SetSize(WW, h)
    welcome:Show()
end

------------------------------------------------------------------------------------------------ dungeon reminder
-- Coming into a dungeon or raid with nothing remembered for it (TrackByTarget.lua says when): a panel at the top of
-- the screen says what to do, there and then. It lets clicks through, so it never stands in a fight's way. It goes
-- when a tracking is picked there, on leaving, after 20 seconds, or with Escape.
local reminder, reminderTitle, reminderText
local REMINDER_W = 440
local REMINDER_FOR = 20 -- seconds
local reminderShows = 0 -- a timer hides only the show it was set for

local function CreateReminder()
    if reminder then return reminder end
    local f = CreateFrame("Frame", "TrackByTargetReminder", UIParent, "BackdropTemplate")
    reminder = f
    f:SetPoint("TOP", 0, -150)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.047, 0.055, 0.075, 0.94)
    f:SetBackdropBorderColor(1, 0.64, 0.12, 0.9)
    tinsert(UISpecialFrames, "TrackByTargetReminder")

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\Ability_Tracking")
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", 14, -14)
    reminderTitle = f:CreateFontString(nil, "OVERLAY")
    reminderTitle:SetFontObject(FONT.Hot())
    reminderTitle:SetPoint("TOPLEFT", 62, -14)
    reminderTitle:SetWidth(REMINDER_W - 76)
    reminderTitle:SetJustifyH("LEFT")
    reminderText = f:CreateFontString(nil, "OVERLAY")
    reminderText:SetFontObject(FONT.Body())
    reminderText:SetPoint("TOPLEFT", reminderTitle, "BOTTOMLEFT", 0, -6)
    reminderText:SetWidth(REMINDER_W - 76)
    reminderText:SetJustifyH("LEFT")
    reminderText:SetSpacing(2)
    reminderText:SetTextColor(0.76, 0.76, 0.76) -- dimmer: its white words, what to do, stand out
    f:Hide()
    return f
end

function UI.ShowDungeonReminder(place)
    CreateReminder()
    reminderTitle:SetText(("%s: pick the tracking yourself"):format(place))
    reminderText:SetText("The game hides the target's type here. |cffffffffOpen the minimap's tracking menu and turn "
        .. "on the one you want|r, or pick it on the floating button: it is remembered, and goes on by itself each "
        .. "time you come in.")
    local h = 14 + math.ceil(reminderTitle:GetStringHeight() or 0) + 6 + math.ceil(reminderText:GetStringHeight() or 0)
        + 14
    reminder:SetSize(REMINDER_W, math.max(64, h))
    reminder:Show()
    reminderShows = reminderShows + 1
    local this = reminderShows
    if C_Timer and C_Timer.After then
        C_Timer.After(REMINDER_FOR, function()
            if reminderShows == this then reminder:Hide() end
        end)
    end
end

function UI.HideDungeonReminder()
    if reminder then reminder:Hide() end
end
