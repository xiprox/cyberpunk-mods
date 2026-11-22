"""Which keyboard and mouse keys the game uses while you drive, and which are free.

Reads the game's r6/config/inputContexts.xml (what each input context includes, followed through includes) and
inputUserMappings.xml (which keys each mapping has), for the driving contexts. Run with `python -I`.
"""
import os
import re
import xml.etree.ElementTree as ET

CONFIG = r"C:\Program Files (x86)\Steam\steamapps\common\Cyberpunk 2077\r6\config"
DRIVING = ["VehicleDrive", "VehicleDriverCombat", "VehicleDriveMountedWeapons"]
CANDIDATES = (
    [f"IK_{c}" for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"]
    + [f"IK_F{n}" for n in range(1, 13)]
    + ["IK_LShift", "IK_RShift", "IK_LControl", "IK_RControl", "IK_LAlt", "IK_RAlt", "IK_Alt", "IK_Space", "IK_Tab",
       "IK_CapsLock", "IK_Tilde", "IK_LeftMouse", "IK_RightMouse", "IK_MiddleMouse", "IK_Mouse4", "IK_Mouse5",
       "IK_MouseWheelUp", "IK_MouseWheelDown", "IK_Comma", "IK_Period", "IK_Slash", "IK_Semicolon", "IK_SingleQuote",
       "IK_LeftBracket", "IK_RightBracket", "IK_Backslash", "IK_Minus", "IK_Equals", "IK_Backspace", "IK_Enter",
       "IK_Up", "IK_Down", "IK_Left", "IK_Right", "IK_Insert", "IK_Delete", "IK_Home", "IK_End", "IK_PageUp",
       "IK_PageDown"]
    + [f"IK_NumPad{n}" for n in range(10)]
)


def contexts():
    root = ET.parse(os.path.join(CONFIG, "inputContexts.xml")).getroot()
    found = {}
    for context in root.iter("context"):
        name = context.get("name")
        actions, includes = [], []
        for child in context:
            if child.tag == "include":
                includes.append(child.get("name"))
            elif child.tag == "action":
                actions.append((child.get("name"), child.get("map")))
        found[name] = (actions, includes)
    return found


def mappings():
    text = open(os.path.join(CONFIG, "inputUserMappings.xml"), encoding="utf-8").read()
    keys = {}
    for m in re.finditer(r'<mapping name="([^"]+)"[^>]*>(.*?)</mapping>', text, re.S):
        keys[m.group(1)] = set(re.findall(r'button id="(IK_[^"]+)"', m.group(2)))
    return keys


def actions_of(name, all_contexts, seen=None):
    seen = seen if seen is not None else set()
    if name in seen or name not in all_contexts:
        return []
    seen.add(name)
    actions, includes = all_contexts[name]
    out = list(actions)
    for include in includes:
        out += actions_of(include, all_contexts, seen)
    return out


def main():
    all_contexts = contexts()
    keys_of = mappings()
    used = {}
    for driving in DRIVING:
        for action, mapping in actions_of(driving, all_contexts):
            for key in keys_of.get(mapping or "", set()):
                if "Pad" in key or "Touch" in key:
                    continue
                used.setdefault(key, set()).add(action)
    for key in CANDIDATES:
        print(f"{key:18} {'free' if key not in used else ', '.join(sorted(used[key]))}")


if __name__ == "__main__":
    main()
