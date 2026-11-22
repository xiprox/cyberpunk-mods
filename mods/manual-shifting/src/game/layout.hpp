// Where the game keeps a car's gearbox and engine, read from 2.5's exe (record/areas/manual-shifting/log.md, 2026-11-08 and 2026-11-14).
// src/game/patterns.hpp has a witness for each group: if the game's code that reads them is missing after a patch,
// these may have moved, and the plugin stays off.
#pragma once

#include <cstddef>
#include <cstdint>

namespace msh::game
{
// The vehicle (vehicleWheeledBaseObject).
constexpr size_t kVehW = 0x264;        // W, 0..1
constexpr size_t kVehS = 0x268;        // S, 0..1
constexpr size_t kVehThrottle = 0x2B4; // the throttle the engine gets this update, 0..1
constexpr size_t kVehMaxTorque = 0xA48; // the torque the engine's curve is scaled by
constexpr size_t kVehPhysics = 0x5F0;  // a pointer; its +0xC8 is the forward speed in m/s, below zero going back
constexpr size_t kPhysForwardSpeed = 0xC8;
constexpr size_t kVehGearbox = 0xBC8;  // a pointer
constexpr size_t kVehEngine = 0xBD0;   // a pointer

// The gearbox. Its owner (the vehicle) is at +0. Gears: -1 neutral, 0 reverse, 1 and up forward.
constexpr size_t kGbGears = 0x18;     // 8 entries of kGearSize; entry 0 is reverse
constexpr size_t kGearSize = 0x30;
constexpr size_t kGbGearCount = 0x198; // entries in use, reverse included
constexpr size_t kGbShiftTimer = 0x1AC; // above 0.001 while the game's own shift runs
constexpr size_t kGbPending = 0x1C4;  // the gear a shift goes to (the current one when none runs)
constexpr size_t kGbCurrent = 0x1C8;  // -1 during the game's own shift
constexpr size_t kMaxGears = 8;

// A gear entry, from its start: RPM = a + b * |wheel RPM| (the game's own downshift and drivetrain use these).
// The game's lines aren't ratios: each maps its gear's speed band onto its RPM band, so a is far below zero in the
// high gears (record/areas/manual-shifting/log.md, 2026-11-14). The plugin gives the car it drives real ones.
constexpr size_t kGearMinRpm = 0x08;
constexpr size_t kGearMaxRpm = 0x0C;
constexpr size_t kGearTorque = 0x10; // the torque multiplier, which in the game stands in for the ratio
constexpr size_t kGearA = 0x1C;
constexpr size_t kGearB = 0x20;

// The engine. Its owner (the vehicle) is at +0.
constexpr size_t kEngRpm = 0x14;
constexpr size_t kEngWheelRpm = 0x1C;   // the driven wheels' RPM: set from RPM with the clutch in, measured with it out
constexpr size_t kEngWheelInertia = 0x20; // the driven wheels' inertia, summed by the physics step; the RPM step divides
                                          // it by the load ratio
constexpr size_t kEngTorque = 0x24;     // this update's torque, which the RPM step uses
constexpr size_t kEngClutch = 0x34;     // 0 open .. 1 fully in; the torque step rewrites it every update
constexpr size_t kEngClutchState = 0x38; // 0 in, 1 coming out, 2 neutral, 3 coming in
constexpr size_t kEngRunning = 0x60;    // a byte
constexpr size_t kEngIdleRpm = 0x68;    // the RPM step clamps RPM to this at least
constexpr size_t kEngMaxRpm = 0x6C;     // and to this + 100 at most
constexpr size_t kEngLoadRatio = 0x74;  // the RPM step divides the wheels' torque and inertia by this; the same in
                                        // every gear, set from the car's geometry

template<typename T>
T& At(void* aBase, size_t aOffset)
{
    return *reinterpret_cast<T*>(static_cast<uint8_t*>(aBase) + aOffset);
}
} // namespace msh::game
