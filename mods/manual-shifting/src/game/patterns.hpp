// The game functions the plugin uses, found by byte patterns in the running exe, so a patch that only moves code
// doesn't break the mod. Made and checked against the exe by tools/patterns.py (keep the {"Name", "BYTES"} form it
// reads). ?? stands for bytes a patch moves: call and jump distances, RIP-relative addresses.
#pragma once

namespace msh::game
{
struct Pattern
{
    const char* name;
    const char* bytes;
};

// Those the plugin hooks or calls come first, in Fn's order; the witnesses after them are only looked for.
inline constexpr Pattern kPatterns[] = {
    // every gear change; hooked to refuse the game's own in a manual car, called for ours
    {"ChangeGear", "48 89 5C 24 08 57 48 83 EC 30 48 8B D9 0F 29 74 24 20 8B 89 C8 01 00 00"},
    // the engine's RPM step each update; hooked for the clutch, idle floor and stalls
    {"EngineRpmStep", "40 53 48 83 EC 30 80 79 60 00 48 8B D9"},
    // turns W and S into throttle and brake; hooked so reverse keeps W as the throttle
    {"AssignPedals", "88 51 47 45 84 C0 74 36 84 D2 48 8D 41 04"},
    // whether the player drives a vehicle; called
    {"IsPlayerControlled", "48 8B 81 C8 05 00 00 48 85 C0 74 06"},
    // puts the gearbox in N; hooked so a stalled engine leaves the car in gear
    {"GearboxReset", "40 53 48 83 EC 20 B8 FF FF 7F FF 0F 57 C0"},
    // the automatic gearbox's call to GearboxReset while the engine is off; only that caller is refused
    {"AutoGearboxResetCall", "E8 ?? ?? ?? ?? E9 ?? ?? ?? ?? 48 8B 03 44 8A F7"},
    // the gearbox's update, first in the car's; hooked to start the mod's shifts there
    {"GearboxUpdate", "48 8B C4 48 89 58 10 48 89 68 18 48 89 70 20 57 41 54 41 55 41 56 41 57 48 83 EC 40 0F 29 70 C8"},
    // vehicle +0xBC8 gearbox, +0xBD0 engine, +0x264 W, +0x268 S, engine +0x60 running
    {"WitnessPedalsAndParts", "48 8B 06 48 8B CE 40 32 FF 48 8B A8 C8 0B 00 00 48 8D 98 64 02 00 00 E8 ?? ?? ?? ?? 0F 57 D2 84 C0 0F 85 ?? ?? ?? ?? 48 8B 0E B2 01 E8 ?? ?? ?? ?? 84 C0 75 7D 40 3A 7B 47 0F 85 ?? ?? ?? ?? 40 84 FF 0F 85 ?? ?? ?? ?? F3 0F 10 73 04 F3 0F 10 43 58 0F 28 CE 0F 2E C2 0F 85 ?? ?? ?? ?? 0F 2E F2 0F 85 ?? ?? ?? ?? 0F 2E 53 5C 0F 85 ?? ?? ?? ?? 48 8B 06 0F 28 DE 40 8A D7 F3 0F 11 7C 24 20 48 8B CB 4C 8B 80 D0 0B 00 00 45 8A 40 60 E8 ?? ?? ?? ??"},
    // vehicle +0x5F0 physics, its +0xC8 forward speed
    {"WitnessForwardSpeed", "49 8B 81 F0 05 00 00 F3 0F 10 05 ?? ?? ?? ?? 0F 2F 80 C8 00 00 00 76 B0"},
    // engine clutch +0x34, state +0x38, torque +0x24, RPM +0x14, idle +0x68, max +0x6C; gearbox gears +0x1C4/C8/CC
    {"WitnessRpmIntegrate", "F3 0F 10 0D ?? ?? ?? ?? 48 8B 13 0F 28 C1 F3 0F 5E 43 74 4C 8B 92 C8 0B 00 00 41 83 BA C8 01 00 00 00 F3 0F 10 5B 34 0F 28 D0 F3 0F 59 53 28 F3 0F 58 53 2C F3 0F 59 D3 74 21 8A 43 38 3C 01 75 0C 41 83 BA CC 01 00 00 00 74 10 EB 15 3C 03 75 11 41 83 BA C4 01 00 00 00 75 07 0F 57 15 ?? ?? ?? ?? F3 0F 58 53 24 F3 0F 59 43 20 F3 0F 10 25 ?? ?? ?? ?? 0F 2F DC F3 0F 11 53 30 F3 0F 59 C3 F3 0F 59 D6 F3 0F 58 43 78 F3 0F 5E D0 F3 0F 10 43 14 F3 0F 59 05 ?? ?? ?? ?? F3 0F 58 D0 F3 0F 10 43 6C F3 0F 58 05 ?? ?? ?? ?? F3 0F 59 15 ?? ?? ?? ?? F3 0F 5F 53 68 F3 0F 5D D0 F3 0F 11 53 14"},
    // gear torque multiplier +0x28, shift timer +0x1AC, vehicle +0xA48
    {"WitnessEngineTorque", "4D 8B 81 C8 0B 00 00 41 8B 90 C8 01 00 00 83 FA FF 74 10 48 8D 0C 52 48 03 C9 F3 41 0F 10 74 C8 28 EB 03 0F 28 F7 F3 41 0F 10 90 AC 01 00 00 49 8B C8 F3 45 0F 10 91 48 0A 00 00 F3 41 0F 5F D0 F3 44 0F 10 0D ?? ?? ?? ?? 41 0F 2F D0 0F 86 ?? ?? ?? ?? E8 ?? ?? ?? ??"},
    // vehicle +0x2B4 throttle into the engine
    {"WitnessThrottle", "0F 28 C7 F3 41 0F 59 81 B4 02 00 00 49 8B C8 F3 0F 10 53 1C 0F 54 15 ?? ?? ?? ?? F3 0F 11 43 0C"},
    // gear entries of 0x30 bytes: +0x20 min RPM, +0x24 max, +0x34 a, +0x38 b
    {"WitnessGearRpm", "8B C7 4C 8D 04 40 48 8B 03 4D 03 C0 48 8B 88 D0 0B 00 00 F3 42 0F 10 44 C3 24 F3 42 0F 5C 44 C3 20 F3 0F 10 71 1C 0F 54 35 ?? ?? ?? ?? F3 42 0F 59 74 C3 38 F3 0F 59 05 ?? ?? ?? ?? F3 42 0F 58 74 C3 34 F3 0F 58 F0 F3 42 0F 5D 74 C3 24"},
    // gear count +0x198, a gear's +0x1C up speed
    {"WitnessGearSpeeds", "41 B8 01 00 00 00 83 FA FF 74 2A 4C 8B 49 08 41 8B 81 98 01 00 00 41 2B C0 3B D0 7D 15 8B C2 48 8D 14 40 48 03 D2 F3 41 0F 10 44 D1 1C 0F 2F 01 72 03 45 32 C0"},
};

enum class Fn
{
    ChangeGear,
    EngineRpmStep,
    AssignPedals,
    IsPlayerControlled,
    GearboxReset,
    AutoGearboxResetCall, // a call instruction, not a function: its return address is what the hook compares
    GearboxUpdate,
    Count,
};

// Looks for every pattern in the running exe and logs each one's result. True only when every one is there
// exactly once.
bool FindAll();

void* Address(Fn aFn);
} // namespace msh::game
