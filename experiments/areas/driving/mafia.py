"""Read the handling data out of Mafia: Definitive Edition, as the scouting entry of record/areas/driving/log.md describes it.

  cars     every vehicle's physics setup, from sds_retail/cars, to build/mafia-cars.json
  tires    the tire presets and the tire-by-surface table, from sds_retail/tables, to build/mafia-tires.json
  summary  one line per car from build/mafia-cars.json
  dump SDS OUT   every resource of one archive into the folder OUT, named by its path where it has one

Run with `python -I`: it reads the game's files as data. It decompresses with the game's own Oodle DLL, which it loads.
The formats are inferred from the files (record/areas/driving/log.md, 2026-11-16), so a game patch can break them.
"""
import argparse
import ctypes
import json
import os
import re
import struct
import sys

MAFIA = r"H:\SteamLibrary\steamapps\common\Mafia Definitive Edition"
BUILD = os.path.join(os.path.dirname(os.path.abspath(__file__)), "build")


def u32(b, o):
    return struct.unpack_from("<I", b, o)[0]


# --- SDS archives -------------------------------------------------------------------------------
# An SDS (version 20) holds a resource-type table and a block stream. Each block is Oodle-compressed
# in chunks; the decompressed stream is the resources back to back, each with a 38-byte header.

_dec = None


def _oodle(buf, size):
    global _dec
    if _dec is None:
        _dec = ctypes.WinDLL(os.path.join(MAFIA, "oo2core_8_win64.dll")).OodleLZ_Decompress
        _dec.restype = ctypes.c_longlong
        _dec.argtypes = [ctypes.c_char_p, ctypes.c_longlong, ctypes.c_char_p, ctypes.c_longlong,
                         ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_longlong,
                         ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_longlong, ctypes.c_int]
    out = ctypes.create_string_buffer(size)
    got = _dec(bytes(buf), len(buf), out, size, 1, 0, 0, None, 0, None, None, None, 0, 3)
    if got != size:
        raise ValueError(f"Oodle returned {got} bytes, wanted {size}")
    return out.raw


def read_sds(path):
    """The resources of one archive, as (type name, payload) pairs."""
    b = open(path, "rb").read()
    if b[:4] != b"SDS\0" or u32(b, 4) != 20:
        raise ValueError(f"{path}: not a version 20 SDS")
    # Each resource type: id, u32-length name, parent id.
    o = u32(b, 0x10)
    count, o, types = u32(b, o), o + 4, {}
    for _ in range(count):
        tid, n = u32(b, o), u32(b, o + 4)
        types[tid] = b[o + 8:o + 8 + n].decode()
        o += 12 + n
    # The block stream: 'UEzl', a u32, a flags byte, then blocks of (u32 size, u8 compressed, bytes).
    o = u32(b, 0x14)
    if b[o:o + 4] != b"UEzl":
        raise ValueError(f"{path}: no block stream at {o:#x}")
    o += 9
    data = bytearray()
    while o < len(b):
        size, packed = u32(b, o), b[o + 4]
        o += 5
        if size == 0:
            break
        block = b[o:o + size]
        o += size
        if not packed:
            data += block
            continue
        # A compressed block: total size, header size (128), u16, u16 chunk count, chunk size, chunk sizes.
        left, at = u32(block, 0), u32(block, 4)
        count, chunk = struct.unpack_from("<H", block, 10)[0], u32(block, 12)
        for i in range(count):
            packed_size = u32(block, 16 + 4 * i)
            data += _oodle(block[at:at + packed_size], min(chunk, left))
            at += packed_size
            left -= chunk
    out, o = [], 0
    while o + 38 <= len(data):
        tid, size = u32(data, o), u32(data, o + 4)
        if size < 38 or o + size > len(data):
            break
        out.append((types.get(tid, f"?{tid}"), bytes(data[o + 38:o + size])))
        o += size
    return out


# --- Generic resources (GENR) ---------------------------------------------------------------------
# A car's setup is a 'Generic' resource: a token stream that carries its own schema. Each struct's
# typedef comes inline before its first value, so values are named by the typedef's fields.
# Each token starts with a u32 tag:
#   0 typedef: type hash, u8, kind u32 (0x2ca struct, 0x3c0 array, 0x1ba blob), size u32, then per
#              field a string token (5, u8 length, name) and a value token holding the field's type
#              hash (4, type U32, size 4, hash); then a 1
#   2 object:  u32, u32, type hash, then one value per field (an array: a count, then items), then a 3
#   4 value:   type hash, u32 size, bytes
#   5 string:  u8 length, bytes

FLOAT, INT, BOOL, U32, VEC3, NAME = 0x36E4794B, 0x69114292, 0x48F01836, 0x0D125062, 0x09B305D1, 0x153E26B2
TYPEDEF = re.compile(rb"\x00\x00\x00\x00(....)\x00(?:\xca\x02|\xc0\x03|\xba\x01)\x00\x00", re.S)


class Genr:
    def __init__(self, blob):
        self.b = blob
        self.types = {}
        # car_setup starts reading partway into the blob, and a value there can use a type whose
        # typedef sits before that point, so learn every typedef in the blob first.
        for m in TYPEDEF.finditer(blob):
            try:
                self.typedef(m.start() + 4)
            except (ValueError, struct.error, IndexError):
                pass

    def typedef(self, o):
        h, kind = u32(self.b, o), u32(self.b, o + 5)
        o += 13
        fields = []
        while u32(self.b, o) == 5:
            n = self.b[o + 4]
            name = self.b[o + 5:o + 5 + n].decode("latin1")
            o += 5 + n
            if u32(self.b, o) != 4 or u32(self.b, o + 4) != U32:
                raise ValueError(f"field {name} at {o:#x}")
            fields.append((name, u32(self.b, o + 12)))
            o += 16
        if u32(self.b, o) != 1:
            raise ValueError(f"typedef not closed at {o:#x}")
        self.types[h] = (kind, fields)
        return o + 4

    def value(self, o):
        t = u32(self.b, o)
        if t == 0:
            return self.value(self.typedef(o + 4))
        if t == 4:
            h, n = u32(self.b, o + 4), u32(self.b, o + 8)
            raw = self.b[o + 12:o + 12 + n]
            return self.primitive(h, raw), o + 12 + n
        if t == 5:
            n = self.b[o + 4]
            return self.b[o + 5:o + 5 + n].decode("latin1"), o + 5 + n
        if t == 2:
            h = u32(self.b, o + 12)
            o += 16
            if h not in self.types:
                raise ValueError(f"object of unknown type {h:08x} at {o - 16:#x}")
            kind, fields = self.types[h]
            if kind == 0x3C0 or not fields:
                items = []
                while u32(self.b, o) != 3:
                    v, o = self.value(o)
                    items.append(v)
                return items[1:], o + 4  # items[0] is the count
            out = {}
            for name, _ in fields:
                out[name], o = self.value(o)
            if u32(self.b, o) != 3:
                raise ValueError(f"object {h:08x} not closed at {o:#x}")
            return out, o + 4
        raise ValueError(f"token {t:#x} at {o:#x}")

    @staticmethod
    def primitive(h, raw):
        if h == FLOAT and len(raw) == 4:
            return round(struct.unpack("<f", raw)[0], 5)
        if h == INT and len(raw) == 4:
            return struct.unpack("<i", raw)[0]
        if h == U32 and len(raw) == 4:
            return struct.unpack("<I", raw)[0]
        if h == BOOL and len(raw) == 1:
            return bool(raw[0])
        if h == VEC3 and len(raw) == 12:
            return [round(x, 4) for x in struct.unpack("<3f", raw)]
        if h == NAME:
            return raw.split(b"\0")[0].decode("latin1")
        if len(raw) % 4 == 0 and len(raw) >= 8:
            # A small typed struct whose first u32 is its type hash, such as the final drive's (ratio, 1.0).
            return [round(x, 5) for x in struct.unpack_from(f"<{len(raw) // 4 - 1}f", raw, 4)]
        return raw.hex()


# The car's physics setup is 14 groups in a row, starting with the basic physics parameters.
BASIC = 0xC0A20E82
SECTIONS = ["basic", "engine", "fuel", "gearbox", "gears", "steering", "differential", "axle_differentials",
            "axle_settings", "axles", "brakes", "aero", "additional_load", "special"]


def car_setup(blob):
    g = Genr(blob)
    key = struct.pack("<I", BASIC)
    i = blob.find(key)
    while i >= 0:
        # The setup starts either at the basic parameters' typedef (00000000 hash) or at its object (02 ... hash).
        for start in (i - 4, i - 12):
            if start >= 0 and u32(blob, start) == (0 if start == i - 4 else 2):
                try:
                    o, out = start, {}
                    for name in SECTIONS:
                        out[name], o = g.value(o)
                    return out
                except (ValueError, struct.error, IndexError):
                    pass
        i = blob.find(key, i + 1)
    return None


def cmd_cars(_):
    folder = os.path.join(MAFIA, "sds_retail", "cars")
    out = {}
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".sds") or name.startswith("player_audio"):
            continue
        for kind, payload in read_sds(os.path.join(folder, name)):
            if kind == "Generic" and struct.pack("<I", BASIC) in payload:
                setup = car_setup(payload)
                if setup:
                    out[name[:-4]] = setup
                    break
        else:
            print(f"{name}: no setup found")
    os.makedirs(BUILD, exist_ok=True)
    path = os.path.join(BUILD, "mafia-cars.json")
    json.dump(out, open(path, "w"), indent=1)
    print(f"{len(out)} vehicles to {path}")


# --- The tire tables ------------------------------------------------------------------------------
# tables.sds holds one large SystemObjectDatabase with fixed-size records. The tire presets are 152 bytes
# each (u32 0, u32 index, u32 0, 8-byte name hash, 33 floats); the field names come from the exe's
# S_TirePresetsTableItem. The tire-by-surface table follows them, 104 bytes a row.

PRESET = ("MjuLongFull MjuLatFull DeflAngleFull InclMinAngleFull InclMinCoeffFull InclAngleDeformFull MaxAdhesSlipFull "
          "DegrLongDriveFull DegrLongSlipFull DegrLatSlipFull DegrLongBlockFull DegrLatBlockFull DegrLoadFull "
          "RollResistArmFull MiddleRadiusCoeff DeflAngleMid InclMinAngleMid InclMinCoeffMid InclAngleDeformMid "
          "MjuLongEmpty MjuLatEmpty DeflAngleEmpty InclMinAngleEmpty InclMinCoeffEmpty InclAngleDeformEmpty "
          "MaxAdhesSlipEmpty DegrLongDriveEmpty DegrLongSlipEmpty DegrLatSlipEmpty DegrLongBlockEmpty "
          "DegrLatBlockEmpty DegrLoadEmpty RollResistArmEmpty").split()


def cmd_tires(_):
    db = next(p for k, p in read_sds(os.path.join(MAFIA, "sds_retail", "tables", "tables.sds"))
              if k == "SystemObjectDatabase" and b"tires_cheap\0" in p)
    table = db.find(b"cheap\0" + b"\0" * 26 + b"\0\0\0\0undefined\0")
    if table < 0:
        raise SystemExit("no tire-by-surface table")

    def is_preset(o):
        if u32(db, o) or u32(db, o + 8) or u32(db, o + 4) > 200:
            return False
        v = struct.unpack_from("<33f", db, o + 20)
        return 0.1 < v[0] < 3 and all(abs(x) < 500 for x in v)

    last = next(o for o in range(table - 152, table - 152 - 64, -4) if is_preset(o))
    first = last
    while is_preset(first - 152):
        first -= 152
    presets, names = {}, {}
    for o in range(first, last + 1, 152):
        index = u32(db, o + 4)
        names[db[o + 12:o + 20]] = index
        presets[index] = {k: round(x, 4) for k, x in zip(PRESET, struct.unpack_from("<33f", db, o + 20))}
    rows, o = [], table
    while db[o:o + 1].isalpha():
        dry, wet = db[o + 72:o + 80], db[o + 88:o + 96]
        rows.append(dict(tire=db[o:o + 32].split(b"\0")[0].decode(), surface=db[o + 36:o + 72].split(b"\0")[0].decode(),
                         dry=names.get(dry), dry_coeff=round(struct.unpack_from("<f", db, o + 80)[0], 3),
                         wet=names.get(wet), wet_coeff=round(struct.unpack_from("<f", db, o + 96)[0], 3),
                         aquaplaning=round(struct.unpack_from("<f", db, o + 100)[0], 3)))
        o += 104
    os.makedirs(BUILD, exist_ok=True)
    path = os.path.join(BUILD, "mafia-tires.json")
    json.dump(dict(presets=presets, by_surface=rows), open(path, "w"), indent=1)
    print(f"{len(presets)} presets and {len(rows)} tire-by-surface rows to {path}")


def cmd_summary(_):
    cars = json.load(open(os.path.join(BUILD, "mafia-cars.json")))
    print("vehicle  mass kg  torque Nm  RPM max  flywheel  final  gears  tires F/R  grip F/R  springs F/R  brake Nm  fake ESP")
    for name, s in cars.items():
        e, front, rear = s["engine"], s["axles"][0], s["axles"][-1]
        gears = "/".join(f"{g['m_GearRatio']:g}" for g in s["gears"] if g["m_GearIndex"] > 0)
        print(f"{name}  {s['basic']['m_Mass']:g}  {e['m_TorqueMax']:g}  {e['m_RotationsMaxMax']:g}  {e['m_MotorInertia']:g}  "
              f"{s['gearbox']['m_FinalGearRatio'][0]:g}  {gears}  {front['m_Tyre']}/{rear['m_Tyre']}  "
              f"{front['m_GripCoeff']:g}/{rear['m_GripCoeff']:g}  {front['m_SpringK']:g}/{rear['m_SpringK']:g}  "
              f"{s['brakes']['m_BrakeTorque']:g}  {s['special']['m_AMFakeESP']}")


def cmd_dump(o):
    os.makedirs(o.out, exist_ok=True)
    for i, (kind, payload) in enumerate(read_sds(o.sds)):
        name = None
        if kind in ("XML", "MemFile"):
            n = u32(payload, 0)
            if n < 256:
                name = payload[4:4 + n].decode("latin1")
                if kind == "XML":
                    m = u32(payload, 5 + n)
                    name = payload[9 + n:9 + n + m].decode("latin1") if m < 256 else name
        safe = re.sub(r"[^A-Za-z0-9_.\-]+", "_", (name or "").strip("/"))[:100]
        with open(os.path.join(o.out, f"{i:04d}_{kind}_{safe}"), "wb") as f:
            f.write(payload)
        print(i, kind, len(payload), name or "")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("cars")
    sub.add_parser("tires")
    sub.add_parser("summary")
    d = sub.add_parser("dump")
    d.add_argument("sds")
    d.add_argument("out")
    o = p.parse_args()
    {"cars": cmd_cars, "tires": cmd_tires, "summary": cmd_summary, "dump": cmd_dump}[o.cmd](o)


if __name__ == "__main__":
    main()
