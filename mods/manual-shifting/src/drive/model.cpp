#include "drive/model.hpp"

#include "core/tuning.hpp"

#include <algorithm>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstring>

namespace msh
{
namespace
{
constexpr float kPi = 3.14159265f;
constexpr float kClutchIn = 0.15f; // below this engagement the clutch counts as pressed for shifting and starting

float Clamp01(float aValue)
{
    return std::clamp(aValue, 0.0f, 1.0f);
}

float Smooth(float aValue)
{
    const float x = Clamp01(aValue);
    return x * x * (3.0f - 2.0f * x);
}

float Approach(float aValue, float aTarget, float aStep)
{
    return aValue < aTarget ? std::min(aTarget, aValue + aStep) : std::max(aTarget, aValue - aStep);
}

float Lerp(float aFrom, float aTo, float aShare)
{
    return aFrom + (aTo - aFrom) * aShare;
}

// Adds to the update's note, after anything already in it.
void Note(Decision& aOut, const char* aFormat, ...)
{
    size_t used = strnlen(aOut.note, sizeof(aOut.note));
    if (used > 0 && used + 2 < sizeof(aOut.note))
    {
        aOut.note[used++] = ';';
        aOut.note[used++] = ' ';
        aOut.note[used] = 0;
    }
    va_list args;
    va_start(args, aFormat);
    vsnprintf(aOut.note + used, sizeof(aOut.note) - used, aFormat, args);
    va_end(args);
}

const char* SelectorName(Selector aSelector)
{
    return aSelector == Selector::Reverse ? "R" : aSelector == Selector::Neutral ? "N" : "D";
}

// By value, so two in one line of the log don't share a buffer.
struct GearName
{
    char text[8];
};

GearName MakeName(int aGear)
{
    GearName name{};
    if (aGear == kNeutral || aGear == kReverse)
    {
        snprintf(name.text, sizeof(name.text), "%s", aGear == kNeutral ? "N" : "R");
    }
    else
    {
        snprintf(name.text, sizeof(name.text), "%d", aGear);
    }
    return name;
}

#define Name(gear) (MakeName(gear).text)

bool Forward(const CarState& aCar, int aGear)
{
    return aGear >= 1 && aGear < aCar.gearCount && aGear < static_cast<int>(kGearSlots);
}

// The RPM a gear turns the engine at, at the wheels' current speed, with the clutch in.
float GearRpm(const CarState& aCar, int aGear)
{
    const Ratio& ratio = aCar.ratio[aGear];
    return ratio.a + ratio.b * std::fabs(aCar.wheelRpm);
}

bool RevsMatch(const CarState& aCar, int aGear)
{
    return Forward(aCar, aGear) && std::fabs(aCar.rpm - GearRpm(aCar, aGear)) <= Tuned(Tune::RevMatchRpm);
}

// The RPM a gear would turn the engine at with the driven wheels at aWheelRpm.
float RpmIn(const CarState& aCar, int aGear, float aWheelRpm)
{
    const Ratio& ratio = aCar.ratio[aGear];
    return ratio.a + ratio.b * aWheelRpm;
}
} // namespace

float ConverterTorqueRatio(float aSpeedRatio)
{
    const float stall = std::max(1.0f, Tuned(Tune::ConverterStallRatio));
    const float coupling = std::max(0.05f, Tuned(Tune::ConverterCoupling));
    return 1.0f + (stall - 1.0f) * Clamp01(1.0f - aSpeedRatio / coupling);
}

float UpShiftRpm(const CarState& aCar, float aDemand)
{
    return aCar.maxRpm * Lerp(Tuned(Tune::ShiftUpLightOfMax), Tuned(Tune::ShiftUpFullOfMax), Clamp01(aDemand));
}

int WantedGear(const CarState& aCar, float aWheelRpm, float aDemand)
{
    const int top = std::min(aCar.gearCount, static_cast<int>(kGearSlots)) - 1;
    if (top < 1)
    {
        return aCar.gear;
    }
    const float demand = Clamp01(aDemand);
    const float wheels = std::fabs(aWheelRpm);
    const float up = UpShiftRpm(aCar, demand);
    const float down =
        Lerp(aCar.idleRpm * Tuned(Tune::ShiftDownLightOfIdle), aCar.maxRpm * Tuned(Tune::ShiftDownFullOfMax), demand);
    const float margin = Tuned(Tune::ShiftMarginRpm);

    if (aCar.gear < 1 || aCar.gear > top)
    {
        // The tallest gear that turns the engine past the down point, so the one with the lowest RPM of those.
        for (int gear = top; gear > 1; --gear)
        {
            if (RpmIn(aCar, gear, wheels) >= down + margin)
            {
                return gear;
            }
        }
        return 1;
    }

    const int gear = aCar.gear;
    if (gear < top && RpmIn(aCar, gear, wheels) >= up && RpmIn(aCar, gear + 1, wheels) >= down + margin)
    {
        return gear + 1;
    }
    if (gear > 1 && RpmIn(aCar, gear, wheels) < down)
    {
        // As many gears down as it takes to get back over the down point, as when slowing hard; 1st once stopping.
        int lower = 1;
        for (int candidate = gear - 1; candidate >= 1; --candidate)
        {
            if (RpmIn(aCar, candidate, wheels) >= down)
            {
                lower = candidate;
                break;
            }
        }
        return RpmIn(aCar, lower, wheels) <= up - margin ? lower : gear;
    }
    return gear;
}

Ratio RealRatio(const Ratio& aGame, float aMaxRpm)
{
    if (std::fabs(aGame.a) < 0.5f || aGame.b <= 0.0f)
    {
        return aGame;
    }
    const float redlineWheelRpm = (aMaxRpm - aGame.a) / aGame.b;
    if (!(redlineWheelRpm > 0.0f))
    {
        return aGame;
    }
    return {0.0f, aMaxRpm / redlineWheelRpm};
}

bool GearsFromTorque(const Ratio* aGame, const float* aTorque, int aCount, float aMaxRpm, Ratio* aOut)
{
    if (aCount < 2 || aCount > static_cast<int>(kGearSlots) || !(aTorque[1] > 0.0f))
    {
        return false;
    }
    for (int i = 2; i < aCount; ++i)
    {
        if (!(aTorque[i] > 0.0f) || aTorque[i] > aTorque[i - 1])
        {
            return false;
        }
    }
    const Ratio first = RealRatio(aGame[1], aMaxRpm);
    if (first.a != 0.0f || !(first.b > 0.0f))
    {
        return false;
    }
    aOut[0] = RealRatio(aGame[0], aMaxRpm);
    aOut[1] = first;
    for (int i = 2; i < aCount; ++i)
    {
        aOut[i] = {0.0f, first.b * aTorque[i] / aTorque[1]};
    }
    return true;
}

float LoadRatio(float aGearRatio, float aEfficiency)
{
    return aGearRatio * aEfficiency;
}

float WheelInertiaScale(float aGameLoadRatio, float aGearRatio, float aEfficiency)
{
    return aGearRatio > 0.0f ? aGameLoadRatio * aEfficiency / aGearRatio : 1.0f;
}

int NextGear(int aGear, int aDirection, int aGearCount)
{
    const int top = aGearCount - 1;
    if (top < 1)
    {
        return aGear;
    }
    if (aDirection > 0)
    {
        return aGear == kReverse ? kNeutral : aGear == kNeutral ? 1 : std::min(aGear + 1, top);
    }
    if (aDirection < 0)
    {
        return aGear >= 2 ? aGear - 1 : aGear == 1 ? kNeutral : kReverse;
    }
    return aGear;
}

void Driver::Reset(const Keys& aKeys)
{
    m_pedal = aKeys.clutch ? 1.0f : 0.0f;
    m_clutchHeld = aKeys.clutch;
    m_launching = false;
    m_engagement = aKeys.clutch ? 0.0f : 1.0f;
    m_stalled = false;
    m_attempt = {};
    m_wheelRpmPerMs = 0.0f; // another car, other wheels
    m_selectorKnown = false;
    m_demand = 0.0f;
    m_lastShift = m_time - 100.0;
    m_lugging = false;
    m_refusedAt = m_time - 100.0;
}

bool Driver::ShiftLight(const CarState& aCar) const
{
    const int top = std::min(aCar.gearCount, static_cast<int>(kGearSlots)) - 1;
    const int gear = aCar.shifting ? aCar.pendingGear : aCar.gear;
    if (!aCar.engineRunning || m_stalled || gear < 1 || gear >= top)
    {
        return false;
    }
    if (m_inAutomatic)
    {
        return m_selector == Selector::Drive && aCar.rpm >= UpShiftRpm(aCar, m_demand);
    }
    return aCar.rpm >= aCar.maxRpm * Tuned(Tune::ShiftLightOfMax);
}

float Driver::RoadWheelRpm(const CarState& aCar) const
{
    return m_wheelRpmPerMs > 0.0f ? std::fabs(aCar.speed) * m_wheelRpmPerMs : 0.0f;
}

// While the wheels roll with the road, their RPM over the car's speed is their size. That's in neutral off the brakes
// (measured), or with the clutch in, off the brakes and easy on the throttle, so they neither spin nor skid.
void Driver::LearnWheels(const CarState& aCar)
{
    const float speed = std::fabs(aCar.speed);
    if (speed < 3.0f || aCar.brake > 0.05f || aCar.shifting)
    {
        return;
    }
    const bool rolling = aCar.gear == kNeutral || (aCar.gear >= 0 && m_engagement >= 0.999f && aCar.throttle < 0.3f);
    if (!rolling)
    {
        return;
    }
    const float sample = std::fabs(aCar.wheelRpm) / speed;
    if (sample < 5.0f || sample > 100.0f)
    {
        return;
    }
    m_wheelRpmPerMs = m_wheelRpmPerMs > 0.0f ? m_wheelRpmPerMs + 0.05f * (sample - m_wheelRpmPerMs) : sample;
}

bool Driver::BelowIdle(const CarState& aCar) const
{
    if (aCar.gear < 0 || aCar.gear >= aCar.gearCount || aCar.gear >= static_cast<int>(kGearSlots))
    {
        return false;
    }
    const float wheels = m_wheelRpmPerMs > 0.0f ? RoadWheelRpm(aCar) : std::fabs(aCar.wheelRpm);
    const Ratio& ratio = aCar.ratio[aCar.gear];
    return ratio.a + ratio.b * wheels < aCar.idleRpm;
}

float Driver::Random()
{
    m_seed = m_seed * 1664525u + 1013904223u;
    return static_cast<float>(m_seed >> 8) / static_cast<float>(1u << 24);
}

// A key is on or off, so it stands for a foot that does what a driver's does: lets the clutch out quickly after a shift
// at speed, and eases it out when pulling away, where it has to slip until the car reaches the gear's idle speed.
float Driver::ManualEngagement(const CarState& aCar, bool aHeld, float aDt)
{
    if (aHeld)
    {
        m_launching = false;
    }
    else if (m_clutchHeld)
    {
        m_launching = BelowIdle(aCar); // decided the moment the key is let go
    }
    m_clutchHeld = aHeld;

    const float target = aHeld ? 1.0f : 0.0f;
    const Tune letGo = m_launching ? Tune::LaunchReleaseSeconds : Tune::ClutchReleaseSeconds;
    const float seconds = std::max(0.01f, Tuned(target > m_pedal ? Tune::ClutchPressSeconds : letGo));
    m_pedal = Approach(m_pedal, target, aDt / seconds);
    const float release = 1.0f - m_pedal;
    const float start = Tuned(Tune::BiteStart);
    const float end = std::max(start + 0.01f, Tuned(Tune::BiteEnd));
    return Smooth((release - start) / (end - start));
}

// An automated clutch: in whenever the engine can turn at idle or above in this gear; below that speed it grips as
// RPM rises above idle (pulling away, long and weak in a high gear), and it opens before the engine would stall.
float Driver::AutoEngagement(const CarState& aCar, float aDt)
{
    if (aCar.gear == kNeutral || aCar.gear >= aCar.gearCount || aCar.gear >= static_cast<int>(kGearSlots))
    {
        return m_engagement;
    }
    const Ratio& ratio = aCar.ratio[aCar.gear];
    const float idleWheelRpm = ratio.b > 0.0f ? (aCar.idleRpm - ratio.a) / ratio.b : 0.0f;
    float want;
    if (std::fabs(aCar.wheelRpm) >= idleWheelRpm * 1.02f + 2.0f)
    {
        want = 1.0f;
    }
    else
    {
        const float bite = Tuned(Tune::AutoBiteRpm);
        const float full = std::max(bite + 1.0f, Tuned(Tune::AutoFullRpm));
        want = Clamp01((aCar.rpm - aCar.idleRpm - bite) / (full - bite));
    }
    if (aCar.rpm < aCar.idleRpm * Tuned(Tune::AutoOpenOfIdle))
    {
        want = 0.0f;
    }
    return Approach(m_engagement, want, aDt * (want > m_engagement ? 4.0f : 12.0f));
}

// A torque converter couples the engine to the gearbox through oil: at idle it grips a little, so the car creeps, and
// more as RPM rises, fully at its stall speed. Once the car turns the engine at idle or above in this gear, off the
// throttle or easy on it, its lock-up clutch holds it in.
// In a real car the brakes hold a creeping car, since the creep is a fraction of what they can hold. In the game a
// coupled wheel's spin is set from the drivetrain's speed, so they'd lose to even a weak coupling (record/areas/manual-shifting/log.md,
// 2026-11-08); below the gear's idle speed the converter lets go under the brake instead.
float Driver::ConverterEngagement(const CarState& aCar, float aDt)
{
    if (aCar.shifting || aCar.gear >= aCar.gearCount || aCar.gear >= static_cast<int>(kGearSlots))
    {
        return m_engagement; // the game works the clutch during its shift
    }
    if (aCar.gear == kNeutral)
    {
        // Selected out of gear the converter turns free, so D or R take up from nothing.
        return Approach(m_engagement, 0.0f, aDt * 12.0f);
    }
    const float idle = aCar.idleRpm;
    const float creep = Clamp01(Tuned(Tune::ConverterCreep));
    float want;
    if (aCar.rpm >= idle)
    {
        want = creep + (1.0f - creep) * Clamp01((aCar.rpm - idle) / std::max(1.0f, Tuned(Tune::ConverterFullRpm)));
    }
    else
    {
        // Under idle it lets go, before the engine would stall.
        const float open = idle * Tuned(Tune::AutoOpenOfIdle);
        want = creep * Clamp01((aCar.rpm - open) / std::max(1.0f, idle - open));
    }
    const Ratio& ratio = aCar.ratio[aCar.gear];
    const float idleWheelRpm = ratio.b > 0.0f ? (idle - ratio.a) / ratio.b : 0.0f;
    if (std::fabs(aCar.wheelRpm) >= idleWheelRpm * 1.02f + 2.0f)
    {
        if (aCar.throttle < 0.5f)
        {
            want = 1.0f;
        }
    }
    else
    {
        want *= 1.0f - Clamp01(aCar.brake);
    }
    return Approach(m_engagement, want, aDt * (want > m_engagement ? 4.0f : 12.0f));
}

// The speed ratio is the gear's RPM at the road's speed over the engine's: how far the converter slips.
float Driver::ConverterRatio(const CarState& aCar, float aEngagement) const
{
    if (aEngagement >= 0.999f || aCar.gear < 0 || aCar.gear >= aCar.gearCount || aCar.gear >= static_cast<int>(kGearSlots) ||
        aCar.rpm < 1.0f)
    {
        return 1.0f;
    }
    const float wheels = m_wheelRpmPerMs > 0.0f ? RoadWheelRpm(aCar) : std::fabs(aCar.wheelRpm);
    return ConverterTorqueRatio(RpmIn(aCar, aCar.gear, wheels) / aCar.rpm);
}

bool Driver::Starting(const CarState& aCar, const Keys& aKeys) const
{
    return aKeys.startPresses > 0 && (m_stalled || !aCar.engineRunning);
}

void Driver::Start(const CarState& aCar, Decision& aOut)
{
    m_stalled = false;
    aOut.engine = 2;
    aOut.setRpm = true;
    aOut.rpm = aCar.idleRpm;
    Note(aOut, "started in %s", Name(aCar.gear));
}

Decision Driver::Update(const CarState& aCar, const Keys& aKeys, ClutchMode aMode, float aDt)
{
    m_time += aDt;
    m_inAutomatic = false;
    Decision out;

    LearnWheels(aCar);
    const float engagement =
        aMode == ClutchMode::Manual ? ManualEngagement(aCar, aKeys.clutch, aDt) : AutoEngagement(aCar, aDt);
    m_engagement = engagement;

    if (Starting(aCar, aKeys))
    {
        if (aCar.gear == kNeutral || engagement < kClutchIn)
        {
            Start(aCar, out);
        }
        else
        {
            Note(out, "the starter won't turn in %s with the clutch out", Name(aCar.gear));
        }
    }

    Shift(aCar, aKeys, aMode, engagement, out);

    // The game keeps the clutch during its own shift and in neutral.
    const bool gameClutch = aCar.shifting || aCar.gear == kNeutral;
    if (!gameClutch)
    {
        out.setClutch = true;
        out.clutch = engagement;
        out.clutchState = engagement >= 0.999f ? 0 : 3;
    }
    Engine(aCar, aMode == ClutchMode::Manual, true, gameClutch ? 0.0f : engagement, aDt, out);
    return out;
}

Decision Driver::UpdateAutomatic(const CarState& aCar, const Keys& aKeys, float aDt)
{
    m_time += aDt;
    Decision out;
    if (!m_inAutomatic)
    {
        m_inAutomatic = true;
        m_selectorKnown = false;
        m_attempt = {};
    }
    if (!m_selectorKnown)
    {
        // Getting in, or switching from the manual gearbox: the selector where the gear is.
        const int gear = aCar.shifting ? aCar.pendingGear : aCar.gear;
        m_selector = gear == kReverse ? Selector::Reverse : gear >= 1 ? Selector::Drive : Selector::Neutral;
        m_selectorKnown = true;
    }

    // A key's throttle is all or nothing, so the gearbox reads the foot from how long it's been down or up.
    const Tune follow = aCar.throttle > m_demand ? Tune::DemandRiseSeconds : Tune::DemandFallSeconds;
    m_demand += (Clamp01(aCar.throttle) - m_demand) * Clamp01(aDt / std::max(0.01f, Tuned(follow)));

    LearnWheels(aCar);
    const float engagement = ConverterEngagement(aCar, aDt);
    m_engagement = engagement;

    if (Starting(aCar, aKeys))
    {
        if (m_selector == Selector::Neutral && aCar.gear == kNeutral && !aCar.shifting)
        {
            Start(aCar, out);
        }
        else
        {
            Note(out, "the starter turns only in N");
        }
    }

    Select(aCar, aKeys, out);
    if (!FollowSelector(aCar, out))
    {
        ShiftItself(aCar, out);
    }

    const bool gameClutch = aCar.shifting || aCar.gear == kNeutral;
    if (!gameClutch)
    {
        out.setClutch = true;
        out.clutch = engagement;
        out.clutchState = engagement >= 0.999f ? 0 : 3;
        out.torqueRatio = ConverterRatio(aCar, engagement);
    }
    Engine(aCar, false, false, gameClutch ? 0.0f : engagement, aDt, out);
    return out;
}

// Up and Down step the selector along R, N, D. R goes in only below walking pace going forward, and D only below it
// rolling back, as a real automatic's interlock does.
void Driver::Select(const CarState& aCar, const Keys& aKeys, Decision& aOut)
{
    const int direction = aKeys.upPresses > aKeys.downPresses ? 1 : aKeys.downPresses > aKeys.upPresses ? -1 : 0;
    if (direction == 0)
    {
        return;
    }
    Selector to;
    if (direction > 0)
    {
        to = m_selector == Selector::Reverse ? Selector::Neutral : Selector::Drive;
    }
    else
    {
        to = m_selector == Selector::Drive ? Selector::Neutral : Selector::Reverse;
    }
    if (to == m_selector)
    {
        return;
    }
    const float limit = Tuned(Tune::ReverseSpeed);
    if (to == Selector::Reverse && aCar.speed > limit)
    {
        Note(aOut, "R won't go in at %.1f m/s", aCar.speed);
        m_refused = to;
        m_refusedAt = m_time;
        return;
    }
    if (to == Selector::Drive && aCar.speed < -limit)
    {
        Note(aOut, "D won't go in rolling back at %.1f m/s", -aCar.speed);
        m_refused = to;
        m_refusedAt = m_time;
        return;
    }
    m_selector = to;
}

// The gearbox follows the selector: N and R as soon as no shift runs, D in the gear that suits the speed. A shift the
// game refused is asked for again a moment later.
bool Driver::FollowSelector(const CarState& aCar, Decision& aOut)
{
    if (aCar.shifting || m_time - m_lastShift < 0.25)
    {
        return false;
    }
    int target = kNeutral;
    if (m_selector == Selector::Reverse)
    {
        target = kReverse;
    }
    else if (m_selector == Selector::Drive)
    {
        target = aCar.gear >= 1 ? aCar.gear : WantedGear(aCar, std::fabs(aCar.wheelRpm), m_demand);
    }
    if (target == aCar.gear)
    {
        return false;
    }
    aOut.shiftTo = target;
    aOut.instant = target == kNeutral; // into a gear with the game's own timing, as its automatic does
    m_lastShift = m_time;
    Note(aOut, "%s selected: %s to %s at %.1f m/s", SelectorName(m_selector), Name(aCar.gear), Name(target), aCar.speed);
    return true;
}

// In D, the gearbox's own shifts, with the game's own timing.
void Driver::ShiftItself(const CarState& aCar, Decision& aOut)
{
    if (m_selector != Selector::Drive || aCar.shifting || aCar.gear < 1 ||
        m_time - m_lastShift < Tuned(Tune::ShiftGapSeconds))
    {
        return;
    }
    const int want = WantedGear(aCar, std::fabs(aCar.wheelRpm), m_demand);
    if (want == aCar.gear)
    {
        return;
    }
    aOut.shiftTo = want;
    aOut.instant = false;
    m_lastShift = m_time;
    Note(aOut, "D: %s to %s at %.0f RPM, %.1f m/s, demand %.2f", Name(aCar.gear), Name(want), aCar.rpm, aCar.speed, m_demand);
}

void Driver::Shift(const CarState& aCar, const Keys& aKeys, ClutchMode aMode, float aEngagement, Decision& aOut)
{
    const int direction = aKeys.upPresses > aKeys.downPresses ? 1 : aKeys.downPresses > aKeys.upPresses ? -1 : 0;

    // A gear that didn't go in without the clutch: the lever stays pushed while the key is held, or for a moment
    // after a tap, and it goes in as soon as the revs match or the clutch is pressed.
    if (m_attempt.active && direction == 0)
    {
        const bool pushing = (m_attempt.direction > 0 ? aKeys.up : aKeys.down) || m_time < m_attempt.until;
        if (aCar.gear != kNeutral || aCar.shifting)
        {
            m_attempt.active = false;
        }
        else if (aEngagement < kClutchIn || RevsMatch(aCar, m_attempt.target))
        {
            aOut.shiftTo = m_attempt.target;
            aOut.instant = true;
            Note(aOut, "N to %s, %s (%.0f RPM, the gear wants %.0f)", Name(m_attempt.target),
                 aEngagement < kClutchIn ? "with the clutch" : "revs matched", aCar.rpm, GearRpm(aCar, m_attempt.target));
            m_attempt.active = false;
        }
        else if (!pushing)
        {
            Note(aOut, "%s didn't go in; stays in N (%.0f RPM, the gear wants %.0f)", Name(m_attempt.target), aCar.rpm,
                 GearRpm(aCar, m_attempt.target));
            m_attempt.active = false;
        }
        else
        {
            aOut.grinding = true;
        }
        return;
    }
    if (direction == 0)
    {
        return;
    }

    const int from = m_attempt.active ? m_attempt.target : aCar.shifting ? aCar.pendingGear : aCar.gear;
    const int to = NextGear(from, direction, aCar.gearCount);
    m_attempt.active = false;
    if (to == from)
    {
        return;
    }

    if (to == kReverse && std::fabs(aCar.speed) > Tuned(Tune::ReverseSpeed))
    {
        aOut.grinding = true;
        Note(aOut, "R won't go in at %.1f m/s", aCar.speed);
        return;
    }

    if (aMode == ClutchMode::Automatic)
    {
        aOut.shiftTo = to;
        aOut.instant = false;
        Note(aOut, "%s to %s (automatic clutch)", Name(from), Name(to));
        return;
    }

    if (aEngagement < kClutchIn)
    {
        aOut.shiftTo = to;
        aOut.instant = true;
        Note(aOut, "%s to %s with the clutch", Name(from), Name(to));
        return;
    }

    // Without the clutch.
    if (to == kReverse)
    {
        aOut.grinding = true;
        Note(aOut, "R needs the clutch");
        return;
    }
    if (from != kNeutral)
    {
        if (aCar.throttle > Tuned(Tune::UnloadedThrottle))
        {
            Note(aOut, "%s won't come out under load (throttle %.2f)", Name(from), aCar.throttle);
            return;
        }
        aOut.shiftTo = kNeutral;
        aOut.instant = true;
        if (to == kNeutral)
        {
            Note(aOut, "%s to N without the clutch", Name(from));
            return;
        }
        m_attempt = {true, to, direction, m_time + Tuned(Tune::ShiftTrySeconds)};
        Note(aOut, "%s out without the clutch, pushing for %s", Name(from), Name(to));
        return;
    }
    if (RevsMatch(aCar, to))
    {
        aOut.shiftTo = to;
        aOut.instant = true;
        Note(aOut, "N to %s, revs matched (%.0f RPM, the gear wants %.0f)", Name(to), aCar.rpm, GearRpm(aCar, to));
        return;
    }
    m_attempt = {true, to, direction, m_time + Tuned(Tune::ShiftTrySeconds)};
    aOut.grinding = true;
}

void Driver::Engine(const CarState& aCar, bool aCanStall, bool aCanLug, float aEngagement, float aDt, Decision& aOut)
{
    const float idle = aCar.idleRpm;
    const float stall = idle * Tuned(Tune::StallOfIdle);
    m_lugging = false;

    if (m_stalled)
    {
        // A dead engine: nothing of its own, and with the clutch in it turns with the wheels.
        aOut.torqueAdd = 0.0f;
        aOut.torqueScale = 0.0f;
        if (aCar.engineRunning && aEngagement > 0.02f)
        {
            aOut.setLimits = true;
            aOut.floorRpm = 0.0f;
            aOut.ceilingRpm = aCar.maxRpm * Tuned(Tune::OverRevOfMax);
        }
        return;
    }
    if (!aCar.engineRunning)
    {
        return;
    }

    if (aEngagement > 0.02f)
    {
        // The game holds RPM at idle whatever the load; with the clutch in it can sag, and the wheels can drag it
        // past the redline after a downshift.
        aOut.setLimits = true;
        aOut.floorRpm = idle * Tuned(Tune::FloorOfIdle);
        aOut.ceilingRpm = aCar.maxRpm * Tuned(Tune::OverRevOfMax);

        // ABS: braking, the driven wheels keep turning with the road instead of locking, so the engine follows the car's
        // speed and stalls only once the car is slower than the gear at idle. Without it the brakes drag the wheels,
        // and the engine with them, down far faster than the car slows.
        const int gear = aCar.gear;
        if (aCar.brake > 0.05f && gear >= 0 && gear < aCar.gearCount && gear < static_cast<int>(kGearSlots))
        {
            const float road = RoadWheelRpm(aCar);
            if (road > 0.0f)
            {
                const float roadRpm = aCar.ratio[gear].a + aCar.ratio[gear].b * road;
                aOut.floorRpm = std::min(aOut.ceilingRpm, std::max(aOut.floorRpm, roadRpm * Tuned(Tune::AbsWheelShare)));
            }
        }
    }

    // The idle governor: throttle of its own under idle RPM, as an engine's idle control does. It's enough to hold idle
    // and creep in first gear; more load than that, the brakes or a high gear from a standstill, still stalls it.
    if (aCar.rpm < idle)
    {
        const float reach = std::max(1.0f, Tuned(Tune::GovernorRpm));
        aOut.torqueAdd = aCar.maxTorque * Tuned(Tune::GovernorOfMaxTorque) * Clamp01((idle - aCar.rpm) / reach);
    }

    // Lugging: at low RPM under load the engine shudders, harder the closer it gets to stalling. Under load means on
    // the throttle, or dragged under idle by the wheels with the governor fighting them, as when slowing in too high a
    // gear: that's the warning before a stall.
    const float lug = idle * Tuned(Tune::LugOfIdle);
    const bool loaded = aCar.throttle > 0.1f || aCar.rpm < idle;
    if (aCanLug && aEngagement > 0.5f && aCar.rpm < lug && loaded && lug > stall)
    {
        m_lugging = true;
        const float depth = Tuned(Tune::JudderDepth) * Clamp01((lug - aCar.rpm) / (lug - stall));
        m_judderPhase += 2.0f * kPi * Tuned(Tune::JudderHz) * aDt * (0.7f + 0.6f * Random());
        if (m_judderPhase > 2.0f * kPi)
        {
            m_judderPhase -= 2.0f * kPi;
        }
        aOut.torqueScale = std::max(0.0f, 1.0f + depth * std::sin(m_judderPhase));
    }

    const bool heldUp = aOut.setLimits && aOut.floorRpm >= stall; // the wheels keep it turning (ABS)
    if (aCanStall && aEngagement > 0.3f && aCar.rpm < stall && !heldUp)
    {
        m_stalled = true;
        aOut.engine = 1;
        aOut.torqueAdd = 0.0f;
        aOut.torqueScale = 0.0f;
        if (aOut.note[0] == 0)
        {
            Note(aOut, "stalled in %s at %.0f RPM, %.1f m/s", Name(aCar.gear), aCar.rpm, aCar.speed);
        }
    }
}
} // namespace msh
