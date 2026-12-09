# Changelog

## 1.2.0

- **Hide the guide's map pins and lines when you hide it.** New switch, on by default for each character, hides world map pins and lines and minimap pins with the guide. Showing the guide restores them with your usual pin settings.
- **Guide command.** New `/ae rxp guide` shows or hides RestedXP Guides, just like its minimap button, menu, or settings. Use `/ae rxp guide hide` or `/ae rxp guide show` in macros.
- **Missing and unavailable quests.** One switch controls both panels. **Missing quests** now lists only step quests you can pick up now, with the pickup location or item when known.
- **Unavailable quests.** Rows show the level you need, how many quests come first and what to do next, or which quest you completed instead. Row tooltips across the panels show earned, total, and available chain XP.
- **AllExtensions.** RestedXP now needs the latest AllExtensions to load. If the RestedXP page shows **Needs update**, update AllExtensions and restart the game.

## 1.1.0

- **Unavailable quests.** New panel that lists step quests whose next quest to pick up needs a higher level than yours. It has its own switch.
- **Integrations.** The Questie and Almanac integrations each have a section and a switch on the module's page.
- **Quest chains.** Middle-clicking a Questie quest icon used to open its chain in Almanac without a switch. While **Open quest chains** in Almanac is off, Questie's **Open quest chains from quest icons** row is greyed out and its tooltip names that switch.
- **Missing quests.** Fixed incorrect entries for auction house steps that only have you buy an item ahead of time. For vendor purchases, the panel now skips the quest when Questie shows that the quest doesn't need the item.
