// The mod's keys, polled on a thread of their own so nothing is hooked, and only while the game has focus and CET's
// overlay is closed. Each key counts its presses, so a tap shorter than a frame isn't lost.
#pragma once

#include <array>
#include <atomic>
#include <string>
#include <thread>

namespace msh
{
// IK_ names, as the game and Native Settings use them, to Windows virtual keys; 0 for an unknown name.
int VirtualKeyFromInputKey(const std::string& aName);

enum class Key
{
    Up,
    Down,
    Clutch,
    Start,
    Count,
};

class KeyWatcher
{
public:
    KeyWatcher();
    ~KeyWatcher();

    void SetKey(Key aKey, int aVirtualKey);
    void SetBlocked(bool aBlocked); // while CET's overlay has the keyboard

    bool Held(Key aKey) const;
    int TakePresses(Key aKey); // presses since the last call
    bool Uses(int aVirtualKey) const; // whether one of the mod's keys is this one

private:
    void Loop();

    struct State
    {
        std::atomic<int> virtualKey{0};
        std::atomic<bool> held{false};
        std::atomic<int> presses{0};
    };
    std::array<State, static_cast<size_t>(Key::Count)> m_keys;
    std::atomic<bool> m_blocked{false};
    std::atomic<bool> m_stop{false};
    std::thread m_thread;
};
} // namespace msh
