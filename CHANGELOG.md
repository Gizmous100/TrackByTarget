# Track By Target

## 1.1.1

- **Now on CurseForge.** Install and update it with the CurseForge app: pick your *WoW Forever* installation first. The addon itself is the same as in 1.1.0.

## 1.1.0

- **A settings window**, made like Addon Overlap's. `/autotrack` opens it. At the top it shows whether automatic switching runs, the tracking that is on, your target, and where the addon goes back after this fight. Only spell trackings are listed, not the town's (Flight Master, Mailbox...).
- **A minimap button.** Left-click opens the window, right-click turns automatic switching on or off, drag moves it round the map. Its icon is gray while automatic switching doesn't run. `/autotrack minimap` hides it. The addon is also in the game's addon menu.
- **Each creature type can be turned off.** A type turned off is no longer tracked by itself. **Track target now** still does it.
- **Back to gathering after the fight.** With no living enemy in target and out of combat, the addon goes back to the gathering that was on before (the default), or always to Find Herbs or Find Minerals, or stays. Only a tracking the addon turned on is changed back.
- **Hunters: only with the Improved Tracking talent.** On by default, `/autotrack talent` turns it off. Other classes don't have this talent: for them nothing changes. If the game doesn't show your talents, the addon switches as without this check.
- `/autotrack` alone now opens the window. `/autotrack auto` turns automatic switching on or off.
- `/autotrack info` prints what the addon reads: the Improved Tracking talent node and the trackings that are on.

## 1.0.0

- Turns on the tracking for your target's creature type when you target a living enemy. In combat it waits until the fight is over.
- `/autotrack now` and a key binding do it for any target, friendly or dead too.
- `/autotrack msg` turns the chat messages off.
