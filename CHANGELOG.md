# Changelog

What's new in each release of Nameplates on Hover, newest first.

## 0.9.0-beta.2 (2026-12-28)

### Added

- **An About tab** in the settings, with the `/noh` commands you can use and why the add-on exists.

### Changed

- Hovering over a player of the other faction whom you can't attack no longer shows a nameplate at your cursor. The game doesn't give these players nameplates, so NOH doesn't either. Once you can attack them, hovering works as usual.

### Fixed

- With ForeverUI's nameplates, glows are in front of the nameplate again, not hidden behind it. The nameplate's text still shows on top of the glow.
- I'd Hit That's marker is also in front of ForeverUI's nameplates.

## 0.9.0-beta.1 (2026-12-28)

The first beta. I'd Hit That is still being tested, so please report anything that looks wrong with it.

### Changed

- **Nameplates now stay hidden in combat for every unit type**, until you hover over or select the unit. Before, neutral and enemy units showed theirs while they were fighting.
  - To see a type's nameplates during fights, click the crossed swords beside it on the Hover tab.
  - If you already have the add-on, your settings stay as they are. To switch, click the crossed swords that have a red NO symbol.

## 0.9.0-alpha.10 (2026-12-27)

### Added

- **A Testers tab** in the settings, with a problem report to copy and a way to try the add-on on its own. It's for people helping to test, and it stays hidden unless you've been asked to turn it on.

### Fixed

- With the game's own nameplates, the nameplate at your cursor now matches the one you see when you select the unit:
  - It shows a player's full name, surname included.
  - It shows the unit's level even when it's the same as yours.
  - Its name and health bar have the same colors.
- The names NOH shows over players' heads include surnames too.
- Friendly players' names over their heads are the same blue as their health bars, not a lighter one.

## 0.9.0-alpha.9 (2026-12-27)

The first public release of Nameplates on Hover, as an alpha. It hides nameplates in World of Warcraft: Forever until you hover over a unit, then shows that unit's nameplate at your cursor.

It's an early version. Much of it hasn't been widely tested in game, so expect some rough edges.

### Added

- **Hover to reveal** for the unit types you choose: players, pets and NPCs, friendly, neutral or enemy.
- **Group Focus**: hover over a friend, guild member or party member, and the group's other nearby members show their nameplates too. World bosses and rares have groups of their own.
- **Always On and Hide Others**, to keep your groups' nameplates showing without hovering.
- **Glows** for each group, in its own color and a style you pick.
- **I'd Hit That**, a marker that shows rogues and druids when they're behind their target. It works outdoors only.
- Support for the game's own nameplates and for ForeverUI's.
