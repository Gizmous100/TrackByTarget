<p align="center"><img src=".github/logo.png" width="128" alt="Track By Target logo"></p>

# Track By Target

A World of Warcraft addon (WoW Forever) that turns on the tracking for your target's creature type: Track Beasts on a beast, Track Humanoids on a humanoid, and so on. After the fight it goes back to Find Herbs or Find Minerals.

Type `/autotrack` in game, or click the minimap button.

> [!IMPORTANT]
> **In dungeons and raids you pick the tracking yourself, once.** There the game hides the target's type from addons. The three steps are in [Dungeons and raids](#dungeons-and-raids-you-pick-the-tracking-once).

> [!IMPORTANT]
> **For everything to work in dungeons, install [DungeonNav](https://www.curseforge.com/wow/addons/dungeon-maps-navigation)** (*Dungeon Maps Navigation*) too. The game doesn't tell addons where you are inside a dungeon. DungeonNav works it out, and Track By Target uses it to turn on a boss's tracking as you come near its room. Without DungeonNav the rest works, but you pick a boss's tracking yourself before each pull. More in [Dungeons and raids](#dungeons-and-raids-you-pick-the-tracking-once).

## Install

**From CurseForge:** install it with the CurseForge app. Pick your *WoW Forever* installation first. **Install [DungeonNav](https://www.curseforge.com/wow/addons/dungeon-maps-navigation) too**: it is needed for everything to work in dungeons (above).

**From GitHub:**
1. Download the latest release zip (or *Code → Download ZIP*).
2. Put the folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Make sure the folder is named exactly **`TrackByTarget`**. *Download ZIP* names it `TrackByTarget-main`, so rename it.
4. Restart the game or type `/reload`.

## How it works

- **You target a living enemy:** the tracking for its type goes on. It knows seven types and their trackings:
  - Beast, Dragonkin, Elemental, Giant: the hunter's tracking;
  - Demon: Track Demons, or the warlock's Sense Demons;
  - Undead: Track Undead, or the paladin's Sense Undead;
  - Humanoid: Track Humanoids, for hunters and for druids in Cat Form.
- **A friendly or dead target changes nothing.** Talking to a quest giver keeps your tracking.
- **In combat** the game doesn't let addons change the tracking. The addon waits until the fight is over.
- **Feign Death** is never broken by the addon. A tracking change casts a spell, which would end it. While you feign death the addon changes nothing, also not the way back after the fight. It does what waited when you stand up.
- **Dungeons and raids work differently:** you pick the tracking there, once. See [below](#dungeons-and-raids-you-pick-the-tracking-once).
- **After the fight** (no living enemy in target, out of combat) it goes back, as you choose:
  - to the gathering that was on before (Find Herbs, Find Minerals or Find Treasure); if none was on, to the last one this character used;
  - always to Find Herbs, or always to Find Minerals;
  - or it stays on the creature tracking.

  Only a tracking the addon turned on is changed back. One you chose yourself stays.
- **After logging in** outside a dungeon, raid or battleground, a creature tracking still on from the last session goes back to gathering the same way, a moment after the loading screen. A `/reload` keeps what is on.
- **Hunters: only with Improved Tracking.** By default a hunter's automatic switching runs only while the Improved Tracking talent (Survival) is taken. Other classes don't have this talent, so for them it changes nothing. If the game doesn't show your talents, the addon switches as without this check. Battlegrounds and arenas don't wait for the talent: Track Humanoids goes on there anyway, since it shows the enemy players on the minimap. The window's box **Battlegrounds: Track Humanoids even without it** turns that off.

## Dungeons and raids: you pick the tracking, once

Inside, the game hides every target's creature type from addons, so no addon can switch by target there. Instead:

1. **Inside, open the minimap's tracking menu and turn on the tracking you want** (Track Undead, Track Humanoids...), or pick it on the [floating button](#the-floating-button). In a place with nothing remembered yet (and nothing built in, see below), a panel at the top of the screen reminds you.
2. The addon remembers it for that dungeon or raid. **Each time you come in, it goes on by itself** (if you come in fighting, after the fight), and again when you are alive after dying there, if dying took it off.
3. When you leave, it goes back as after a fight (above). A gathering you turned on inside stays.

**Built in: some places and bosses come with the addon**, from its author's runs, so you needn't pick there. Their tracking goes on the first time too:

- Scholomance and Razorfen Downs: Track Undead.
- Stratholme: Track Humanoids, and Track Undead by its Service Entrance (the undead side).
- Blackrock Depths, Blackrock Spire, Scarlet Monastery and Gnomeregan: Track Humanoids.
- Dire Maul: Track Undead (West). Its East wing gets Track Elementals, and its North wing (the ogres) Track Humanoids, by their entrances or by the Dungeon Finder.
- Sunken Temple: Track Dragonkin. The Shaper's Terrace: Track Beasts.
- The Barrow Deeps (a raid): Track Humanoids.
- 83 bosses of Stratholme, Scholomance, Blackrock Depths, Scarlet Monastery, Dire Maul, Gnomeregan, Blackrock Spire, Sunken Temple, The Shaper's Terrace and The Barrow Deeps, each with its tracking, and 81 of them with their rooms. With DungeonNav (below), a boss whose tracking isn't the one of the entrance you came in by switches near its room from the first run on. Maleki the Pallid, Doctor Theolen Krastinov, Instructor Malicia and Darkmaster Gandling get Track Humanoids. In Stratholme the undead bosses get Track Undead for one who came in by the main gate, and the living ones Track Humanoids for one who came in by the Service Entrance. In Blackrock Spire, Mother Smolderweb, Gizrul the Slavener and Halycon get Track Beasts, and Overlord Wyrmthalak Track Dragonkin. In Blackrock Depths, Lord Roccor and Lord Incendius get Track Elementals. The Avatar of Hakkar gets Track Undead, and Nanaya in The Shaper's Terrace Track Giants. In The Barrow Deeps, the Well of Sorrow and Chillhowl get Track Elementals, Amethrax Track Giants, the Torment of the Sayaad Track Demons, and Khalith the Dreadspinner Track Beasts.

A tracking you pick there replaces the built-in one for you, and is saved apart from it. `/autotrack forget` brings the built-in one back. The built-in ones go by creature type, so each class gets its own tracking of that type. The window, **Bosses** and `/autotrack info` mark them *built in*.

**A dungeon with wings** (Dire Maul, Scarlet Monastery): pick once in each wing. Each entrance keeps its own tracking. The addon knows the wing by where you stood outside as you went in. In a Dungeon Finder group it also knows the wing by the Dungeon Finder's ID, even when the Dungeon Finder teleports you in. Forever gives each wing of Dire Maul and Blackrock Spire its own ID. If you were summoned in, or came in by an entrance with nothing remembered yet and no Dungeon Finder wing, the dungeon's last tracking goes on.

**Bosses: their own tracking.** A boss can be another type than the rest of the place, for example a dragon in a dungeon full of humanoids. The game tells addons when a boss fight starts and ends, but only once it has started. In a fight addons can't change the tracking, so you pick the boss's tracking yourself: right before the pull, or during the fight. The addon then:

- remembers it for that boss, not for the place. The place's tracking stays as it was.
- once a boss has its own tracking, the place's tracking on at its pull doesn't replace it: you forgot to switch. A tracking you pick during the fight does replace it.
- after the kill, turns the place's tracking back on once the fight is over.
- after a wipe, turns the boss's tracking on for the next pull, once you are alive again. This works after running back in as a ghost too.

A tracking you picked and then fought trash with stays the place's. `/autotrack info` shows the last boss fight and the bosses remembered in the place.

**Forgot to switch before the pull?** Set the boss's tracking without fighting it again. In the settings window, **Bosses** lists the bosses remembered, by place. Each one has an icon for each creature tracking your character knows, and the boss's own is lit. Click another icon to make that tracking the boss's, or **Forget** to forget the boss. In chat: `/autotrack boss maleki humanoids`. A part of the boss's name is enough. The type is one of beasts, dragonkin, demons, elementals, giants, undead, humanoids. `/autotrack boss` lists the bosses remembered (in a dungeon, its own). `/autotrack boss maleki forget` forgets one, and its next pull remembers the tracking on then.

**The boss's tracking as you come near its room: this needs the DungeonNav addon.** The game doesn't tell addons where you are inside a dungeon. **DungeonNav** (*Dungeon Maps Navigation*, a separate addon with maps of the dungeons) works it out while its map is open on the screen, and Track By Target uses its position. Without DungeonNav, or with its map closed, none of this happens, and you pick the boss's tracking yourself as above.

You don't need DungeonNav's big window for this. Its **overlay map** is enough: a see-through map over the game, and clicks pass through it. **Track By Target turns it on for you** as you come into a dungeon or raid that DungeonNav has a map of, if it is off. *Shift+M* hides it until the next time in. The box **Turn on DungeonNav's overlay map in dungeons** in the window turns this off, and also turns off the overlay map if the addon turned it on. Once on, DungeonNav itself shows it in each dungeon. Hold Alt over it to move it or make it smaller, and DungeonNav's settings can make it more see-through. One thing to know: while it shows, DungeonNav hides the on-screen arrow to a tracked quest or waypoint.

With DungeonNav and its map open:

- At each boss's pull, the addon remembers where you stood.
- The next time you come within about 40 yards of that spot, on the same floor and out of a fight, the boss's tracking goes on by itself.
- With two bosses' rooms that close, the nearer boss not yet killed counts. If its tracking is the place's, nothing switches until it is killed. In Stratholme, Archivist Galford's room comes right before Balnazzar's.
- If you go more than 60 yards away without fighting the boss, the place's tracking comes back.
- A boss killed in this run switches nothing any more. Running back in as a ghost keeps this list.
- The first fight with each boss only teaches the addon where it is. A built-in boss's room is known already.

`/autotrack info` shows, in the line **boss room**, whether DungeonNav gives a position, and if not, why.

`/autotrack forget` forgets the tracking you picked for the place you are in, and for its bosses. The built-in ones stay.

## Battlegrounds and arenas: Track Humanoids

The enemies there are players, and players are humanoids. So **as you come into a battleground or arena, Track Humanoids goes on by itself**, a moment after the loading screen (if you come in fighting, after the fight). There the addon doesn't switch by target, and the tracking stays on after each fight. **After dying, it goes on again** once you are alive at the graveyard. When you leave, it goes back as after a fight (above).

Pick another creature tracking in a battleground and the addon remembers it for that battleground, as in a dungeon. `/autotrack forget` brings back Track Humanoids. The window's check box **Dungeons, raids, battlegrounds** turns this off too.

Track Humanoids is a hunter's tracking (a druid has it only in Cat Form). Other characters get no change in battlegrounds.

## The window

`/autotrack` or a left-click on the minimap button opens it. At the top: automatic switching on or off, the tracking that is on, your target, and where the addon goes back after this fight.

- **Switching:** automatic switching, the Improved Tracking check (and under it, battlegrounds without the talent), the dungeons' own tracking (it shows the one remembered for the place you are in), chat messages, the minimap button, the floating button.
- **Bosses:** a panel beside the window with the bosses remembered, by place, the one you are in first. Dungeons and raids each have a tab, with how many bosses are in it. It opens on the tab of the place you are in. Click an icon to change a boss's tracking, or **Forget** to forget the boss. A built-in boss says *built in* there instead: click another icon to replace it with yours.
- **Turn on DungeonNav's overlay map in dungeons:** for the bosses' rooms (see above). It shows whether the overlay map is on, or that DungeonNav isn't loaded.
- **Creature types:** which tracking the addon may turn on by itself. A green name: this character knows that tracking. A gray one: it doesn't.
- **After the fight:** stay, back to the gathering from before, Find Herbs, or Find Minerals.
- **Track target now:** turns on the tracking for your target's type now: friendly and dead targets too, and the types turned off above. It stays after the fight.

The minimap button: left-click opens the window, right-click turns automatic switching on or off, drag moves it round the map. Its icon is gray while automatic switching doesn't run.

**The welcome window** opens once, a few seconds after the first login with the addon. It says what the addon does and how to use it, and what stops it for this character, if anything does: automatic switching off, Improved Tracking not taken, or another addon that turns gathering back on. **How it works** in the window, or `/autotrack welcome`, opens it again.

## The floating button

A button you can put anywhere on the screen. **It shows in dungeons, raids and battlegrounds**, where you pick the tracking yourself. The window's check box **Outside dungeons and raids too** shows it everywhere. Its icon is the tracking that is on now. **Hover it and it opens into a plus:** the trackings your character knows lie round it, gathering on the left arm and the creature types on the other three. **Click one to turn it on**, without the minimap's menu. It is your pick, as in the menu: it stays after the fight, and in a dungeon or raid it is remembered for the place. In combat the game doesn't let addons change the tracking, so a click says so, and so does the tracking's tooltip.

It starts in the middle of the screen, a little under your character. A click on the button opens the window. **Shift+drag** moves it (without Shift it stays put). A check box in the window, or `/autotrack button`, turns it off or on.

## Chat commands

| Command | What it does |
| --- | --- |
| `/autotrack` | open or close the window (also `/atrack`) |
| `/autotrack auto` | automatic switching on or off |
| `/autotrack now` | track your target's type now (friendly or dead targets too) |
| `/autotrack msg` | chat messages on tracking changes on or off |
| `/autotrack minimap` | hide or show the minimap button |
| `/autotrack button` | the floating button on or off |
| `/autotrack talent` | hunters: switch only with Improved Tracking, on or off |
| `/autotrack forget` | in a dungeon, raid or battleground: forget the tracking you picked for it and its bosses (the built-in ones stay) |
| `/autotrack boss` | the bosses remembered; `/autotrack boss <name> <type>` sets one's tracking (e.g. `maleki humanoids`), `/autotrack boss <name> forget` forgets it |
| `/autotrack info` | what the addon reads: the talent, the trackings that are on, the dungeon, the last boss, the target |
| `/autotrack welcome` | what the addon does and how to use it |

**Key binding:** *Game Menu → Options → Keybindings → AddOns → Track target's creature type*.

## Tests

`tests/test_trackbytarget.lua` loads the addon's files in the `.toc` order against a fake WoW API and checks the switching, the way back after a fight, the dungeons' own tracking, the talent check, the window, the minimap button and the floating button:

```
luajit tests/test_trackbytarget.lua
```

GitHub runs them on every push.

## The built-in list

`Data.lua` holds the built-in places and bosses. `tools/make_builtin.lua` makes it from the author's own records, the addon's saved file. Run it before a release:

```
luajit tools/make_builtin.lua "<WoW>/WTF/Account/<ACCOUNT>/SavedVariables/TrackByTarget.lua"
```

It keeps each place's tracking, the entrances and Dungeon Finder wings whose tracking isn't the place's, and every boss with its room. That includes the bosses with their place's tracking: a place's entrances can differ (Stratholme's main gate Track Humanoids, its Service Entrance Track Undead), and near a boss's room the addon switches only when the boss's tracking isn't the one of the entrance you came in by. Nothing about the characters goes in. The places in its `SKIP` list are left out. A place or boss of the list so far that the saved file doesn't hold stays: the addon keeps no record of yours that says the same as the built-in one. `TYPE_FIX` sets the creature type of a boss whose saved tracking was the wrong one at the pull. The packaged zip leaves `tools` out.

## Releases

A tag such as `v1.2.0` builds the zip and publishes it as a GitHub release (`.github/workflows/release.yml`, with the BigWigs packager). The tag must match `## Version:` in `TrackByTarget.toc`, and `CHANGELOG.md` needs a `## 1.2.0` section. The zip also goes to CurseForge as a WoW Forever file, when the `.toc` has `## X-Curse-Project-ID` and the repository has a `CF_API_TOKEN` secret.

*Actions → Release → Run workflow* only builds the zip, as a downloadable artifact, without publishing anything.

A release doesn't change the CurseForge project page. The page's description is kept in `.github/curseforge-description.html`, as HTML. When a release adds or renames a feature, update that file and paste it into **Description** in the CurseForge author console. The project's logo is `.github/logo.png`.

## License

MIT, see [LICENSE](LICENSE).
