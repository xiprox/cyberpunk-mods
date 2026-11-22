// The drive model without the game: real gears, shifting, the clutch, stalls and the engine's limits, and the
// automatic's selector, shift points and torque converter.
// The car is the Porsche 911 from the drives' logs (record/areas/manual-shifting/log.md, 2026-11-14): idle 900, max 7000, five gears, with the
// game's gear lines and torque multipliers turned into real ratios the way the plugin does it, and wheels turning
// 26.8 RPM per m/s.
#include "core/tuning.hpp"
#include "drive/model.hpp"

#include <windows.h>

#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>

using namespace msh;

namespace
{
int g_passed = 0;
int g_failed = 0;

#define CHECK(condition, ...)                                                                                              \
    do                                                                                                                     \
    {                                                                                                                      \
        if (condition)                                                                                                     \
        {                                                                                                                  \
            ++g_passed;                                                                                                    \
        }                                                                                                                  \
        else                                                                                                               \
        {                                                                                                                  \
            ++g_failed;                                                                                                    \
            printf("FAIL line %d: ", __LINE__);                                                                            \
            printf(__VA_ARGS__);                                                                                           \
            printf("\n");                                                                                                  \
        }                                                                                                                  \
    } while (0)

constexpr float kDt = 1.0f / 60.0f;
constexpr float kWheelRpmPerMs = 26.8f;
constexpr float kIdle = 900.0f;
constexpr float kMax = 7000.0f;

// The game's lines and torque multipliers for that car, R and 1st to 5th (the log; v_sport2_porsche_911turbo.tweak).
constexpr Ratio kGameLines[] = {{0.0f, 21.99f}, {0.0f, 14.17f}, {-2022.0f, 12.62f}, {-6686.0f, 15.97f}, {-11000.0f, 18.33f}, {-13400.0f, 18.33f}};
constexpr float kGameTorque[] = {0.87f, 0.87f, 0.54f, 0.39f, 0.31f, 0.25f};

CarState Car(int aGear, float aSpeed, float aRpm)
{
    CarState car;
    car.gearCount = 6;
    GearsFromTorque(kGameLines, kGameTorque, car.gearCount, kMax, car.ratio);
    car.gear = aGear;
    car.pendingGear = aGear;
    car.speed = aSpeed;
    car.wheelRpm = aSpeed * kWheelRpmPerMs;
    car.rpm = aRpm;
    car.idleRpm = kIdle;
    car.maxRpm = kMax;
    car.maxTorque = 300.0f;
    return car;
}

float GearRpm(const CarState& aCar, int aGear)
{
    return aCar.ratio[aGear].a + aCar.ratio[aGear].b * std::fabs(aCar.wheelRpm);
}

// Runs updates for a while with the same keys held, presses only on the first; returns the last decision.
Decision Run(Driver& aDriver, const CarState& aCar, Keys aKeys, ClutchMode aMode, float aSeconds)
{
    Decision last;
    for (float t = 0.0f; t < aSeconds; t += kDt)
    {
        last = aDriver.Update(aCar, aKeys, aMode, kDt);
        aKeys.upPresses = aKeys.downPresses = aKeys.startPresses = 0;
    }
    return last;
}

// The same with the automatic gearbox.
Decision RunAuto(Driver& aDriver, const CarState& aCar, Keys aKeys, float aSeconds)
{
    Decision last;
    for (float t = 0.0f; t < aSeconds; t += kDt)
    {
        last = aDriver.UpdateAutomatic(aCar, aKeys, kDt);
        aKeys.upPresses = aKeys.downPresses = aKeys.startPresses = 0;
    }
    return last;
}

// A car in this gear with its engine at this RPM, at the speed that turns it so.
CarState CarAtRpm(int aGear, float aRpm)
{
    CarState car = Car(aGear, 0.0f, aRpm);
    car.wheelRpm = aRpm / car.ratio[aGear].b;
    car.speed = car.wheelRpm / kWheelRpmPerMs;
    return car;
}

void TestRealGears()
{
    const Ratio fifthLine = RealRatio(kGameLines[5], kMax);
    CHECK(fifthLine.a == 0.0f && std::fabs(fifthLine.b - 6.29f) < 0.01f, "5th's line through zero: %.3f", fifthLine.b);
    const float gameRedline = (kMax - kGameLines[5].a) / kGameLines[5].b;
    CHECK(std::fabs(fifthLine.b * gameRedline - kMax) < 1.0f, "reaches the redline at the game's wheel RPM");

    // The 911's ratios from its multipliers: 14.17, 8.80, 6.35, 5.05, 4.07 (record/areas/manual-shifting/log.md, 2026-11-14).
    const CarState car = Car(5, 110.0f / 3.6f, 0.0f);
    CHECK(car.ratio[1].a == 0.0f && car.ratio[1].b == 14.17f, "1st keeps the game's ratio");
    const float expected[] = {0.0f, 14.17f, 8.80f, 6.35f, 5.05f, 4.07f};
    for (int i = 2; i < 6; ++i)
    {
        CHECK(car.ratio[i].a == 0.0f && std::fabs(car.ratio[i].b - expected[i]) < 0.01f, "gear %d is %.2f", i, car.ratio[i].b);
        CHECK(car.ratio[i].b < car.ratio[i - 1].b, "and taller than the one before");
    }
    CHECK(car.ratio[0].b == 21.99f, "R keeps the game's ratio");
    const float redlineKmh = kMax / car.ratio[5].b / kWheelRpmPerMs * 3.6f;
    CHECK(redlineKmh > 220.0f && redlineKmh < 240.0f, "5th runs out at %.0f km/h at 26.8 wheel RPM per m/s", redlineKmh);
    const float rpm = GearRpm(car, 5);
    CHECK(rpm > 3000.0f && rpm < 3700.0f, "5th at 110 km/h turns %.0f RPM", rpm);

    // Multipliers that don't fall gear by gear give no spacing.
    const float flat[] = {0.87f, 0.87f, 0.54f, 0.60f, 0.31f, 0.25f};
    Ratio out[6] = {};
    CHECK(!GearsFromTorque(kGameLines, flat, 6, kMax, out) && out[2].b == 0.0f, "refused when a multiplier rises");

    // The load through the gear's ratio, and the wheels' inertia through its square, matching the game's at its ratio.
    CHECK(std::fabs(LoadRatio(car.ratio[5].b, 0.9f) - 3.66f) < 0.01f, "5th loads the engine through %.2f",
          LoadRatio(car.ratio[5].b, 0.9f));
    CHECK(std::fabs(WheelInertiaScale(15.0f, 15.0f, 1.0f) - 1.0f) < 1e-6f, "the inertia is the game's where the ratio is 15");
    const float fifth = car.ratio[5].b;
    const float term = WheelInertiaScale(15.0f, fifth, 0.9f) / LoadRatio(fifth, 0.9f); // what the RPM step ends up with
    CHECK(std::fabs(term - 15.0f / (fifth * fifth)) < 1e-4f, "the wheels' inertia goes through the ratio squared");
}

void TestSequence()
{
    CHECK(NextGear(kNeutral, 1, 6) == 1, "N up is 1");
    CHECK(NextGear(1, 1, 6) == 2, "1 up is 2");
    CHECK(NextGear(5, 1, 6) == 5, "5 is the top");
    CHECK(NextGear(1, -1, 6) == kNeutral, "1 down is N");
    CHECK(NextGear(kNeutral, -1, 6) == kReverse, "N down is R");
    CHECK(NextGear(kReverse, -1, 6) == kReverse, "R is the bottom");
    CHECK(NextGear(kReverse, 1, 6) == kNeutral, "R up is N");
}

void TestClutchPedal()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(1, 5.0f, 0.0f);
    car.rpm = GearRpm(car, 1);
    CHECK(driver.Engagement() == 1.0f, "starts in with the key up");

    Keys held;
    held.clutch = true;
    Run(driver, car, held, ClutchMode::Manual, 0.1f);
    CHECK(driver.Engagement() < 0.01f, "pressed in 0.1 s: %.2f", driver.Engagement());

    Run(driver, car, {}, ClutchMode::Manual, 0.12f);
    CHECK(driver.Engagement() < 0.05f, "not gripping yet just after letting go: %.2f", driver.Engagement());
    Run(driver, car, {}, ClutchMode::Manual, 0.15f);
    const float middle = driver.Engagement();
    CHECK(middle > 0.05f && middle < 0.95f, "half way through the bite: %.2f", middle);
    Run(driver, car, {}, ClutchMode::Manual, 0.4f);
    CHECK(driver.Engagement() > 0.99f, "fully in after the release time: %.2f", driver.Engagement());
}

void TestShiftWithClutch()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(kNeutral, 0.0f, kIdle);
    Keys keys;
    keys.clutch = true;
    Run(driver, car, keys, ClutchMode::Manual, 0.1f);
    keys.upPresses = 1;
    const Decision d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == 1 && d.instant, "N to 1 with the clutch: %d", d.shiftTo);
    CHECK(!d.setClutch, "the game keeps the clutch in neutral");
}

void TestClutchlessUpshift()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(2, 20.0f, 0.0f);
    car.rpm = GearRpm(car, 2);
    Keys keys;
    keys.upPresses = 1;
    keys.up = true;
    Decision d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kNeutral && d.instant, "2 comes out to N off the throttle: %d", d.shiftTo);
    CHECK(driver.Pushing() == 3, "pushing for 3");

    // In neutral the revs are still those of 2nd, well above what 3rd wants: it grinds.
    car.gear = car.pendingGear = kNeutral;
    keys.upPresses = 0;
    d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kNoShift && d.grinding, "grinds while the revs don't match (%.0f vs %.0f)", car.rpm, GearRpm(car, 3));

    // The revs fall to 3rd's: it goes in.
    car.rpm = GearRpm(car, 3) + 100.0f;
    d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == 3, "goes into 3 once the revs match: %d", d.shiftTo);
}

void TestClutchlessGivesUp()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(kNeutral, 20.0f, 6000.0f);
    Keys keys;
    keys.upPresses = 1; // a tap from N to 1 at 20 m/s: 1st would turn past the redline
    Decision d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.grinding && d.shiftTo == kNoShift, "grinds");
    d = Run(driver, car, {}, ClutchMode::Manual, 0.5f);
    CHECK(driver.Pushing() == kNoShift, "lets go after the tap's moment");
    CHECK(d.shiftTo == kNoShift, "and stays in N");
}

void TestUnderLoad()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(3, 25.0f, 0.0f);
    car.rpm = GearRpm(car, 3);
    car.throttle = 0.8f;
    Keys keys;
    keys.upPresses = 1;
    const Decision d = driver.Update(car, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kNoShift && !d.grinding, "won't come out under load");
}

void TestReverse()
{
    Driver driver;
    driver.Reset({});
    Keys keys;
    keys.clutch = true;
    CarState rolling = Car(kNeutral, 5.0f, kIdle);
    Run(driver, rolling, keys, ClutchMode::Manual, 0.1f);
    keys.downPresses = 1;
    Decision d = driver.Update(rolling, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kNoShift && d.grinding, "R won't go in rolling at 5 m/s");

    CarState stopped = Car(kNeutral, 0.0f, kIdle);
    d = driver.Update(stopped, keys, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kReverse, "R goes in stopped, with the clutch: %d", d.shiftTo);

    Driver noClutch;
    noClutch.Reset({});
    Keys tap;
    tap.downPresses = 1;
    d = noClutch.Update(stopped, tap, ClutchMode::Manual, kDt);
    CHECK(d.shiftTo == kNoShift && d.grinding, "R needs the clutch");
}

void TestStallAndStart()
{
    // Coasting in 5th at highway speed, the engine is far from stalling.
    Driver cruise;
    cruise.Reset({});
    CarState highway = Car(5, 110.0f / 3.6f, 0.0f);
    highway.rpm = GearRpm(highway, 5);
    Decision d = Run(cruise, highway, {}, ClutchMode::Manual, 1.0f);
    CHECK(!cruise.Stalled() && d.torqueScale == 1.0f, "no stall or judder in 5th at 110 km/h (%.0f RPM)", highway.rpm);

    Driver driver;
    driver.Reset({});
    CarState car = Car(3, 2.0f, 480.0f);
    d = driver.Update(car, {}, ClutchMode::Manual, kDt);
    CHECK(d.engine == 1 && driver.Stalled(), "stalls in 3rd at 480 RPM with the clutch in");
    CHECK(d.torqueScale == 0.0f, "no torque once stalled");

    Keys start;
    start.startPresses = 1;
    d = driver.Update(car, start, ClutchMode::Manual, kDt);
    CHECK(d.engine == 0 && driver.Stalled(), "the starter won't turn in gear with the clutch out");

    Keys clutch;
    clutch.clutch = true;
    Run(driver, car, clutch, ClutchMode::Manual, 0.1f);
    clutch.startPresses = 1;
    d = driver.Update(car, clutch, ClutchMode::Manual, kDt);
    CHECK(d.engine == 2 && !driver.Stalled() && d.setRpm && d.rpm == kIdle, "starts with the clutch in");
}

void TestWarningBeforeStall()
{
    // Slowing in too high a gear, off the throttle: the wheels drag RPM under idle, and the engine shudders before it
    // dies.
    Driver driver;
    driver.Reset({});
    CarState car = Car(5, 4.0f, 650.0f);
    bool juddered = false;
    Decision d;
    for (int i = 0; i < 30; ++i)
    {
        d = driver.Update(car, {}, ClutchMode::Manual, kDt);
        juddered = juddered || std::fabs(d.torqueScale - 1.0f) > 0.05f;
    }
    CHECK(juddered && !driver.Stalled(), "judders at 650 RPM off the throttle, not stalled yet");
    CHECK(d.torqueAdd > 0.0f, "with the governor pushing");
}

void TestEngineLimits()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(2, 6.0f, 1000.0f);
    car.throttle = 0.5f;
    Decision d = driver.Update(car, {}, ClutchMode::Manual, kDt);
    CHECK(d.setLimits && std::fabs(d.floorRpm - kIdle * 0.3f) < 1.0f, "the floor drops with the clutch in: %.0f", d.floorRpm);
    CHECK(d.ceilingRpm > car.maxRpm, "and the wheels can drag RPM past the redline: %.0f", d.ceilingRpm);
    CHECK(d.setClutch && d.clutch == 1.0f && d.clutchState == 0, "the clutch is in");

    bool juddered = false;
    for (int i = 0; i < 30; ++i)
    {
        d = driver.Update(car, {}, ClutchMode::Manual, kDt);
        juddered = juddered || std::fabs(d.torqueScale - 1.0f) > 0.05f;
    }
    CHECK(juddered, "the engine judders lugging at 1000 RPM");

    car.rpm = 800.0f;
    car.throttle = 0.0f;
    d = driver.Update(car, {}, ClutchMode::Manual, kDt);
    CHECK(d.torqueAdd > 0.0f, "the idle governor pushes under idle: %.0f", d.torqueAdd);

    car.rpm = 3000.0f;
    d = driver.Update(car, {}, ClutchMode::Manual, kDt);
    CHECK(d.torqueAdd == 0.0f && d.torqueScale == 1.0f, "and leaves the engine alone at 3000");
}

void TestIdleGovernor()
{
    // In 1st, off the throttle, at 100 RPM under idle: the governor pushes hard enough to hold idle and creep.
    Driver driver;
    driver.Reset({});
    CarState car = Car(1, 1.0f, kIdle - 100.0f);
    const Decision d = driver.Update(car, {}, ClutchMode::Manual, kDt);
    CHECK(d.torqueAdd > 50.0f, "the governor pushes %.0f of 300 at 100 RPM under idle", d.torqueAdd);
    CHECK(d.engine == 0, "and the engine runs on");
}

void TestPullingAway()
{
    // From a standstill in 1st, the clutch has to slip: letting the key go eases it out over a second.
    Driver driver;
    Keys held;
    held.clutch = true;
    driver.Reset(held);
    CarState standing = Car(1, 0.0f, kIdle);
    Run(driver, standing, held, ClutchMode::Manual, 0.2f);
    Run(driver, standing, {}, ClutchMode::Manual, 0.5f);
    CHECK(driver.Engagement() > 0.05f && driver.Engagement() < 0.6f, "half a second after letting go it's still slipping: %.2f",
          driver.Engagement());
    Run(driver, standing, {}, ClutchMode::Manual, 0.6f);
    CHECK(driver.Engagement() > 0.99f, "in after a second: %.2f", driver.Engagement());

    // After a shift at speed it comes up in half a second.
    Driver shifting;
    shifting.Reset(held);
    CarState moving = Car(2, 15.0f, 0.0f);
    moving.rpm = GearRpm(moving, 2);
    Run(shifting, moving, held, ClutchMode::Manual, 0.2f);
    Run(shifting, moving, {}, ClutchMode::Manual, 0.5f);
    CHECK(shifting.Engagement() > 0.99f, "in half a second after a shift at speed: %.2f", shifting.Engagement());
}

void TestAbs()
{
    // Cruising teaches it the wheels' size.
    Driver driver;
    driver.Reset({});
    CarState cruising = Car(3, 25.0f, 0.0f);
    cruising.rpm = GearRpm(cruising, 3);
    cruising.throttle = 0.1f;
    CHECK(driver.WheelRpmPerMs() == 0.0f, "nothing known yet");
    Run(driver, cruising, {}, ClutchMode::Manual, 2.0f);
    CHECK(std::fabs(driver.WheelRpmPerMs() - kWheelRpmPerMs) < 0.5f, "learnt %.1f wheel RPM per m/s", driver.WheelRpmPerMs());

    // Braking hard in 5th at 15 m/s: the wheels can't drag the engine below most of what the road turns it at.
    CarState braking = Car(5, 15.0f, 700.0f);
    braking.brake = 1.0f;
    braking.wheelRpm = 30.0f; // the brakes dragging the wheels down
    Decision d = driver.Update(braking, {}, ClutchMode::Manual, kDt);
    const float roadRpm = braking.ratio[5].b * 15.0f * kWheelRpmPerMs;
    CHECK(std::fabs(d.floorRpm - 0.85f * roadRpm) < 60.0f, "the floor is %.0f (the road turns 5th at %.0f)", d.floorRpm, roadRpm);
    CHECK(d.engine == 0 && !driver.Stalled(), "no stall braking at 15 m/s in 5th");

    // Braking on down to walking pace without the clutch: now it stalls.
    CarState slow = Car(5, 2.0f, 450.0f);
    slow.brake = 1.0f;
    d = driver.Update(slow, {}, ClutchMode::Manual, kDt);
    CHECK(d.engine == 1 && driver.Stalled(), "stalls braking to 2 m/s in 5th without the clutch");
}

void TestAutomaticClutch()
{
    Driver driver;
    driver.Reset({});
    CarState slow = Car(3, 3.0f, kIdle);
    Run(driver, slow, {}, ClutchMode::Automatic, 0.5f);
    CHECK(driver.Engagement() < 0.05f, "opens off the throttle below 3rd's idle speed: %.2f", driver.Engagement());
    CHECK(!driver.Stalled(), "and never stalls");

    CarState pulling = slow;
    pulling.throttle = 1.0f;
    pulling.rpm = 2000.0f;
    Run(driver, pulling, {}, ClutchMode::Automatic, 0.5f);
    CHECK(driver.Engagement() > 0.5f && driver.Engagement() < 1.0f, "grips as RPM rises pulling away: %.2f",
          driver.Engagement());

    CarState cruising = Car(3, 25.0f, 0.0f);
    cruising.rpm = GearRpm(cruising, 3);
    Run(driver, cruising, {}, ClutchMode::Automatic, 0.5f);
    CHECK(driver.Engagement() > 0.99f, "fully in at 25 m/s in 3rd: %.2f", driver.Engagement());

    Keys keys;
    keys.upPresses = 1;
    const Decision d = driver.Update(cruising, keys, ClutchMode::Automatic, kDt);
    CHECK(d.shiftTo == 4 && !d.instant, "shifts with the game's own clutch timing");
}

void TestSelector()
{
    Driver driver;
    driver.Reset({});
    CarState car = Car(kNeutral, 0.0f, kIdle);
    Decision d = driver.UpdateAutomatic(car, {}, kDt);
    CHECK(driver.CurrentSelector() == Selector::Neutral && d.shiftTo == kNoShift, "in N, the selector starts at N");

    Keys up;
    up.upPresses = 1;
    Keys down;
    down.downPresses = 1;
    d = driver.UpdateAutomatic(car, up, kDt);
    CHECK(driver.CurrentSelector() == Selector::Drive && d.shiftTo == 1 && !d.instant,
          "Up from N is D, in 1st with the game's timing: %d", d.shiftTo);
    driver.UpdateAutomatic(car, up, kDt);
    CHECK(driver.CurrentSelector() == Selector::Drive, "and D is the end");

    car.gear = car.pendingGear = 1;
    RunAuto(driver, car, {}, 0.3f);
    d = driver.UpdateAutomatic(car, down, kDt);
    CHECK(driver.CurrentSelector() == Selector::Neutral && d.shiftTo == kNeutral && d.instant, "Down from D is N, at once");

    car.gear = car.pendingGear = kNeutral;
    CarState rolling = car;
    rolling.speed = 5.0f;
    rolling.wheelRpm = 5.0f * kWheelRpmPerMs;
    RunAuto(driver, rolling, {}, 0.3f);
    d = driver.UpdateAutomatic(rolling, down, kDt);
    CHECK(driver.CurrentSelector() == Selector::Neutral && d.shiftTo == kNoShift, "R won't go in rolling at 5 m/s");
    d = driver.UpdateAutomatic(car, down, kDt);
    CHECK(driver.CurrentSelector() == Selector::Reverse && d.shiftTo == kReverse, "R goes in stopped: %d", d.shiftTo);

    // Rolling back in R: N goes in, D doesn't.
    CarState back = car;
    back.gear = back.pendingGear = kReverse;
    back.speed = -3.0f;
    back.wheelRpm = 3.0f * kWheelRpmPerMs;
    RunAuto(driver, back, {}, 0.3f);
    d = driver.UpdateAutomatic(back, up, kDt);
    CHECK(driver.CurrentSelector() == Selector::Neutral && d.shiftTo == kNeutral, "Up from R is N, rolling back too");
    back.gear = back.pendingGear = kNeutral;
    RunAuto(driver, back, {}, 0.3f);
    d = driver.UpdateAutomatic(back, up, kDt);
    CHECK(driver.CurrentSelector() == Selector::Neutral && d.shiftTo == kNoShift, "D won't go in rolling back at 3 m/s");

    // Getting in, or switching over from the manual gearbox, in 3rd: the selector is at D.
    Driver other;
    other.Reset({});
    CarState third = CarAtRpm(3, 2000.0f);
    other.Update(third, {}, ClutchMode::Manual, kDt);
    other.UpdateAutomatic(third, {}, kDt);
    CHECK(other.CurrentSelector() == Selector::Drive, "in 3rd the selector is at D");
}

void TestShiftPoints()
{
    CarState car = CarAtRpm(1, 2900.0f);
    CHECK(WantedGear(car, car.wheelRpm, 0.0f) == 2, "a light foot shifts up from 1st at 2900 RPM");
    CHECK(WantedGear(car, car.wheelRpm, 1.0f) == 1, "floored, 1st holds at 2900");
    car = CarAtRpm(1, 6700.0f);
    CHECK(WantedGear(car, car.wheelRpm, 1.0f) == 2, "and goes up near the redline");

    // No shift is undone by the next, at any demand and speed: no hunting. (Lifting at high RPM may go up twice.)
    bool steady = true;
    for (float demand = 0.0f; demand <= 1.0f; demand += 0.25f)
    {
        for (int gear = 1; gear <= 5; ++gear)
        {
            const CarState from = Car(gear, 0.0f, 0.0f);
            for (float wheels = 0.0f; wheels * from.ratio[gear].b < kMax; wheels += 1.0f)
            {
                const int want = WantedGear(from, wheels, demand);
                if (want == gear)
                {
                    continue;
                }
                const int next = WantedGear(Car(want, 0.0f, 0.0f), wheels, demand);
                const bool undone = want > gear ? next < want : next > want;
                if (undone)
                {
                    steady = false;
                    printf("  %d to %d then %d at %.0f wheel RPM, demand %.2f\n", gear, want, next, wheels, demand);
                }
            }
        }
    }
    CHECK(steady, "no shift is undone by the next");

    // Coasting in 5th at 1000 RPM it goes down to 4th, back over the down point.
    car = CarAtRpm(5, 1000.0f);
    CHECK(WantedGear(car, car.wheelRpm, 0.0f) == 4, "5th at 1000 RPM goes down to 4th");
    car.wheelRpm = 0.0f;
    CHECK(WantedGear(car, 0.0f, 0.0f) == 1, "stopping, straight to 1st");

    // At 110 km/h, 5th with a light foot, 4th floored.
    car = Car(5, 110.0f / 3.6f, 0.0f);
    CHECK(WantedGear(car, car.wheelRpm, 0.0f) == 5, "a light foot stays in 5th at 110 km/h");
    CHECK(WantedGear(car, car.wheelRpm, 1.0f) == 4, "floored, it goes down to 4th");

    // Into D from N at 30 m/s: a tall gear, not 1st.
    car = Car(kNeutral, 30.0f, 0.0f);
    CHECK(WantedGear(car, car.wheelRpm, 0.0f) == 5, "into D at 30 m/s with a light foot: %d", WantedGear(car, car.wheelRpm, 0.0f));
}

void TestAutomaticShifts()
{
    Driver driver;
    driver.Reset({});
    CarState car = CarAtRpm(1, 3000.0f);
    Decision d = driver.UpdateAutomatic(car, {}, kDt);
    CHECK(d.shiftTo == 2 && !d.instant, "D shifts 1 to 2 at 3000 RPM off the throttle, with the game's timing: %d", d.shiftTo);
    d = driver.UpdateAutomatic(car, {}, kDt);
    CHECK(d.shiftTo == kNoShift, "and waits before another");
    car.shifting = true;
    car.pendingGear = 2;
    d = RunAuto(driver, car, {}, 1.0f);
    CHECK(d.shiftTo == kNoShift && !d.setClutch, "nothing while the game's shift runs, which keeps the clutch");

    // Flooring it in 5th at 110 km/h: once the gearbox has read the foot, down to 4th.
    Driver kick;
    kick.Reset({});
    CarState cruise = Car(5, 110.0f / 3.6f, 0.0f);
    cruise.rpm = GearRpm(cruise, 5);
    cruise.throttle = 1.0f;
    int first = kNoShift;
    float when = 0.0f;
    for (float t = 0.0f; t < 2.0f && first == kNoShift; t += kDt)
    {
        first = kick.UpdateAutomatic(cruise, {}, kDt).shiftTo;
        when = t;
    }
    CHECK(first == 4 && when > 0.3f && when < 1.5f, "floored, down to %d after %.2f s", first, when);
}

void TestConverter()
{
    CHECK(std::fabs(ConverterTorqueRatio(0.0f) - 2.0f) < 1e-4f, "doubles the torque with the car held still");
    CHECK(std::fabs(ConverterTorqueRatio(0.425f) - 1.5f) < 1e-3f, "half as much half way to the coupling point");
    CHECK(ConverterTorqueRatio(0.85f) == 1.0f && ConverterTorqueRatio(1.0f) == 1.0f, "none from the coupling point");

    // In N it turns free, so D takes up from nothing.
    Driver driver;
    driver.Reset({});
    RunAuto(driver, Car(kNeutral, 0.0f, kIdle), {}, 0.5f);
    CHECK(driver.Engagement() < 0.01f, "free in N: %.2f", driver.Engagement());

    // In D, stopped, at idle, off the brake: it grips a little, and the car creeps.
    CarState standing = Car(1, 0.0f, kIdle);
    driver.UpdateAutomatic(standing, {}, kDt);
    CHECK(driver.Engagement() < 0.1f, "taking up gently in D: %.2f", driver.Engagement());
    Decision d = RunAuto(driver, standing, {}, 0.5f);
    CHECK(std::fabs(driver.Engagement() - 0.35f) < 0.02f, "grips %.2f at idle", driver.Engagement());
    CHECK(d.setClutch && d.clutchState == 3, "slipping");
    CHECK(d.torqueRatio > 1.9f, "multiplying the torque by %.2f with the car still", d.torqueRatio);

    // On the brake it lets go, and the engine idles on.
    CarState braking = standing;
    braking.brake = 1.0f;
    d = RunAuto(driver, braking, {}, 0.5f);
    CHECK(driver.Engagement() < 0.01f, "lets go on the brake: %.2f", driver.Engagement());
    CHECK(d.engine == 0 && !driver.Stalled(), "and the engine runs on");

    // Dragged far under idle, it lets go and never stalls.
    CarState dragged = Car(1, 0.5f, 450.0f);
    d = RunAuto(driver, dragged, {}, 0.5f);
    CHECK(driver.Engagement() < 0.01f && d.engine == 0 && !driver.Stalled(), "no stall at 450 RPM");

    // Pulling away it grips harder as RPM rises, multiplies the torque, and never judders.
    CarState pulling = Car(1, 0.5f, 1700.0f);
    pulling.throttle = 1.0f;
    d = RunAuto(driver, pulling, {}, 0.5f);
    CHECK(driver.Engagement() > 0.6f && driver.Engagement() < 0.8f, "grips %.2f at 1700 RPM pulling away", driver.Engagement());
    CHECK(d.torqueRatio > 1.5f, "multiplying by %.2f", d.torqueRatio);
    CHECK(d.torqueScale == 1.0f, "no judder through a converter");

    // Cruising easy on the throttle, the lock-up clutch holds it in, with nothing multiplied.
    CarState cruising = CarAtRpm(3, 2000.0f);
    cruising.throttle = 0.2f;
    d = RunAuto(driver, cruising, {}, 0.5f);
    CHECK(driver.Engagement() > 0.99f && d.torqueRatio == 1.0f && d.clutchState == 0, "locked up cruising: %.2f",
          driver.Engagement());
}

void TestAutomaticStarter()
{
    Driver driver;
    driver.Reset({});
    CarState off = Car(1, 0.0f, 0.0f);
    off.engineRunning = false;
    Keys start;
    start.startPresses = 1;
    Decision d = driver.UpdateAutomatic(off, start, kDt);
    CHECK(d.engine == 0, "the starter won't turn in D");

    Keys down;
    down.downPresses = 1;
    driver.UpdateAutomatic(off, down, kDt);
    off.gear = off.pendingGear = kNeutral;
    d = driver.UpdateAutomatic(off, start, kDt);
    CHECK(d.engine == 2 && d.setRpm, "and turns in N");
}

// What the HUD shows besides the gear: lugging, the shift light, and a selector move the automatic refused.
void TestHudStates()
{
    Driver manual;
    manual.Reset({});
    Run(manual, CarAtRpm(3, 3000.0f), {}, ClutchMode::Manual, 0.2f);
    CHECK(!manual.Lugging(), "no lugging cruising at 3000 RPM in 3rd");
    Run(manual, Car(5, 4.0f, 650.0f), {}, ClutchMode::Manual, 0.2f);
    CHECK(manual.Lugging() && !manual.Stalled(), "lugging at 650 RPM in 5th, before the stall");

    const float light = kMax * Tuned(Tune::ShiftLightOfMax);
    manual.Reset({});
    manual.Update(CarAtRpm(3, light + 50.0f), {}, ClutchMode::Manual, kDt);
    CHECK(manual.ShiftLight(CarAtRpm(3, light + 50.0f)), "the shift light is on at %.0f RPM in 3rd", light + 50.0f);
    CHECK(!manual.ShiftLight(CarAtRpm(3, light - 300.0f)), "and off at %.0f", light - 300.0f);
    CHECK(!manual.ShiftLight(CarAtRpm(5, kMax)), "and never in the top gear");

    Driver automatic;
    automatic.Reset({});
    CarState second = CarAtRpm(2, 3000.0f);
    automatic.UpdateAutomatic(second, {}, kDt);
    const float up = UpShiftRpm(second, automatic.Demand());
    CHECK(automatic.ShiftLight(CarAtRpm(2, up + 50.0f)), "in D the light is on at the automatic's up point, %.0f RPM", up);
    CHECK(!automatic.ShiftLight(CarAtRpm(2, up - 300.0f)), "and off under it");

    Keys down;
    down.downPresses = 1;
    CarState rolling = Car(kNeutral, 5.0f, kIdle);
    Driver selector;
    selector.Reset({});
    selector.UpdateAutomatic(rolling, {}, kDt);
    selector.UpdateAutomatic(rolling, down, kDt);
    CHECK(selector.Refused() == Selector::Reverse && selector.SinceRefused() < 0.1,
          "R refused rolling at 5 m/s: %.2f s ago", selector.SinceRefused());
    RunAuto(selector, rolling, {}, 1.0f);
    CHECK(selector.SinceRefused() > 0.9, "and a second later it's a second ago");
    CHECK(!selector.ShiftLight(rolling), "no shift light in N");
}

std::string ReadAll(const std::filesystem::path& aFile)
{
    std::ifstream file(aFile);
    std::stringstream text;
    text << file.rdbuf();
    return text.str();
}

// An older tuning file: the player's opened line stays, the commented-out ones get this build's values, and the
// numbers it lacks are added.
void TestTuningFileUpdate()
{
    const std::filesystem::path file = std::filesystem::temp_directory_path() / L"manual_shifting_tuning_test.ini";
    {
        std::ofstream old(file, std::ios::trunc);
        old << "# Manual Shifting tuning, format 1.\n#governor_of_max_torque=0.15\ngovernor_rpm=150\n";
    }
    StartTuning(file);
    Sleep(300);
    StopTuning();
    const std::string text = ReadAll(file);
    CHECK(text.find("#governor_of_max_torque=0.35\n") != std::string::npos, "the commented-out governor shows 0.35");
    CHECK(text.find("\ngovernor_rpm=150\n") != std::string::npos, "the player's opened line stays");
    CHECK(text.find("#launch_release_s=1\n") != std::string::npos, "a missing number is added, commented out");
    CHECK(Tuned(Tune::GovernorRpm) == 150.0f, "and the opened value applies: %g", Tuned(Tune::GovernorRpm));

    // Put the starting values back for anything after this.
    {
        std::ofstream none(file, std::ios::trunc);
        none << "# Manual Shifting tuning, format 1.\n";
    }
    Sleep(20);
    ReadTuning(file);
    std::filesystem::remove(file);
}
} // namespace

int main()
{
    TestRealGears();
    TestSequence();
    TestClutchPedal();
    TestShiftWithClutch();
    TestClutchlessUpshift();
    TestClutchlessGivesUp();
    TestUnderLoad();
    TestReverse();
    TestStallAndStart();
    TestWarningBeforeStall();
    TestEngineLimits();
    TestIdleGovernor();
    TestPullingAway();
    TestAbs();
    TestAutomaticClutch();
    TestSelector();
    TestShiftPoints();
    TestAutomaticShifts();
    TestConverter();
    TestAutomaticStarter();
    TestHudStates();
    TestTuningFileUpdate();
    printf("%d passed, %d failed\n", g_passed, g_failed);
    return g_failed == 0 ? 0 : 1;
}
