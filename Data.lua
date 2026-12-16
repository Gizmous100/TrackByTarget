-- Track By Target: the built-in places and bosses (TrackByTarget.lua reads them as ns.BUILT_IN). Made by
-- tools/make_builtin.lua from the author's runs: run it again rather than change this by hand.
-- type: the creature type (1 Beast, 2 Dragonkin, 3 Demon, 4 Elemental, 5 Giant, 6 Undead, 7 Humanoid).
local _, ns = ...

ns.BUILT_IN = {
    -- by the instance's map ID: the place's tracking, and the entrances (where you stood outside: c, x, y) and
    -- Dungeon Finder wings whose tracking isn't the place's
    dungeons = {
        [90] = { zone = "Gnomeregan", type = 7 },
        [129] = { zone = "Razorfen Downs", type = 6 },
        [189] = { zone = "Scarlet Monastery", type = 7 },
        [230] = { zone = "Blackrock Depths", type = 7 },
        [289] = { zone = "Scholomance", type = 6 },
        [329] = { zone = "Stratholme", type = 6 },
        [429] = {
            zone = "Dire Maul", type = 4,
            doors = { { c = 1, x = 1077.6, y = -3520.1, type = 7 } },
            wings = { [37] = { type = 7 } },
        },
    },
    -- by encounter ID: the bosses whose tracking isn't their place's; pos: where the pull was (DungeonNav's position)
    bosses = {
        [481] = { boss = "Maleki the Pallid", place = 329, zone = "Stratholme", type = 7,
            pos = { x = 3996.8, y = -3642.3, z = 132.4 } },
        [2779] = { boss = "Bloodmage Thalnos", place = 189, zone = "Scarlet Monastery", type = 6 },
        [2802] = { boss = "Doctor Theolen Krastinov", place = 289, zone = "Scholomance", type = 7,
            pos = { x = 194.8, y = -68.9, z = 85.5 } },
        [2803] = { boss = "Instructor Malicia", place = 289, zone = "Scholomance", type = 7,
            pos = { x = 128.4, y = -1.6, z = 85.5 } },
    },
}
