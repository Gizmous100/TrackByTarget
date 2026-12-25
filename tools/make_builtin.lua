-- Makes Data.lua, the addon's built-in places and bosses, from the author's own records: the SavedVariables file of
-- TrackByTarget (TrackByTargetDB). Run it before a release, with LuaJIT or Lua 5.1:
--   luajit tools/make_builtin.lua "<WoW>/WTF/Account/<ACCOUNT>/SavedVariables/TrackByTarget.lua" [out file]
-- The out file is Data.lua beside the .toc unless given. Not packaged (.pkgmeta ignores tools).
--
-- It keeps what helps a player who hasn't picked anything yet:
-- - each place's tracking (not the places in SKIP);
-- - the entrances and Dungeon Finder wings whose tracking isn't the place's;
-- - every boss, with the spot of its pull (DungeonNav's position). Also those with their place's tracking: a place's
--   entrances may differ (Stratholme's main gate Track Humanoids, its Service Entrance Track Undead), and the addon
--   switches nothing for a boss whose tracking is the one of the entrance you came in by.
-- All by creature type, not by spell: each class has its own spell for a type (a druid's Track Humanoids).
-- Nothing about the characters goes in: no names, no settings.
-- A place or boss of the built-in list so far (Data.lua beside the .toc) that the saved file doesn't hold stays as it
-- was: the addon keeps no record of yours that says the same as the built-in one (The Ravenian, pulled with Track
-- Undead, went out of 1.5.2's list that way). To take one out, put its place in SKIP.

-- A script for LuaJIT, not the game: io, os and loadfile are there.
---@diagnostic disable: undefined-global, undefined-field

-- Places left out: not dungeons everyone runs.
local SKIP = {
    [2959] = "City of Dalaran",
    [2974] = "Blackmaw Hold",
}

-- Bosses whose tracking in the saved file was the wrong one at the pull, by encounter ID: the creature type to use.
local TYPE_FIX = {
    [477] = 7, -- Archivist Galford, a living human: 1.5.2 had turned on Balnazzar's Track Undead before his pull
}

-- The creature tracking spells by type ID, as TrackByTarget.lua's TYPES has them.
local TYPE_OF_SPELL = {
    [1494] = 1, [19879] = 2, [19878] = 3, [5500] = 3, [19880] = 4, [19882] = 5, [19884] = 6, [5502] = 6,
    [19883] = 7, [5225] = 7,
}
local TYPE_NAMES = { "Beast", "Dragonkin", "Demon", "Elemental", "Giant", "Undead", "Humanoid" }

-- Dire Maul's portals, from Classic Era's AreaTrigger table (as OpenMap's Map/Dungeons.lua has them), in the addon's
-- door yards: x is UnitPosition's second value, y its first. An entrance within `radius` of one is that Dungeon Finder
-- wing too, for those it teleports in.
local PORTALS = {
    [429] = { radius = 35,
        { c = 1, x = 933.975, y = -3730.48, lfg = 33 }, -- East
        { c = 1, x = 771.193, y = -3981.58, lfg = 33 },
        { c = 1, x = 123.966, y = -4028.21, lfg = 33 },
        { c = 1, x = 1250.23, y = -3837.79, lfg = 35 }, -- West
        { c = 1, x = 1249.18, y = -3741.96, lfg = 35 },
        { c = 1, x = 1068.72, y = -3520.65, lfg = 37 }, -- North
    },
}

local svPath = arg[1]
if not svPath then
    io.stderr:write("Usage: luajit tools/make_builtin.lua <SavedVariables/TrackByTarget.lua> [out file]\n")
    os.exit(1)
end
local here = (arg[0]:match("^(.*)[/\\]") or ".")
local outPath = arg[2] or (here .. "/../Data.lua")

-- The saved file is data; it runs with nothing of this script in reach.
local chunk = assert(loadfile(svPath))
local env = {}
setfenv(chunk, env)
chunk()
local db = env.TrackByTargetDB
assert(type(db) == "table", "no TrackByTargetDB in " .. svPath)

local function typeOf(rec)
    if type(rec) ~= "table" then return end
    if rec.spellID and TYPE_OF_SPELL[rec.spellID] then return TYPE_OF_SPELL[rec.spellID] end
    if type(rec.name) == "string" then
        for id, n in ipairs(TYPE_NAMES) do
            if rec.name:find(n, 1, true) then return id end
        end
    end
end

local function round(v) return math.floor(v * 10 + 0.5) / 10 end
local function num(v) return (("%.1f"):format(round(v)):gsub("%.0$", "")) end
local function str(s) return ("%q"):format(s) end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

local function portalWing(place, door)
    local p = PORTALS[place]
    if not p then return end
    for _, portal in ipairs(p) do
        if portal.c == door.c and (portal.x - door.x) ^ 2 + (portal.y - door.y) ^ 2 <= p.radius ^ 2 then
            return portal.lfg
        end
    end
end

local places, bosses, notes = {}, {}, {}
for id, rec in pairs(type(db.dungeons) == "table" and db.dungeons or {}) do
    local t = typeOf(rec)
    if SKIP[id] then
        notes[#notes + 1] = ("left out: %s (%d)"):format(SKIP[id], id)
    elseif not t then
        notes[#notes + 1] = ("left out: place %d, no creature type in %s"):format(id, tostring(rec.name))
    else
        local p = { zone = rec.zone or ("instance " .. id), type = t, doors = {}, wings = {} }
        local wingTypes = {}
        for _, d in ipairs(type(rec.doors) == "table" and rec.doors or {}) do
            local dt = typeOf(d)
            if dt and dt ~= t and type(d.x) == "number" and type(d.y) == "number" and type(d.c) == "number" then
                p.doors[#p.doors + 1] = { c = d.c, x = d.x, y = d.y, type = dt }
                local lfg = portalWing(id, d)
                if lfg then
                    if wingTypes[lfg] and wingTypes[lfg] ~= dt then wingTypes[lfg] = false end -- two answers: none
                    if wingTypes[lfg] == nil then wingTypes[lfg] = dt end
                end
            end
        end
        for lfg, w in pairs(type(rec.wings) == "table" and rec.wings or {}) do
            local wt = typeOf(w)
            if wt and wt ~= t then wingTypes[lfg] = wt end -- the Dungeon Finder's own word counts first
        end
        for lfg, wt in pairs(wingTypes) do
            if wt then p.wings[lfg] = wt end
        end
        places[id] = p
    end
end

for id, b in pairs(type(db.bosses) == "table" and db.bosses or {}) do
    local t = typeOf(b)
    if TYPE_FIX[id] and t and t ~= TYPE_FIX[id] then
        notes[#notes + 1] = ("type fixed: %s, %s for %s"):format(tostring(b.boss), TYPE_NAMES[TYPE_FIX[id]],
            TYPE_NAMES[t])
    end
    t = t and TYPE_FIX[id] or t
    local place = type(b) == "table" and b.place
    if type(place) ~= "number" or not t or type(b.boss) ~= "string" then
        notes[#notes + 1] = ("left out: boss %s, not complete"):format(tostring(id))
    elseif SKIP[place] then
        notes[#notes + 1] = ("left out: %s (%s)"):format(b.boss, SKIP[place])
    else
        local pos = type(b.pos) == "table" and type(b.pos.x) == "number" and type(b.pos.y) == "number"
            and type(b.pos.z) == "number" and b.pos or nil
        bosses[id] = { boss = b.boss, place = place, zone = b.zone or (places[place] and places[place].zone), type = t,
            pos = pos }
    end
end

-- The built-in list so far: what the saved file doesn't hold stays; a boss of yours without a room gets the built-in
-- one's.
local baseChunk = loadfile(here .. "/../Data.lua")
local base = {}
if baseChunk then
    local ns = {}
    setfenv(baseChunk, {})
    baseChunk("TrackByTarget", ns)
    base = type(ns.BUILT_IN) == "table" and ns.BUILT_IN or {}
end
for id, p in pairs(type(base.dungeons) == "table" and base.dungeons or {}) do
    if not places[id] and not SKIP[id] then
        local doors, wings = {}, {}
        for _, d in ipairs(p.doors or {}) do doors[#doors + 1] = { c = d.c, x = d.x, y = d.y, type = d.type } end
        for lfg, wing in pairs(p.wings or {}) do wings[lfg] = wing.type end
        places[id] = { zone = p.zone, type = p.type, doors = doors, wings = wings }
        notes[#notes + 1] = ("kept from Data.lua: %s (%d)"):format(tostring(p.zone), id)
    end
end
for id, b in pairs(type(base.bosses) == "table" and base.bosses or {}) do
    local mine = bosses[id]
    if not mine and not SKIP[b.place] then
        bosses[id] = { boss = b.boss, place = b.place, zone = b.zone, type = b.type, pos = b.pos }
        notes[#notes + 1] = ("kept from Data.lua: %s (%s)"):format(tostring(b.boss), tostring(b.zone))
    elseif mine and not mine.pos and b.pos then
        mine.pos = b.pos
    end
end

local out = {}
local function w(line) out[#out + 1] = line end
w("-- Track By Target: the built-in places and bosses (TrackByTarget.lua reads them as ns.BUILT_IN). Made by")
w("-- tools/make_builtin.lua from the author's runs: run it again rather than change this by hand.")
w("-- type: the creature type (1 Beast, 2 Dragonkin, 3 Demon, 4 Elemental, 5 Giant, 6 Undead, 7 Humanoid).")
w("local _, ns = ...")
w("")
w("ns.BUILT_IN = {")
w("    -- by the instance's map ID: the place's tracking, and the entrances (where you stood outside: c, x, y) and")
w("    -- Dungeon Finder wings whose tracking isn't the place's")
w("    dungeons = {")
for _, id in ipairs(sortedKeys(places)) do
    local p = places[id]
    local parts = { ("zone = %s, type = %d"):format(str(p.zone), p.type) }
    if #p.doors > 0 then
        local doors = {}
        for _, d in ipairs(p.doors) do
            doors[#doors + 1] = ("{ c = %d, x = %s, y = %s, type = %d }"):format(d.c, num(d.x), num(d.y), d.type)
        end
        parts[#parts + 1] = "doors = { " .. table.concat(doors, ", ") .. " }"
    end
    local wingKeys = sortedKeys(p.wings)
    if #wingKeys > 0 then
        local wings = {}
        for _, lfg in ipairs(wingKeys) do wings[#wings + 1] = ("[%d] = { type = %d }"):format(lfg, p.wings[lfg]) end
        parts[#parts + 1] = "wings = { " .. table.concat(wings, ", ") .. " }"
    end
    local line = ("        [%d] = { %s },"):format(id, table.concat(parts, ", "))
    if #line > 120 then -- one part a line
        w(("        [%d] = {"):format(id))
        for _, part in ipairs(parts) do w("            " .. part .. ",") end
        w("        },")
    else
        w(line)
    end
end
w("    },")
w("    -- by encounter ID: every boss; pos: where the pull was (DungeonNav's position)")
w("    bosses = {")
for _, id in ipairs(sortedKeys(bosses)) do
    local b = bosses[id]
    local head = ("        [%d] = { boss = %s, place = %d, zone = %s, type = %d"):format(id, str(b.boss), b.place,
        str(tostring(b.zone)), b.type)
    if b.pos then
        w(head .. ",")
        w(("            pos = { x = %s, y = %s, z = %s } },"):format(num(b.pos.x), num(b.pos.y), num(b.pos.z)))
    else
        w(head .. " },")
    end
end
w("    },")
w("}")

local f = assert(io.open(outPath, "w"))
f:write(table.concat(out, "\n"), "\n")
f:close()

local nPlaces, nBosses = #sortedKeys(places), #sortedKeys(bosses)
print(("%s: %d places, %d bosses"):format(outPath, nPlaces, nBosses))
table.sort(notes)
for _, n in ipairs(notes) do print("  " .. n) end
