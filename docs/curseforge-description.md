Catch up on quests you missed and see which quests to pick up for later steps. This is an AllExtensions module for World of Warcraft: Forever.

Needs: RestedXP Guides

## Guide panels

The guide panels sit below the RestedXP Guides window.

- **Missing quests** — see which step quests to pick up now
- **Unavailable quests** (needs Questie) — see why you can't pick up a step quest
- **Quests not needed** — make room in your quest log by abandoning quests the guide doesn't need later

## Quest marks

- **When a quest NPC has several quests** — colored RXP marks show which ones your guide needs later
- **Before you accept a quest** — see which guide and step need it, if any, and check again when you open it on the map
- **In the map's quest log** — an RXP mark beside each quest title your guide needs later

## Quest tracker

The quest tracker is the list of quests and objectives on the right side of your screen.

- **Track only step quests** — see just the quests your current steps need as the guide moves on
- **All quests** — switch back to every quest in your quest log except those you untracked in this mode

## Map and minimap (needs Questie)

- **RXP marks on pickup icons** — plan your route around quests the guide needs later
- **Show guide steps in icon tooltips** — the guide and step that need the quest
- **Hide lower-level quest icons** — fewer pickup icons, with dungeon and guide quests still visible

## Side guides

- **In a dungeon or prep guide** — marks and map icons still point to your leveling guide
- **Quests not needed** — no suggestions to abandon quests during a side guide

## Guide visibility

- **Map pins and lines** — hide world map pins and lines, plus minimap pins, whenever you hide the guide
- **Guide command** — use `/ae rxp guide hide` or `/ae rxp guide show` in a macro

## Integrations

The module works without the optional addons listed below.

### Questie (optional)

- **Guide panels** — quest chains, levels, XP, and known pickup and turn-in locations
- **Quest marks** — RXP marks on quests that lead to one the guide needs later
- **All quests** — remembers which quests you untrack in Questie's tracker
- **Open quest chains from quest icons** — middle-click a Questie quest icon to open its chain in Almanac
  - Also needs: Almanac

### Almanac (optional)

- **Open quest chains** — open a quest's chain from any guide panel
- **RXP marks** — see which quests the guide needs later in quest lists and tooltips

### Shortest Path Forever (optional)

- **Guide panel routes** — route to a known pickup or turn-in location from a quest row
  - Also needs: Questie

### TomTom (optional)

- **Map locations** — a waypoint if Shortest Path Forever can't route there, or a map pin without either addon
  - Also needs: Questie

## Commands

<div class="spoiler">

| Command | What it does |
| --- | --- |
| `/ae rxp` | Opens the RestedXP module. |
| `/ae rxp focus` | Switches between step quests and all quests. Add `on`, `only`, or `steps` for step quests. Add `off` or `all` for all quests. `track` and `tracker` work in place of `focus`. |
| `/ae rxp reset` | Forgets which quests you chose to track, untrack, or keep. `forget` works in place of `reset`. |
| `/ae rxp guide` | Hides RestedXP Guides if it's shown and shows it if it's hidden. Add `hide` or `off` to hide it, or `show` or `on` to show it. `/ae guide` works if no other running module has a `guide` command. |

The tracking commands work while the module runs. `/ae rxp focus`, `/ae rxpfocus`, and `/ae RXP-Focus` do the same thing. `/ae focus` works while no other running module has a `focus` command.

These shortcuts work while the module runs.

| Shortcut | Same as |
| --- | --- |
| `/rxpfocus` | `/ae rxp focus` |
| `/rxpfocus all` | `/ae rxp focus all` |
| `/rxpfocus reset` | `/ae rxp reset` |

Use `/ae rxp reset` for quest choices and `/ae reset` for the window.

</div>

## Installing

In the CurseForge app, choose your Forever installation. Then click **Install** on this page to install this module with the app. If the game is running, restart it so it finds the new addons.

## Credits

The RestedXP module is not affiliated with the authors of RestedXP Guides, Questie, Almanac, Shortest Path Forever, or TomTom and changes none of their files. Updates to those addons can affect the features that use them.

Released under the MIT license.
