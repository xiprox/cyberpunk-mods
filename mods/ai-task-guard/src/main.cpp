#include <RED4ext/RED4ext.hpp>
#include <RED4ext/RTTITypes.hpp>
#include <RED4ext/Scripting/Functions.hpp>

#include <Windows.h>

#include <atomic>
#include <cstdint>
#include <cstring>

namespace
{
const RED4ext::v1::Sdk* g_sdk = nullptr;
RED4ext::v1::PluginHandle g_handle = nullptr;

// The game calls a script function of an object, such as an AI behavior task's Activate or Deactivate, through two
// helpers that look like this: take a guard on the object, call rtti::Function::CallFunction, then end the guard by
// calling the object's virtual at +0xF8. Neither helper holds a reference to the object. When a co-op mod resets an
// NPC's behavior tree while the tree is running one of its tasks, the task's last handle goes during the call, the
// object is freed, and the guard's end jumps through a freed vtable (record/areas/ai-task-guard/log.md, 2026-11-15).
using CallFn = bool (*)(RED4ext::ISerializable* aObject, RED4ext::CBaseFunction* aFunction, void* aArgs);

// mov rdx, [rcx]; call qword ptr [rdx+0F8h]: the guard's end, where the crashes happen.
constexpr uint8_t kGuardEnd[] = {0x48, 0x8B, 0x11, 0xFF, 0x92, 0xF8, 0x00, 0x00, 0x00};
constexpr uint32_t kCallFunctionHash = 3850641639; // rtti::Function::CallFunction

struct Target
{
    const char* name;
    uint32_t hash;       // RED4ext address library hash
    uint32_t callAt;     // offset of the call to rtti::Function::CallFunction
    uint32_t guardEndAt; // offset of kGuardEnd
    void* address;
    CallFn original;
};

// The offsets are the ones in Cyberpunk 2077 2.5 (3.0.5813403). A game patch that moves them makes Verify fail, and
// the plugin then leaves that helper alone.
Target g_targets[] = {
    {"script call by name, exe+0x1bad20", 3224646252, 0xAB, 0xD1, nullptr, nullptr},
    {"cached script call, exe+0x7c5fe4", 1640969110, 0xA8, 0xD9, nullptr, nullptr},
};
constexpr size_t kTargetCount = sizeof(g_targets) / sizeof(g_targets[0]);

uintptr_t g_exeBegin = 0;
uintptr_t g_exeEnd = 0;

enum class Event
{
    KeptAlive,
    SkippedFreed,
};
std::atomic<uint32_t> g_kept{0};
std::atomic<uint32_t> g_skipped{0};

// A live object's vtable lies in a loaded module: the exe for the game's classes, a plugin's DLL for a class a
// plugin registers. A freed one's first word is zero or the allocator's link to the next free block.
bool InSomeModule(uintptr_t aAddress)
{
    if (aAddress >= g_exeBegin && aAddress < g_exeEnd)
    {
        return true;
    }
    if (aAddress < 0x10000)
    {
        return false;
    }
    HMODULE owner = nullptr;
    const BOOL found = GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                          reinterpret_cast<LPCWSTR>(aAddress), &owner);
    return found && owner;
}

enum class Life
{
    Untracked, // not reference counted (some objects are used as plain structs): left to the game
    Freed,
    Alive,
};

// Reads the object's ISerializable header: vtable, ref.instance (the object itself) and ref.refCount. SEH guards the
// reads because a freed object's memory may hold anything; MSVC allows __try only in a function without objects that
// need unwinding, so this one holds plain values only.
Life Probe(const void* aObject)
{
    __try
    {
        const auto* words = static_cast<const uintptr_t*>(aObject);
        const uintptr_t self = words[1];
        const auto* refs = reinterpret_cast<const RED4ext::RefCnt*>(words[2]);
        if (!InSomeModule(words[0]))
        {
            return Life::Freed;
        }
        // The game's destructor clears ref.refCount and leaves ref.instance (read in the 2026-11-11 dump).
        if (!refs)
        {
            return self == reinterpret_cast<uintptr_t>(aObject) ? Life::Freed : Life::Untracked;
        }
        if (self != reinterpret_cast<uintptr_t>(aObject))
        {
            return Life::Untracked;
        }
        return refs->strongRefs ? Life::Alive : Life::Freed;
    }
    __except (EXCEPTION_EXECUTE_HANDLER)
    {
        return Life::Freed;
    }
}

const char* NameOf(RED4ext::CName aName)
{
    const char* text = aName.ToString();
    return text ? text : "?";
}

// Logs the first 100 events of each kind, then every 1000th, so a storm can't flood the log.
void Report(Event aEvent, size_t aTarget, RED4ext::CBaseFunction* aFunction)
{
    const uint32_t count = (aEvent == Event::KeptAlive ? g_kept : g_skipped).fetch_add(1) + 1;
    if (count > 100 && count % 1000 != 0)
    {
        return;
    }
    const char* function = aFunction ? NameOf(aFunction->shortName) : "?";
    RED4ext::CClass* owner = aFunction ? aFunction->GetParent() : nullptr;
    const char* cls = owner ? NameOf(owner->name) : "?";
    if (aEvent == Event::KeptAlive)
    {
        g_sdk->logger->InfoF(g_handle, "kept %s.%s alive: its last other handle went during the call (%s; %u so far)",
                             cls, function, g_targets[aTarget].name, count);
    }
    else
    {
        g_sdk->logger->WarnF(g_handle, "skipped %s.%s: the object was already freed (%s; %u so far)", cls, function,
                             g_targets[aTarget].name, count);
    }
}

// The game's guard (exe+0x1b9278) stays off for a function with bit 0x2 or 0x2000 of its flags at +0xA8 set, the
// static and const ones, and only then may the object be something without a vtable. This plugin steps in exactly
// where the guard's end would dereference the object.
bool GameGuardsCall(const RED4ext::CBaseFunction* aFunction)
{
    uint32_t flags = 0;
    std::memcpy(&flags, reinterpret_cast<const uint8_t*>(aFunction) + 0xA8, sizeof(flags));
    return (flags & 0x2002) == 0;
}

template<size_t I>
bool CallDetour(RED4ext::ISerializable* aObject, RED4ext::CBaseFunction* aFunction, void* aArgs)
{
    const CallFn original = g_targets[I].original;
    if (!aObject || !aFunction || !GameGuardsCall(aFunction))
    {
        return original(aObject, aFunction, aArgs);
    }
    switch (Probe(aObject))
    {
    case Life::Untracked:
        return original(aObject, aFunction, aArgs);
    case Life::Freed:
        // Both helpers' callers ignore the result, so false only says the function didn't run.
        Report(Event::SkippedFreed, I, aFunction);
        return false;
    case Life::Alive:
        break;
    }

    // Takes a strong reference only while one exists, with a compare-and-swap, so a release on another thread
    // can't slip in between. If the tree drops the object during the call, this handle frees it afterwards, through
    // the game's own delete.
    RED4ext::Handle<RED4ext::ISerializable> keep(aObject->ref);
    if (!keep.instance)
    {
        Report(Event::SkippedFreed, I, aFunction);
        return false;
    }
    const uint32_t before = keep.GetUseCount();
    const bool result = original(aObject, aFunction, aArgs);
    if (before >= 2 && keep.GetUseCount() == 1)
    {
        Report(Event::KeptAlive, I, aFunction);
    }
    return result;
}

void* const kDetours[kTargetCount] = {reinterpret_cast<void*>(&CallDetour<0>), reinterpret_cast<void*>(&CallDetour<1>)};

// RED4ext's own resolver, called directly: the SDK's wrapper ends the game with an error box on an unknown hash, and a
// game patch that drops one of these hashes should only turn this plugin off.
uintptr_t ResolveHash(uint32_t aHash)
{
    using ResolveFn = uintptr_t (*)(uint32_t);
    HMODULE red4ext = GetModuleHandleW(L"RED4ext.dll");
    auto resolve = red4ext ? reinterpret_cast<ResolveFn>(GetProcAddress(red4ext, "RED4ext_ResolveAddress")) : nullptr;
    return resolve ? resolve(aHash) : 0;
}

bool Verify(const Target& aTarget, uintptr_t aCallFunction)
{
    const auto* code = static_cast<const uint8_t*>(aTarget.address);
    if (!code || code[aTarget.callAt] != 0xE8)
    {
        return false;
    }
    int32_t distance = 0;
    std::memcpy(&distance, code + aTarget.callAt + 1, sizeof(distance));
    if (reinterpret_cast<uintptr_t>(code + aTarget.callAt + 5 + distance) != aCallFunction)
    {
        return false;
    }
    return std::memcmp(code + aTarget.guardEndAt, kGuardEnd, sizeof(kGuardEnd)) == 0;
}

void FindExe()
{
    auto* base = reinterpret_cast<const uint8_t*>(GetModuleHandleW(nullptr));
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    g_exeBegin = reinterpret_cast<uintptr_t>(base);
    g_exeEnd = g_exeBegin + nt->OptionalHeader.SizeOfImage;
}

size_t InstallHooks()
{
    FindExe();
    const uintptr_t callFunction = ResolveHash(kCallFunctionHash);
    size_t attached = 0;
    for (size_t i = 0; i < kTargetCount; ++i)
    {
        Target& target = g_targets[i];
        target.address = reinterpret_cast<void*>(ResolveHash(target.hash));
        if (!callFunction || !Verify(target, callFunction))
        {
            g_sdk->logger->WarnF(g_handle, "the game's code at the %s isn't the one this build was made for; left alone",
                                 target.name);
            target.address = nullptr;
            continue;
        }
        if (!g_sdk->hooking->Attach(g_handle, target.address, kDetours[i], reinterpret_cast<void**>(&target.original)))
        {
            g_sdk->logger->WarnF(g_handle, "couldn't hook the %s; left alone", target.name);
            target.address = nullptr;
            continue;
        }
        ++attached;
    }
    return attached;
}

void RemoveHooks()
{
    for (Target& target : g_targets)
    {
        if (target.address)
        {
            g_sdk->hooking->Detach(g_handle, target.address);
            target.address = nullptr;
        }
    }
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
        aSdk->logger->Info(aHandle, "AI Task Guard " ATG_VERSION " loaded, built " ATG_BUILT);
        const size_t attached = InstallHooks();
        aSdk->logger->InfoF(aHandle, "guarding %zu of %zu script call helpers", attached, kTargetCount);
        break;
    }
    case RED4ext::v1::EMainReason::Unload:
    {
        RemoveHooks();
        if (g_kept.load() || g_skipped.load())
        {
            aSdk->logger->InfoF(aHandle, "this session: kept %u task(s) alive, skipped %u freed one(s)", g_kept.load(),
                                g_skipped.load());
        }
        g_sdk = nullptr;
        break;
    }
    }
    return true;
}

RED4EXT_C_EXPORT void RED4EXT_CALL Query(RED4ext::v1::PluginInfo* aInfo)
{
    aInfo->name = L"AITaskGuard";
    aInfo->author = L"ihsan";
    aInfo->version = RED4EXT_V1_SEMVER(ATG_VERSION_MAJOR, ATG_VERSION_MINOR, ATG_VERSION_PATCH);
    aInfo->runtime = RED4EXT_V1_RUNTIME_VERSION_INDEPENDENT;
    aInfo->sdk = RED4EXT_V1_SDK_VERSION_CURRENT;
}

RED4EXT_C_EXPORT uint32_t RED4EXT_CALL Supports()
{
    return RED4EXT_API_VERSION_1;
}
