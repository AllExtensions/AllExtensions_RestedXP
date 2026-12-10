# AllExtensions: RestedXP

Track the quests your guide needs now and see which quests to pick up for later steps. This module for World of Warcraft: Forever (interface 16001) needs RestedXP Guides and [AllExtensions](https://github.com/AllExtensions/AllExtensions).

## Quest tracker

Step quests are the quests for the guide's current step and the side steps that run with it. The module uses the game's quest watch list.

- Turn on **Track only step quests** to make the quest tracker follow the current steps. Quests you track or untrack yourself stay that way until you change guides or turn the switch off.
- Turning the switch off tracks every quest in your quest log again, except the ones you untracked while it was off.
- Click **Reset** beside **Quest choices** to forget which quests you chose to track, untrack, or keep.

Your quest choices and feature switches are saved per character. The module and integration switches apply to your account.

## Guide panels

Turn on **Show guide panels** to see lists under the RestedXP Guides window. **Missing quests** and **Unavailable quests** share a switch, and **Quests not needed** has its own.

- **Missing quests** lists step quests to pick up now that are missing from your quest log. Each row names the pickup location or the item that starts the quest, if known. In this panel and **Unavailable quests**, click a row with a known location to route there. Click its circle to skip the quest in the guide without confirmation. If the guide can't skip it, the circle hides the row until the step changes.
- **Unavailable quests** lists step quests you can't pick up now. For a chain, the row shows how many quests come first and what to do next. It shows the level you need if the next quest needs a higher level, or names the quest you completed instead if you're locked out. Once you can pick up the quest, it moves to **Missing quests** unless the current steps already tell you to pick it up.
- **Quests not needed** lists quests in your quest log that the guide doesn't need later. It leaves out finished quests and dungeon quests. Click a row to abandon the quest or its circle to keep it. Abandoning one quest and choosing **Abandon all** both ask first.

Outside combat, right-click a row to open quest details. If the quest is missing, the row opens the latest quest in its chain that is in your quest log. At least one quest from the chain must be in your quest log.

Questie supplies quest chains, levels, and locations. For routes, the core tries Shortest Path Forever, then TomTom, then the game's map pin.

## Quests needed later

When you're away from the guide's route, an RXP mark shows which quests to pick up.

- **Mark quests needed later** adds marks to NPC quest lists and quest details. Each mark shows which guide and step need the quest or its chain.
- **Quest log**, under it, adds marks beside quest titles in the map's quest log.
- Marks cover the current guide from the current step on, then later guides in the same group. In a side guide, the marks follow the leveling guide you'll return to.

## Guide visibility

On its own, RestedXP Guides leaves its map pins and lines visible when you hide it.

- **Hide the guide's map pins and lines when you hide it** removes the guide's pins and lines from the world map and its pins from the minimap. Showing the guide again restores them with your usual pin settings.
- The feature works with the RestedXP Guides minimap button, its menu, the guide's settings, and commands. It's on by default, and your choice is saved per character.
- Use `/ae rxp guide hide` in a macro to hide the guide every time, or `/ae rxp guide show` to show it every time. With the feature off, these commands leave the pins and lines in place.

## Questie integration

This integration adds guide information to Questie's map and minimap. Questie's tracker follows the game's quest watch list and keeps a list of its own. The integration reads that list. When you untrack a quest in Questie's tracker, the module remembers it as your choice.

- **Mark map icons** and **Mark minimap icons** mark Questie's quest pickup icons for quests the guide needs later. Each has its own switch.
- Turn on **Show guide steps in icon tooltips** to see which guide steps need the quest.
- **Hide lower-level quest icons** hides pickup icons for lower-level quests the guide doesn't need later. It covers the map and minimap. Icons stay visible for dungeon quests and quests whose chains the guide needs later.
- With **Open quest chains from quest icons** on, middle-click a Questie quest icon to open its chain in Almanac. Turn on **Open quest chains** in the Almanac integration. If Almanac has no chain for the quest, it searches by quest name.

## Almanac integration

This integration connects the guide panels to Almanac and shows which quests in Almanac the guide needs later.

- With **Open quest chains** on, middle-click a quest row in a guide panel to open its chain in Almanac.
- **Mark quests needed later** adds RXP marks to quests in Almanac's lists and tooltips.

<details>
<summary>Commands</summary>

| Command | What it does |
| --- | --- |
| `/ae rxp` | Opens the RestedXP module. |
| `/ae rxp focus` | Switches between step quests and all quests. Add `on`, `only`, or `steps` for step quests. Add `off` or `all` for all quests. `track` and `tracker` work in place of `focus`. |
| `/ae rxp reset` | Does the same as clicking **Reset** beside **Quest choices**. `forget` works in place of `reset`. |
| `/ae rxp guide` | Hides RestedXP Guides if it's shown and shows it if it's hidden. Add `hide` or `off` to hide it, or `show` or `on` to show it. `/ae guide` works if no other running module has a `guide` command. |

The tracking commands work while the module runs. `/ae rxp focus`, `/ae rxpfocus`, and `/ae RXP-Focus` do the same thing. `/ae focus` works while no other running module has a `focus` command.

These shortcuts work while the module runs.

| Shortcut | Same as |
| --- | --- |
| `/rxpfocus` | `/ae rxp focus` |
| `/rxpfocus all` | `/ae rxp focus all` |
| `/rxpfocus reset` | `/ae rxp reset` |

Use `/ae rxp reset` for quest choices and `/ae reset` for the window.

</details>

## Installing

The RestedXP module's download includes all three folders. Install the AllExtensions core separately. To install from this repository, copy `AllExtensions_RestedXP` into `Interface\AddOns`, next to `AllExtensions`.

| Optional folder | Needs | What it adds |
| --- | --- | --- |
| `AllExtensions_RestedXP_Questie` | The RestedXP module and Questie | Remembers quests you untrack in Questie's tracker. Adds map and minimap marks, icon tooltips, a lower-level quest filter, and middle-click for quest chains. |
| `AllExtensions_RestedXP_Almanac` | The RestedXP module and Almanac | Quest chains and RXP marks in Almanac. |

Copy the integration folders you want into the same place and restart the game. Each integration has its own section and switch on the RestedXP module's page.

## Working on it

Clone AllExtensions and this module into the same parent folder.

    git clone https://github.com/AllExtensions/AllExtensions
    git clone https://github.com/AllExtensions/AllExtensions_RestedXP

The offline tests, build script, and install script are in `AllExtensions`. They read this module from `AllExtensions_RestedXP` next to it.

For the module API and how to fork a module or integration, see the [module author guide](https://github.com/AllExtensions/AllExtensions/blob/HEAD/docs/MODULES.md).

## License

MIT. See [LICENSE](LICENSE).
