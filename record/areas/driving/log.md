# Driving: log

What we found and decided while building Driving (working name), newest entry first.
"User" marks what the user saw or felt in the game.

## 2026-11-22: The record moves into record/areas

Until this entry the log was `mods/driving/RECORD.md`, and its first lines held the mod's status.
The status moved into [plan.md](plan.md), cut to what holds now, and the lines as they stood are kept here:

> Installed: nothing; no code is written.
> Not yet checked in the game: everything.
> Decided: nothing; the entry's "What we propose" waits on the user.

## 2026-11-16: Read NCGT's installed files

The user installed NCGT – A Driving Simulation (v24l) and asked how solid it is.
We read its files in the game folder while the game ran, and ran or changed none of them.

What we found:
- **Tires:** its road curve set, `ncgt\physics\road_contact_balanced.curveset`, is the game's `road_surface.curveset` with the front sideways curve replaced by the game's rear one (read with the repository's `tools/rdar.py` and `tools/pkg.py`).
  Grip still rises and holds, nothing falls past its peak, and nothing depends on load.
  Asphalt's multipliers are 1.12 and 1.18, against the game's 1.1 and 1.2.
- **Assists:** its `NCGT_UphillDriveHelper_Realistic` has the game's values, 0.5 up to 20°.
- **Per-car tunes:** its core DLL's strings name a `NCGT_Vanilla_Physics_CAL1` tweak per car, which isn't on disk.
  We read them as packed into its 100 sealed files, each 66,022 or 66,023 bytes of encrypted data at 8.0 bits per byte (unverified).
- **Native code:** `NCGTRuntime.dll` checks a signed package and loads `resources/native/NCGTRuntimeCore.bin`, a 2.3 MB DLL.
  By its strings and imports, the core decrypts the sealed Lua its CET mods load, and registers natives for wheel torque, the powertrain, each car's brake and steering input, and NOS.
  `NCGTTractionControl.dll`, 6 KB, hooks one function found by RED4ext's address hashes and scales the throttle.
  None of the three imports a network library.
- **Protection:** its CET mods make `GetMod("!NightCityStutterTrace")` return nothing, and its README says a changed or unknown file disables it.
- **In the user's game:** at 21:59 all three of its CET mods failed with `Tried to access invalid path '.c3b996c7f7a411639.tmp'!`.
  In the session started at 22:21, its runtime log says `NCGT Automatic: game code differs from verified 2.5 or another hook owns it; correction disabled.`.
  Manual Shifting hooks the gearbox code, which we guess is the cause (unverified; a drive without Manual Shifting would settle it).

What it means here: NCGT's readable physics is a retune of the game's model, and what could go further is encrypted, so driving it can't show how far a retune gets.
We don't build on it, and it must be off while our measuring plugin runs, or its changes mix into the measurements.

## 2026-11-16: Scouted how Mafia: Definitive Edition and Cyberpunk 2077 drive, and what a mod can replace

The user's idea: "cyberpunk's driving is a hit or miss and often kinda sucks. mafia's driving is amazing."
The goal is to replace how driving a car feels in Cyberpunk 2077, from how it handles to how it shifts, with Mafia: Definitive Edition's simulation mode as the model.
Buying and customizing cars are out of scope.

What we concluded:
- Retuning Cyberpunk's data can take its assists away and reshape its grip curves.
- Retuning can't give grip that depends on the load on a tire, since the data has no load term, or wheels that spin up against the engine, since the physics step sets a driven wheel's spin from the drivetrain.
- A native model for the car the player drives can. Let There Be Flight already switches the game's tire and anti-roll forces off for a flying car and applies its own, and the function it skips sits among the drivetrain functions Manual Shifting hooks.

### How we read Mafia

Mafia: Definitive Edition (Steam, as installed on 2026-11-16) keeps its data in SDS archives (version 20), compressed with Oodle in 64 KB chunks.
`experiments/areas/driving/mafia.py` reads them with the game's own `oo2core_8_win64.dll`; [experiments/areas/driving/README.md](../../../experiments/areas/driving/README.md) says how to run it.
- A car's setup is a `Generic` resource in `sds_retail/cars/<car>.sds`: a token stream that writes each struct's schema, field names included, before its first value.
- The tire presets and the tire-by-surface table are fixed-size records in a `SystemObjectDatabase` in `sds_retail/tables/tables.sds`.
  Their field names are in the exe, beside `S_TirePresetsTableItem`.
- Every format above is inferred from the files.
  The tool refuses anything that doesn't parse, and the 52 cars and trucks (called cars below), 12 tire presets, and 313 tire-by-surface rows all parse.
- The bikes, boats, the streetcar, the subway, and 4 other vehicles store their setups differently and weren't read.

[mafia.md](mafia.md) lists every field and six cars' values.

### What Mafia's model holds

Read in the 52 setups and the tire tables.
Each field's meaning and unit is read from its name or inferred from its values; none is checked against Mafia's code.
- **Engine:** torque at idle, a peak held over part of the RPM range, and torque at the limit, with a flywheel (`m_MotorInertia`, 0.22 to 2.2, unit unknown) and engine braking (`m_MotorBrakeTorque`).
  The Lassiter V16 makes 320 N·m at idle and 431 N·m at its peak, and revs to 5000 RPM.
- **Gearbox:** 1 to 4 forward gears with real ratios, top gear 1:1, and a final drive of 1.44 to 7.5.
  `m_ShiftDelayMin` is 0.1 s, and 0.2 s in trucks.
  All 52 cars are driven at the rear, through an open differential, except the Crazy Horse's viscous one.
- **Suspension:** springs, a damper for bump and one for rebound, toe, caster, kingpin inclination, and camber.
  The anti-roll bar is 0 on 50 of the 52.
  Read as N/m over a quarter of the car's mass, the front springs give 1.31 Hz to 2.57 Hz, with a median of 1.7 Hz; that's why we read them as N/m.
- **Tires:** a class per axle (`cheap`, `normal`, `high`, or `truck`) picks a dry and a wet preset for each surface, with a multiplier.
  Road surfaces fall back to each class's `undefined` row (unverified), which uses preset 1: friction 1.27 at its peak at 14% slip, then falling away, times 0.8 (`truck`) to 1.07 (`high`).
  In the wet, preset 2 peaks at 0.82 at 9% slip.
  Each preset has a load term (`DegrLoad`, 0.61), camber terms, rolling resistance, and a second set for a flat tire.
- **Sideways force:** each car adds a spring and a damper on the tires' sideways force (`m_TyreLateraStifnessCoeff` 60 and `m_TyreLateraDamperCoeff` 1.8, units unknown).
  By their names, sideways grip builds up over time rather than at once (unverified; Mafia's tire code would settle it).
- **Steering:** a lock of 45° to 50° at low speed and 10° at high speed.
  The wheels turn in at 150°/s at low speed and 60°/s at high speed, and come back at 250°/s and 120°/s, with rates of their own in reverse; a truck's are about half.
  `m_OppositeSteerAngleLimit` (10°) may limit how far the driver can steer against a slide.
- **Brakes and drag:** 900 N·m (Bolt Ace) to 8000 N·m (buses) of brake torque, coming on over 0.2 s to 0.4 s, and drag as area times coefficient, with spoilers.
- **Stability and traction control:** `m_ESP` and `m_ASR` are false on all 52, so no car has either outside arcade mode's fake one.
- **The body:** `m_TireHorizForceMomentRatio` is 0.75 or 0.8 on every car; by its name it reduces body roll and pitch ([mafia.md](mafia.md) gives two readings; unverified).

`edit/config/game_constants.xml` adds engine temperature and a badly tuned engine.

### What simulation mode changes

The exe's strings include the setting `drivingMode`, the field `m_ArcadeDriving`, the script functions `GetArcadeDriving` and `SetArcadeDriving`, and the constant `GlobalArcadeDrivingDefault`.
We read simulation mode as `m_ArcadeDriving` off (unverified: inferred from these strings; the code that reads the flag wasn't followed).
The per-car fields show what arcade mode adds:
- `m_AMFakeESP` is on for every car but the box trailer, `m_AMFakeURVM` for none, and `m_ArcadeMinCoeff` is 0 throughout.
- The fake ESP's code is in `mafiadefinitiveedition.exe` (Steam, as installed on 2026-11-16) at `0x141c3143c`, which reads `CarMaxFakeESPRotVel` (2.0) and `CarFakeESPHandbrakeRecovery` (2.0) from `game_constants.xml`.
  Read there, without following every branch: it computes a target yaw rate from the car's speed and steering, caps the gap between that and the car's own yaw rate at 2.0 rad/s, and brakes single wheels to close it.
  After the handbrake, a value capped at 1 grows by 2.0 per second, which we read as the fake ESP coming back in 0.5 s.
- What `URVM` stands for is unknown.

Whether arcade mode changes anything else, such as the steering, wasn't looked for.

### What Cyberpunk's model holds

Cyberpunk 2077 2.5 runs a model of CDPR's own on PhysX 3 rigid bodies: the game ships `bin/x64/PhysX3_x64.dll`, and the exe has no `PxVehicle` strings.
Read in the game's tweak files, curve sets, and exe, and the RED4ext SDK; [cyberpunk.md](cyberpunk.md) lists the fields, two cars' values, and the sources.
- **Tires:** grip comes from curves over what we read as slip speed (unverified), times per-surface multipliers.
  In `road_surface.curveset`, longitudinal grip rises to 1.12 and stays near 1.1, and sideways grip rises to 1.6 and stays there.
  Of the two curve sets read, only `road_surface_sport.curveset` falls past its peak, by 13%.
  A third curve takes sideways grip from a spinning wheel.
  Nothing in the data depends on the load on a tire.
- **Weight transfer:** `forwardWeightTransferFactor` and `sideWeightTransferFactor` (0.2 and 0.23 in both example cars) set how much weight moves.
  How the code applies them is unread, and so is the config var `WeightTransferMode`.
- **Body roll:** `turningRollFactor` and `bankBody…TanMultiplier` look like added lean rather than lean from the springs (unverified).
- **Drivetrain:** a torque curve, and RPM integrated against a flywheel.
  While the clutch is in, the physics step sets a driven wheel's spin to the drivetrain's speed (read in [Manual Shifting's log](../manual-shifting/log.md), 2026-11-08).
- **Assists, always on:** a yaw-rate cap (`RotationLimiter`, 1.8 to 2.7 rad/s), less rear grip at low speed while sliding, a traction boost of 1.6 to 2 times after the handbrake, extra pull with a random imbalance, help uphill, speed-based downforce on sports cars, extra gravity and steering in the air, and a launch grip bonus of 3 to 12 times (`burnOutGripBonus`).
- **Steering:** lock and turn rate fall with speed, as in Mafia; what `perfectSteeringFactor` does is unknown.
- **The exe:** [cyberpunk.md](cyberpunk.md), "The exe's functions", lists the drive model's loader, the friction curves' reader, and the physics step, which loops over the wheels and asks the vehicle object about each through its virtual functions.

### Where a mod can take over

Let There Be Flight, a RED4ext plugin that makes cars fly, names the game's vehicle physics functions in its source ([`VehiclePhysicsUpdate.cpp`](https://github.com/jackhumbert/let_there_be_flight/blob/main/src/red4ext/Physics/VehiclePhysicsUpdate.cpp), read on 2026-11-16).
It finds them by RED4ext's address hashes rather than by byte pattern; whether those hashes hold across game patches is unverified, and RED4ext's documentation would settle it.
While a car flies, it skips the tire forces (`DrivingForcesHelper::Apply`, its hook `RollFactorTorqueThing`) and the anti-roll forces (`ApplyAntiSwaybarForce`, its hook `FourWheelTorque`), empties `driveHelpers`, and applies its own forces.

Its version 0.3.20 attached these hooks in the user's game on 2026-11-05 (measured: vehicle customizer's `experiments/areas/vehicle-customizer/game-files/results/flight-log-second-run-2026-11-05.txt`).
The log gives each one's place in the exe, and 9 of the 10 we checked are function starts in today's exe, the 2.5 build Manual Shifting targets (read with Manual Shifting's `tools/exe.py`):
- `DrivingForcesHelper::Apply` at `0x1406e14e8` (1351 bytes), `VehicleHelperUpdate` at `0x1406e0f28`, and `ProcessAirResistance` at `0x1406e54b8`, among the drivetrain functions Manual Shifting hooks, such as the RPM step at `0x1406e0a58`.
- `ApplyAntiSwaybarForce` at `0x140c26890`, and `ApplyTorqueAtPosition` at `0x1402121d4`.
- `ApplyForceAtPosition` at `0x14061bd28`, beside the physics step at `0x14061ce1c`. It has no entry in the exe's unwind table, as a leaf function wouldn't.
- `UpdateTireParameters` at `0x140cf3c1c`, `WheelEffectUpdate` at `0x1403d3800`, and `CarSuspension_AnimationUpdate` at `0x14053de14`, which a model would keep fed so the wheels, effects, and suspension still look right.

Traffic and NPC drivers keep the game's model, since their AI is tuned for it (unverified).

### How the two compare, part by part

| Part | Mafia, simulation mode | Cyberpunk 2077 2.5 |
| --- | --- | --- |
| Tire grip | Peaks at a slip ratio and slip angle, then falls away; less per kilogram as load rises (by `DegrLoad`'s name) | Rises with slip (x-axis unverified) and holds; no load term in the data |
| Surfaces | A dry and a wet preset per tire class and surface, and aquaplaning | A multiplier per surface type and car class |
| Weight transfer | From springs (N/m, inferred) and dampers | Two factors per car (code unread) |
| Body roll | From the springs, reduced by `m_TireHorizForceMomentRatio` (by its name; unverified) | A roll factor and lean multipliers |
| Wheel spin | Free, against the engine through the clutch and differential (by its fields; unverified in the code) | Set to the drivetrain's speed while the clutch is in |
| Gearbox | Real ratios and a final drive | A line from speed to RPM per gear (RPM = a + b × wheel RPM), not a ratio; Manual Shifting replaces them |
| Differential | Open, viscous, or locked, per axle and in the center | `differentialOvershootFactor` only |
| Steering | Lock and rates by speed; separate turn-in and return; reverse rates | Lock and rates by speed |
| Assists | None | Up to seven per car, always on, and a launch grip bonus |

### Why Cyberpunk feels hit or miss

Our guesses, none tested:
- A tire that never loses grip past its peak gives no warning before a slide, and the yaw-rate cap and rear-grip cut decide when the car lets go, not the driver.
- If weight moves by a fixed factor, it arrives at once, so braking into a corner doesn't load the front the way a driver expects.
- The launch and post-handbrake grip boosts make the same input do different things from one moment to the next.

Step 1 of the plan below would test them.

### What a mod can reach

1. **TweakDB and the curve sets:** TweakXL can empty `driveHelpers`, take away the grip bonuses, and change the multipliers, steering, and weights; ArchiveXL can replace the friction curves with ones that fall away past their peak.
   Whether a car already spawned picks up the changes is unverified.
2. **A native model for the player's car:** a RED4ext plugin that, in the car the player drives, skips the game's tire forces, anti-roll forces, and assists, as Let There Be Flight does in flight, and applies its own tire, suspension, and drivetrain forces through `ApplyForceAtPosition`.
   Manual Shifting already hooks the drivetrain half: the gearbox, the engine, and the RPM step.

### What other mods do

Read on each mod's Nexus Mods page on 2026-11-16.
These change TweakDB, CET's view of it, or `user.ini`:
- NCGT – A Driving Simulation (31730) retunes handling, tires, terrain, and weather after Gran Turismo, and lets a slide go uncorrected.
  It needs CET, TweakXL, redscript, RED4ext, Codeware, ArchiveXL, Audioware, and Mod Settings, and its page doesn't say whether it hooks the game's code.
- True Grip (17209) turns off the uphill helper and the post-handbrake boost.
- Gashetka's mods turn off the angle correction (14454), change the downforce helper (12841), set `differentialOvershootFactor` for a limited-slip differential (19095), and add surface presets (26332).
  Stock, `differentialOvershootFactor` is 0 on every car but one (read in the tweak files).
- Grand Theft Auto 2077 (30578) shows that the steering's input lag lives in `turnUpdateInputSlowChangeSpeed`.
- Better Vehicle Handling (210) is a `user.ini`.

These hook the game's code:
- Let There Be Flight (5208), above.
- Manual Transmission V10 (28342), a RED4ext clutch and stall mod like Manual Shifting.
- WheelBridge (38035) reads a racing wheel through DirectInput, hands the game an Xbox controller, and makes its own force feedback from the car's motion.
  Its H-shifter caps each gear's speed over the game's automatic gearbox.

No mod's page says it replaces the tire model, and NCGT's doesn't say whether it hooks the game's code.
NCGT is the nearest to this idea: driving it would show how far it gets, though not whether it gets there by retuning alone.

### What others say of Mafia's simulation mode

- Hangar 13's game director calls the default mode "accessible, arcade-style", and describes simulation as a realistic model carried over from Mafia II and III ([GamesRadar](https://www.gamesradar.com/mafia-definitive-edition-is-shaping-up-to-be-a-stunning-remake-of-a-game-thought-lost-to-time/)).
- In simulation, cars slide more, turn in more slowly, and take longer to stop ([vidabytes](https://en.vidabytes.com/mafia-definitive-edition-what-is-the-difference-between-standard-driving-and-simulated-driving/)).
- Mafia III's players found the arcade mode's automatic counter-steering heavy ([Steam discussion](https://steamcommunity.com/app/360430/discussions/0/343788552539122802)), which fits the fake ESP above.
- God is a Geek praises how it rewards braking before a corner ([review](https://godisageek.com/reviews/mafia-definitive-edition-review/)), and GameWatcher calls it weighty but finds nearly every car understeers ([review](https://www.gamewatcher.com/mafia-definitive-edition/review)).

### What we propose, not yet decided

Build the native model (option 2 under "What a mod can reach"), in this order:
1. Measure first.
   Our plugin hooks `DrivingForcesHelper::Apply` and `ApplyForceAtPosition` and logs each wheel's load, slip, and forces while the user drives, and the assists go off one at a time through TweakDB.
   That shows which part of Cyberpunk's feel comes from where, and what a wheel's state looks like in memory.
2. Write the model as code that knows nothing of the game, with a test rig that drives it through set maneuvers (a step steer, braking in a corner, a launch), as Manual Shifting's `src/drive` and `tools/shifting_test.cpp` do.
   - Tires: grip that peaks at a slip and falls away, load sensitivity, combined slip, and sideways force that builds up over time if that reading of Mafia's `m_TyreLatera…` fields holds, with Mafia's numbers as the target.
   - Suspension: springs, dampers, and anti-roll bars in real units, from which weight transfer and roll follow.
   - Drivetrain: wheels that spin against the engine through a clutch and differentials.
   - Steering: Mafia's speed-dependent turn-in and return rates.
3. Take over the player's car with it, with every assist off, and keep the game's wheels, sounds, and effects fed from the model so they still match.
4. Derive each car's numbers from the game's own data (mass, inertia, wheel sizes, torque curve, gear count, drive layout), with a tire class per vehicle type, rather than tuning each of the game's cars by hand.

We don't take Mafia's code or files: the mod is our own model, using Mafia's structure and numbers as the target for how it should feel.

Open questions for the user:
- Whether Manual Shifting stays a mod of its own once its gearbox becomes this mod's drivetrain, or the two merge.
- Whether bikes, which have tilt fields of their own (`bikeTilt…`, listed in [cyberpunk.md](cyberpunk.md)), come later or not at all.

### What we don't know

- How Cyberpunk's step applies weight transfer, and where the wheels' contact data (load, contact point, surface) sits in memory.
- Whether skipping the game's tire forces leaves the wheels' visuals, sounds, and skid effects working, or whether they read state the skipped code writes.
- Cyberpunk's spring and damper units, and its curves' x-axis units.
- Mafia's tire force code: the meaning of each `Degr…` term is read from its name.
- How co-op behaves.
  NightCoop's docs say the driver's PC leads a car, and partners get a mirror (documented in `vendor/nightcoop-sdk/docs/shared-spawns.md`, "Who leads a shared spawn").
  So the model would run only on the driver's PC; a drive with a partner would settle it.
