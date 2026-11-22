# Passenger Take Control

Adds the cyberdeck's takeover hack for cars to the quickhacks you get in a passenger seat, so you can take control of a car while riding in someone else's.
The game offers that hack only on foot.
From a seat it costs the same RAM, needs the same perk and cyberdeck, and grays out for the same reasons as on foot.

## Using it

1. In a passenger seat, scan a car and pick the takeover from its quickhacks.
   The car's driver and passengers get out, and you drive it with the driving keys.
2. To stop, press the key you get out of a car with.
   You stay in your seat; let go of the key before pressing it again to get out.

## What it needs

- redscript.
- Cyberpunk 2077 2.5.

## Installing and removing

Copy `r6/scripts/PassengerTakeControl` into the game folder, keeping the path.
To remove it, delete that folder.

## What it works with

- **Co-op on NightCoop:** not tried yet, so we don't know what partners see of the car you take over.
- **Other mods:** a mod that adds to a car's quickhacks keeps working, since this one adds to the game's list rather than replacing it.
- **Game patches:** made for 2.5. If a patch changes when the game grays out the takeover on foot, the takeover from a seat keeps 2.5's reasons until the mod is updated.
- **Linux:** nothing in it is Windows-only; not tried.

## Known limits

- While you drive from a seat, you can't scan or switch the camera: the game's controls for that case have no keys for either.
- You can save while you drive from a seat, which the game blocks when you drive a car remotely on foot, and we don't know what that save loads into.

## Bug reports

With Cyber Engine Tweaks installed, close the game, then send `bin/x64/plugins/cyber_engine_tweaks/gamelog.log` from the game folder.

## For developers

### How it works

One redscript file, `game/r6/scripts/PassengerTakeControl/PassengerTakeControl.reds`, changes three things the game does, and logs each step:

- The mod adds the takeover to a car's quickhack list while V is a passenger in another car, and builds it as the game does on foot.
- In the controls the game uses while V remote-drives a car from a seat, the exit key ends remote driving, as it does on foot, and its hint says so.
- The seat's own way out stays shut while V drives another car, and after the exit key ends remote driving it stays shut until the key comes up, so one press doesn't also take V out of the seat.

The mod leaves the game's quests that remote-drive the car V sits in as the game plays them.
[The log in record/areas/passenger-take-control](../../record/areas/passenger-take-control/log.md) has why each change is this way, and [its plan](../../record/areas/passenger-take-control/plan.md) what's still untested.

### Installing and sharing

The commands to check and install it are in [CLAUDE.md](CLAUDE.md#checking-and-installing).
The crew gets it through Choom Collector's Mods tab, as the folder `r6/scripts/PassengerTakeControl`.
