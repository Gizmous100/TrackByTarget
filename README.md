<p align="center"><img src=".github/logo.png" width="128" alt="Track By Target logo"></p>

# Track By Target

A World of Warcraft addon (WoW Forever) that turns on the tracking for your target's creature type: Track Beasts on a beast, Track Humanoids on a humanoid, and so on. After the fight it goes back to Find Herbs or Find Minerals.

Type `/autotrack` in game, or click the minimap button.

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
- **After the fight** (no living enemy in target, out of combat) it goes back, as you choose:
  - to the gathering that was on before (Find Herbs, Find Minerals or Find Treasure);
  - always to Find Herbs, or always to Find Minerals;
  - or it stays on the creature tracking.

  Only a tracking the addon turned on is changed back. One you chose yourself stays.
- **Hunters: only with Improved Tracking.** By default a hunter's automatic switching runs only while the Improved Tracking talent (Survival) is taken. Other classes don't have this talent, so for them it changes nothing. If the game doesn't show your talents, the addon switches as without this check.

## The window

`/autotrack` or a left-click on the minimap button opens it. At the top: automatic switching on or off, the tracking that is on, your target, and where the addon goes back after this fight.

- **Switching:** automatic switching, the Improved Tracking check, chat messages, the minimap button.
- **Creature types:** which tracking the addon may turn on by itself. A green name: this character knows that tracking. A gray one: it doesn't.
- **After the fight:** stay, back to the gathering from before, Find Herbs, or Find Minerals.
- **Track target now:** turns on the tracking for your target's type now: friendly and dead targets too, and the types turned off above. It stays after the fight.

The minimap button: left-click opens the window, right-click turns automatic switching on or off, drag moves it round the map. Its icon is gray while automatic switching doesn't run.

## Chat commands

| Command | What it does |
| --- | --- |
| `/autotrack` | open or close the window (also `/atrack`) |
| `/autotrack auto` | automatic switching on or off |
| `/autotrack now` | track your target's type now (friendly or dead targets too) |
| `/autotrack msg` | chat messages on tracking changes on or off |
| `/autotrack minimap` | hide or show the minimap button |
| `/autotrack talent` | hunters: switch only with Improved Tracking, on or off |
| `/autotrack info` | what the addon reads: the talent and the trackings that are on |

**Key binding:** *Game Menu → Options → Keybindings → AddOns → Track target's creature type*.

## Tests

`tests/test_trackbytarget.lua` loads the addon's files in the `.toc` order against a fake WoW API and checks the switching, the way back after a fight, the talent check, the window and the minimap button:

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
