# QuestSync

Compare your quest log with your party's. See which of your quests they're missing, which of theirs you're missing, and where to pick each one up.

Made for **WoW Forever** (interface `16001`).

## Features

- **Quest diff window** with three sections:
  - quests you have that the group is missing
  - quests someone has that you're missing
  - quests everyone has
- **Find the quest giver**: click a quest to put a waypoint on the nearest quest giver and open the world map there. With Questie, every spawn of the giver is pinned on the world map and minimap. With TomTom, you also get a TomTom arrow.
- **Share quickly**:
  - **Shift-click:** link a quest in chat.
  - **Arrow button:** share one of your quests with the group.
  - **Share button** (or `/qsync share`): post the whole difference to party chat.
- **`!quests` in chat**: anyone in the group can type `!quests` to get the difference posted. If several people run QuestSync, only one of them answers.
- **Minimap button** for quick access, with hints in its tooltip.

## Install

1. Download the latest release, or this repository as a ZIP.
2. Put the folder in `World of Warcraft\_forever_\Interface\AddOns\`. The folder must be named exactly `QuestSync`.
3. Restart the game, or `/reload` if it was already running.

## Commands

| Command | What it does |
|---|---|
| `/qsync` or `/questsync` | Show or hide the window |
| `/qsync share` | Post the quest differences to group chat |
| `/qsync refresh` | Ask the group for their quest logs again |
| `/qsync clear` | Remove the quest giver pins |
| `/qsync autoreply [on\|off]` | Answer `!quests` typed in group chat |
| `/qsync map` | Toggle opening the world map on click |
| `/qsync tomtom` | Toggle TomTom waypoints |
| `/qsync minimap` | Show or hide the minimap button |
| `/qsync options` | Open the settings |

## Optional addons

- **QuestieDB**: needed to find quest givers. Without it, the comparison still works, but clicking a quest can't show where to get it. Any button that needs QuestieDB explains why in its tooltip.
- **Questie**: pins on the world map and minimap.
- **TomTom**: waypoint arrow.

## Good to know

- Everyone in the group who runs QuestSync shares their full quest log over hidden addon messages. For party members without it, QuestSync can only check which of *your* quests they also have. To see quests you're missing, they need QuestSync too.
- Nothing leaves your group: quest lists only go to your party or raid.

## Issues

Found a bug or have an idea? Open an [issue](../../issues).

## AI disclosure

Much of this addon's code was written with the help of an AI coding assistant (Claude). It's tested in game and maintained by me, but it hasn't been audited line by line. Any destructive behavior (updating bars, buying things, etc.) is human audited prior to release. Please report anything that misbehaves.

## Credits

- Quest data comes from [Questie](https://github.com/Questie/Questie)'s QuestieDB when it's installed.
- Bundles LibStub, CallbackHandler-1.0, LibDataBroker-1.1 and LibDBIcon-1.0, each under its own license.

World of Warcraft is a trademark of Blizzard Entertainment. This addon is not affiliated with or endorsed by Blizzard or the WoW Forever team.

## License

This addon's own code is released into the public domain under [The Unlicense](LICENSE): use it, copy it, change it, sell it, no attribution needed.

Not covered:
- Everything in `Libs/` keeps its original license (LibStub: public domain; CallbackHandler-1.0: BSD, see its `LICENSE.txt`; LibDataBroker-1.1 and LibDBIcon-1.0: their authors' terms).
