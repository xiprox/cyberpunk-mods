# Passenger Take Control

The cyberdeck's takeover hack on cars, from a passenger seat; [README.md](README.md) says what it does and how it's built, and its [plan](../../record/areas/passenger-take-control/plan.md) and [log](../../record/areas/passenger-take-control/log.md) where it stands and why.

- The mod's log lines start with `[PassengerTakeControl]`, and `FTLog` writes them to CET's `bin/x64/plugins/cyber_engine_tweaks/gamelog.log` (measured, [Simple Vehicle Controls' log](../../record/areas/simple-vehicle-controls/log.md), 2026-11-14, "First run, on the Hellhound").
  CET writes that file only when the game closes, so read it after the game has closed ([Vehicle Customizer's log](../../record/areas/vehicle-customizer/log.md), 2026-11-06, "The buying crashes were the screen's own code: an array function on a function's result").
  In a player's folder of the collected logs, it's `game/bin/x64/plugins/cyber_engine_tweaks/gamelog.log`.
- After a game patch, compare the passenger branch of the `GetQuickHackActions` wrap with the game's function in `<game>/tools/redmod/scripts/core/components/scriptComponents/vehicleComponentPS.script`, and change the wrap to match: the branch repeats the game's on-foot rules for the takeover.
- When you report a change or write its commit, say what went untested in the game.

## Checking and installing

Run these from `mods/passenger-take-control`.

1. Check the scripts.
   The log shows no `ERROR` line.

   ```bash
   powershell -File ../../tools/check-scripts.ps1 -Mod passenger-take-control
   ```

2. If the game is closed, install.
   It prints `installed r6\scripts\PassengerTakeControl`, and refuses while the game runs.

   ```bash
   powershell -File tools/install.ps1
   ```

## Commits

The scope is `takeover`, with one change per commit.
