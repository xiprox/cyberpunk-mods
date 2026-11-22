"""Byte patterns for the game functions the plugin uses, made from the exe and checked against it.

  make     print a pattern for each function in TARGETS, masking what a patch moves (rel32 calls and jumps,
           RIP-relative addresses), as short as stays unique in .text
  check    find every pattern in src/game/patterns.hpp in the exe, and say whether each is there exactly once

After a game patch: run `check`. A pattern that's gone means that code changed; find the function again
(tools/exe.py, record/areas/manual-shifting/log.md says how each was found), put its new address in TARGETS and run `make`.
Run with `python -I`: it reads the exe as data only.
"""
import argparse
import os
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe  # noqa: E402

MOD = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HEADER = os.path.join(MOD, "src", "game", "patterns.hpp")

# Name, address in the 2.5 Steam exe, the end of the bytes to take (None: as few as stay unique), and why.
TARGETS = [
    ("ChangeGear", 0x14081DB9C, None, "every gear change; hooked to refuse the game's own in a manual car, called for ours"),
    ("EngineRpmStep", 0x1406E0A58, None, "the engine's RPM step each update; hooked for the clutch, idle floor and stalls"),
    ("AssignPedals", 0x1406E21D8, None, "turns W and S into throttle and brake; hooked so reverse keeps W as the throttle"),
    ("IsPlayerControlled", 0x1401BC74C, None, "whether the player drives a vehicle; called"),
    ("GearboxReset", 0x14081DD80, None, "puts the gearbox in N; hooked so a stalled engine leaves the car in gear"),
    ("AutoGearboxResetCall", 0x1406E314C, None,
     "the automatic gearbox's call to GearboxReset while the engine is off; only that caller is refused"),
    ("GearboxUpdate", 0x1406E2E6C, None, "the gearbox's update, first in the car's; hooked to start the mod's shifts there"),
    # Not used, only found. Each is the stretch of the game's code that reads the fields the plugin reads and writes,
    # so if one is missing after a patch, those fields may have moved, and the plugin stays off.
    ("WitnessPedalsAndParts", 0x1406E1F8E, 0x1406E2021,
     "vehicle +0xBC8 gearbox, +0xBD0 engine, +0x264 W, +0x268 S, engine +0x60 running"),
    ("WitnessForwardSpeed", 0x1406E209D, 0x1406E20B5, "vehicle +0x5F0 physics, its +0xC8 forward speed"),
    ("WitnessRpmIntegrate", 0x1406E0265, 0x1406E0326,
     "engine clutch +0x34, state +0x38, torque +0x24, RPM +0x14, idle +0x68, max +0x6C; gearbox gears +0x1C4/C8/CC"),
    ("WitnessEngineTorque", 0x1406E36BA, 0x1406E3712,
     "gear torque multiplier +0x28, shift timer +0x1AC, vehicle +0xA48"),
    ("WitnessThrottle", 0x1406E381B, 0x1406E383B, "vehicle +0x2B4 throttle into the engine"),
    ("WitnessGearRpm", 0x14081DCD2, 0x14081DD20, "gear entries of 0x30 bytes: +0x20 min RPM, +0x24 max, +0x34 a, +0x38 b"),
    ("WitnessGearSpeeds", 0x1406E4820, 0x1406E4855, "gear count +0x198, a gear's +0x1C up speed"),
]


def masked(address, length):
    """The instructions from address on, as bytes and a mask (True = must match), one instruction at a time."""
    out = []
    for at, raw, text in exe.disassemble(address, address + length, raw=True):
        mask = [True] * len(raw)
        op = raw.lstrip(b"\x40\x41\x42\x43\x44\x45\x46\x47\x48\x49\x4a\x4b\x4c\x4d\x4e\x4f\x66\xf2\xf3")
        if op[:1] in (b"\xe8", b"\xe9") or (op[:1] == b"\x0f" and 0x80 <= op[1] <= 0x8f):
            for i in range(len(raw) - 4, len(raw)):
                mask[i] = False
        m = re.search(r"#\s*0x([0-9a-f]+)", text)
        if m and "(%rip)" in text:
            target = int(m.group(1), 16)
            disp = struct.pack("<i", target - (at + len(raw)))
            where = raw.find(disp)
            if where < 0:
                raise SystemExit(f"{at:x}: can't find the RIP displacement in {raw.hex(' ')} ({text})")
            for i in range(where, where + 4):
                mask[i] = False
        out.append((at, raw, mask, text))
    return out


def regex(raw, mask):
    return re.compile(b"(?=" + b"".join(re.escape(bytes([b])) if keep else b"." for b, keep in zip(raw, mask)) + b")", re.S)


def count(text, raw, mask):
    return sum(1 for _ in regex(raw, mask).finditer(text))


def as_string(raw, mask):
    return " ".join(f"{b:02X}" if keep else "??" for b, keep in zip(raw, mask))


def make():
    image = exe.Image()
    text, _ = image.text()
    for name, address, end, why in TARGETS:
        instructions = masked(address, (end - address) if end else 0x100)
        raw, mask = b"", []
        unique = False
        for at, ins_raw, ins_mask, _ in instructions:
            raw += ins_raw
            mask += ins_mask
            if not end and len(raw) >= 12 and count(text, raw, mask) == 1:
                unique = True
                break
        if end:
            unique = count(text, raw, mask) == 1
        if not unique:
            raise SystemExit(f"{name}: no unique pattern from {address:x}")
        print(f"// {why}")
        print(f'{{"{name}", "{as_string(raw, mask)}"}},')


def parse(value):
    raw, mask = b"", []
    for token in value.split():
        if token == "??":
            raw += b"\0"
            mask.append(False)
        else:
            raw += bytes([int(token, 16)])
            mask.append(True)
    return raw, mask


def check():
    header = open(HEADER, encoding="utf-8").read()
    entries = re.findall(r'\{"(\w+)",\s*"([0-9A-F? ]+)"\}', header)
    if not entries:
        raise SystemExit(f"no patterns in {HEADER}")
    image = exe.Image()
    text, start = image.text()
    bad = 0
    for name, value in entries:
        raw, mask = parse(value)
        hits = [start + m.start() for m in regex(raw, mask).finditer(text)]
        state = "ok" if len(hits) == 1 else "MISSING" if not hits else f"{len(hits)} places"
        bad += state != "ok"
        print(f"{name:22} {state:10} {' '.join(f'{h:x}' for h in hits[:4])}")
    sys.exit(1 if bad else 0)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("cmd", choices=["make", "check"])
    o = p.parse_args()
    make() if o.cmd == "make" else check()


if __name__ == "__main__":
    main()
