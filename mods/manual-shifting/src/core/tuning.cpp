#include "core/tuning.hpp"

#include "core/common.hpp"

#include <windows.h>

#include <array>
#include <atomic>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace msh
{
namespace
{
struct Entry
{
    const char* name;
    float start;
    const char* about;
};

// In Tune's order.
constexpr std::array<Entry, static_cast<size_t>(Tune::Count)> kEntries{{
    {"clutch_press_s", 0.08f, "the clutch key pushes the pedal down in this many seconds"},
    {"clutch_release_s", 0.5f, "letting the key go brings the pedal up over this many seconds"},
    {"bite_start", 0.3f, "how far up the pedal is (0 to 1) when the clutch starts to grip"},
    {"bite_end", 0.85f, "how far up it is when the clutch is fully in"},
    {"stall_of_idle", 0.55f, "with the clutch in, the engine dies below this share of idle RPM"},
    {"floor_of_idle", 0.3f, "with the clutch in, RPM can sag to this share of idle"},
    {"governor_of_max_torque", 0.35f, "the idle governor's strongest push, as a share of the engine's torque"},
    {"governor_rpm", 200.0f, "how far under idle RPM the governor reaches that push"},
    {"lug_of_idle", 1.6f, "under load, the engine judders below this share of idle RPM"},
    {"judder_depth", 0.6f, "the share of torque that comes and goes at the stall RPM"},
    {"judder_hz", 7.0f, "how fast the judder is"},
    {"overrev_of_max", 1.35f, "with the clutch in, the wheels can drag RPM up to this share of max RPM"},
    {"revmatch_rpm", 300.0f, "without the clutch, a gear goes in only this close to its RPM"},
    {"unloaded_throttle", 0.15f, "without the clutch, a gear comes out only below this much throttle"},
    {"shift_try_s", 0.35f, "a tap keeps pushing the lever this many seconds"},
    {"reverse_speed", 1.5f, "reverse goes in only below this speed, in m/s"},
    {"auto_bite_rpm", 150.0f, "automatic clutch: starts to grip this far above idle RPM when pulling away"},
    {"auto_full_rpm", 1400.0f, "automatic clutch: fully in this far above idle RPM"},
    {"auto_open_of_idle", 0.92f, "automatic clutch and torque converter: let go below this share of idle RPM"},
    {"launch_release_s", 1.0f, "pulling away, letting the clutch key go brings the pedal up over this many seconds"},
    {"abs_wheel_share", 0.85f, "braking, the driven wheels keep at least this share of the road's speed (ABS)"},
    {"drivetrain_efficiency", 0.9f, "the share of the engine's torque that reaches the wheels through the gears"},
    {"converter_creep", 0.35f, "automatic: at idle the torque converter grips this much (0 to 1), so the car creeps"},
    {"converter_full_rpm", 1500.0f, "automatic: the torque converter grips fully this far above idle RPM"},
    {"converter_stall_ratio", 2.0f, "automatic: the torque converter multiplies the engine's torque by up to this, with the car held still (1: not at all)"},
    {"converter_coupling", 0.85f, "automatic: and less and less, until the wheels' side turns at this share of the engine's speed"},
    {"shift_up_light_of_max", 0.4f, "automatic: with a light foot, shifts up at this share of max RPM"},
    {"shift_up_full_of_max", 0.94f, "automatic: floored, shifts up at this share of max RPM"},
    {"shift_down_light_of_idle", 1.25f, "automatic: with a light foot, shifts down below this share of idle RPM"},
    {"shift_down_full_of_max", 0.5f, "automatic: floored, shifts down below this share of max RPM"},
    {"shift_margin_rpm", 200.0f, "automatic: a shift must leave the engine this far inside the other shift point, so it doesn't hunt"},
    {"shift_gap_s", 0.6f, "automatic: at least this many seconds between shifts"},
    {"demand_rise_s", 0.4f, "automatic: the gearbox follows a pressed throttle over about this many seconds"},
    {"demand_fall_s", 1.2f, "automatic: and a lifted one over about this many seconds"},
    {"shift_light_of_max", 0.92f, "manual: the HUD's shift light comes on at this share of max RPM"},
}};

constexpr const char* kTemplateMark = "# Manual Shifting tuning, format 1.";

std::array<std::atomic<float>, static_cast<size_t>(Tune::Count)> g_values;

// After g_values in this file, so it runs after it's made.
const bool g_started = [] {
    for (size_t i = 0; i < g_values.size(); ++i)
    {
        g_values[i].store(kEntries[i].start);
    }
    return true;
}();

std::atomic<bool> g_stop{false};
std::thread g_thread;
int64_t g_stamp = 0;

int64_t Stamp(const std::filesystem::path& aFile)
{
    std::error_code error;
    const auto time = std::filesystem::last_write_time(aFile, error);
    return error ? 0 : static_cast<int64_t>(time.time_since_epoch().count());
}

std::string CommentedLine(const Entry& aEntry)
{
    std::ostringstream line;
    line << "#" << aEntry.name << "=" << aEntry.start;
    return line.str();
}

void WriteLines(const std::filesystem::path& aFile, const std::vector<std::string>& aLines)
{
    std::error_code error;
    std::filesystem::create_directories(aFile.parent_path(), error);
    std::filesystem::path temp = aFile;
    temp += L".tmp";
    {
        std::ofstream file(temp, std::ios::trunc);
        for (const std::string& line : aLines)
        {
            file << line << "\n";
        }
    }
    std::filesystem::rename(temp, aFile, error);
    if (error)
    {
        Logf(LogWarn, "tuning: couldn't write the file: %s", error.message().c_str());
    }
}

// A new file holds every number commented out at the mod's own starting value. An older one keeps the lines the player
// opened; its commented-out lines get this build's starting values, and numbers it lacks are added, commented out.
void PrepareFile(const std::filesystem::path& aFile)
{
    std::error_code error;
    std::vector<std::string> lines;
    if (!std::filesystem::exists(aFile, error))
    {
        lines.push_back(kTemplateMark);
        lines.push_back("# Each line is commented out and holds the mod's own starting value. Take the # off a line and change");
        lines.push_back("# the number to try another; the mod reads this file again within a second of a save.");
        lines.push_back("");
        for (const Entry& entry : kEntries)
        {
            lines.push_back(std::string("# ") + entry.about);
            lines.push_back(CommentedLine(entry));
            lines.push_back("");
        }
        WriteLines(aFile, lines);
        return;
    }

    std::ifstream file(aFile);
    std::string line;
    while (std::getline(file, line))
    {
        if (!line.empty() && line.back() == '\r')
        {
            line.pop_back();
        }
        lines.push_back(line);
    }
    file.close();

    bool changed = false;
    std::array<bool, static_cast<size_t>(Tune::Count)> present{};
    for (std::string& text : lines)
    {
        for (size_t i = 0; i < kEntries.size(); ++i)
        {
            const std::string opened = std::string(kEntries[i].name) + "=";
            if (text.rfind(opened, 0) == 0)
            {
                present[i] = true;
            }
            else if (text.rfind("#" + opened, 0) == 0)
            {
                present[i] = true;
                const std::string current = CommentedLine(kEntries[i]);
                if (text != current)
                {
                    text = current;
                    changed = true;
                }
            }
        }
    }
    for (size_t i = 0; i < kEntries.size(); ++i)
    {
        if (!present[i])
        {
            lines.push_back(std::string("# ") + kEntries[i].about);
            lines.push_back(CommentedLine(kEntries[i]));
            lines.push_back("");
            changed = true;
        }
    }
    if (changed)
    {
        WriteLines(aFile, lines);
        Logf(LogInfo, "tuning: brought the file's commented-out values up to this build's");
    }
}

void Loop(std::filesystem::path aFile)
{
    PrepareFile(aFile);
    while (!g_stop.load())
    {
        ReadTuning(aFile);
        for (int i = 0; i < 10 && !g_stop.load(); ++i)
        {
            Sleep(100);
        }
    }
}
} // namespace

float Tuned(Tune aTune)
{
    return g_values[static_cast<size_t>(aTune)].load();
}

bool ReadTuning(const std::filesystem::path& aFile)
{
    const int64_t stamp = Stamp(aFile);
    if (stamp == 0 || stamp == g_stamp)
    {
        return false;
    }
    g_stamp = stamp;

    std::array<float, static_cast<size_t>(Tune::Count)> values;
    for (size_t i = 0; i < values.size(); ++i)
    {
        values[i] = kEntries[i].start;
    }
    std::ifstream file(aFile);
    std::string line;
    int opened = 0;
    while (std::getline(file, line))
    {
        if (!line.empty() && line.back() == '\r')
        {
            line.pop_back();
        }
        if (line.empty() || line[0] == '#')
        {
            continue;
        }
        const size_t split = line.find('=');
        if (split == std::string::npos)
        {
            continue;
        }
        const std::string name = line.substr(0, split);
        for (size_t i = 0; i < kEntries.size(); ++i)
        {
            if (name == kEntries[i].name)
            {
                char* end = nullptr;
                const float value = std::strtof(line.c_str() + split + 1, &end);
                if (end != line.c_str() + split + 1)
                {
                    values[i] = value;
                    ++opened;
                    Logf(LogInfo, "tuning: %s=%g (the mod's own is %g)", kEntries[i].name, value, kEntries[i].start);
                }
            }
        }
    }
    for (size_t i = 0; i < values.size(); ++i)
    {
        g_values[i].store(values[i]);
    }
    Logf(LogInfo, "tuning: read, %d value(s) opened", opened);
    return true;
}

void StartTuning(const std::filesystem::path& aFile)
{
    if (!g_thread.joinable())
    {
        g_stop.store(false);
        g_thread = std::thread(Loop, aFile);
    }
}

void StopTuning()
{
    g_stop.store(true);
    if (g_thread.joinable())
    {
        g_thread.join();
    }
}
} // namespace msh
