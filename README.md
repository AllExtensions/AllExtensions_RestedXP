# AllExtensions: RestedXP

The RestedXP module for [AllExtensions](https://github.com/AllExtensions/AllExtensions).
For World of Warcraft: Forever (interface 16001).

Track step quests, see Missing quests and Quests not needed, and mark quests needed later
in NPC quest lists and quest details. The module needs AllExtensions and RestedXP Guides.

## Folders

| Addon folder | What it adds | Needs |
| --- | --- | --- |
| `AllExtensions_RestedXP` | The RestedXP module. | AllExtensions and RestedXP Guides |
| `AllExtensions_RestedXP_Questie` | The Questie integration. Marks map and minimap icons, shows guide steps in icon tooltips, and hides lower-level quest icons. | The RestedXP module and Questie |
| `AllExtensions_RestedXP_Almanac` | The Almanac integration. Opens quest chains and marks quests needed later in Almanac. | The RestedXP module and Almanac |

## Installing

The AllExtensions download includes all three folders. To install from this repository,
copy `AllExtensions_RestedXP` and any integration folders you want into `Interface\AddOns`,
next to `AllExtensions`. Restart the game.

## Working on it

Clone AllExtensions and this module into the same parent folder.

    git clone https://github.com/AllExtensions/AllExtensions
    git clone https://github.com/AllExtensions/AllExtensions_RestedXP

The offline tests, build script, and install script are in `AllExtensions`. They read this
module from `AllExtensions_RestedXP` next to it.

See the [module author guide](https://github.com/AllExtensions/AllExtensions/blob/HEAD/docs/MODULES.md)
for the module API and how to fork a module or integration.

## License

MIT. See [LICENSE](LICENSE).
