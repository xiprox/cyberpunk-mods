# Manual Shifting

Adds a real gearbox to the cars and bikes you drive in Cyberpunk 2077: a manual one, where you shift every gear yourself, reverse and neutral included, or an automatic with R, N and D.
With either, S only ever brakes, and W drives in reverse.

## The manual gearbox

- **Up** and **Down** shift a gear at a time: R, N, 1, 2 and on. Reverse goes in only when you're nearly stopped.
- **Left** is the clutch, by default a manual one. Hold it to shift and to pull away, and let it out: it comes up over half a second and grips on the way.
  - With the clutch in, the engine follows the wheels, and its idle control keeps it turning. In 1st you can come off the throttle and crawl along. In too high a gear at low speed it shudders and struggles. Brake to a stop without the clutch and it stalls. **Right** is the starter, which turns with the clutch in or in neutral.
  - Pulling away, letting the clutch key go eases the clutch out over a second. After a shift at speed it comes up in half a second.
  - Braking, the wheels keep turning with the road, as with ABS, so the engine follows the car's speed down.
  - Without the clutch a gear comes out when you're off the throttle, and goes in only when the engine's revs match it. Otherwise it grinds and you stay in neutral until they do or you let go.
- **Automatic clutch** (in the settings) works the clutch for you, so you only shift. It opens before the engine would stall and slips as you pull away.
- Downshifting too early is allowed: the wheels drag the engine past its redline.
- A stalled car stays in gear, so start it with the clutch in or after shifting to neutral.

## The automatic gearbox

- **Up** and **Down** move the selector along R, N and D, Up toward D. R goes in only when you're nearly stopped, and D only when you aren't rolling back.
- In D the gearbox shifts itself, through the same gears as the manual. With a light foot it shifts up early, holding the throttle down keeps each gear to near the redline, and flooring it at speed drops a gear after a moment. On a keyboard, how long you hold W stands in for how far the pedal is down.
- A torque converter takes the clutch's place. At idle in D or R the car creeps, on the brake it stays put, and the engine never stalls. Pulling away, it multiplies the engine's pull, as a real one does.
- **Right** is the starter, in N. The automatic doesn't use **Left**, so the game keeps it.

## The HUD

The gearbox's HUD takes the place of the game's speedometer at the bottom right, and shows in first person too.
It has the gear, the speed, the RPM up to the redline, and with the manual gearbox how far the clutch is pressed.
With the automatic it shows R, N and D, and the gear D is in.

- **Shift light:** the RPM blinks cyan when it's time to shift up. With the automatic that's where it shifts up by itself.
- **Lugging:** the RPM lights yellow while the engine shudders, before it stalls.
- **N > 3** in yellow: 3rd is grinding without the clutch because the revs don't match it.
- **Stalled** or **Engine off:** the HUD says how to start the engine again, and the manual's gear dims.
- A selector move the automatic won't take, such as R while rolling forward, blinks that letter yellow.

## With either gearbox

- **Shift with** in the settings puts the same keys on **WASD** instead (A clutch, W and S to shift, D the starter) if you drive with the arrows, or **Custom** lets you choose each one.
  While you drive, the game doesn't see the keys the gearbox uses, so they don't also steer, brake, heal or fire cyberware. Out of the car, and in menus, they're the game's again.
- The car you drive gets real gears. In the game each gear only covers its own speed band, and RPM drops off a cliff below it.
  With the mod each gear is a fixed ratio, spaced the way the game makes each gear pull, and the engine feels the road through the gear it's in. Low gears pull hard and high gears gently, and the top gear cruises at low RPM.
  Top speed is wherever the engine can't push the car faster against the air, not a rev limiter in the top gear, so a car can go faster than it does without the mod.
- When autodrive or a scene drives the car, the game's own gearbox and speedometer take over.

The gearbox, the keys, the clutch and the HUD are in the game's Settings, under Manual Shifting (with Native Settings installed). **The game's** there turns the mod's gearbox off, and turning the HUD off brings back the game's speedometer.
`tools/driving_keys.py` lists every key the game itself uses while you drive, for choosing custom ones.

## What it needs

RED4ext, redscript, Cyber Engine Tweaks, and Codeware; Native Settings for the menu. It's made for the game's 2.5 exe. On any other, the log says which part of the game's code it couldn't find, and it stays off.

## Logs and tuning

- The log is the game's `red4ext/logs/ManualShifting-*.log`. It has the patterns it found, the car you drive with each gear's RPM line, every shift, stall and selector move, and a state line every 2 seconds.
- `%LOCALAPPDATA%\ManualShifting\settings.ini` holds the settings. `tuning.ini` beside it holds every number the gearbox uses, the automatic's shift points and torque converter among them, commented out. Take the `#` off a line to change a number; the mod reads the file again within a second of saving.

## Building

```bash
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
```

```bash
cmake --build build --config Release --target shifting_test ManualShifting -- /m /v:minimal /nologo
```

```bash
build/Release/shifting_test.exe
```

```bash
powershell -File ../../tools/check-scripts.ps1 -Mod manual-shifting
```

```bash
cmake --install build --config Release --prefix build/stage
```

The script check compiles the HUD's redscript beside every installed mod, into the temp folder, so it's safe while the game runs.
`build/stage` then holds `red4ext/plugins/ManualShifting/` (the DLL, and the HUD's scripts in `scripts/`) and `bin/x64/plugins/cyber_engine_tweaks/mods/ManualShifting/init.lua`.
Install by copying it over the game folder with the game closed. The crew gets both folders through the log collector's Mods tab.

The plugin hands its `scripts` folder to RED4ext, which compiles it with the game's scripts only when the plugin loads.
CET ticks the HUD every frame; the HUD reads the gear, RPM and states from the plugin and the speed from the game, as the game's speedometer does.

The RED4ext SDK is the repo's shared one in `deps/` (`tools/fetch-red4ext-sdk.ps1` at the root).

## After a game patch

```bash
python -I tools/patterns.py check
```

It says whether each of the game's functions the plugin uses is still in the exe exactly once. A missing one means that code changed: find it again with `tools/exe.py` ([the log in record/areas/manual-shifting](../../record/areas/manual-shifting/log.md) says how each was found), then `patterns.py make` writes its new pattern.
