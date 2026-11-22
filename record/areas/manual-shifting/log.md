# Manual Shifting: log

What we found and decided while building Manual Shifting, newest entry first.
"User" marks what the user saw or felt in the game. Everything else came from the exe, logs, code or tests.
Paths in entries are from `mods/manual-shifting/`, unless they start with `record/` or `experiments/`.

## 2026-11-22: The record moves into record/areas

Until this entry the log was `mods/manual-shifting/RECORD.md`, and its first lines held the mod's status.
The status moved into [plan.md](plan.md), cut to what holds now, and the lines as they stood are kept here:

> Installed: the HUD (the entry below), on the user's PC on 2026-11-15 (hashes checked; 124 tests passing, every pattern found, its redscript compiling beside the installed mods), on top of the automatic gearbox (the second entry below), the fix for the crash on shifting into N with the automatic clutch (the third entry below), the gears spaced by the game's own pull and the physical drivetrain. Not shared with the crew.
> Played once on 0.1.0 (2026-11-14): every pattern found, the car taken over, shifts with the clutch work, and the game's own shifts are refused. 5th stalled at 110 km/h (entry below).
> Played on the real-gears and keys build (2026-11-14): shifting "feels better now", keys hidden, gear kept after a stall. Stalls were far too eager (entry below).
> Played on the idle-control build (2026-11-14) in the Hella, the Nazaré and the 911: the gears were squeezed together (the second entry below).
> Not yet checked in the game: everything in the HUD; everything in the automatic gearbox; the crash fix; everything in the new gears build; from the idle-control build, creeping in 1st, ABS and the slower launch; W in reverse, the automatic clutch, the Custom key rows.

## 2026-11-15: A HUD in place of the game's speedometer, in both cameras

The user asked for a better HUD than the text readout.
We proposed a cluster in the game's style beside the game's third-person speedometer, with nothing in first person, where the car's own dashboard is the gauge.
The user wanted it in first person too, "since the cars' own dashboards vary and some aren't very readable".
So the plan became one cluster in both cameras, in the game's speedometer's place, with that one hidden, and the user approved it after a mockup ("Build it").

What the game has (read in `tools/redmod/scripts/cyberpunk/UI/vehicles/`, game 2.5):
- `car_hud.script`'s `hudCarController` is the third-person speedometer: the speed and a row of RPM chunks, shown only to the driver and only while the third-person camera is on. Its `OnGearValueChanged` is empty, so no gear is shown.
- It works the speed out from the vehicle blackboard's `SpeedValue` through the curve `vehicle_ui` / `speed_to_multiplier`, in miles per hour, times 1.60934 for km/h, by the setting `/interface` `SpeedometerUnits` (index 1 is mph).
- The dashboards' and the bike's gear displays read the blackboard's `GearValue`, and they disagree on what 0 is (one shows it as Neutral). The HUD doesn't use `GearValue`, so it doesn't matter to it.

Built:
- `game/scripts/ManualShiftingHud.reds`, a script service on the HUD layer, as Headset's HUD is. CET ticks it every frame. It reads the gear, selector, RPM, clutch and states from the plugin's new `Hud*` natives, and the speed the way the game's speedometer does.
- At the bottom right: the gear (the automatic's R, N and D, with the gear D is in), the speed in the game's units, 16 RPM segments from 0 to the engine's max with the last two as the redline, and the manual gearbox's clutch as a line.
- The shift light blinks the lit segments cyan: in the automatic at its own up point for the current demand, in the manual at 0.92 of max RPM (`shift_light_of_max`). Never in the top gear.
- Lugging, the drive model's judder before a stall, lights the segments yellow. "N > 3" in yellow while a gear grinds without the clutch. A stall or a dead engine dims the manual's gear and shows how to start it. A selector move the automatic refused blinks that letter yellow for 0.8 s.
- While the HUD shows, the game's speedometer is see-through: `hudCarController`'s `OnInitialize` hands its root to the HUD, which sets its opacity to 0 every frame and back to 1 when the mod lets go of the car. The game shows and hides it by visibility, which this leaves alone.
- The menu's "Gearbox HUD" switch (setting `hud`) replaces "Gear readout"; the old `readout` setting carries over. The ImGui readout is gone.
- The plugin hands its `scripts` folder to RED4ext, so the HUD's scripts compile only when the plugin loads.

Not known until the game runs it:
- where the cluster sits against the game's speedometer, and its size: the margins (110 from the right, 90 from the bottom) and the sizes are guesses on Headset's finding that the HUD layer is about one unit to a screen pixel;
- whether a widget anchored bottom right with those margins sits where we think;
- whether the HUD layer hides the cluster in photo mode and scenes, as the game's own HUD is hidden;
- whether the game's speedometer stays see-through through camera changes, getting in and its intro animation;
- whether the shift light at 0.92 of max RPM comes at a useful moment in the manual, and whether the automatic's flashes too briefly to mean anything, since it shifts as soon as it lights.

## 2026-11-14: An automatic gearbox with R, N and D, on the same real gears

The user asked for a second mode, automatic shifting with a real selector, because with the game's own automatic "S being both brake and reverse" is a constant annoyance.
We proposed an automatic on the mod's real gears and drivetrain, with the mod's own shift points and a torque converter in place of the clutch (user: "Build it").
The proposal had a P as well, held by the brake; the user dropped it: "I think P is unnecessary."

Built:
- The menu's "Gearbox" picks Manual, Automatic or The game's (setting `gearbox`). The old switch, `enabled` set to false, reads as The game's. The Clutch row shows only for Manual.
- The selector: Up and Down step along R, N and D, Up toward D. R goes in only below 1.5 m/s forward, and D only above -1.5 m/s, rolling back. On getting in, or on switching over from the manual gearbox, the selector is wherever the gear is.
  Into N is an instant shift; into a gear uses the game's own timing, as its automatic does. Both start in the gearbox update, as every shift of the mod's does.
- The shift points rise with the driver's demand, from 0 for a light foot to 1 floored:
  - up at 0.4 to 0.94 of max RPM, down below 1.25 times idle to 0.5 of max;
  - a shift goes only into a gear that turns the engine at least 200 RPM inside the other point, so it doesn't hunt. A downshift skips gears to get back over the down point, as when braking hard. At least 0.6 s passes between shifts.
  - A key's throttle is all or nothing, so the demand is the throttle followed over 0.4 s while pressed and 1.2 s while lifted. Holding W at 110 km/h in the 911's 5th drops to 4th after about a second (tested).
  - Tested for the 911 at every demand and speed: no shift is undone by the next.
- The torque converter is the clutch's engagement, worked by the mod:
  - 0.35 at idle, so the car creeps in D and R, rising to fully in 1500 RPM over idle, and letting go below 0.92 of idle, so the engine never stalls;
  - fully in (its lock-up clutch) once the car turns the engine at idle or above in the gear, with the throttle under 0.5;
  - below that speed the brake opens it. In a real car the brakes hold against the creep, but in the game a coupled wheel's spin is set from the drivetrain's speed (the scouting entry), so they'd lose to it.
  - In N it turns free, so D and R take up from nothing rather than starting fully in. During the game's own shift the game works the clutch.
- The converter multiplies torque while it slips. The RPM step divides the wheels' load by the load ratio (first drive entry), so the mod multiplies the load ratio by the converter's torque ratio: 2 with the car still, falling to 1 where the gear's RPM at the road's speed is 0.85 of the engine's. The wheels' inertia is multiplied by the same, so the engine feels it as before.
- No judder and no stall with the automatic; the starter turns only in N. The clutch key isn't used, so the game keeps it.
- Every number above is in `tuning.ini`.

Not known until the game runs it:
- how the creep and the brake's hold feel, and whether the converter letting go under the brake shows as a jolt;
- whether the doubled torque spins a powerful car's wheels pulling away;
- how the shift points feel on a keyboard, where holding W reads as flooring it after a second;
- how the game's timed shift, which goes through N for the gear's shift time, feels as an automatic's shift.

## 2026-11-14: A crash shifting into N with the automatic clutch, from starting shifts in the wrong place

The mod crashed the user's game twice, at 19:47:23 and 20:01:06, both with the automatic clutch, shifting from 1st into N while rolling.
The "Game crash investigation" session found it and sent the evidence. We checked it against xip's collected logs (`Choom Collector Logs/2026-11-14 2HN-ZHN/xip`):
- NightCoop's crash log has an access violation at `Cyberpunk2077.exe+0x6e038c` both times, called from `ManualShifting.dll+0xd3ab` (the RPM step hook's call to the game's step) through `+0x6e0a8f`.
  The registers were `rax=00000000ffffffff`, `rcx=00000005fffffffa` and `r10` the gearbox: gear entry -1, read about 192 GB past the gearbox.
- Each mod log's last line is `1 to N (automatic clutch)`, in the crash's millisecond and on its thread (10276 and 29324).

The cause, read in the exe:
- At `0x1406e0358` the RPM integrator, during a shift with the clutch in, reads the previous gear's entry if the clutch's state is 1 ("coming out"), and otherwise the pending gear's. `0x1406e038c` is that read.
- A timed shift into N (`ChangeGear` with `instant` false) sets the pending gear to -1. The torque step then sets the state to 1 for it (`0x1406e373f` to `0x1406e379e`), so in the game the read always lands on the previous gear.
- The game starts every shift in the gearbox update, which runs first in the car's update, before the torque step. The mod started its shifts inside the RPM step hook, after the torque step had run.
  So on the shift's first update the state was still the one from before the shift, 0, and the read landed on entry -1. The mod's own clutch write that update was 0 too, but leaving it out wouldn't have helped.
- Only timed shifts into N can do it. Instant shifts (the manual clutch) never run a shift timer, a timed shift into a gear reads a real entry, and with the clutch open the RPM step skips the integrator. Of the seven shifts from 1st into N in those two runs, the two that crashed were the rolling ones with the clutch in.

Fixed: the RPM step queues the shift it decides on, and a new hook on the gearbox update (`0x1406e2e6c`, pattern `GearboxUpdate`) starts it there, after the game's own update and before the torque step, as the game starts its shifts.
A shift now starts one update after it's decided, about 16 ms at 60 fps. The model's next update sees the shift's result in the same update as before, since the gearbox update runs before the RPM step.
Not checked in the game: that shifting into N with the automatic clutch while rolling no longer crashes.

## 2026-11-14: Gears spaced by the game's own pull, and a fully physical drivetrain

The user asked whether the entry below's proposal was the right fix or the easy one. It was half each:
- The spacing from the game's torque multipliers is the only gearbox the game's data has, so it keeps each vehicle's gearbox the way it was tuned. It also lets top speed come from the engine against the air, not from a rev limiter in a fake top gear (user: "agreed").
- The proposal kept the game's one load ratio in the calibration, though it's 15 in all three vehicles, where the Hella's 1st turns the engine 18.94 times per wheel turn. It left the wheels' inertia divided by the ratio where a real drivetrain divides by its square. And "each gear pulls exactly as hard as stock" holds only at the same engine RPM: at the same road speed the RPM differs, and the torque curve with it.

Decided (user: "build it"), and built:
- `GearsFromTorque`: R and 1st as `RealRatio` makes them, then each other forward gear 1st's ratio times its torque multiplier over 1st's. It's refused, with a warning in the log, when the multipliers don't fall gear by gear; then each gear keeps its own redline speed, as before.
  The 911's become 14.17, 8.80, 6.35, 5.05 and 4.07 (tested). Every multiplier is 1st's, as before.
- In the RPM step the load ratio (engine +0x74) is the gear's ratio times the drivetrain's efficiency, 0.9 (`drivetrain_efficiency`).
  The wheels' inertia (engine +0x20) is multiplied by the game's load ratio times the efficiency over the gear's ratio. The RPM step divides it by the load ratio, so it ends up divided by the ratio squared, and matches the game's where the gear's ratio equals the game's load ratio (tested). Both are put back after the step.
- Each vehicle's overall pull then moves by its 1st's ratio over the game's 15, times 0.9: the Hella about +14%, the 911 about -15%, the Nazaré about the same.
- Not known until the game runs it:
  - each vehicle's top speed, now where the engine stops pushing faster against the air;
  - how the pull per gear feels against stock;
  - bike reverse: the Nazaré's R is 71.49, so it pulls about five times stock.

## 2026-11-14: The real gears are squeezed together, and the top ones pull too hard

User, on the idle-control build, in the Archer Hella, the Arch Nazaré and the Porsche 911: "the gears seem to be all out of whack. there's barely any point to them."
On full throttle you go through the gears at once and are in the top gear almost at once. Going up to 6th in the Hella and quickly dropping to 2nd still revs at the maximum. In the Nazaré, going from 2nd up to 6th, the RPM barely drops.

The log (`manualshifting-2026-11-14-16-54-42.log`, measured on Cyberpunk 2077 2.5) has three vehicles. The game's data names them (read in their tweak files under `<game>/tools/redmod/tweaks`):

| Vehicle | Engine data | Redline | The mod's ratios, 1st to top |
| --- | --- | --- | --- |
| Porsche 911 | its own, in `v_sport2_porsche_911turbo.tweak` | 7000 | 14.17, 9.79, 8.17, 7.13, 6.29 |
| Archer Hella | `VehicleEngineData_4_Regular_Medium` | 5300 | 18.94, 11.24, 9.13, 7.10, 6.44, 6.42 |
| Arch Nazaré | `VehicleEngineData_Arch` | 6450 | 16.48, 9.80, 7.97, 6.94, 6.15, 5.40 |

- On full throttle the Hella went through all six gears in 12 s, to 27 m/s, and was near its redline in 6th by 30 m/s. The Nazaré was in 6th at its redline at 30 m/s, its wheel turning a third faster than the road.
- The ratios are squeezed because the earlier entry's `RealRatio` takes each gear's top speed from where the game's line reaches the redline, and the game's bands are squeezed at the top.
  The Hella's bands are 0–9, 7–15, 13–20, 18–26, 24–30 and 28–32 m/s. Its 5th and 6th both reach the redline at about 116 km/h, so they're the same gear.
- The game's torque multipliers are a real gearbox. In the stock game they set how hard each gear pulls, since the engine feels the wheels through one ratio in every gear (the earlier entries).
  - Hella: 1.2, 0.7, 0.55, 0.41, 0.34, 0.29, a 4.1× spread, with steps from 1.71 down to 1.17.
  - 911: 0.87, 0.54, 0.39, 0.31, 0.25, a 3.5× spread.
  - Nazaré: 1.15, 0.75, 0.53, 0.41, 0.30, 0.25, a 4.6× spread.
- Flattening the multipliers to 1st's, with these squeezed ratios, makes the high gears pull harder than stock. The earlier entry guessed 2nd to 4th would pull a quarter to a third less. In fact each gear pulls more than stock, the higher the more, up to the Hella's 6th at 1.40×, the 911's 5th at 1.55× and the Nazaré's 6th at 1.51×.
  That's the Nazaré's wheelspin in 6th, and why the RPM barely drops on a shift up: the wheels spin up instead.
- Also seen: the learnt wheel size on the Nazaré wandered between 22 and 34 wheel RPM per m/s, where the cars held steady at 24.7 and 25.5. Not looked into.

Proposed, not decided: each forward gear's ratio as 1st's times its torque multiplier over 1st's, with the engine loaded through that ratio.
Then each gear pulls exactly as hard as in the stock game, 1st keeps the game's ratio, and the gears are spread the way the game made them pull. With the multipliers flattened as before, the gears' redline speeds would be:
- Hella: 40, 68, 86, 116, 139 and 163 km/h, where the mod's are 40, 67, 82, 105, 116 and 116;
- 911: 72, 116, 161, 202 and 251 km/h, where the mod's are 72, 104, 125, 143 and 162;
- Nazaré: 48, 73, 104, 134, 183 and 220 km/h, where the mod's are 48, 80, 99, 113, 128 and 146.

The top gears then run out far above the stock top speeds, which the game's rev limiter set in the top gear. A car would top out where the engine can't push harder against the air, and where that is is unverified.
The other choice keeps the stock top speeds, with every gear 1.40 to 1.55 times shorter. Every gear would then pull that much harder than stock, and 1st would top out at 28 to 47 km/h.

## 2026-11-14: Stalls only when a real car would: idle control, ABS, and a slower clutch pulling away

User, on the real-gears build: "shifting feels better now but the stalling seems too aggressive. sometimes you can't even start the car because it keeps stalling if you don't also hit the throttle."
Also (user): in slow traffic you can drive in 1st, come off the throttle, and the car keeps crawling on by itself; it only stalls if you then brake without the clutch.

The log (`manualshifting-2026-11-14-15-48-55.log`):
- **The new parts worked.** Each gear's line was rewritten (the first car's 5th went from -13400 + 18.33 to 6.29, its multiplier from 0.25 to 0.87). The arrows were hidden from the game (`hiding key 0x25` and so on). A stall left the car in gear.
- **Pulling away without throttle stalled every time,** within a second: `started in 1`, then `stalled in 1 at 394 RPM, 0.1 m/s`.
  The governor's push, 15% of 300, barely beats the engine's own friction, which the game takes off at zero throttle. Rolling in 5th at 4 m/s it held 770 RPM for seconds, but it can't get a standing car moving.
  The key also let the clutch out in 0.5 s, gripping over a quarter of a second, where a foot pulling away takes a second or more.
- **Stalls at speed came while braking hard.**
  - `stalled in 5 at 439 RPM, 15.4 m/s`: 0.37 s after 20 m/s, so 12 m/s² of braking. 5th at 15.4 m/s is about 2400 RPM.
  - `stalled in 5 at 476 RPM, 10.6 m/s`: after 14 m/s, 8 m/s².
  The brakes dragged the driven wheels, and the engine coupled to them, down far faster than the car slowed. In the game that can't happen, because RPM never drops below idle.
  The two stalls just after downshifts to 2nd at 24 and 17 m/s are likely the same, but the log had no brake pedal to prove it.
- The starter refused in gear without the clutch four times running (`the starter won't turn in 1 with the clutch out`), so the readout didn't say what to do.

Built (user: "go ahead"):
- **The idle governor** pushes up to 35% of the engine's torque, reached 200 RPM under idle (it was 15% at 150). That's enough to hold idle and creep in 1st, as an engine's idle control does.
- **ABS while braking:** with the clutch in and S pressed, the RPM floor is at least 0.85 of what the road's speed turns the gear at. So the driven wheels keep turning with the road, and braking without the clutch stalls only once the car is slower than the gear at idle.
  It stalls only below the stall RPM, and not while that floor holds it above.
  The road's speed in wheel RPM comes from the wheels' size. The driver model learns it per car (`WheelRpmPerMs`), from the wheels' RPM over the car's speed:
  - in neutral off the brakes, or with the clutch fully in, off the brakes and under 0.3 throttle;
  - above 3 m/s, averaged.
  Until it's learnt there's no ABS.
- **Pulling away:** when the clutch key is let go and the road's speed would turn the gear under idle, the pedal comes up over 1 s (`launch_release_s`). After a shift at speed it's still 0.5 s.
- **The readout** says `stalled: clutch + starter`.
- **The log** writes the last second before each stall, a line every 0.1 s: gear, RPM, the wheels' and the road's RPM, speed, clutch, throttle, brake, torque and the floor. The state line has the brake and the learnt wheel size.
- **The tuning file** is brought up to date on start. Its commented-out lines get this build's starting values (the user's still said governor 0.15), missing numbers are added, and opened lines stay as they are.
- Not known until the game runs it:
  - whether 35% creeps in 1st without throttle, and still stalls a high gear from a standstill;
  - how the ABS floor feels braking, since it also pulls RPM up to the road's speed when braking during a downshift;
  - whether the downshift stalls were braking.

## 2026-11-14: The gearbox on the arrows, hidden from the game while driving

User, on 0.1.0: E and X didn't work as gear keys. E is cyberware (overclock) and X the healing item, and both still work while driving.
My first look at the keys only read mappings named for vehicles. The game's driving context (`VehicleDriveBase` in `r6/config/inputContexts.xml`) also includes:
- `IconicCyberware` (E) and `UseConsumable` (X);
- `LeanFB`/`RockFB` (LShift and LCtrl, which lean a bike);
- UIExploration, VisionActions, PhotoMode and QuickLoadAndSave.
T opens notifications. `tools/driving_keys.py` now lists every key the driving contexts use. Around WASD none is free, and the arrows are the game's second set of driving keys (accelerate, brake, steer).

Decided (user): a menu setting "Shift with: Arrows, WASD or Custom".
- Arrows (the default): Left clutch, Up and Down shift, Right starter.
- WASD: the same on A, W, S, D, for players who drive with the arrows.
- Custom: the four key rows, shown only then. Native Settings can't grey a row out, but it can add and remove rows. The first time, Custom starts from the layout the player had, then keeps its own keys (`custom_keys`).
- The cost was accepted: dialogue choices that come up while driving can't be picked with hidden arrows, and the right hand leaves the mouse to shift.

Built:
- While the player drives with the mod on (its car updated in the last 0.2 s, not under autodrive or a scene), the game doesn't see the mod's four keys.
  The game reads the keyboard and mouse through raw input (it imports `GetRawInputData` and `RegisterRawInputDevices`, not DirectInput). The plugin hooks user32's `GetRawInputData` and turns those keys' events into `VKey 0xFF`, `MakeCode 0xFF` (the keyboard's overrun code), and mouse buttons' bits into nothing.
  A key that went down before the hiding began still comes up for the game, so it isn't left held. Shift, Ctrl and Alt are matched by side from the scan code and the E0 flag. The mod's own key thread reads `GetAsyncKeyState`, which the hook doesn't touch.
- If the hook fails, the gearbox still works and the log says the game sees its keys too. The log says `hiding key 0x26 from the game while you drive` the first time it hides each key.
- Not known until the game runs it:
  - whether the game takes its keyboard only from raw input (it also imports GameInput, likely for controllers);
  - whether a hidden key really does nothing in the game;
  - whether adding and removing the Custom rows while the menu is open works in Native Settings.

## 2026-11-14: Real gears, the load through each gear's ratio, and a warning before a stall

Built after the first drive (entry below), with the user's choice of fully physical gears. Still 0.1.0 by number; the log's `built` time tells the builds apart. Nothing of it has run in the game.

- Real gears, in the car the player drives:
  - When the mod takes over a car, each forward gear's line becomes a ratio through zero that reaches the redline (engine +0x6C) at the same wheel RPM as the game's (`RealRatio`). Lines already through zero, 1st and R in the first car, stay.
  - Every gear's torque multiplier becomes 1st's, since in the game it stood in for the ratio.
  - The log lists each gear's line before and after. The game's lines and multipliers go back when the mod lets go: on getting out, on the mod being switched off, under autodrive or a scene, and on unload. They go back only if the mod's values are still there, read under SEH, in case the car is gone.
  - For the first car, the ratios become 14.2, 9.6, 8.0, 7.0 and 6.3, with R at 22. 5th turns about 5100 RPM at 110 km/h and reaches idle at about 20 km/h.
- The load through each gear's ratio: during the RPM step the engine's +0x74 is multiplied by the gear's ratio over 1st's (`LoadScale`), then put back.
  So the wheels load the engine through the gear, calibrated on the game's own 1st: a tall gear works the engine harder and pulls less, a short one the other way.
  The wheels' inertia goes through +0x74 too, so it scales with the ratio, not with its square as in a real drivetrain; it's small next to the car's mass.
  A guess for the first car, from the ratios and the game's multipliers it doesn't log: 2nd to 4th pull about a quarter to a third less than stock.
- A stall leaves the car in gear. With the engine off, the automatic gearbox's update calls the gearbox reset (`0x14081dd80`), which sets N directly, past ChangeGear. That's why 0.1.0's stall ended in N.
  The reset is hooked, and refused only when its return address is that one call (`0x1406e314c`; the plugin checks the call's target before trusting it). Its six other callers go through.
- Rev matching and the automatic clutch use the driven wheels' RPM (engine +0x1C), which the gear lines are in. With the clutch out it's measured, so a clutchless shift compares against the real wheel speed.
- The judder now also comes off the throttle when the wheels drag RPM under idle with the clutch in. Slowing in too high a gear shudders before it stalls.
- The log names both gears of a shift ("2 to 3"), and the state line has the wheels' RPM.
- Not known until the game runs it:
  - how each gear pulls compared with stock;
  - what engine +0x74 is in each car (logged);
  - whether the torque multipliers were what the car's pull per gear rested on;
  - whether a stalled car rolls freely in gear (with the engine off, the physics step uncouples the wheels).

## 2026-11-14: First drive: 5th stalled at 110 km/h, because the game's gears aren't ratios

User, on 0.1.0: shifted up to 5th, came off the throttle at a slow highway speed, and the car stalled without them noticing, with no struggle first. "That's not how it works."
The log (`manualshifting-2026-11-14-15-05-52.log`) has `stalled in 5 at 494 RPM, 30.2 m/s`. Two seconds before that it was 5th at 31.4 m/s and 5005 RPM with the clutch pressed, then 675 RPM once it came up.

The cause is in the game's gears:
- The lines are in wheel RPM, not m/s. The engine's +0x1C is the driven wheels' RPM: the physics step turns it into their spin with 2π/60, and ChangeGear's downshift multiplies it by b.
  Coasting in 1st with the clutch in, the log has RPM at 380 per m/s, so 26.8 wheel RPM per m/s, a wheel of 0.36 m.
- The car in the log (idle 900, max 7000) has these lines, RPM = a + b × wheel RPM:
  R 0 + 22.0, 1st 0 + 14.2, 2nd -2022 + 12.6, 3rd -6686 + 16.0, 4th -11000 + 18.3, 5th -13400 + 18.3.
  The game makes each one from its gear's speed band and RPM band, so the slopes are all alike and each gear is moved along by its offset. 5th reaches idle at about 105 km/h and 0 RPM at about 97 km/h. The game's own gearbox never runs a gear below its band, so this never showed.
- The engine feels the wheels the same way in every gear. The RPM step divides the wheels' torque (+0x28, summed by the physics step) and their inertia (+0x20) by engine +0x74.
  That's computed once from the car's geometry (`0x1406e1a30`), and nothing in the gearbox or engine code rewrites it on a shift. So the slope doesn't change how hard a gear pulls: that comes from the torque curve at the RPM and the gear's torque multiplier (+0x10).
- 0.1.0 bugs this showed:
  - Rev matching compared against the lines with m/s instead of wheel RPM, so no gear but 1st and R could ever match.
  - The judder came only with throttle, so coasting down to a stall gave no warning.
  - The log printed "1 to 1" for "1 to 2" (one buffer for both names).
- Also seen: after the stall the gear was N on its own, with the game's shifts refused, so the game's engine-off sets it some other way. Not looked into yet.
- Decided (user): real ratios, fully physical. The other choice kept the game's pull per gear and changed only how RPM follows speed.

## 2026-11-14: 0.1.0, every gear by hand, with a manual clutch or an automatic one

Built to the decisions in the entry below; nothing of it has run in the game.

- The plugin finds its four functions and seven witnesses by byte pattern (`src/game/patterns.hpp`, made and checked by `tools/patterns.py`). If any one is missing or in more than one place, it logs which and hooks nothing.
- `ChangeGear` (`0x14081DB9C`) is hooked: in the player's car every gear change that isn't the mod's own is refused. That covers the automatic gearbox, the snap to the right gear on getting in, and the game's moves into and out of reverse. Autodrive and scenes are let through: the CET side tells the plugin when `IsAutoDriveModeEnabled` or `IsInQuestOrScenePhysicsState`.
- `AssignPedals` (`0x1406E21D8`, one caller, in the brakes' update) is hooked. The brakes' update swaps the pedals in reverse, or rolling back in neutral (vehicle `+0x2AB`, S the throttle and W the brake); the mod keeps them unswapped, so W drives in reverse and S always brakes.
- `EngineRpmStep` (`0x1406E0A58`, one caller, the last step of the drive update) is hooked. Before the game's step it carries out the drive model's decision (`src/drive/model.cpp`):
  - a shift: instant with the clutch, the game's own timing with the automatic clutch;
  - the clutch fraction and state;
  - the idle floor at 0.3 of idle and the max at 1.35 of max while the clutch is in, both put back after the step;
  - the torque: the idle governor's push, the judder, nothing after a stall.
- Shifting is sequential: R, N, 1, 2 and on. Reverse goes in only below 1.5 m/s.
  With the manual clutch it needs the clutch, and a forward gear needs it too unless the revs match: a gear comes out only below 0.15 throttle, and goes in when RPM is within 300 of that gear's RPM at the current speed. Otherwise it stays in N and grinds while the key is held, or for 0.35 s after a tap.
- The manual clutch: the key pushes the pedal in over 0.08 s, and letting go brings it up over 0.5 s. It grips from 0.3 to 0.85 of the way up.
- The automatic clutch: it's in when the car is above the gear's speed at idle. Below that it grips as RPM rises from 150 to 1400 over idle, and it opens under 0.92 of idle.
- Stalls (manual clutch only): with the clutch over 0.3 in and RPM under 0.55 of idle, the engine dies.
  The CET side turns it off with `TurnEngineOn(false)`, and the starter key turns it on again, only with the clutch in or in neutral. Until then the plugin gives the engine no torque and lets the wheels turn it.
- Every number above is in `tuning.ini` (AppData\Local\ManualShifting), commented out, and is read again within a second of a save.
- Keys, polled like Headset's: E up, X down, LShift clutch, T starter; none is used while driving in the game's own bindings.
  The settings menu goes through Native Settings. The readout is a small CET window in the bottom right with the gear and RPM, "N > 3" while a gear is pushed for, and "stalled".
- Left for later: a controller, a grinding sound or a rumble, the game's shift sound and camera on instant shifts (the game's shift plays them, an instant one may not), a bump start, and a stalled engine in gear holding the car (once the game turns the engine off, the wheels uncouple).
- Not known until the game runs it:
  - whether `IsPlayerControlled` (`0x1401BC74C`) is true only for the car the player drives;
  - whether `TurnEngineOn(false)` stops the physics engine (`+0x60`);
  - whether W really drives in reverse;
  - how the judder feels and sounds;
  - whether the engine sound follows the RPM the mod makes;
  - what an over-revving downshift does to the tyres.

## 2026-11-08: Scouted, with one check in the game on 2026-11-14

Shifting gears by hand in cars and bikes: the user's idea. Scouted by reading the exe (moved here from `ideas/manual-shifting.md` when the mod started).

The addresses are for the 2.5 Steam exe (66,704,848 bytes, base 0x140000000). The plugin finds them by byte patterns, since a game patch moves them.
They came from a full disassembly made by `tools/exe.py disasm` (llvm-objdump, about 600 MB, in `build/`, out of git).

### Decided (user, 2026-11-14)

- Reverse and neutral are shifted by hand too. In the game, S brakes and then drives the car backwards once it stops; with the mod, S only brakes.
- Two clutch modes: a manual clutch by default, and an automatic clutch as an option, where the player only shifts. (At first the user wanted only the automatic one.)
- With the manual clutch, a shift goes in without pressing the clutch when the revs match, as in a real car; otherwise it grinds and stays out.
- A downshift that would over-rev is allowed, not refused.
- In reverse, W drives the car and S brakes, as in a real car.
- Bikes: the user's CET check was made in a car and on a bike, with the same result, so bikes most likely share the code.
- Low speed in a high gear: the engine struggles visibly; the car doesn't roll freely. At idle, the manual clutch stalls the engine unless the player presses the clutch, and the automatic clutch opens just before the stall.

### What the first check showed (2026-11-14)

CET: `GameOptions.SetBool("Vehicle", "BlockChangeGear", true)` while driving. CET does see this config var.

- User: at the top of a gear RPM peaks and no shift happens; that part feels good.
- User: in a high gear at low speed the car keeps accelerating, holding S does nothing, and the handbrake can fight it. After a stop with the handbrake, releasing it makes the car spin its wheels and pull away in that high gear with ease.

The cause, from the code: while the clutch is in, a driven wheel's spin is set to the drivetrain's speed, and RPM never drops below idle.
So below the gear's speed at idle, the engine forces the driven wheels up to that speed: brakes on them lose, the handbrake (which uncouples them) wins, and letting go spins them up at once.
The game never shows this, because its gearbox drops to lower gears and to neutral first. A manual gearbox needs a clutch that opens there.

### What the exe has

- Vehicle (`WheeledBaseObject`): gearbox at `*(veh+0xBC8)`, engine at `*(veh+0xBD0)`, two more drive parts at `*(veh+0xBC0)` (the brakes) and `*(veh+0xBD8)`.
- Each update, `0x1406e247c` (vehicle at this+0x108) runs, in order: the gearbox `0x1406e2e6c`, the brakes `0x1406e1f5c`, the BD8 part `0x1406e0ab8`, engine torque `0x1406e35a8`, engine RPM `0x1406e0a58` (which calls `0x1406e01e8`).
- Input: `0x1406e8e7c` writes the vehicle's +0x264 (W), +0x268 (S), +0x26C (handbrake) and +0x278 (steering), 0..1.
  The brakes' update chooses which pedal brakes and passes it to `0x1406e21d8`. That function writes the flag (+0x2AB) and the throttle into the engine (+0x2B4 = W, or S when swapped, at most +0x2B0), and the brake (+0x2C0).
  The game's scripted driving writes +0x2B4 throttle, +0x2B8 handbrake, +0x2BC steering and +0x2C0 brake itself (`0x140893c04`).
- `0x1401bc74c` (vehicle, flag) compares the handles at +0x5C0/+0x5C8 with +0x5D0/+0x5D8: whether the player controls the vehicle. The vehicle code calls it with the flag set.
- Gearbox: owner at +0, 8 gear entries of 0x30 bytes from +0x18, count +0x198, current gear +0x1C8, pending +0x1C4, previous +0x1CC, cooldown timer +0x1B4, shift timer +0x1AC.
  Gear -1 is neutral, 0 is reverse, 1 and up are forward.
  Per entry (offsets from the gearbox, at index 0): +0x18 down speed, +0x1C up speed, +0x20 min RPM, +0x24 max RPM, +0x28 torque multiplier; +0x34 and +0x38 give RPM = a + b * speed (a flag at +0x44 flips it for reverse).
- `0x14081db9c` ChangeGear(gearbox, gear, instant, ignoreCooldown): every gear change goes through it.
  It refuses during the cooldown unless forced, and when the config var `Vehicle/BlockChangeGear` is on (its value at 0x143917138). A non-instant change goes through neutral for the gear's shift time; an instant one sets the gear at once.
- `0x1406e2e6c` is the automatic gearbox (gearbox, dt). All its decisions end in the one call at `0x1406e32ba`, reverse (0) and neutral (-1) included. It shifts up when RPM reaches the gear's max RPM.
  ChangeGear's other callers: `0x1406e41f0` snaps to the right gear (instant), `0x1406e94cc` goes from reverse to 1st, `0x14081e0ec` to reverse.
- Engine: RPM +0x14 (min +0x68, max +0x6C), drivetrain speed +0x1C, torque +0x24, net torque +0x30, clutch 0..1 +0x34, clutch state +0x38 (0 in, 1 out, 2 neutral, 3 coming in), fuel-cut timer +0x4C, running +0x60.
  - `0x1406e35a8` computes torque, and rewrites the clutch and its state every update from the shift timer: fully in unless shifting or in neutral.
  - `0x1406e01e8` integrates RPM from engine torque and the wheels' load (scaled by the clutch) over the flywheel's inertia. It clamps RPM to min RPM .. max + 100 (`0x1406e0318`).
    It then sets the drivetrain speed: (RPM - a) / b in the current gear with the clutch fully in, otherwise blended toward the real speed by the clutch.
  - `0x1406e3a00` is the rev limiter (a 0.05 s fuel cut).
- The physics step `0x14061ce1c` couples a driven wheel when the engine runs, the clutch is above a threshold and no handbrake holds that wheel (`0x1406e0678`). Its spin is then set to the drivetrain speed (`0x14061d304` to `0x14061d32c`).
- The vehicle's physics object (+0x5F0) has the forward speed at +0xC8, in m/s: the brakes' update counts the car as rolling back below -0.02.

So the engine already simulates a flywheel, a slipping clutch and a rev limiter. What it lacks is a clutch that opens at low speed outside a shift.

An existing mod, Manual Transmission by khaganmv (Nexus Mods 15562), seems to be CET-based; how it works wasn't looked at.
