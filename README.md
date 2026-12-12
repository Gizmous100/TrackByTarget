<p align="center"><img src=".github/logo.png" width="128" alt="Track By Target logo"></p>

# Track By Target

A World of Warcraft addon (WoW Forever) that turns on the tracking for your target's creature type: Track Beasts on a beast, Track Humanoids on a humanoid, and so on. After the fight it goes back to Find Herbs or Find Minerals.

Type `/autotrack` in game, or click the minimap button.

> [!IMPORTANT]
> **In dungeons and raids you pick the tracking yourself, once.** There the game hides the target's type from addons. The three steps are in [Dungeons and raids](#dungeons-and-raids-you-pick-the-tracking-once).

## Install

**From CurseForge:** install it with the CurseForge app. Pick your *WoW Forever* installation first.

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
- **Hunters: only with Improved Tracking.** By default a hunter's automatic switching runs only while the Improved Tracking talent (Survival) is taken. Other classes don't have this talent, so for them it changes nothing. If the game doesn't show your talents, the addon switches as without this check.

## Dungeons and raids: you pick the tracking, once

Inside, the game hides every target's creature type from addons, so no addon can switch by target there. Instead:

1. **Inside, open the minimap's tracking menu and turn on the tracking you want** (Track Undead, Track Humanoids...), or pick it on the [floating button](#the-floating-button). In a place with nothing remembered yet, a panel at the top of the screen reminds you.
2. The addon remembers it for that dungeon or raid. **Each time you come in, it goes on by itself** (if you come in fighting, after the fight), and again when you are alive after dying there, if dying took it off.
3. When you leave, it goes back as after a fight (above). A gathering you turned on inside stays.

**A dungeon with wings** (Dire Maul, Scarlet Monastery): pick once in each wing. Each entrance keeps its own tracking. The addon knows the wing by where you stood outside as you went in. If you were summoned in, or came in by an entrance with nothing remembered yet, the dungeon's last tracking goes on.

`/autotrack forget` forgets the tracking of the place you are in.

## Battlegrounds and arenas: Track Humanoids

The enemies there are players, and players are humanoids. So **as you come into a battleground or arena, Track Humanoids goes on by itself**, a moment after the loading screen (if you come in fighting, after the fight). There the addon doesn't switch by target, and the tracking stays on after each fight. **After dying, it goes on again** once you are alive at the graveyard. When you leave, it goes back as after a fight (above).

Pick another creature tracking in a battleground and the addon remembers it for that battleground, as in a dungeon. `/autotrack forget` brings back Track Humanoids. The window's check box **Dungeons, raids, battlegrounds** turns this off too.

Track Humanoids is a hunter's tracking (a druid has it only in Cat Form). Other characters get no change in battlegrounds.

## The window

`/autotrack` or a left-click on the minimap button opens it. At the top: automatic switching on or off, the tracking that is on, your target, and where the addon goes back after this fight.

- **Switching:** automatic switching, the Improved Tracking check, the dungeons' own tracking (it shows the one remembered for the place you are in), chat messages, the minimap button, the floating button.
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
| `/autotrack forget` | in a dungeon or raid: forget the tracking remembered for it |
| `/autotrack info` | what the addon reads: the talent, the trackings that are on, the dungeon, the target |
| `/autotrack welcome` | what the addon does and how to use it |

**Key binding:** *Game Menu → Options → Keybindings → AddOns → Track target's creature type*.

## Tests

`tests/test_trackbytarget.lua` loads the addon's files in the `.toc` order against a fake WoW API and checks the switching, the way back after a fight, the dungeons' own tracking, the talent check, the window, the minimap button and the floating button:

```
luajit tests/test_trackbytarget.lua
```

GitHub runs them on every push.

## Releases

A tag such as `v1.2.0` builds the zip and publishes it as a GitHub release (`.github/workflows/release.yml`, with the BigWigs packager). The tag must match `## Version:` in `TrackByTarget.toc`, and `CHANGELOG.md` needs a `## 1.2.0` section. The zip also goes to CurseForge as a WoW Forever file, when the `.toc` has `## X-Curse-Project-ID` and the repository has a `CF_API_TOKEN` secret.

*Actions → Release → Run workflow* only builds the zip, as a downloadable artifact, without publishing anything.

A release doesn't change the CurseForge project page. The page's description is kept in `.github/curseforge-description.html`, as HTML. When a release adds or renames a feature, update that file and paste it into **Description** in the CurseForge author console. The project's logo is `.github/logo.png`.

## License

MIT, see [LICENSE](LICENSE).
