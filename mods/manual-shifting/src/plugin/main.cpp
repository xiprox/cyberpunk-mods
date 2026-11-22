// RED4ext plugin: finds the game's gearbox and engine code (src/game), hooks it, and runs the drive model
// (src/drive) for the car the player drives. Also the settings, the keys, the HUD's values, and the native class that
// game/cet and game/scripts talk to.
//
// The hooks, all running on the vehicle's own update:
// - GearboxUpdate: starts the shift the RPM step decided on, where the game starts its own, before the torque step.
// - ChangeGear: refuses every gear change in the player's car that isn't the mod's own.
// - GearboxReset: refused when the automatic gearbox calls it because the engine is off, so a stall leaves the car in
//   gear.
// - AssignPedals: keeps W the throttle and S the brake in reverse (the game swaps them there).
// - EngineRpmStep: runs the drive model, the manual gearbox's or the automatic's, queues its shift for the next gearbox
//   update, and before the game's step sets the clutch (or the torque converter), the idle floor and max, the torque,
//   and the load through the gear's ratio; after it, puts the floor, max and load back.
// - GetRawInputData (Windows, on the game's input thread): while the player drives, the mod's keys don't reach the
//   game, so they don't also steer, brake, heal or fire cyberware.
//
// The car the player drives also gets real gears: 1st keeps the game's ratio, every other forward gear's ratio is 1st's
// times its torque multiplier over 1st's, and every multiplier, which in the game stands in for the ratio, becomes
// 1st's. The RPM step then loads the engine through the gear's ratio (EngineRpmStep above). The game's own lines go back
// when the mod lets go of the car.

#include <RED4ext/RED4ext.hpp>
#include <RED4ext/RTTITypes.hpp>
#include <RED4ext/Scripting/IScriptable.hpp>
#include <RED4ext/Scripting/Utils.hpp>

#include "build_time.h"
#include "core/common.hpp"
#include "core/settings.hpp"
#include "core/tuning.hpp"
#include "drive/model.hpp"
#include "game/layout.hpp"
#include "game/patterns.hpp"
#include "plugin/keys.hpp"

#include <intrin.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <memory>
#include <mutex>
#include <string>

namespace
{
using namespace msh;
using game::At;

// The keys the gearbox uses: "Shift with" in the menu picks the arrows, WASD, or the player's own (key_up and so on).
// While the player drives, the game doesn't see them (GetRawInputDataDetour).
struct KeySet
{
    const char* up;
    const char* down;
    const char* clutch;
    const char* start;
};
constexpr KeySet kArrows{"IK_Up", "IK_Down", "IK_Left", "IK_Right"};
constexpr KeySet kWasd{"IK_W", "IK_S", "IK_A", "IK_D"};
constexpr double kStateLogMs = 2000.0;
constexpr double kDrivingMs = 200.0; // the player counts as driving this long after the car's last update

using ChangeGearFn = bool (*)(void* aGearbox, int32_t aGear, bool aInstant, bool aIgnoreCooldown);
using RpmStepFn = void (*)(void* aEngine, float aDt);
using AssignPedalsFn = void (*)(void* aPedals, bool aWIsBrake, bool aEngineOn, float aBrake, float aDt);
using IsPlayerControlledFn = bool (*)(void* aVehicle, bool aAlso);
using GearboxResetFn = void (*)(void* aGearbox);
using GearboxUpdateFn = void (*)(void* aGearbox, float aDt);
using GetRawInputDataFn = UINT(WINAPI*)(HRAWINPUT aInput, UINT aCommand, LPVOID aData, PUINT aSize, UINT aHeaderSize);

// One gear entry's values the mod changes.
struct GearValues
{
    float a;
    float b;
    float torque;
};

// The gears of the car whose lines the mod changed: the game's, to put back, and the mod's, to know they're still there.
struct Regeared
{
    void* gearbox = nullptr;
    int count = 0;
    GearValues game[game::kMaxGears];
    GearValues real[game::kMaxGears];
};

RED4ext::v1::PluginHandle g_handle = nullptr;
const RED4ext::v1::Sdk* g_sdk = nullptr;
Settings g_settings;
std::unique_ptr<KeyWatcher> g_keys;

ChangeGearFn g_changeGear = nullptr;
RpmStepFn g_rpmStep = nullptr;
AssignPedalsFn g_assignPedals = nullptr;
IsPlayerControlledFn g_isPlayerControlled = nullptr;
GearboxResetFn g_gearboxReset = nullptr;
GearboxUpdateFn g_gearboxUpdate = nullptr;
void* g_autoResetReturn = nullptr; // where the automatic gearbox's call to GearboxReset returns to
GetRawInputDataFn g_getRawInputData = nullptr;
void* g_rawInputTarget = nullptr;

// Per virtual key: the game saw it go down and hasn't seen it come up, and whether the log said it's hidden.
std::array<std::atomic<bool>, 256> g_gameHasDown{};
std::array<std::atomic<bool>, 256> g_toldHidden{};

std::atomic<bool> g_ready{false}; // every pattern found and every hook in
std::atomic<bool> g_enabled{true};          // the mod's gearbox, manual or automatic, not the game's
std::atomic<bool> g_automaticGearbox{false}; // the automatic, with R, N, D
std::atomic<bool> g_automatic{false};        // the manual gearbox's clutch works itself
std::atomic<bool> g_suspended{false}; // the CET side says autodrive or a scene drives the car
std::atomic<int> g_engineRequest{0};  // for the CET side: 1 turn the engine off, 2 on
std::atomic<int> g_refused{0};        // the game's own gear changes refused since the last state line

// What the HUD shows (game/scripts/ManualShiftingHud.reds), written by the RPM step.
struct Hud
{
    int gear = kNeutral;      // in a shift, the gear it goes to
    int selector = -1;        // -1 the manual gearbox; otherwise the automatic's Selector
    int pushing = kNoShift;   // the gear the lever is pushed toward, revs not matching
    float rpm = 0.0f;
    float maxRpm = 7000.0f;
    float clutch = 0.0f;      // the manual gearbox's: how far the clutch is pressed, 0 in .. 1 out
    int flags = 0;            // kHud* below
    int refused = 0;          // with kHudRefused: the Selector the automatic wouldn't take
};
constexpr int kHudStalled = 1;
constexpr int kHudEngineOff = 2;
constexpr int kHudLugging = 4;
constexpr int kHudShiftLight = 8;
constexpr int kHudRefused = 16;
constexpr double kHudRefusedSeconds = 0.8; // the refused letter blinks this long
constexpr double kBlinkMs = 150.0;         // a blinking part of the HUD is on this long, then off this long

std::mutex g_hudMutex;
Hud g_hud;
std::atomic<bool> g_hudOn{true}; // the setting: the mod's HUD, in place of the game's speedometer
std::atomic<double> g_lastDriveMs{0.0};

// The car the player drives; only the vehicle's update touches these.
void* g_car = nullptr;
Driver g_driver;
Regeared g_regeared;
double g_lastStateMs = 0.0;

// The last second before a stall, a sample every 0.1 s, for the log.
struct Sample
{
    double ms;
    int gear;
    float rpm;
    float wheels;
    float road;
    float speed;
    float clutch;
    float throttle;
    float brake;
    float torque;
    float floor;
};
constexpr size_t kSamples = 12;
Sample g_samples[kSamples] = {};
size_t g_nextSample = 0;
double g_lastSampleMs = 0.0;

const char* GearName(int aGear, char (&aBuffer)[8]);

void LogStallTrace(double aNow)
{
    Logf(LogInfo, "the last second before the stall (s ago: gear, RPM, wheels/road RPM, m/s, clutch, throttle, brake, torque, floor):");
    for (size_t i = 0; i < kSamples; ++i)
    {
        const Sample& s = g_samples[(g_nextSample + i) % kSamples];
        if (s.ms <= 0.0 || aNow - s.ms > 1500.0)
        {
            continue;
        }
        char gear[8];
        Logf(LogInfo, "  %.1f: %s, %.0f, %.0f/%.0f, %.1f, %.2f, %.2f, %.2f, %.0f, %.0f", (aNow - s.ms) / 1000.0,
             GearName(s.gear, gear), s.rpm, s.wheels, s.road, s.speed, s.clutch, s.throttle, s.brake, s.torque, s.floor);
    }
}

thread_local bool t_ours = false; // our own call to ChangeGear is running

void WriteLog(int aLevel, const char* aText)
{
    if (!g_sdk)
    {
        return;
    }
    if (aLevel >= LogWarn)
    {
        g_sdk->logger->Warn(g_handle, aText);
    }
    else
    {
        g_sdk->logger->Info(g_handle, aText);
    }
}

std::filesystem::path PluginFolder()
{
    HMODULE self = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                       reinterpret_cast<LPCWSTR>(&PluginFolder), &self);
    wchar_t path[MAX_PATH * 2] = {};
    GetModuleFileNameW(self, path, static_cast<DWORD>(std::size(path)));
    return std::filesystem::path(path).parent_path();
}

// Outside the game folder, so sharing the mod's folder with friends doesn't hand them your settings.
std::filesystem::path DataFolder()
{
    wchar_t appData[MAX_PATH * 2] = {};
    const DWORD size = GetEnvironmentVariableW(L"LOCALAPPDATA", appData, static_cast<DWORD>(std::size(appData)));
    if (size > 0 && size < std::size(appData))
    {
        return std::filesystem::path(appData) / L"ManualShifting";
    }
    return PluginFolder();
}

// The keys in use, as IK_ names: a layout's, or the player's own under "custom".
KeySet ActiveKeys(std::string (&aStore)[4])
{
    const std::string layout = g_settings.Get("keys", "arrows");
    if (layout != "custom")
    {
        return layout == "wasd" ? kWasd : kArrows;
    }
    aStore[0] = g_settings.Get("key_up", kArrows.up);
    aStore[1] = g_settings.Get("key_down", kArrows.down);
    aStore[2] = g_settings.Get("key_clutch", kArrows.clutch);
    aStore[3] = g_settings.Get("key_start", kArrows.start);
    return {aStore[0].c_str(), aStore[1].c_str(), aStore[2].c_str(), aStore[3].c_str()};
}

// "manual", "automatic" or "game". Before the automatic there was only the switch "enabled", off for the game's.
std::string GearboxSetting()
{
    return g_settings.Get("gearbox", g_settings.Get("enabled", "true") == "false" ? "game" : "manual");
}

void ApplySettings()
{
    const std::string gearbox = GearboxSetting();
    g_enabled.store(gearbox != "game");
    g_automaticGearbox.store(gearbox == "automatic");
    g_automatic.store(g_settings.Get("clutch", "manual") == "automatic");
    // Before the HUD there was a text readout, with the switch "readout".
    g_hudOn.store(g_settings.Get("hud", g_settings.Get("readout", "true")) != "false");
    if (g_keys)
    {
        std::string store[4];
        const KeySet keys = ActiveKeys(store);
        g_keys->SetKey(Key::Up, VirtualKeyFromInputKey(keys.up));
        g_keys->SetKey(Key::Down, VirtualKeyFromInputKey(keys.down));
        // The automatic has no clutch, so its key stays the game's.
        g_keys->SetKey(Key::Clutch, gearbox == "automatic" ? 0 : VirtualKeyFromInputKey(keys.clutch));
        g_keys->SetKey(Key::Start, VirtualKeyFromInputKey(keys.start));
    }
}

std::string DescribeKeys()
{
    std::string store[4];
    const KeySet keys = ActiveKeys(store);
    return g_settings.Get("keys", "arrows") + ": up " + keys.up + ", down " + keys.down + ", clutch " + keys.clutch +
           ", starter " + keys.start;
}

std::string DescribeGearbox()
{
    const std::string gearbox = GearboxSetting();
    return gearbox == "manual" ? std::string("manual, clutch ") + (g_automatic.load() ? "automatic" : "manual") : gearbox;
}

const char* GearName(int aGear, char (&aBuffer)[8])
{
    if (aGear == kNeutral)
    {
        return "N";
    }
    if (aGear == kReverse)
    {
        return "R";
    }
    snprintf(aBuffer, sizeof(aBuffer), "%d", aGear);
    return aBuffer;
}

bool Controlling(void* aVehicle)
{
    return aVehicle && g_ready.load() && g_enabled.load() && !g_suspended.load() && g_isPlayerControlled(aVehicle, true);
}

// The car as the drive model sees it; false if the gearbox doesn't look like one.
bool ReadCar(void* aVehicle, void* aGearbox, void* aEngine, CarState& aCar)
{
    aCar.gearCount = At<int32_t>(aGearbox, game::kGbGearCount);
    if (aCar.gearCount < 2 || aCar.gearCount > static_cast<int>(game::kMaxGears))
    {
        return false;
    }
    aCar.gear = At<int32_t>(aGearbox, game::kGbCurrent);
    aCar.pendingGear = At<int32_t>(aGearbox, game::kGbPending);
    aCar.shifting = At<float>(aGearbox, game::kGbShiftTimer) > 0.001f;
    for (int i = 0; i < aCar.gearCount; ++i)
    {
        void* entry = static_cast<uint8_t*>(aGearbox) + game::kGbGears + game::kGearSize * i;
        aCar.ratio[i] = {At<float>(entry, game::kGearA), At<float>(entry, game::kGearB)};
    }
    aCar.rpm = At<float>(aEngine, game::kEngRpm);
    aCar.wheelRpm = At<float>(aEngine, game::kEngWheelRpm);
    aCar.idleRpm = At<float>(aEngine, game::kEngIdleRpm);
    aCar.maxRpm = At<float>(aEngine, game::kEngMaxRpm);
    aCar.engineRunning = At<uint8_t>(aEngine, game::kEngRunning) != 0;
    aCar.throttle = At<float>(aVehicle, game::kVehThrottle);
    aCar.brake = At<float>(aVehicle, game::kVehS); // the mod keeps S the brake in every gear (AssignPedalsDetour)
    void* physics = At<void*>(aVehicle, game::kVehPhysics);
    aCar.speed = physics ? At<float>(physics, game::kPhysForwardSpeed) : 0.0f;
    const float torque = At<float>(aVehicle, game::kVehMaxTorque);
    aCar.maxTorque = torque > 10.0f && torque < 20000.0f ? torque : 300.0f;
    return aCar.idleRpm > 100.0f && aCar.maxRpm > aCar.idleRpm;
}

void* GearEntry(void* aGearbox, int aIndex)
{
    return static_cast<uint8_t*>(aGearbox) + game::kGbGears + game::kGearSize * aIndex;
}

bool SameFloat(float aOne, float aOther)
{
    return std::memcmp(&aOne, &aOther, sizeof(float)) == 0;
}

// Puts the game's gear lines back if the mod's are still there. No C++ objects in here, so SEH can guard it: when the
// car is gone, its memory may be gone or someone else's.
bool PutBackGears(void* aGearbox, int aCount, const GearValues* aGame, const GearValues* aReal)
{
    __try
    {
        for (int i = 0; i < aCount; ++i)
        {
            void* entry = GearEntry(aGearbox, i);
            float& a = At<float>(entry, game::kGearA);
            float& b = At<float>(entry, game::kGearB);
            float& torque = At<float>(entry, game::kGearTorque);
            if (!SameFloat(a, aReal[i].a) || !SameFloat(b, aReal[i].b) || !SameFloat(torque, aReal[i].torque))
            {
                return false;
            }
        }
        for (int i = 0; i < aCount; ++i)
        {
            void* entry = GearEntry(aGearbox, i);
            At<float>(entry, game::kGearA) = aGame[i].a;
            At<float>(entry, game::kGearB) = aGame[i].b;
            At<float>(entry, game::kGearTorque) = aGame[i].torque;
        }
        return true;
    }
    __except (EXCEPTION_EXECUTE_HANDLER)
    {
        return false;
    }
}

void PutBackGears()
{
    if (!g_regeared.gearbox)
    {
        return;
    }
    const bool done = PutBackGears(g_regeared.gearbox, g_regeared.count, g_regeared.game, g_regeared.real);
    Logf(LogInfo, done ? "put the game's gears back" : "the car's gears weren't the mod's any more, so they stay as they are");
    g_regeared = {};
}

// Real gears for the car the player drives, spaced by the game's torque multipliers (GearsFromTorque), and every
// gear's multiplier at first gear's, since the ratio now does what it stood in for.
void GiveRealGears(void* aGearbox, int aCount, float aMaxRpm, float aLoadRatio)
{
    PutBackGears();
    Regeared regeared;
    regeared.gearbox = aGearbox;
    regeared.count = aCount;
    Ratio lines[game::kMaxGears];
    float torques[game::kMaxGears];
    for (int i = 0; i < aCount; ++i)
    {
        void* entry = GearEntry(aGearbox, i);
        regeared.game[i] = {At<float>(entry, game::kGearA), At<float>(entry, game::kGearB), At<float>(entry, game::kGearTorque)};
        lines[i] = {regeared.game[i].a, regeared.game[i].b};
        torques[i] = regeared.game[i].torque;
    }
    Ratio real[game::kMaxGears];
    const bool byTorque = GearsFromTorque(lines, torques, aCount, aMaxRpm, real);
    if (!byTorque)
    {
        // Without multipliers that fall gear by gear there's no spacing to take, so each line goes through zero as it is.
        Logf(LogWarn, "  the game's torque multipliers don't fall gear by gear, so each gear keeps its own redline speed");
        for (int i = 0; i < aCount; ++i)
        {
            real[i] = RealRatio(lines[i], aMaxRpm);
        }
    }
    const float firstTorque = aCount > 1 ? regeared.game[1].torque : 1.0f;
    for (int i = 0; i < aCount; ++i)
    {
        regeared.real[i] = {real[i].a, real[i].b, firstTorque};
        void* entry = GearEntry(aGearbox, i);
        At<float>(entry, game::kGearA) = real[i].a;
        At<float>(entry, game::kGearB) = real[i].b;
        At<float>(entry, game::kGearTorque) = firstTorque;
        char name[8];
        Logf(LogInfo, "  %s: the game's RPM = %.0f + %.2f x wheel RPM, torque x%.2f; now %.2f x wheel RPM, torque x%.2f",
             GearName(i, name), regeared.game[i].a, regeared.game[i].b, regeared.game[i].torque, real[i].b, firstTorque);
    }
    Logf(LogInfo, "  the wheels load the engine through each gear's ratio at %.0f%% efficiency (the game: %.2f in every gear)",
         Tuned(Tune::DrivetrainEfficiency) * 100.0f, aLoadRatio);
    g_regeared = regeared;
}

void LogCar(void* aVehicle, const CarState& aCar)
{
    Logf(LogInfo, "driving a car at %p: %d gears and reverse, idle %.0f RPM, max %.0f, torque %.0f, gearbox %s",
         aVehicle, aCar.gearCount - 1, aCar.idleRpm, aCar.maxRpm, aCar.maxTorque, DescribeGearbox().c_str());
}

void PublishHud(const CarState& aCar, bool aAutomatic, float aRpm, double aNow)
{
    Hud hud;
    hud.gear = aCar.shifting ? aCar.pendingGear : aCar.gear;
    hud.rpm = aRpm;
    hud.maxRpm = aCar.maxRpm;
    if (aAutomatic)
    {
        hud.selector = static_cast<int>(g_driver.CurrentSelector());
        if (g_driver.SinceRefused() < kHudRefusedSeconds)
        {
            hud.flags |= kHudRefused;
            hud.refused = static_cast<int>(g_driver.Refused());
        }
    }
    else
    {
        hud.pushing = g_driver.Pushing();
        hud.clutch = 1.0f - g_driver.Engagement();
    }
    hud.flags |= g_driver.Stalled() ? kHudStalled : !aCar.engineRunning ? kHudEngineOff : 0;
    hud.flags |= g_driver.Lugging() ? kHudLugging : 0;
    hud.flags |= g_driver.ShiftLight(aCar) ? kHudShiftLight : 0;
    {
        std::lock_guard lock(g_hudMutex);
        g_hud = hud;
    }
    g_lastDriveMs.store(aNow);
}

bool ChangeGearDetour(void* aGearbox, int32_t aGear, bool aInstant, bool aIgnoreCooldown)
{
    if (!t_ours && aGearbox && Controlling(At<void*>(aGearbox, 0)))
    {
        g_refused.fetch_add(1);
        return false;
    }
    return g_changeGear(aGearbox, aGear, aInstant, aIgnoreCooldown);
}

// The automatic gearbox puts the car in N whenever the engine is off. A stalled car stays in the gear it stalled in;
// the game's other calls (getting in, the car being reset) go through.
void GearboxResetDetour(void* aGearbox)
{
    if (_ReturnAddress() == g_autoResetReturn && aGearbox && Controlling(At<void*>(aGearbox, 0)))
    {
        return;
    }
    g_gearboxReset(aGearbox);
}

// A shift the RPM step decided on, waiting for the car's next gearbox update to start it.
struct QueuedShift
{
    void* gearbox = nullptr;
    int gear = kNoShift;
    bool instant = true;
};
std::mutex g_queuedMutex;
QueuedShift g_queued;

// The mod's shifts start here, where the game starts its own: in the gearbox update, before the torque step. The torque
// step sets the clutch's state for a shift, and the RPM step reads the gear entry that state points at. A timed shift
// into N started later, between the two, left the RPM step reading entry -1, which crashed the game (record/areas/manual-shifting/log.md,
// 2026-11-14).
void GearboxUpdateDetour(void* aGearbox, float aDt)
{
    g_gearboxUpdate(aGearbox, aDt);

    QueuedShift shift;
    {
        std::lock_guard lock(g_queuedMutex);
        if (g_queued.gearbox != aGearbox)
        {
            return;
        }
        shift = g_queued;
        g_queued = {};
    }
    if (!Controlling(At<void*>(aGearbox, 0)))
    {
        return;
    }
    t_ours = true;
    const bool done = g_changeGear(aGearbox, shift.gear, shift.instant, true);
    t_ours = false;
    if (!done)
    {
        char name[8];
        Logf(LogWarn, "the game refused the shift to %s", GearName(shift.gear, name));
    }
}

bool HidingKeys()
{
    return g_ready.load() && g_enabled.load() && !g_suspended.load() && NowMs() - g_lastDriveMs.load() < kDrivingMs;
}

// Raw input names Shift, Ctrl and Alt without their side; the mod's keys may name one.
bool IsModKey(USHORT aKey, USHORT aMakeCode, USHORT aFlags)
{
    if (g_keys->Uses(aKey))
    {
        return true;
    }
    int sided = 0;
    if (aKey == VK_SHIFT)
    {
        sided = aMakeCode == 0x36 ? VK_RSHIFT : VK_LSHIFT;
    }
    else if (aKey == VK_CONTROL)
    {
        sided = (aFlags & RI_KEY_E0) ? VK_RCONTROL : VK_LCONTROL;
    }
    else if (aKey == VK_MENU)
    {
        sided = (aFlags & RI_KEY_E0) ? VK_RMENU : VK_LMENU;
    }
    return sided != 0 && g_keys->Uses(sided);
}

// Whether the game may see this press or release of one of the mod's keys. A key that went down before the hiding
// began still comes up for the game, so nothing is left held.
bool GameMaySee(int aKey, bool aUp, bool aModKey)
{
    if (!aModKey || !HidingKeys())
    {
        g_gameHasDown[aKey].store(!aUp);
        return true;
    }
    if (aUp && g_gameHasDown[aKey].exchange(false))
    {
        return true;
    }
    if (!g_toldHidden[aKey].exchange(true))
    {
        Logf(LogInfo, "hiding key 0x%02X from the game while you drive", aKey);
    }
    return false;
}

// The game reads the keyboard and mouse through raw input. While the player drives, the mod's keys are turned into
// nothing on their way to it; the mod's own key thread reads them another way (GetAsyncKeyState).
UINT WINAPI GetRawInputDataDetour(HRAWINPUT aInput, UINT aCommand, LPVOID aData, PUINT aSize, UINT aHeaderSize)
{
    const UINT result = g_getRawInputData(aInput, aCommand, aData, aSize, aHeaderSize);
    if (aCommand != RID_INPUT || !aData || result == static_cast<UINT>(-1) || result < sizeof(RAWINPUTHEADER) || !g_keys)
    {
        return result;
    }
    auto* raw = static_cast<RAWINPUT*>(aData);
    if (raw->header.dwType == RIM_TYPEKEYBOARD && result >= sizeof(RAWINPUTHEADER) + sizeof(RAWKEYBOARD))
    {
        RAWKEYBOARD& keyboard = raw->data.keyboard;
        const USHORT key = keyboard.VKey;
        if (key == 0 || key >= 255)
        {
            return result;
        }
        const bool up = (keyboard.Flags & RI_KEY_BREAK) != 0;
        if (!GameMaySee(key, up, IsModKey(key, keyboard.MakeCode, keyboard.Flags)))
        {
            keyboard.VKey = 0xFF;
            keyboard.MakeCode = KEYBOARD_OVERRUN_MAKE_CODE;
            keyboard.Flags &= RI_KEY_BREAK;
        }
    }
    else if (raw->header.dwType == RIM_TYPEMOUSE && result >= sizeof(RAWINPUTHEADER) + sizeof(RAWMOUSE))
    {
        struct Button
        {
            int key;
            USHORT down;
            USHORT up;
        };
        static constexpr Button kButtons[] = {
            {VK_LBUTTON, RI_MOUSE_LEFT_BUTTON_DOWN, RI_MOUSE_LEFT_BUTTON_UP},
            {VK_RBUTTON, RI_MOUSE_RIGHT_BUTTON_DOWN, RI_MOUSE_RIGHT_BUTTON_UP},
            {VK_MBUTTON, RI_MOUSE_MIDDLE_BUTTON_DOWN, RI_MOUSE_MIDDLE_BUTTON_UP},
            {VK_XBUTTON1, RI_MOUSE_BUTTON_4_DOWN, RI_MOUSE_BUTTON_4_UP},
            {VK_XBUTTON2, RI_MOUSE_BUTTON_5_DOWN, RI_MOUSE_BUTTON_5_UP},
        };
        USHORT& flags = raw->data.mouse.usButtonFlags;
        for (const Button& button : kButtons)
        {
            const bool modKey = g_keys->Uses(button.key);
            if ((flags & button.down) && !GameMaySee(button.key, false, modKey))
            {
                flags = static_cast<USHORT>(flags & ~button.down);
            }
            if ((flags & button.up) && !GameMaySee(button.key, true, modKey))
            {
                flags = static_cast<USHORT>(flags & ~button.up);
            }
        }
    }
    return result;
}

void AssignPedalsDetour(void* aPedals, bool aWIsBrake, bool aEngineOn, float aBrake, float aDt)
{
    if (aWIsBrake)
    {
        void* vehicle = static_cast<uint8_t*>(aPedals) - game::kVehW;
        if (Controlling(vehicle))
        {
            aWIsBrake = false;
            aBrake = At<float>(vehicle, game::kVehS);
        }
    }
    g_assignPedals(aPedals, aWIsBrake, aEngineOn, aBrake, aDt);
}

void RpmStepDetour(void* aEngine, float aDt)
{
    void* vehicle = aEngine ? At<void*>(aEngine, 0) : nullptr;
    if (!Controlling(vehicle))
    {
        if (vehicle && vehicle == g_car)
        {
            // Got out, the mod was switched off, or autodrive or a scene took over: the game's gears again.
            PutBackGears();
            g_car = nullptr;
        }
        g_rpmStep(aEngine, aDt);
        return;
    }
    void* gearbox = At<void*>(vehicle, game::kVehGearbox);
    CarState car;
    if (!gearbox || At<void*>(gearbox, 0) != vehicle || At<void*>(vehicle, game::kVehEngine) != aEngine ||
        !ReadCar(vehicle, gearbox, aEngine, car))
    {
        g_rpmStep(aEngine, aDt);
        return;
    }

    Keys keys;
    keys.clutch = g_keys->Held(Key::Clutch);
    keys.up = g_keys->Held(Key::Up);
    keys.down = g_keys->Held(Key::Down);
    keys.upPresses = g_keys->TakePresses(Key::Up);
    keys.downPresses = g_keys->TakePresses(Key::Down);
    keys.startPresses = g_keys->TakePresses(Key::Start);

    if (vehicle != g_car)
    {
        g_car = vehicle;
        g_driver.Reset(keys);
        LogCar(vehicle, car);
        GiveRealGears(gearbox, car.gearCount, car.maxRpm, At<float>(aEngine, game::kEngLoadRatio));
        ReadCar(vehicle, gearbox, aEngine, car);
    }

    const bool automatic = g_automaticGearbox.load();
    const ClutchMode mode = g_automatic.load() ? ClutchMode::Automatic : ClutchMode::Manual;
    const Decision decision = automatic ? g_driver.UpdateAutomatic(car, keys, aDt) : g_driver.Update(car, keys, mode, aDt);

    if (decision.shiftTo != kNoShift)
    {
        // Started by the car's next gearbox update (GearboxUpdateDetour), never here between the torque and RPM steps.
        std::lock_guard lock(g_queuedMutex);
        g_queued = {gearbox, decision.shiftTo, decision.instant};
    }
    if (decision.note[0])
    {
        Logf(LogInfo, "%s", decision.note);
    }
    if (decision.engine != 0)
    {
        g_engineRequest.store(decision.engine);
        if (decision.engine == 1)
        {
            LogStallTrace(NowMs());
        }
    }

    if (decision.setClutch)
    {
        At<float>(aEngine, game::kEngClutch) = decision.clutch;
        At<uint8_t>(aEngine, game::kEngClutchState) = static_cast<uint8_t>(decision.clutchState);
    }
    float& idle = At<float>(aEngine, game::kEngIdleRpm);
    float& max = At<float>(aEngine, game::kEngMaxRpm);
    const float gameIdle = idle;
    const float gameMax = max;
    if (decision.setLimits)
    {
        idle = decision.floorRpm;
        max = std::max(gameMax, decision.ceilingRpm - 100.0f); // the step clamps RPM to max + 100
    }
    float& torque = At<float>(aEngine, game::kEngTorque);
    torque = (torque + decision.torqueAdd) * decision.torqueScale;
    if (decision.setRpm)
    {
        At<float>(aEngine, game::kEngRpm) = decision.rpm;
    }
    // The wheels load the engine through the ratio of the gear it's in, less the drivetrain's losses, and their inertia
    // goes through that ratio squared, as in a real drivetrain; the game uses one ratio for every gear. A slipping torque
    // converter multiplies the engine's torque on top: the load is divided by its ratio, the inertia isn't.
    float& loadRatio = At<float>(aEngine, game::kEngLoadRatio);
    float& wheelInertia = At<float>(aEngine, game::kEngWheelInertia);
    const float gameLoadRatio = loadRatio;
    const float gameWheelInertia = wheelInertia;
    const int loadGear = car.shifting ? car.pendingGear : car.gear;
    if (loadGear >= 0 && loadGear < car.gearCount && car.ratio[loadGear].b > 0.0f)
    {
        const float efficiency = Tuned(Tune::DrivetrainEfficiency);
        loadRatio = LoadRatio(car.ratio[loadGear].b, efficiency) * decision.torqueRatio;
        wheelInertia =
            gameWheelInertia * WheelInertiaScale(gameLoadRatio, car.ratio[loadGear].b, efficiency) * decision.torqueRatio;
    }

    g_rpmStep(aEngine, aDt);

    idle = gameIdle;
    max = gameMax;
    loadRatio = gameLoadRatio;
    wheelInertia = gameWheelInertia;

    const double now = NowMs();
    PublishHud(car, automatic, At<float>(aEngine, game::kEngRpm), now);
    if (now - g_lastSampleMs >= 100.0)
    {
        g_lastSampleMs = now;
        g_samples[g_nextSample] = {now, car.gear, At<float>(aEngine, game::kEngRpm), At<float>(aEngine, game::kEngWheelRpm),
                                   g_driver.RoadWheelRpm(car), car.speed, g_driver.Engagement(), car.throttle, car.brake,
                                   torque, decision.setLimits ? decision.floorRpm : gameIdle};
        g_nextSample = (g_nextSample + 1) % kSamples;
    }
    if (now - g_lastStateMs >= kStateLogMs)
    {
        g_lastStateMs = now;
        char gear[8];
        char automaticState[64] = {};
        if (automatic)
        {
            const Selector selector = g_driver.CurrentSelector();
            snprintf(automaticState, sizeof(automaticState), ", selector %s, demand %.2f, converter x%.2f",
                     selector == Selector::Drive ? "D" : selector == Selector::Reverse ? "R" : "N", g_driver.Demand(),
                     decision.torqueRatio);
        }
        Logf(LogInfo,
             "state: %s, %.0f RPM, %.1f m/s, wheels %.0f RPM (road %.0f, %.1f per m/s), throttle %.2f, brake %.2f, clutch "
             "%.2f%s%s%s, refused %d of the game's shifts",
             GearName(car.gear, gear), At<float>(aEngine, game::kEngRpm), car.speed, car.wheelRpm, g_driver.RoadWheelRpm(car),
             g_driver.WheelRpmPerMs(), car.throttle, car.brake, g_driver.Engagement(), automaticState,
             g_driver.Stalled() ? ", stalled" : "", car.engineRunning ? "" : ", engine off", g_refused.exchange(0));
    }
}

bool InstallHooks()
{
    if (!game::FindAll())
    {
        Logf(LogWarn, "the game's code isn't what this build was made for, so the mod stays off");
        return false;
    }
    g_isPlayerControlled = reinterpret_cast<IsPlayerControlledFn>(game::Address(game::Fn::IsPlayerControlled));

    // The call's own target must be GearboxReset, or the pattern found some other call.
    auto* call = static_cast<uint8_t*>(game::Address(game::Fn::AutoGearboxResetCall));
    int32_t distance = 0;
    std::memcpy(&distance, call + 1, sizeof(distance));
    if (call[0] != 0xE8 || call + 5 + distance != game::Address(game::Fn::GearboxReset))
    {
        Logf(LogWarn, "the automatic gearbox's reset call doesn't call the reset, so the mod stays off");
        return false;
    }
    g_autoResetReturn = call + 5;

    struct Hook
    {
        game::Fn fn;
        void* detour;
        void** original;
        const char* name;
    };
    const Hook hooks[] = {
        {game::Fn::ChangeGear, reinterpret_cast<void*>(&ChangeGearDetour), reinterpret_cast<void**>(&g_changeGear), "ChangeGear"},
        {game::Fn::GearboxReset, reinterpret_cast<void*>(&GearboxResetDetour), reinterpret_cast<void**>(&g_gearboxReset), "GearboxReset"},
        {game::Fn::GearboxUpdate, reinterpret_cast<void*>(&GearboxUpdateDetour), reinterpret_cast<void**>(&g_gearboxUpdate), "GearboxUpdate"},
        {game::Fn::AssignPedals, reinterpret_cast<void*>(&AssignPedalsDetour), reinterpret_cast<void**>(&g_assignPedals), "AssignPedals"},
        {game::Fn::EngineRpmStep, reinterpret_cast<void*>(&RpmStepDetour), reinterpret_cast<void**>(&g_rpmStep), "EngineRpmStep"},
    };
    for (const Hook& hook : hooks)
    {
        if (!g_sdk->hooking->Attach(g_handle, game::Address(hook.fn), hook.detour, hook.original))
        {
            Logf(LogWarn, "couldn't hook %s, so the mod stays off", hook.name);
            for (const Hook& other : hooks)
            {
                if (*other.original)
                {
                    g_sdk->hooking->Detach(g_handle, game::Address(other.fn));
                }
            }
            return false;
        }
    }

    // Not needed for the gearbox to work, so a failure only means the game sees the mod's keys too.
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    void* rawInput = user32 ? reinterpret_cast<void*>(GetProcAddress(user32, "GetRawInputData")) : nullptr;
    if (rawInput && g_sdk->hooking->Attach(g_handle, rawInput, reinterpret_cast<void*>(&GetRawInputDataDetour),
                                           reinterpret_cast<void**>(&g_getRawInputData)))
    {
        g_rawInputTarget = rawInput;
    }
    else
    {
        Logf(LogWarn, "couldn't hook raw input, so the game sees the gearbox's keys too");
    }
    return true;
}

void RemoveHooks()
{
    for (game::Fn fn : {game::Fn::ChangeGear, game::Fn::GearboxReset, game::Fn::GearboxUpdate, game::Fn::AssignPedals,
                        game::Fn::EngineRpmStep})
    {
        if (game::Address(fn))
        {
            g_sdk->hooking->Detach(g_handle, game::Address(fn));
        }
    }
    if (g_rawInputTarget)
    {
        g_sdk->hooking->Detach(g_handle, g_rawInputTarget);
        g_rawInputTarget = nullptr;
    }
}
} // namespace

struct ManualShiftingNative : RED4ext::IScriptable
{
    RED4ext::CClass* GetNativeType();
};

RED4ext::TTypedClass<ManualShiftingNative> g_class("ManualShiftingNative");

RED4ext::CClass* ManualShiftingNative::GetNativeType()
{
    return &g_class;
}

namespace natives
{
void Version(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, RED4ext::CString* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = RED4ext::CString(MS_VERSION);
    }
}

void Ready(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, bool* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = g_ready.load();
    }
}

void GetSetting(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, RED4ext::CString* aOut, int64_t)
{
    RED4ext::CString key;
    RED4ext::CString fallback;
    RED4ext::GetParameter(aFrame, &key);
    RED4ext::GetParameter(aFrame, &fallback);
    aFrame->code++;
    if (aOut)
    {
        *aOut = RED4ext::CString(g_settings.Get(key.c_str(), fallback.c_str()).c_str());
    }
}

void SetSetting(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, void*, int64_t)
{
    RED4ext::CString key;
    RED4ext::CString value;
    RED4ext::GetParameter(aFrame, &key);
    RED4ext::GetParameter(aFrame, &value);
    aFrame->code++;
    g_settings.Set(key.c_str(), value.c_str());
    ApplySettings();
    Logf(LogInfo, "setting %s=%s; gearbox %s, keys %s", key.c_str(), value.c_str(), DescribeGearbox().c_str(),
         DescribeKeys().c_str());
}

void SetSuspended(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, void*, int64_t)
{
    bool suspended = false;
    RED4ext::GetParameter(aFrame, &suspended);
    aFrame->code++;
    if (g_suspended.exchange(suspended) != suspended)
    {
        Logf(LogInfo, suspended ? "autodrive or a scene drives the car; the game shifts" : "the player drives again");
    }
}

void SetOverlayOpen(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, void*, int64_t)
{
    bool open = false;
    RED4ext::GetParameter(aFrame, &open);
    aFrame->code++;
    if (g_keys)
    {
        g_keys->SetBlocked(open);
    }
}

void TakeEngineRequest(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, int32_t* aOut, int64_t)
{
    aFrame->code++;
    const int request = g_engineRequest.exchange(0);
    if (aOut)
    {
        *aOut = request;
    }
}

void Driving(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, bool* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = NowMs() - g_lastDriveMs.load() < 500.0;
    }
}

// The HUD's values, each a native of its own, read every frame by game/scripts/ManualShiftingHud.reds.
Hud ReadHud()
{
    std::lock_guard lock(g_hudMutex);
    return g_hud;
}

template<typename T, T Hud::*Field>
void HudValue(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, T* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = ReadHud().*Field;
    }
}

void HudOn(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, bool* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = g_hudOn.load();
    }
}

void Blink(RED4ext::IScriptable*, RED4ext::CStackFrame* aFrame, bool* aOut, int64_t)
{
    aFrame->code++;
    if (aOut)
    {
        *aOut = static_cast<int64_t>(NowMs() / kBlinkMs) % 2 == 0;
    }
}
} // namespace natives

namespace
{
void AddStatic(const char* aName, RED4ext::ScriptingFunction_t<void*> aFunction, const char* aReturnType,
               std::initializer_list<std::pair<const char*, const char*>> aParameters = {})
{
    auto* function = RED4ext::CClassStaticFunction::Create(&g_class, aName, aName, aFunction);
    function->flags = {.isNative = true, .isStatic = true};
    if (aReturnType)
    {
        function->SetReturnType(aReturnType);
    }
    for (const auto& [type, name] : aParameters)
    {
        function->AddParam(type, name);
    }
    g_class.RegisterFunction(function);
}

template<typename T>
RED4ext::ScriptingFunction_t<void*> Erase(void (*aFunction)(RED4ext::IScriptable*, RED4ext::CStackFrame*, T*, int64_t))
{
    return reinterpret_cast<RED4ext::ScriptingFunction_t<void*>>(aFunction);
}

void RegisterTypes()
{
    RED4ext::CNamePool::Add("ManualShiftingNative");
    g_class.flags = {.isNative = true};
    RED4ext::CRTTISystem::Get()->RegisterType(&g_class);
}

void PostRegisterTypes()
{
    g_class.parent = RED4ext::CRTTISystem::Get()->GetClass("IScriptable");

    AddStatic("Version", Erase(&natives::Version), "String");
    AddStatic("Ready", Erase(&natives::Ready), "Bool");
    AddStatic("GetSetting", Erase(&natives::GetSetting), "String", {{"String", "key"}, {"String", "fallback"}});
    AddStatic("SetSetting", Erase(&natives::SetSetting), nullptr, {{"String", "key"}, {"String", "value"}});
    AddStatic("SetSuspended", Erase(&natives::SetSuspended), nullptr, {{"Bool", "suspended"}});
    AddStatic("SetOverlayOpen", Erase(&natives::SetOverlayOpen), nullptr, {{"Bool", "open"}});
    AddStatic("TakeEngineRequest", Erase(&natives::TakeEngineRequest), "Int32");
    AddStatic("Driving", Erase(&natives::Driving), "Bool");
    AddStatic("HudOn", Erase(&natives::HudOn), "Bool");
    AddStatic("Blink", Erase(&natives::Blink), "Bool");
    AddStatic("HudGear", Erase(&natives::HudValue<int, &Hud::gear>), "Int32");
    AddStatic("HudSelector", Erase(&natives::HudValue<int, &Hud::selector>), "Int32");
    AddStatic("HudPushing", Erase(&natives::HudValue<int, &Hud::pushing>), "Int32");
    AddStatic("HudRpm", Erase(&natives::HudValue<float, &Hud::rpm>), "Float");
    AddStatic("HudMaxRpm", Erase(&natives::HudValue<float, &Hud::maxRpm>), "Float");
    AddStatic("HudClutch", Erase(&natives::HudValue<float, &Hud::clutch>), "Float");
    AddStatic("HudFlags", Erase(&natives::HudValue<int, &Hud::flags>), "Int32");
    AddStatic("HudRefused", Erase(&natives::HudValue<int, &Hud::refused>), "Int32");
}
} // namespace

RED4EXT_C_EXPORT bool RED4EXT_CALL Main(RED4ext::v1::PluginHandle aHandle, RED4ext::v1::EMainReason aReason,
                                        const RED4ext::v1::Sdk* aSdk)
{
    switch (aReason)
    {
    case RED4ext::v1::EMainReason::Load:
    {
        g_handle = aHandle;
        g_sdk = aSdk;
        SetLogSink(&WriteLog);
        aSdk->logger->Info(aHandle, "Manual Shifting " MS_VERSION " loaded, built " MS_BUILT);

        auto* rtti = RED4ext::CRTTISystem::Get();
        rtti->AddRegisterCallback(RegisterTypes);
        rtti->AddPostRegisterCallback(PostRegisterTypes);

        // The HUD's scripts compile only when this plugin loads, so a missing DLL can't break anyone's scripts.
        const std::wstring scripts = (PluginFolder() / L"scripts").wstring();
        aSdk->scripts->Add(aHandle, scripts.c_str());

        const std::filesystem::path data = DataFolder();
        g_settings.Load(data / L"settings.ini");
        g_keys = std::make_unique<KeyWatcher>();
        ApplySettings();
        StartTuning(data / L"tuning.ini");

        g_ready.store(InstallHooks());
        if (g_ready.load())
        {
            Logf(LogInfo, "hooked the gearbox, its reset, the pedals, the engine%s; gearbox %s, keys %s",
                 g_rawInputTarget ? " and raw input" : "", DescribeGearbox().c_str(), DescribeKeys().c_str());
        }
        break;
    }
    case RED4ext::v1::EMainReason::Unload:
    {
        g_ready.store(false);
        RemoveHooks();
        PutBackGears();
        StopTuning();
        g_keys.reset();
        SetLogSink(nullptr);
        g_sdk = nullptr;
        break;
    }
    }
    return true;
}

RED4EXT_C_EXPORT void RED4EXT_CALL Query(RED4ext::v1::PluginInfo* aInfo)
{
    aInfo->name = L"ManualShifting";
    aInfo->author = L"ihsan";
    aInfo->version = RED4EXT_V1_SEMVER(MS_VERSION_MAJOR, MS_VERSION_MINOR, MS_VERSION_PATCH);
    aInfo->runtime = RED4EXT_V1_RUNTIME_VERSION_INDEPENDENT;
    aInfo->sdk = RED4EXT_V1_SDK_VERSION_CURRENT;
}

RED4EXT_C_EXPORT uint32_t RED4EXT_CALL Supports()
{
    return RED4EXT_API_VERSION_1;
}
