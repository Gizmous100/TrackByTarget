# Track By Target

## 1.4.0

- **Battlegrounds: Track Humanoids by itself.** The enemies there are players, and players are humanoids. As you come into a battleground or arena, Track Humanoids goes on, a moment after the loading screen. There the addon doesn't switch by target, and the tracking stays on after each fight. After dying it goes on again, once you are alive at the graveyard. When you leave, it goes back to gathering, as after a fight. A creature tracking you pick in a battleground is remembered for it, as in a dungeon; `/autotrack forget` brings back Track Humanoids. The floating button shows in battlegrounds too. The window's check box **Dungeons, raids, battlegrounds** turns all this off.
- **Alive again in a dungeon or raid** (resurrected where you fell): its tracking goes on again, if dying took it off.
- **Back to gathering after logging in.** Logged in outside a dungeon, raid or battleground with a creature tracking on (left from the last session: you logged out in a dungeon or a battleground, or in a fight), the addon goes back to gathering, as after a fight, a moment after the loading screen. It can't know who turned that tracking on, so it doesn't matter. A `/reload` keeps what is on, and so does a tracking you pick in the first seconds, or "stay" after the fight in the settings.
- **A spec change in a dungeon.** Came into a dungeon or raid in a spec without Improved Tracking (or with automatic switching off), the place's tracking didn't go on, and it didn't later either. Now it goes on as soon as you switch to a spec with the talent (or turn switching on), or the reminder shows if nothing is remembered there. A creature tracking you pick there before that stays and is remembered. The one still on from outside is no longer remembered as the place's. `/autotrack info` says what it waits for.

## 1.3.0

- **Back to the last gathering you used.** If no gathering was on before a fight (a creature tracking you picked yourself was on), or as you came into a dungeon or raid, the addon goes back to the last gathering this character had on, Find Minerals for example, instead of staying on the creature tracking. It is kept for each character, across sessions. `/autotrack info` shows it.

- **A floating button to pick the tracking.** It shows in dungeons and raids, where you pick the tracking yourself; a check box in the window shows it outside them too. Its icon is the tracking on now. Hover it and it opens into a plus: the trackings your character knows lie round it, gathering on the left arm and the creature types on the other three. A click on one turns it on, without the minimap's menu. It is your pick, as in the menu: it stays after the fight, and in a dungeon or raid it is remembered for the place. Picked in the first seconds after coming in, it wins over the tracking remembered there. In combat, dead or during Feign Death a click says why it can't switch, and so does the tracking's tooltip. It starts in the middle of the screen, a little under your character. A click on the button opens the settings; Shift+drag moves it (its place is kept). Another check box, or `/autotrack button`, turns it off or on.

## 1.2.0

- **Dungeons and raids: each place has its own tracking.** There the game hides the target's creature type from addons, so no addon can switch by target. Turn on a creature tracking in the minimap's menu inside a dungeon or raid: the addon remembers it and turns it on each time you come in. When you leave, it goes back as after a fight, to the gathering that was on as you went in. Both ways it waits a moment after the loading screen, since right after it the game may not show or cast a tracking yet. It also waits for a fight to end. A check box in the window turns this off; `/autotrack forget` forgets the place's tracking. A dungeon with wings (Dire Maul, Scarlet Monastery) keeps one for each entrance, known by where you stood outside as you went in.
- **Feign Death is never broken.** Feign Death ends the fight, and the addon used to go back to gathering right then: the tracking spell ended Feign Death. Now, while you feign death, it changes nothing and catches up when you stand up. **Track target now** says why it waits.
- **Dying in a dungeon.** A ghost can't cast a tracking, so the addon waits until you are alive again. If you run back in, the place's tracking stays. If you are resurrected outside, it goes back to gathering then.
- **A reminder in each new dungeon.** If you come into a dungeon or raid with nothing remembered for it, a panel at the top of the screen says to pick the tracking in the minimap's menu. It shows once a session for each place. It goes when you pick one, when you leave, after 20 seconds, or with Escape. Clicks go through it. With chat messages off it doesn't show.
- **A welcome window.** It opens once, a few seconds after the first login with the addon (or after updating from 1.1), never during a fight. It says what the addon does and how to use it. Dungeons and raids, where you pick the tracking yourself, get an orange card with the steps. It also says what stops the addon for this character, if anything does: automatic switching off, Improved Tracking not taken, or TheSentenced. **How it works** in the settings window, or `/autotrack welcome`, opens it again.
- **A warning about TheSentenced.** The guild addon TheSentenced, with its *Automatyczne tropienie* on, turns Find Minerals or Find Herbs back on every 15 seconds and after each fight, over any other tracking. After the first switch it would undo, the addon says so once a session and where to turn it off. `/autotrack info` shows it too.
- **Dungeons: no more silence.** When the game hides a target's type and nothing is remembered for the place, the addon says so once a session and what to do. The window shows "type hidden by the game".
- **Improved Tracking is read from every talent node that has it.** An empty copy of the node no longer reads as "not taken". When the talent check stops a switch, the addon says so once a session.
- **`/autotrack info` shows your target** (type, dead, enemy, in combat) and what automatic switching would do now, and why. It also lists the last eight tracking changes with the time. The addon's own changes come with the reason. A tracking that came on any other way (by hand, from another addon, or from the game) is marked as not the addon's. For dungeons it shows what coming in and leaving did, or why they did nothing.
- **A target the game hides** (whether it's alive or an enemy) no longer sends the tracking back to gathering.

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
