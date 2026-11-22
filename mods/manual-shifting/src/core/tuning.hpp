// The numbers the drive model uses, with the source's starting values, and tuning.ini, which can move them while the
// game runs: the file is read again whenever it changes. Every line in it starts commented out, so it changes nothing
// until a line is opened. Safe from any thread.
#pragma once

#include <filesystem>

namespace msh
{
enum class Tune
{
    ClutchPressSeconds,  // the clutch key pushes the pedal down this fast
    ClutchReleaseSeconds, // letting the key go brings the pedal up over this long
    BiteStart,           // how far up the pedal is (0..1) when the clutch starts to grip
    BiteEnd,             // and when it's fully in
    StallOfIdle,         // with the clutch in, the engine dies below this share of idle RPM
    FloorOfIdle,         // with the clutch in, RPM can sag to this share of idle (the game holds it at idle)
    GovernorOfMaxTorque, // the idle governor's strongest push, as a share of the engine's torque
    GovernorRpm,         // how far under idle RPM it reaches that push
    LugOfIdle,           // under load, the engine judders below this share of idle RPM
    JudderDepth,         // how hard, at the stall RPM: the share of torque that comes and goes
    JudderHz,            // and how fast
    OverRevOfMax,        // with the clutch in, the wheels can drag RPM up to this share of max RPM
    RevMatchRpm,         // without the clutch, a gear goes in only this close to its RPM at the current speed
    UnloadedThrottle,    // and comes out only below this much throttle
    ShiftTrySeconds,     // a tap keeps pushing the lever this long
    ReverseSpeed,        // reverse goes in only below this speed, in m/s
    AutoBiteRpm,         // automatic clutch: starts to grip this far above idle RPM when pulling away
    AutoFullRpm,         // and is fully in this far above idle
    AutoOpenOfIdle,      // and opens below this share of idle RPM, before the engine would stall; the converter too
    LaunchReleaseSeconds, // pulling away (slower than the gear at idle), letting the key go brings the pedal up over this long
    AbsWheelShare,       // braking, the driven wheels keep at least this share of the road's speed (ABS)
    DrivetrainEfficiency, // the share of the engine's torque that reaches the wheels through the gears
    ConverterCreep,      // automatic: at idle the torque converter grips this much (0..1), so the car creeps
    ConverterFullRpm,    // and it grips fully this far above idle RPM
    ConverterStallRatio, // it multiplies the engine's torque by up to this, with the car held still
    ConverterCoupling,   // and less and less, until the wheels' side turns at this share of the engine's speed
    ShiftUpLightOfMax,   // with a light foot, the automatic shifts up at this share of max RPM
    ShiftUpFullOfMax,    // floored, at this share
    ShiftDownLightOfIdle, // with a light foot, it shifts down below this share of idle RPM
    ShiftDownFullOfMax,  // floored, below this share of max RPM
    ShiftMarginRpm,      // a shift must leave the engine this far inside the other shift point
    ShiftGapSeconds,     // at least this long between the automatic's shifts
    DemandRiseSeconds,   // the automatic follows a pressed throttle over about this long
    DemandFallSeconds,   // and a lifted one over about this long
    ShiftLightOfMax,     // manual: the HUD's shift light comes on at this share of max RPM
    Count,
};

float Tuned(Tune aTune);

// Writes a commented-out tuning.ini if there's none, then reads it once a second on a thread of its own.
void StartTuning(const std::filesystem::path& aFile);
void StopTuning();

// Reads the file now if it changed; returns whether it did. StartTuning's thread calls this.
bool ReadTuning(const std::filesystem::path& aFile);
} // namespace msh
