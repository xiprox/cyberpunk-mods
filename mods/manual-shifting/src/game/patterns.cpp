#include "game/patterns.hpp"

#include "core/common.hpp"

#include <windows.h>

#include <array>
#include <cstdint>
#include <cstring>
#include <vector>

namespace msh::game
{
namespace
{
std::array<void*, static_cast<size_t>(Fn::Count)> g_found{};

struct Parsed
{
    std::vector<uint8_t> bytes;
    std::vector<bool> keep;
};

Parsed Parse(const char* aText)
{
    Parsed out;
    for (const char* at = aText; *at;)
    {
        if (*at == ' ')
        {
            ++at;
            continue;
        }
        if (at[0] == '?' && at[1] == '?')
        {
            out.bytes.push_back(0);
            out.keep.push_back(false);
            at += 2;
            continue;
        }
        char hex[3] = {at[0], at[1], 0};
        out.bytes.push_back(static_cast<uint8_t>(strtoul(hex, nullptr, 16)));
        out.keep.push_back(true);
        at += 2;
    }
    return out;
}

// The exe's code, as it sits in memory.
bool Text(const uint8_t*& aStart, size_t& aSize)
{
    const auto* base = reinterpret_cast<const uint8_t*>(GetModuleHandleW(nullptr));
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS*>(base + dos->e_lfanew);
    const IMAGE_SECTION_HEADER* section = IMAGE_FIRST_SECTION(nt);
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section)
    {
        if (std::memcmp(section->Name, ".text", 6) == 0)
        {
            aStart = base + section->VirtualAddress;
            aSize = section->Misc.VirtualSize;
            return true;
        }
    }
    return false;
}

// Every place the pattern matches, up to a few.
std::vector<const uint8_t*> Find(const uint8_t* aStart, size_t aSize, const Parsed& aPattern)
{
    std::vector<const uint8_t*> hits;
    const size_t length = aPattern.bytes.size();
    if (length == 0 || !aPattern.keep[0] || length > aSize)
    {
        return hits;
    }
    const uint8_t first = aPattern.bytes[0];
    const uint8_t* end = aStart + aSize - length;
    for (const uint8_t* at = aStart; at <= end;)
    {
        at = static_cast<const uint8_t*>(std::memchr(at, first, static_cast<size_t>(end - at) + 1));
        if (!at)
        {
            break;
        }
        bool match = true;
        for (size_t i = 1; i < length; ++i)
        {
            if (aPattern.keep[i] && at[i] != aPattern.bytes[i])
            {
                match = false;
                break;
            }
        }
        if (match)
        {
            hits.push_back(at);
            if (hits.size() > 4)
            {
                break;
            }
        }
        ++at;
    }
    return hits;
}
} // namespace

bool FindAll()
{
    const uint8_t* start = nullptr;
    size_t size = 0;
    if (!Text(start, size))
    {
        Logf(LogWarn, "patterns: the exe has no .text section");
        return false;
    }
    const auto* base = reinterpret_cast<const uint8_t*>(GetModuleHandleW(nullptr));
    bool all = true;
    size_t index = 0;
    for (const Pattern& pattern : kPatterns)
    {
        const auto hits = Find(start, size, Parse(pattern.bytes));
        if (hits.size() == 1)
        {
            if (index < g_found.size())
            {
                g_found[index] = const_cast<uint8_t*>(hits[0]);
            }
            Logf(LogInfo, "patterns: %s at exe+0x%llx", pattern.name, static_cast<unsigned long long>(hits[0] - base));
        }
        else
        {
            all = false;
            Logf(LogWarn, "patterns: %s %s", pattern.name, hits.empty() ? "is missing" : "is in more than one place");
        }
        ++index;
    }
    if (!all)
    {
        g_found.fill(nullptr);
    }
    return all;
}

void* Address(Fn aFn)
{
    return g_found[static_cast<size_t>(aFn)];
}
} // namespace msh::game
