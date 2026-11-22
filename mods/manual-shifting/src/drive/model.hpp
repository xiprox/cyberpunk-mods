// The driver's side of the gearbox, without the game. With the manual gearbox: what the keys do to the clutch and the
// gears, when the engine judders, stalls and starts. With the automatic: the selector, the gear D picks, and the torque
// converter. The plugin reads the car each update, asks Update or UpdateAutomatic, and carries out the decision
// (src/plugin/main.cpp); tools/shifting_test.cpp drives it without the game.
#pragma once

#include <cstddef>

namespace msh
{
constexpr int kNeutral = -1;
constexpr int kReverse = 0;
constexpr int kNoShift = -100;
constexpr size_t kGearSlots = 8;

// RPM = a + b * |wheel RPM| in a gear, with the clutch in. A real gear has a = 0 and b its overall ratio.
struct Ratio
{
    float a = 0.0f;
    float b = 0.0f;
};

// The game's gear lines map each gear's speed band onto its RPM band, so a high gear's falls below idle at speeds a
// real one runs well at. A real gear instead: a fixed ratio through zero that reaches the redline at the same wheel RPM
// as the game's line. A line that already is one (a = 0), or that can't reach the redline, comes back as it was.
Ratio RealRatio(const Ratio& aGame, float aMaxRpm);

// The game's bands are squeezed at the top, so RealRatio on every gear bunches the high gears together (record/areas/manual-shifting/log.md,
// 2026-11-14). Its torque multipliers set how hard each gear pulls, and they fall gear by gear as a real gearbox's
// ratios do. So: R and 1st as RealRatio makes them, and every other forward gear 1st's ratio times its multiplier over
// 1st's. Returns false, leaving aOut alone, when the multipliers don't fall gear by gear.
bool GearsFromTorque(const Ratio* aGame, const float* aTorque, int aCount, float aMaxRpm, Ratio* aOut);

// The engine feels the wheels through the RPM step's load ratio, which the game sets once per car, the same in every
// gear. In a real drivetrain it's the ratio of the gear it's in, less the drivetrain's losses.
float LoadRatio(float aGearRatio, float aEfficiency);

// The RPM step divides the wheels' inertia by the load ratio; a real drivetrain divides it by the gear's ratio squared.
// Multiplying the wheels' inertia by this makes it so, matching the game where the gear's ratio is the game's load ratio.
float WheelInertiaScale(float aGameLoadRatio, float aGearRatio, float aEfficiency);

struct CarState
{
    int gear = kNeutral;        // -1 neutral (and during the game's own shift), 0 reverse, 1 and up forward
    int pendingGear = kNeutral; // where the game's own shift goes; the current gear when none runs
    bool shifting = false;      // the game's own shift is running
    int gearCount = 0;          // entries, reverse included, so forward gears are 1 .. gearCount - 1
    Ratio ratio[kGearSlots];
    float rpm = 0.0f;
    float idleRpm = 800.0f;
    float maxRpm = 7000.0f;
    float speed = 0.0f; // forward, m/s; below zero going back
    float wheelRpm = 0.0f; // the driven wheels' RPM, which the gear lines use
    float throttle = 0.0f; // into the engine, 0..1
    float brake = 0.0f;    // the brake pedal (S), 0..1
    bool engineRunning = true;
    float maxTorque = 300.0f;
};

struct Keys
{
    bool clutch = false; // held
    bool up = false;
    bool down = false;
    int upPresses = 0; // since the last update
    int downPresses = 0;
    int startPresses = 0;
};

// The manual gearbox's clutch: the player's pedal, or one that works itself.
enum class ClutchMode
{
    Manual,
    Automatic,
};

// The automatic gearbox's selector. Up and Down step along R, N, D; in D the gearbox picks the forward gear.
enum class Selector
{
    Reverse,
    Neutral,
    Drive,
};

// How much a torque converter multiplies the engine's torque at this speed ratio, the wheels' side's speed over the
// engine's (0 with the car held still): the most with the car still, falling to none at the coupling point.
float ConverterTorqueRatio(float aSpeedRatio);

struct Decision
{
    int shiftTo = kNoShift; // a gear change to make, or kNoShift
    bool instant = true;    // false: the game's own shift, with its clutch timing

    bool setClutch = false; // false: leave the game's (its own shift, neutral)
    float clutch = 1.0f;
    int clutchState = 0;

    bool setLimits = false; // false: leave the game's idle floor and max
    float floorRpm = 0.0f;
    float ceilingRpm = 0.0f;

    float torqueAdd = 0.0f; // added to the engine's torque this update, then
    float torqueScale = 1.0f; // the sum multiplied by this

    bool setRpm = false;
    float rpm = 0.0f;

    // The torque converter's multiplication: the RPM step's load ratio is multiplied by this, so the engine feels the
    // wheels' load that much lighter, and the wheels' inertia too, so the engine feels it as before.
    float torqueRatio = 1.0f;

    int engine = 0; // 1: the engine stalled, turn it off; 2: the starter caught, turn it on
    bool grinding = false; // a gear that won't go in is being pushed

    char note[192] = {}; // something for the log, when anything happened
};

int NextGear(int aGear, int aDirection, int aGearCount);

// The forward gear the automatic gearbox wants in D, with the driven wheels at aWheelRpm and the driver's demand (0 a
// light foot .. 1 floored). It shifts up past the up point and down below the down point, both rising with the demand,
// and only into a gear that turns the engine at least the margin inside the other point, so it doesn't hunt between
// two. Out of gear (N, R), it's the gear that suits the speed.
int WantedGear(const CarState& aCar, float aWheelRpm, float aDemand);

// The RPM the automatic shifts up at in D, with the driver's demand (WantedGear).
float UpShiftRpm(const CarState& aCar, float aDemand);

class Driver
{
public:
    void Reset(const Keys& aKeys);
    Decision Update(const CarState& aCar, const Keys& aKeys, ClutchMode aMode, float aDt); // the manual gearbox
    Decision UpdateAutomatic(const CarState& aCar, const Keys& aKeys, float aDt);

    float Engagement() const { return m_engagement; } // 0 open .. 1 in
    bool Stalled() const { return m_stalled; }
    int Pushing() const { return m_attempt.active ? m_attempt.target : kNoShift; } // a gear the lever is pushed toward
    Selector CurrentSelector() const { return m_selector; } // the automatic's
    float Demand() const { return m_demand; }               // the throttle as the automatic reads it, 0..1

    // For the HUD. Lugging: the engine judders, the warning before a stall. ShiftLight: time to shift up, at the
    // automatic's own up point in D and at shift_light_of_max in the manual; never in the top gear. Refused: the
    // selector position the automatic last wouldn't take, and how long ago, in seconds.
    bool Lugging() const { return m_lugging; }
    bool ShiftLight(const CarState& aCar) const;
    Selector Refused() const { return m_refused; }
    double SinceRefused() const { return m_time - m_refusedAt; }

    // The driven wheels' RPM per m/s, learnt while they roll with the road (cruising, or coasting in neutral), and the
    // RPM they'd turn at with the road's speed; 0 until learnt.
    float WheelRpmPerMs() const { return m_wheelRpmPerMs; }
    float RoadWheelRpm(const CarState& aCar) const;

private:
    struct Attempt
    {
        bool active = false;
        int target = kNoShift;
        int direction = 0;
        double until = 0.0;
    };

    float ManualEngagement(const CarState& aCar, bool aHeld, float aDt);
    void LearnWheels(const CarState& aCar);
    bool BelowIdle(const CarState& aCar) const; // in gear, and the road's speed would turn the engine under idle
    float AutoEngagement(const CarState& aCar, float aDt);
    float ConverterEngagement(const CarState& aCar, float aDt);
    float ConverterRatio(const CarState& aCar, float aEngagement) const;
    bool Starting(const CarState& aCar, const Keys& aKeys) const; // the starter pressed with the engine off
    void Start(const CarState& aCar, Decision& aOut);
    void Shift(const CarState& aCar, const Keys& aKeys, ClutchMode aMode, float aEngagement, Decision& aOut);
    void Select(const CarState& aCar, const Keys& aKeys, Decision& aOut);
    bool FollowSelector(const CarState& aCar, Decision& aOut);
    void ShiftItself(const CarState& aCar, Decision& aOut);
    // aCanStall: the manual clutch can stall the engine. aCanLug: a clutch can't slip away a lugging engine's
    // shudder, where a torque converter does.
    void Engine(const CarState& aCar, bool aCanStall, bool aCanLug, float aEngagement, float aDt, Decision& aOut);
    float Random();

    float m_pedal = 0.0f; // 0 up .. 1 down
    bool m_clutchHeld = false;
    bool m_launching = false; // the key was let go below the gear's idle speed, so the pedal comes up slowly
    float m_engagement = 1.0f;
    float m_wheelRpmPerMs = 0.0f;
    bool m_stalled = false;
    Attempt m_attempt;
    bool m_inAutomatic = false; // the last update was the automatic's
    bool m_selectorKnown = false; // false: the next automatic update takes the selector from the gear the car is in
    Selector m_selector = Selector::Neutral;
    float m_demand = 0.0f;
    double m_lastShift = -100.0; // when the automatic last asked for a shift
    bool m_lugging = false;
    Selector m_refused = Selector::Neutral;
    double m_refusedAt = -100.0;
    double m_time = 0.0;
    float m_judderPhase = 0.0f;
    unsigned m_seed = 12345u;
};
} // namespace msh
