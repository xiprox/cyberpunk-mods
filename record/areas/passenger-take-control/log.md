# Passenger Take Control: log

What we found and decided while making Passenger Take Control, newest entry first.
[README.md](../../../mods/passenger-take-control/README.md) says what the mod is; this file says why it's that way.

"User" marks what the user saw or heard in the game.
Paths in entries are from `mods/passenger-take-control/`, unless they start with `record/` or `experiments/`.

## 2026-11-22: The record moves into record/areas

Until this entry the log was `mods/passenger-take-control/RECORD.md`, and its first lines held the mod's status.
The status moved into [plan.md](plan.md), cut to what holds now, and the lines as they stood are kept here:

> Installed: on the user's PC again since 2026-11-16, for the solo test; never shared with the crew.
> On hold since 2026-11-16: the first test ran in a NightCoop session on mirrored cars (below), so a solo test comes before deciding on native work.

## 2026-11-16: The first test ran on NightCoop mirrors

The user asked whether Simple Vehicle Controls could be the cause, so we read both mods' logs for 23:16 to 23:18.

- The test was a co-op session.
  V sat in `seat_back_left` of the host's Hozuki, which on this PC is NightCoop's mirror of peer 0's car (`net id 0x004f8c44`), entered through the back door NightCoop opened (NightCoop's log, 23:16:04).
- Both hacked cars were NightCoop mirrors of the host's traffic, and NightCoop took each one over as the takeover began: "our player remote-controls the mirror of peer 0 — we drive it now, as with the wheel taken (DriverTook)" (NightCoop's log).
- The Emperor stayed remote-driven for 8.8 s and never moved faster than 0.3 m/s (23:16:31 to 23:16:40), and this mod never logged the seated context for it.
  The native writes the car's ID to the blackboard only when the car's handle at `+0x228` is set (read in the previous entry's function), so that write probably didn't happen (unverified).
- The Archer stayed remote-driven for 3.0 s, reached 6.7 m/s (5.7 m/s at 2 s), and went back to the host's traffic when it ended (23:17:29 to 23:17:32).
  Whether the user's keys or its speed before the takeover moved it is unknown.
- 100 ms after the Archer's takeover NightCoop logged "our third-person view is on in a passenger seat", and kept the seat's first-person animations: a third-person view came on while V sat, and we don't know whose camera it was.
- Simple Vehicle Controls logged nothing during either takeover.
  It moved V into `seat_back_left` at 23:16:23, before the Emperor, and none of its code touches a camera or remote driving (read in its `game/r6/scripts/SimpleVehicleControls`).

So the test mixed three things: a seat, cars NightCoop mirrors and hands over, and NightCoop's passenger camera handling.
A solo test, with NightCoop out of a session and V entering a front passenger seat by the game's own door, separates the game's behavior from NightCoop's before any native work.

## 2026-11-16: What the native takeover does with V seated

The user asked what else would need changing before cancelling, so we read the native takeover in `bin/x64/Cyberpunk2077.exe` (2.5, the file dated 2026-10-27) with `llvm-objdump`.
The way in was the name: the string `SetVehicleRemoteControlled`, the code that registers a native under it, the script thunk that registration names (`0x142b99b2c`), and the implementation the thunk calls.
Addresses below are this exe's and change with any patch.

- The implementation, `0x142b9687c` (vehicle, enable, unseat passengers, change interactions, and a fourth flag the script thunk passes as false), has no check of whether V sits in a vehicle (read).
  On enable it sets the car's remote-driven flag (`+0x6c5`), writes the car's ID to the player state machine's `EntityIDVehicleRemoteControlled`, sends events to the player and the car, turns on the car's remote camera when the car has one (`+0x598`), publishes the car to the HUD's `UI_ActiveVehicleData`, and starts a repeating timer (`+0x6c8`, reset from `+0x6cc`).
  It reads `IsVehicleRemoteControlCameraTPP` to choose the camera, and on the third-person path applies `GameplayRestriction.NoCameraControl` (read; the camera toggle at `0x142b975c2` flips the same field).
  This overturns the guess in the 2026-11-16 entry below that the takeover itself treats a seated V as the quest case: the takeover runs the same way from a seat.
- Six native callers turn remote driving off (read):
  - `0x1424b36b0`, the car's update: off when the car is farther from the player than `player.vehicleQuickHacks.maxRange`, and, each time the timer runs out, off when `0x142ae45d0` finds V standing on the car (a ray cast down from the player; the native behind the script's `CheckIsStandingOnVehicle`).
  - `0x1409e6634`, as the car is detached; `0x142b958f4`, on a state change; `0x1412bd07c`, a setter that turns it off with something else.
  - `0x142bb65e4`, a driving or physics update, behind flags we couldn't name.
  None of them names a seated player, and which one ended the test's 3 s is unknown.
- So the camera staying in the Hozuki, and the keys not driving the Archer, come from outside the takeover (inference).
  The likeliest place is the camera of the car V is mounted in, which the passenger's state keeps asking for, and which the takeover's "camera on" event to the other car doesn't outrank (unverified).
  Whether the Archer took the driving keys at all is unknown: with the camera in the Hozuki, the user couldn't have seen it move.
- The signal band's script shows it for any remote-driven car that isn't the one V sits in (read in `remote_control_driving_hud.script`), and the native publishes the car to it, so its absence points at the HUD's widget being hidden in a vehicle (unverified).

What a native attempt would take, in order:

1. A RED4ext probe that hooks `0x142b9687c` and logs who calls it with enable off, plus the active camera each frame while driving from a seat. That names the 3 s stop and the camera that wins.
2. A fix for the camera: make the takeover's camera win over the camera of the car V sits in. Its size is unknown until step 1, and it touches the game's camera system, which nothing in this repository has hooked yet.
3. The stop step 1 names, and the driving keys if the probe shows the Archer ignoring them.
4. The HUD band, and the scanner and camera keys while driving from a seat (an Input Loader file).

## 2026-11-16: The camera and controls stay in V's car, and the mod is cancelled

User: the takeover appeared in the quickhacks from a passenger seat, but "my camera was stuck to the car I was in and I couldn't actually control the other car", and the signal band that remote driving shows on foot never came up.
The user had said to cancel and uninstall if getting it to work would be much more complicated.

Logs (CET's `gamelog.log`, the user's PC, seated in `Vehicle.v_standard2_mizutani_hozuki_player`):

- 23:16:31: takeover of `Vehicle.v_standard3_chevalier_emperor`, and no seated remote-driving context followed, so the game never counted that car as remote-driven.
- 23:17:29: takeover of `Vehicle.v_standard2_archer_quartz_gt`, and the seated remote-driving context began in the same second, so the native takeover marked the car remote-driven and wrote it to the blackboard.
- 23:17:32: the context ended by itself after 3 s, with no exit-key line, so the game ended remote driving, not the mod.

So the script half worked: the hack was offered, and once the game entered remote driving, the input context switched.
What didn't is native: moving the camera to the hacked car, sending the driving keys to it, and the on-foot HUD.
`VehicleObject.SetVehicleRemoteControlled` is the same call on foot and from a seat, so the scripts have nothing more to change, and why it gave up after 3 s is unknown.
Making it work would mean a RED4ext plugin reworking the native takeover, which is far more than this mod was meant to be, so we stopped and removed `r6/scripts/PassengerTakeControl` from the game.

## 2026-11-15: The takeover from a passenger seat

The user asked for "a mod that enables vehicle control quickhack when you are in a vehicle (but not a driver)".
We read the game's scripts (Cyberpunk 2077 2.5, `<game>/tools/redmod/scripts`) and `r6/config/inputContexts.xml`, and tried nothing in the game.
A web search found no mod that does this (unverified: one search, 2026-11-15).

### What blocks it

- `VehicleComponentPS.GetQuickHackActions` builds a car's quickhack list, and adds the takeover (`DeviceAction.TakeControlVehicleClassHack`) only when `VehicleComponent.GetVehicle` finds no vehicle V sits in, as driver or passenger (read in `core/components/scriptComponents/vehicleComponentPS.script`).
  Force Brakes, Accelerate, and Explode have no such check, and all four need the perk `Intelligence_Right_Milestone_1`.
- The quickhack panel opens in a passenger seat: `UiQuickHackPanelContextDecisions.CheckRequiredStates` refuses it while V remote-drives a car, and while V is in the `Driving` or `DriverCombat` vehicle state and controls no device (read in `cyberpunk/player/psm/inputContextTransitions.script`).

### What the game does with V seated while a car is remote-driven

- `r6/config/inputContexts.xml` has a context `VehiclePassengerRemoteControlDrive`, "used when player is remotely controlling a vehicle in the quest context, while mounted to the vehicle".
  The passenger state picks the third-person camera when the car V sits in is the one remote-driven (read in `vehicleTransition.script`, the passenger state's `OnEnter`).
  So the game's case is V sitting in the car being driven, and nothing in the scripts has V seated in one car while driving another.
- `VehicleComponentPS.OnToggleTakeOverControl` sends the takeover with `shouldUnseatPassengers = true`, so the hacked car's driver and passengers get out (read in `vehicleComponentPS.script`; unverified from a seat, and the first test settles it).
- The takeover itself is native, `VehicleObject.SetVehicleRemoteControlled`, which `VehicleComponent.OnTriggerVehicleRemoteControlEvent` calls (read in `vehicleComponent.script`).
  Whether it moves the camera to the hacked car while V sits in another is unverified, and the first test settles it.
  If it doesn't, we expect the fix to need a RED4ext plugin, since the takeover is a native call (unverified).
- On a hit, the game ends remote driving only when V isn't in a vehicle (read in `player.script`, `OnHitAnimation`), and the mod leaves that as it is.
- The seated context's events class, `VehiclePassengerRemoteControlDriverContextEvents`, is an empty subclass of the passenger's, `VehiclePassengerContextEvents` (read in `cyberpunk/player/psm/inputContextTransitions.script`).
  So it shows a passenger's hints, and nothing in it ends remote driving on the exit key, which the on-foot class's `OnUpdate` does.
  The context maps `Exit` (read in `r6/config/inputContexts.xml`), and the car V sits in reads that key in `VehicleTransition.HandleExitRequest`, where a press held 0.3 s gets V out (read in `cyberpunk/player/psm/vehicleTransition.script`).
  So without a change, the exit key would take V out of the seat and leave remote driving on (unverified: read, not measured).
- The seated context has no `ToggleVehCamera` and no `VisionActions`, so there's no camera switch and no scanner while driving from a seat (read in `r6/config/inputContexts.xml`, `VehiclePassengerRemoteControlDrive`).
  Adding them would take an Input Loader file, as Passenger radio's does.
- The on-foot context's events, `VehicleRemoteControlDriverContextEvents`, take the save lock `RemoteControl` in `OnEnter` and release it in both `OnExit` and `OnForcedExit`, and the seated context takes none (read in `cyberpunk/player/psm/inputContextTransitions.script`).
  The mod adds none, because `VehiclePassengerContextEvents` has no `OnForcedExit` to release it in, so a forced exit would leave the lock on and V unable to save until a restart (unverified: we don't know when the game force-exits a context).

### What we built

- A wrap of `GetQuickHackActions` that adds the takeover for a passenger in another car, not for a driver.
  It grays the hack out for the game's on-foot reasons: out of range, a car already remote-driven, a bike V stands on, the car's quickhacks off, the car destroyed or disabled, or the car in a speed-limited area.
  It then runs the game's finishing step, `FinalizeGetQuickHackActions`, which applies the cyberdeck and perk checks and marks whether the hack is a crime (read in `cyberpunk/devices/core/scriptableDeviceBasePS.script`).
  It's a wrap rather than a copy of the game's function, so other mods' changes to the list still apply.
- Wraps of the passenger context's events.
  In the seated remote-driving context, while the car driven isn't the one V sits in, the exit key ends remote driving, as on foot, and the on-foot hint (`LocKey#36196`) replaces the passenger's.
- A wrap of `IsExitVehicleBlocked` that shuts the seat's way out while V drives another car.
  After the exit key ends remote driving, the way out stays shut until the key comes up, so the same press doesn't also take V out of the seat.
- Log lines for each of these, in CET's `gamelog.log`.

It compiles on 2.5 beside the installed mods, and no installed mod's redscript touches the functions it wraps (measured with `tools/check-scripts.ps1` and a search of the game folder's `.reds` files, 2026-11-15).

### What NightCoop hooks

NightCoop hooks `VehicleComponentPS.OnVehicleOverrideAccelerate`, `OnVehicleOverrideExplode`, and `OnVehicleOverrideForceBrakes`, but not the takeover (read in `vendor/nightcoop-sdk/docs/do-not-hook.md`).
So what partners see of a car taken over from a seat is unknown until the co-op test.
