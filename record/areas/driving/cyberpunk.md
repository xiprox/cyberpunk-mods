# Cyberpunk 2077's handling data

Cyberpunk 2077 2.5 drives its cars with its own wheel and tire model, set up in TweakDB, on top of PhysX 3 rigid bodies.
This page lists the records and fields that set how a car handles, with the Archer Hella's and the Porsche 911's values, and the exe's functions that use them.
The reasoning, and the comparison with Mafia, is in [log.md](log.md).

Paths below are short for these folders:
- `T` is `<game>/tools/redmod/tweaks/base/gameplay/static_data/database/vehicles`.
- `S` is `deps/RED4ext.SDK/include/RED4ext/Scripting/Natives` in this repository.

Values were read on 2026-11-16.
A field's meaning comes from its name unless the text says otherwise.
Units are unknown unless given.

## The records

All are declared in `T/schema.tweak`, and the surfaces in `T/surfaces/schema.tweak`.

### `Vehicle`

`vehDriveModelData`, `vehEngineData`, `vehWheelDimensionsSetup`, `vehAirControl`, `curvesPath` (the steering curves), and copies for the AI (`vehDriveModelDataAI`, `vehAirControlAI`).

### `VehicleDriveModelData`

- Body: `total_mass`, `chassis_mass`, `center_of_mass_offset`, `momentOfInertia`, `momentOfInertiaScale`, `bodyFriction`.
- Weight transfer: `forwardWeightTransferFactor`, `sideWeightTransferFactor`.
- Roll: `turningRollFactor` and its `WeakContact…` variants, `bankBodyFBTanMultiplier`, `bankBodyLRTanMultiplier`, `antiSwaybarDampingScalor`.
- Steering: `maxWheelTurnDeg`, `wheelTurnMaxAddPerSecond`, `wheelTurnMaxSubPerSecond`, `useAlternativeTurnUpdate`, `turnUpdate…`, `perfectSteeringFactor`.
- Forces: `handbrakeBrakingTorque`, `airResistanceFactor`, `brakingFrictionFactor`, `lowVelStoppingDeceleration`, `differentialOvershootFactor`, `slopeTractionReduction…`, `smoothWheelContact…Time`.
- Tires: `slipAngleMinSpeedThreshold`, `slipAngleCurveScale`, `slipRatioMinSpeedThreshold`, `slipRatioCurveScale`.
- Bikes: `bikeTilt…` and `bike…COMLongOffset`.
- Links: `wheelSetup`, `wheelsFrictionMap`, `burnOut`, `flatTireSim`, `waterParams`, `driveHelpers`.

### `VehicleWheelDrivingSetup_4`

A front and a back `VehicleWheelDrivingPreset`, and each wheel's role (`isDrive`, `isMainBrake`, `isHandBrake`), which makes a car front-, rear-, or four-wheel drive.

### `VehicleWheelDrivingPreset`

- Grip: `tireFrictionCoef`, `tireRollingResistanceCoef`, `frictionMulLongitudinal`, `frictionMulLateral`, `tireLateralSlipEffectsMul`, `tireLongitudinalSlipEffectsMul`.
- Brakes: `maxBrakingTorque`.
- Suspension: `springStiffness`, `springDamping`, `springReboundDamping`, `springBoundDampingLowRate`, `springReboundDampingLowRate`, `springDampingLowRateCompression`, `springDampingHighRateCompression`, `logicalSuspensionCompressionLength`, `tenderSpringLength`.
- The wheel on screen: `visualSuspensionDroop`, `visualSuspensionCompressionLength`.
- Anti-roll: `swaybarStiffness`, `swaybarDisplacementLimit`, `swaybarLengthScalar`.
- Also `mass`.

Springs run 13 to 30 against dampers of 2000 to 7000, so the springs aren't in N/m.
With a logical and a visual suspension, the wheel on screen may not sit where the physics puts it (unverified).

### The rest

- `VehicleWheelDimensionsPreset`: `tireRadius`, `rimRadius`, `tireWidth`, `wheelOffset`.
- `VehicleEngineData` and `VehicleGear`: the engine and gears; [Manual Shifting's log](../manual-shifting/log.md) maps them in memory.
- `VehicleBurnOut`: `maxDriveWheelSlipRatio`, `burnOutGripBonus`, `gripBonusMax…`, `lateralForceMax…`, `minBrakeForceModifier`, `maxBrakeForceModifier`.
- `VehicleFlatTireSimParams`: `lateralFrictionDecimation`, `longitudinalFrictionDecimation`, `rotationResistanceTorque`, `blowOutImpulse`.
- `VehicleAirControl`: proportional-integral-derivative (PID) controllers that steer the car's attitude in the air, including `flippedOverRecoveryPID`.

## Two cars

From `T/cars/v_standard2_archer_hella.tweak`, `T/cars/v_sport2_porsche_911turbo.tweak`, `T/archetypes/car_driving_model_presets.tweak`, `T/archetypes/car_engine_presets.tweak`, and `T/base_vehicles.tweak`.
The player's Hella resolves through `VehicleDriveModelData_Archer_Players`, `_Archer`, `_Regular_Medium_FWD`, `_Regular_Medium`, and `_Regular_Base` to `VehicleDriveModelDataDefault_4w`.
The 911 resolves through `VehicleDriveModelData_911Turbo`, `_Regular_Small_RWD`, and `_Regular_Small` to `_Regular_Base`.

| Field | Archer Hella (the player's) | Porsche 911 |
| --- | --- | --- |
| `total_mass` (likely kg) | 1800 | 1290 |
| `center_of_mass_offset` (likely m) | 0, 0.39, 0.22 | 0, -0.16, 0.14 |
| `momentOfInertia` | 4500, 1210, 4500 | 1890, 600, 2010 |
| `maxWheelTurnDeg` (°) | 54 | 50 |
| `wheelTurnMaxAddPerSecond` / `…SubPerSecond` | 100 / 145 | 95 / 128 |
| `turnUpdateMaxSpeedTurnMul` | 0.48 | 0.45 |
| `forwardWeightTransferFactor` / `sideWeightTransferFactor` | 0.2 / 0.23 | 0.2 / 0.23 |
| Spring / damping / swaybar, front | 20 / 2700 / 20 | 14 / 2000 / 16 |
| Spring / damping / swaybar, rear | 15 / 2200 / 9 | 21 / 2800 / 17 |
| `frictionMulLateral` front / rear | 0.89 / 0.87 | 0.92 / 0.95 |
| `maxBrakingTorque` front / rear | 320 / 220 | 430 / 340 |
| Friction map | `Default_FWD` | `Default` |
| `RotationLimiter` | `maxAngularSpeedRad` 1.8 | `maxAngularSpeedRad` 2.5, `driftLimit` 1.15 |
| Engine torque | 295 N·m | 431 N·m |
| Engine range | 800 to 5300 RPM | 900 to 7000 RPM |
| Flywheel | 0.3 | 0.15 |

## Tire grip

A car's `wheelsFrictionMap` (`VehicleWheelsFrictionMap`) gives each surface type a `VehicleWheelsFrictionPreset` (`T/surfaces/cars/*.tweak`).
Surface types group physics materials: Asphalt is `concrete`, `asphalt`, `metal`, and `metal_painted`, and Ground is `dirt`, `grass`, `sand`, `mud`, and `stone` (`T/surfaces/base_surfaces.tweak`).
A preset holds a `frictionCurveSet` and multipliers: `frictionLongMultiplier` / `frictionLatMultiplier` are 1.1 / 1.2 for Asphalt_Default, and 1.44 / 2.52 for Asphalt_Sport and Asphalt_Super_Sport.

The exe reads eight curves from a friction curve set (read in the exe at `0x14061fd4c`): `long_speed_diff_to_traction`, `lat_speed_diff_to_traction`, `long_to_lat_speed_coeff`, `lat_to_long_speed_coeff`, and a `_rear` variant of each.
Their x-axis is the slip speed, scaled by `slipAngleCurveScale` and `slipRatioCurveScale` (3 and 2 in `_Regular_Base`), going by the names (unverified).

In `road_surface.curveset` (read with the repository's `tools/pkg.py`):
- `long_speed_diff_to_traction` is 0 at x = 0, 0.97 at 0.86, and 1.12 at 1.2, then stays near 1.1 from x = 1.7 to 2.0, its last point.
- `lat_speed_diff_to_traction` rises to 1.6 at x = 4.0 and stays there; its `_rear` variant reaches 1.6 at x = 1.9.
- `long_to_lat_speed_coeff` cuts sideways grip to 0.83 at x = 7 and 0.75 at x = 10, so wheelspin costs cornering grip.

`road_surface_sport.curveset`'s longitudinal curve peaks at 1.055 at x = 1.46 and falls to 0.92 at x = 3.5.
Nothing in the data scales grip with the load on a tire, and nothing models a tire's temperature or pressure.

## Assists

`DriveHelper` records, listed per car in `driveHelpers` (`T/drive_helpers.tweak`, `T/base_vehicles.tweak`):

| Helper | What it does | Example |
| --- | --- | --- |
| `RotationLimiter` | Caps the car's yaw rate, with separate limits while drifting and on the handbrake | `maxAngularSpeedRad` 2.0 rad/s by default, 1.8 to 2.7 rad/s per car |
| `RearWheelsFrictionModifier` | Cuts rear grip at low speed once the rear slides | Below a `maxSpeed` of 13 to 18 (likely m/s), along the curve `rear_wheels_speed_to_friction_coef` |
| `HandbrakeFrictionModifier` | Sets rear grip on the handbrake, then boosts traction after it | `postHandbrakeTractionBoost` 1.6 to 2.0 |
| `DriveWheelsAccelerateNoise` | Adds to the driven wheels' pull, with a random left-right imbalance | `accelerationBoost` 0.2 by default, and 2.0 in the bikes' `DriveWheelsAccelerateNoise_2w` |
| `UphillDriveHelper` | Adds pull on slopes | `slopeCompensationFactor` 0.5 up to 20° |
| `DynamicDownforceHelper` | Presses sports cars down with speed | `maxSpeedFactorGround` 0.15 to 0.4 |
| `InAirGravityModifier` | Adds gravity in the air | `baseAddedGravity` 0.4 |

`VehicleBurnOut`'s `burnOutGripBonus` multiplies grip while launching: 6.0 by default in `T/schema.tweak`, and 3.0 to 12 per car.

## Steering

- `maxWheelTurnDeg` is the lock, and `wheelTurnMaxAddPerSecond` and `wheelTurnMaxSubPerSecond` are how fast the wheels turn in and come back, in degrees per second by their names.
- With `useAlternativeTurnUpdate` (every Regular car), the lock is multiplied by `…TurnMul` and the turn rate by `…TurnChangeMul` at two speeds, `turnUpdateMidSpeedThreshold` and `turnUpdateMaxSpeedThreshold`.
  The Hella keeps 0.97 of its lock at 20 m/s and 0.48 at 35 m/s.
- `default_car.vehcurveset` holds `speed_to_wheel_max_turn`, falling from 1.0 to 0.35, and `speed_to_wheel_turn_speed`, falling to 0.2, over a speed from 0 to 1.
- `perfectSteeringFactor` is 1 by default and never overridden; what it does is unknown.

## Options

- The settings menu's only handling setting is `SteeringSensitivity` (`<game>/r6/config/settings/platform/pc/options.json`).
- The exe stores these names beside `BlockChangeGear`, which Manual Shifting measured as the config var `Vehicle/BlockChangeGear`: `UseDifferential`, `WeightTransferMode`, `EnableAirResistance`, `EnableLowVelStoppingResistance`, `VelocitySmoothingTime`, `EnableSmoothWheelContacts`, `ForcedSurfaceName`, `EnableLateralTireSkidThinning`, `AirControlCarRollHelper`.
  Their group and effect are unverified; CET's `GameOptions` would show them.

## The exe's functions

Addresses are for the 2.5 Steam exe, as in [Manual Shifting's log](../manual-shifting/log.md).

| Address | What it is | How we know |
| --- | --- | --- |
| `0x140d3b5b4` | Reads a `VehicleDriveModelData` record into the game's drive model, field by field | Read: it loads each field's name string in turn |
| `0x14061fd4c` | Reads the eight friction curves of a curve set | Read: it loads the eight names |
| `0x14061ce1c` | The vehicle's physics step, 3769 bytes: it couples a driven wheel to the drivetrain and sets its spin, looping over the wheels and asking the vehicle object about each through its virtual functions | Read in [Manual Shifting's log](../manual-shifting/log.md) (2026-11-08); the wheel loop read in the step's own calls |
| `0x1406e247c` | The drivetrain's update: gearbox, brakes, torque, engine RPM | Read in [Manual Shifting's log](../manual-shifting/log.md) |
| `0x1406e14e8` | `DrivingForcesHelper::Apply`, the tires' forces | Let There Be Flight's name and hook (below) |
| `0x140c26890` | `ApplyAntiSwaybarForce` | The same |
| `0x1406e0f28` | `vehicle::WheeledPhysics`'s `VehicleHelperUpdate`, the assists | The same |
| `0x1406e54b8` | `vehicle::WheeledPhysics`'s `ProcessAirResistance` | The same |
| `0x14061bd28` | `vehicle::PhysicsData`'s `ApplyForceAtPosition` | The same |
| `0x1402121d4` | `vehicle::PhysicsData`'s `ApplyTorqueAtPosition` | The same |
| `0x140cf3c1c` | `UpdateTireParameters` | The same |
| `0x1403d3800` | `WheelEffectUpdate` | The same |
| `0x14053de14` | `vehicle::CarPhysics`'s suspension animation update | The same |

The names come from [Let There Be Flight's source](https://github.com/jackhumbert/let_there_be_flight/blob/main/src/red4ext/Physics/VehiclePhysicsUpdate.cpp), and the addresses from its log in the user's game on 2026-11-05 (vehicle customizer's `experiments/areas/vehicle-customizer/game-files/results/flight-log-second-run-2026-11-05.txt`).
Each is a function start in today's exe's unwind table, except `ApplyForceAtPosition`, which has no entry there (checked with Manual Shifting's `tools/exe.py`).

The SDK knows little of vehicle physics at runtime:
- `S/vehicleBaseObject.hpp` has `isOnGround` (0x25C), `acceleration` (0x264), `deceleration` (0x268), `isReversing` (0x2AB), and `burnout` (0x2C4).
- `vehicle::WheelRuntimePSData` keeps each wheel's material, spring compression, swaybar displacement, and damped spring force between saves.
- There's no struct for a wheel's or a tire's live state.

Scripts can read speed, RPM, `MeanSlipRatio`, `SuspensionTransversalForce`, and `SuspensionLongitudinalForce` from the vehicle blackboard, `VehicleDef` (read in `<game>/tools/redmod/scripts/core/blackboard/blackboardDefinitions.script`).
They can call `IsSkidding`, `AddCollisionForce`, and `ForceBrakesFor` on `VehicleObject`.
Nothing in script sets a tire's or a spring's state.
