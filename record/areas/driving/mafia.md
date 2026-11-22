# Mafia: Definitive Edition's handling data

Mafia: Definitive Edition keeps each car's whole driving setup in the car's own archive, and its tire grip in one table with a row per tire class and surface.
This page lists what those hold, with the values of six cars.
The reasoning, and what we make of it, is in [log.md](log.md).

Every value here was read from the Steam install on 2026-11-16 with `experiments/areas/driving/mafia.py` ([README.md](../../../experiments/areas/driving/README.md) says how to run it).
A field's meaning comes from its name unless the text says otherwise, so each meaning is unverified until the code or a test settles it.
Units are unknown unless given.

## Where it lives

| Data | Archive | Format |
| --- | --- | --- |
| A car's setup | `sds_retail/cars/<car>.sds`, a `Generic` resource | A token stream that carries its own schema, so every value comes with its field name |
| Tire presets, tire-by-surface table | `sds_retail/tables/tables.sds`, the `SystemObjectDatabase` that holds `tires_cheap` | Fixed-size records; the field names are in the exe, beside `S_TirePresetsTableItem` |
| Global vehicle constants | `edit/config/game_constants.xml`, group `Vehicle` | Plain XML |

The 52 cars and trucks (called cars below) all use one layout.
The bikes, boats, the streetcar, the subway, and 4 other vehicles (`cars_universal`, `camo_infiltrator`, `haverley_tomahawk_p`, `waybar_concept`) store theirs differently and weren't read.

## A car's setup

The setup is 14 groups in this order; the second column gives each group's key in `build/mafia-cars.json`.

| Group | Key | Fields | What they appear to do |
| --- | --- | --- | --- |
| Body | `basic` | `m_Mass`, `m_COM`, `m_Inertia`, `m_InertiaMax`, `m_TireHorizForceMomentRatio` | Mass in kg, center of mass, inertia. The last is in the next section. |
| Engine | `engine` | `m_Power`, `m_MotorEfficiency`, `m_RotationsMin`, `m_RotationsMax`, `m_RotationsMaxMax`, `m_TorqueStart`, `m_TorqueMax`, `m_TorqueEnd`, `m_RotationsTorqueLo`, `m_RotationsTorqueHi`, `m_MotorBrakeTorque`, `m_MotorInertia` | A torque curve: torque at idle, a peak held between two points given as a percentage of the RPM range, and torque at the limit. Engine braking, and the flywheel's inertia. |
| Fuel | `fuel` | `m_FuelConsumption`, `m_FuelTankCapacity` | |
| Gearbox | `gearbox` | `m_FinalGearRatio`, `m_AutomaticGearbox`, `m_ShiftDelayMin`, `m_ShiftDelayMax`, `m_GearCount`, `m_GearReverseCount`, `m_MinClutchGlobal`, `m_MinClutchAngleCoeffGlobal`, `m_MaxAccelSlowMode` | A final drive, and a shift delay in seconds. |
| Gears | `gears` | per gear: `m_GearRatio`, `m_RotationsGearUp`, `m_RotationsGearDown`, `m_SlowStyleGearUpCoeff`, `m_MinClutch`, `m_MinClutchAngleCoeff` | Real ratios; the automatic's shift points as a percentage of the RPM range. |
| Steering | `steering` | `m_SteerAngleMaxLo`, `m_SteerAngleMaxHi`, `m_AngleChangeLo`, `m_AngleChangeHi`, `m_AngleChangeBackLo`, `m_AngleChangeBackHi`, the `…Reverse` variants, `m_AngleChangeCoeff`, `m_SteerAngleDiffMax`, `m_OppositeSteerAngleLimit` | Lock at low and high speed in degrees. How fast the wheels turn in and come back, in degrees per second, slower at speed, with rates of their own in reverse. |
| Differential | `differential` | `m_MotorDifferentialIndex`, `m_CDRatio`, `m_CDViscousClutch`, `m_CDDiffLock` | Which differential the engine drives, and a center differential's split, viscous coupling, and lock. |
| Axle differentials | `axle_differentials` | per axle: `m_ViscousClutch`, `m_ViscousClutchRotLim`, `m_DiffLock`, `m_DiffInertia` | Open, viscous (limited-slip), or locked. |
| Axle settings | `axle_settings` | `m_TyreLateraStifnessCoeff`, `m_TyreLateraDamperCoeff` | A spring and a damper on the tires' sideways force: 60 and 1.8 on every car. |
| Axles | `axles` | per axle: `m_Steering`, `m_HandBrake`, `m_Tyre`, `m_TyreStiffness`, `m_Pressure`, `m_TyreLoadCoeff`, `m_GripCoeff`, `m_LongitudinalToUpForce`, `m_SpringK`, `m_SpringLength`, `m_SpringPreLoad`, `m_DamperBound`, `m_DamperRebound`, `m_AntiRollBarTorque`, `m_ToeIn`, `m_KPInclination`, `m_KPCaster`, `m_Camber`, `m_RollDamper`, `m_BrakeCoeffLeft`, `m_BrakeCoeffRight` | The tire class, its grip multiplier, and load sensitivity. Springs, dampers, anti-roll bar, and the suspension's geometry. |
| Brakes | `brakes` | `m_BrakeTorque`, `m_BrakeReaction`, `m_HandBrakeTorque`, `m_HandBrakeReactionLo`, `m_HandBrakeReactionHi` | Brake torque in N·m, and how long the brakes take to come on. |
| Aerodynamics | `aero` | `m_AerodynamicSurfaceSize`, `m_AerodynamicResistCoeff`, `m_FrontSpoilerSurfaceSize`, `m_FrontSpoilerResistCoeff`, `m_BackSpoilerSurfaceSize`, `m_BackSpoilerResistCoeff` | Drag as area times coefficient, and lift or downforce at each end. |
| Additional load | `additional_load` | `m_AdditionalLoadPos`, `m_AdditionalLoadMax` | Cargo: where it sits, and how heavy it can get. |
| Special | `special` | `m_ESP`, `m_ASR`, `m_ArcadeMinCoeff`, `m_AMFakeESP`, `m_MinSpeed`, `m_MaxSpeedAdd`, `m_ESPRotVelCoeff`, `m_ESPCoeffMinus`, `m_ESPCoeffPlus`, `m_AMFakeESPUseASR`, `m_AMFakeURVM`, `m_SpeedMaxEffectivity`, `m_RotVelSpeedLimit`, `m_Coeff`, `m_AMFakeURVMUseASR`, `m_FFRideMagnitudeCoeff` | Stability control (ESP) and traction control (ASR), the arcade mode's assists (`m_AM…`), and force feedback. |

## `m_TireHorizForceMomentRatio`

It's 0.75 or 0.8 on every car.
By its name it sets where the tires' horizontal forces act on the body, which shrinks the moment that rolls and pitches the body.
If the ratio scales the lever arm, the moment shrinks to 0.75 of what it would be; if the forces act 0.75 of the way up to the center of mass, it shrinks to 0.25.
Both readings are unverified.

## Six cars

| Field | Bolt Ace | Shubert Six | Lassiter V16 | Smith Moray | Crazy Horse | Bolt Truck |
| --- | --- | --- | --- | --- | --- | --- |
| Mass (kg) | 680 | 1220 | 2750 | 1510 | 935 | 1800 |
| Center of mass (m) | 0, 0.25, 0.18 | 0, 0.15, 0.45 | 0, -0.1, 0.38 | 0, 0.1, 0.33 | 0, -0.15, 0.55 | 0, 0.3, 0.3 |
| `m_TireHorizForceMomentRatio` | 0.75 | 0.75 | 0.75 | 0.8 | 0.75 | 0.75 |
| `m_Power` | 15 | 42 | 123 | 202 | 320 | 35 |
| Idle / max / limit (RPM) | 500 / 1600 / 2200 | 600 / 2600 / 3800 | 500 / 3400 / 5000 | 650 / 4800 / 5600 | 600 / 5000 / 6000 | 600 / 2200 / 3000 |
| Torque at idle / peak / limit (N·m) | 100 / 113 / 30 | 170 / 200 / 95 | 320 / 431 / 180 | 350 / 456 / 150 | 400 / 800 / 220 | 160 / 180 / 100 |
| Peak torque between (% of range) | 40–50 | 25–40 | 30–40 | 55–65 | 50–60 | 30–40 |
| `m_MotorBrakeTorque` (likely N·m) | 40 | 80 | 150 | 130 | 220 | 60 |
| `m_MotorInertia` | 0.4 | 0.32 | 0.5 | 0.41 | 0.7 | 0.36 |
| Forward gear ratios | 2.75, 1 | 4, 1 | 4, 1 | 4, 1 | 3.12, 1.85, 1 | 4, 2.5, 1.6, 1 |
| Final drive | 3.61 | 3.82 | 4.5 | 3.55 | 3.23 | 5.2 |
| `m_ShiftDelayMin` (s) | 0.1 | 0.1 | 0.1 | 0.1 | 0.1 | 0.2 |
| Tire class front / rear | cheap / cheap | normal / normal | normal / normal | high / high | high / high | truck / truck |
| `m_GripCoeff` front / rear | 1.05 / 1.05 | 0.97 / 0.97 | 1.03 / 1.03 | 1.1 / 1.1 | 1.2 / 1.8 | 1 / 1 |
| `m_TyreStiffness` | 10000 | 10000 | 10000 | 15000 | 10000 | 15000 |
| `m_TyreLoadCoeff` | 1.5 | 1.1 | 0.75 | 1.1 | 1.3 | 1.3 |
| `m_SpringK` front / rear (N/m, inferred) | 20000 / 22000 | 35000 / 40000 | 65000 / 75000 | 38000 / 40000 | 50000 / 60000 | 50000 / 100000 |
| Front ride frequency (Hz) | 1.73 | 1.70 | 1.55 | 1.60 | 2.33 | 1.68 |
| `m_DamperBound` / `m_DamperRebound`, front | 800 / 800 | 1000 / 1000 | 1500 / 1500 | 3000 / 5000 | 3000 / 3000 | 2000 / 3000 |
| `m_AntiRollBarTorque` front / rear | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
| Rear `m_ViscousClutch` | 0 (open) | 0 (open) | 0 (open) | 0 (open) | 50 | 0 (open) |
| Lock at low / high speed (°) | 45 / 10 | 50 / 10 | 50 / 10 | 50 / 10 | 50 / 10 | 50 / 10 |
| Turn-in at low / high speed (°/s) | 150 / 60 | 150 / 60 | 150 / 60 | 150 / 60 | 150 / 60 | 80 / 30 |
| Return at low / high speed (°/s) | 250 / 120 | 250 / 120 | 250 / 120 | 250 / 120 | 250 / 120 | 120 / 60 |
| `m_OppositeSteerAngleLimit` (°) | 10 | 10 | 10 | 10 | 10 | 10 |
| `m_BrakeTorque` / `m_HandBrakeTorque` (N·m) | 900 / 900 | 2300 / 2300 | 4500 / 4000 | 2800 / 2500 | 2400 / 3500 | 3200 / 3200 |
| `m_BrakeReaction` (s) | 0.3 | 0.3 | 0.3 | 0.2 | 0.4 | 0.3 |
| Drag area (likely m²) × coefficient | 2.2 × 0.9 | 2.6 × 0.7 | 3.4 × 0.6 | 2.4 × 0.5 | 2.4 × 0.6 | 4.2 × 0.7 |
| `m_AMFakeESP` | true | true | true | true | true | true |

The ride frequency is our calculation, reading the springs as N/m: √(k / (m / 4)) / 2π, the spring's rate over a quarter of the car's mass.
Across the 52 cars the front's runs from 1.31 Hz (Samson Tanker) to 2.57 Hz (Brubaker Forte), with a median of 1.7 Hz.

All 52 are driven at the rear: the engine drives differential 1, and the rear axle uses differential 1.
`m_ESP` and `m_ASR` are false on all 52, `m_AMFakeESP` is true on all but the box trailer, and `m_AMFakeURVM` is false on all 52.

## Tires

A car names a tire class per axle: `cheap` (16 axles), `normal` (40), `high` (30), or `truck` (17).
The tire-by-surface table gives each class and surface a dry and a wet preset, each with a multiplier, and an aquaplaning factor.
Surfaces the table leaves at the empty hash 0x25232284e49cf2cb, such as `road_car` and `concrete`, fall back to the class's `undefined` row (unverified).

Each class's `undefined` row:

| Tire class | Dry preset | Dry multiplier | Wet preset | Wet multiplier | Aquaplaning |
| --- | --- | --- | --- | --- | --- |
| `cheap` | 1 | 0.95 | 2 | 0.95 | 0.8 |
| `normal` | 1 | 1.0 | 2 | 1.0 | 0.8 |
| `high` | 1 | 1.07 | 2 | 1.07 | 0.8 |
| `slick` | 1 | 1.2 | 2 | 0.8 | 1.0 |
| `offroad` | 1 | 0.95 | 2 | 1.15 | 0.5 |
| `or-high` | 1 | 1.02 | 2 | 1.2 | 0.5 |
| `truck` | 1 | 0.8 | 2 | 0.85 | 0.8 |
| `rim` | 51 | 1.0 | 51 | 0.8 | 0 |

Each preset has 33 numbers: a set for a full tire, a set for a flat one (`…Empty`), and a few for the stage between (`…Mid`).
The presets' names are stored only as hashes, so they're known by their index.
On `dirt`, `sand`, and `mud` the classes use presets 5 to 10, and on `cobblestones_car` presets 1 and 2 with multipliers of their own.

| Preset | `MjuLong` | `MjuLat` | `MaxAdhesSlip` | `DegrLongDrive` | `DegrLongSlip` | `DegrLatSlip` | `DegrLongBlock` | `DegrLatBlock` | `DegrLoad` | `DeflAngle` (°) | `RollResistArm` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1.27 | 1.27 | 0.14 | 0.2 | 0.1 | 0.8 | 0 | 0.05 | 0.61 | 10 | 0.006 |
| 2 | 0.82 | 0.82 | 0.09 | 0.2 | 0.2 | 0.85 | 0.1 | 0.1 | 0.61 | 7 | 0.01 |
| 3 | 1.02 | 1.02 | 0.2 | 0.2 | 0.1 | 0.8 | 0.1 | 0.1 | 0.61 | 9 | 0.01 |
| 4 | 1.08 | 1.08 | 0.15 | 0.2 | 0.1 | 0.8 | 0 | 0 | 0.61 | 9 | 0.01 |
| 5 | 0.83 | 0.83 | 0.25 | 0.2 | 0.25 | 0.85 | 0.1 | 0.1 | 0.61 | 13 | 0.02 |
| 6 | 0.95 | 0.95 | 0.2 | 0.2 | 0.15 | 0.8 | 0 | 0.1 | 0.61 | 11 | 0.02 |
| 7 | 0.76 | 0.76 | 0.25 | 0 | 0.15 | 0.85 | 0.1 | 0.1 | 0.61 | 13 | 0.08 |
| 8 | 0.88 | 0.88 | 0.2 | 0 | 0.1 | 0.8 | 0 | 0.1 | 0.61 | 11 | 0.08 |
| 9 | 0.64 | 0.64 | 0.25 | 0.1 | 0.3 | 0.9 | 0.3 | 0.1 | 0.61 | 13 | 0.03 |
| 10 | 0.83 | 0.83 | 0.2 | 0.1 | 0.1 | 0.8 | 0 | 0.1 | 0.61 | 11 | 0.03 |
| 51 | 0.46 | 0.69 | 0.1 | 0 | 0.3 | 0.8 | 0 | 0 | 0.1 | 10 | 0 |
| 52 | 0.4 | 0.52 | 0.1 | 0 | 0.2 | 0.8 | 0 | 0 | 0.1 | 12 | 0.03 |

The columns are the full tire's (each name ends in `Full` in the data).
Our reading of the names, unverified until the tire code is read:
- `MjuLong` and `MjuLat` are the peak friction coefficient along and across the tire.
- `MaxAdhesSlip` is the slip ratio where grip peaks, and `DeflAngle` the slip angle where the sideways grip peaks.
- The `Degr…` values say how grip falls away past the peak: while driving or braking (`Long`), sliding sideways (`Lat`), with a locked wheel (`Block`), and under load (`Load`).
- `RollResistArm` is rolling resistance as a lever arm in meters.
- `InclMinAngle`, `InclMinCoeff`, and `InclAngleDeform`, not in the table, describe how camber changes grip.

## Arcade mode

The exe's strings include the setting `drivingMode`, the field `m_ArcadeDriving`, the script functions `GetArcadeDriving` and `SetArcadeDriving`, and the default `GlobalArcadeDrivingDefault`.
The per-car fields named `m_AM…`, and `m_ArcadeMinCoeff`, are the assists that mode adds.
`game_constants.xml` sets the fake ESP's limits: `CarMaxFakeESPRotVel` 2.0 (rad/s, as [log.md](log.md) reads the code) and `CarFakeESPHandbrakeRecovery` 2.0.
[log.md](log.md) describes what the exe does with them.

`game_constants.xml` also models engine temperature (`MotorOperatingTemp` 90, likely °C, `MotorHeatFactor`, and `MotorCooldownFactor`) and a badly tuned engine (`MotorBadTune…`).
