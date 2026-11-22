"""Read Cyberpunk2077.exe as data: where strings are used, and any function's disassembly.

This is how the gearbox and engine code were found (record/areas/manual-shifting/log.md, 2026-11-08 and 2026-11-14). Commands:

  disasm              write the whole .text disassembly to build/game.asm with llvm-objdump (about 600 MB),
                      for searching with ripgrep
  xref TEXT...        where these strings sit and which code loads them (lea)
  fn ADDR...          the function holding ADDR, from the exe's unwind table, with strings shown inline
  range ADDR LEN      LEN bytes of code from ADDR, for leaf functions the unwind table doesn't list
  where ADDR...       which function holds ADDR

ADDR and LEN are hex, as llvm-objdump prints them (14081db9c). Run with `python -I`: it reads the exe as data only.
"""
import argparse
import bisect
import os
import re
import shutil
import struct
import subprocess

GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Cyberpunk 2077"
EXE = os.path.join(GAME, r"bin\x64\Cyberpunk2077.exe")
MOD = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASM = os.path.join(MOD, "build", "game.asm")


def objdump():
    found = shutil.which("llvm-objdump")
    if not found:
        raise SystemExit("llvm-objdump isn't on the PATH (scoop install llvm)")
    return found


class Image:
    def __init__(self, path=EXE):
        self.data = open(path, "rb").read()
        pe = struct.unpack_from("<I", self.data, 0x3C)[0]
        count = struct.unpack_from("<H", self.data, pe + 6)[0]
        optional = struct.unpack_from("<H", self.data, pe + 20)[0]
        self.base = struct.unpack_from("<Q", self.data, pe + 24 + 24)[0]
        self.sections = []
        for i in range(count):
            at = pe + 24 + optional + 40 * i
            name = self.data[at:at + 8].rstrip(b"\0").decode()
            size, va, raw_size, raw = struct.unpack_from("<IIII", self.data, at + 8)
            self.sections.append((name, self.base + va, size, raw, raw_size))
        self._funcs = None
        self._begins = None

    def section(self, wanted):
        return next(s for s in self.sections if s[0] == wanted)

    def text(self):
        """The .text bytes and the address they start at."""
        _, start, size, raw, _ = self.section(".text")
        return self.data[raw:raw + size], start

    def off(self, va):
        for _, start, size, raw, raw_size in self.sections:
            if start <= va < start + raw_size:
                return va - start + raw
        return None

    def va(self, off):
        for _, start, size, raw, raw_size in self.sections:
            if raw <= off < raw + raw_size:
                return start + off - raw
        return None

    def string(self, va):
        off = self.off(va)
        if off is None:
            return None
        end = self.data.find(b"\0", off, off + 300)
        text = self.data[off:end]
        if len(text) >= 3 and all(32 <= c < 127 for c in text):
            return text.decode()
        return None

    def float_at(self, va):
        return struct.unpack_from("<f", self.data, self.off(va))[0]

    def functions(self):
        if self._funcs is None:
            _, start, size, raw, _ = self.section(".pdata")
            rows = struct.iter_unpack("<III", self.data[raw:raw + size - size % 12])
            self._funcs = sorted((b + self.base, e + self.base) for b, e, _ in rows if b)
            self._begins = [b for b, _ in self._funcs]
        return self._funcs

    def function_at(self, va):
        funcs = self.functions()
        i = bisect.bisect_right(self._begins, va) - 1
        if i >= 0 and funcs[i][0] <= va < funcs[i][1]:
            return funcs[i]
        return None

    def strings_at(self, text):
        needle = b"\0" + text.encode() + b"\0"
        found, at = [], self.data.find(needle)
        while at >= 0:
            found.append(self.va(at + 1))
            at = self.data.find(needle, at + 1)
        return found

    def lea_refs(self, targets):
        """Every `lea reg, [rip+x]` in .text whose x is one of targets."""
        text, start = self.text()
        pattern = re.compile(rb"(?=[\x48\x4C]\x8D[\x05\x0D\x15\x1D\x25\x2D\x35\x3D](.{4}))", re.S)
        wanted, hits = set(targets), []
        for m in pattern.finditer(text):
            target = start + m.start() + 7 + struct.unpack("<i", m.group(1))[0]
            if target in wanted:
                hits.append((start + m.start(), target))
        return hits


def disassemble(begin, end, raw=False):
    """llvm-objdump's lines for [begin, end), as (address, bytes or None, text)."""
    args = [objdump(), "-d", f"--start-address={begin:#x}", f"--stop-address={end:#x}", EXE]
    if not raw:
        args.insert(2, "--no-show-raw-insn")
    out = subprocess.run(args, capture_output=True, text=True).stdout
    lines = []
    for line in out.splitlines():
        m = re.match(r"\s*([0-9a-f]+):\s*(.*)$", line)
        if not m:
            continue
        rest = m.group(2)
        if raw:
            hexes = re.match(r"((?:[0-9a-f]{2} )+)\s*(.*)$", rest)
            if not hexes:
                continue
            lines.append((int(m.group(1), 16), bytes.fromhex(hexes.group(1)), hexes.group(2).strip()))
        else:
            lines.append((int(m.group(1), 16), None, rest.strip()))
    return lines


def annotate(image, text):
    m = re.search(r"#\s*0x([0-9a-f]+)", text)
    if m:
        s = image.string(int(m.group(1), 16))
        if s:
            text += f'   ; "{s}"'
    return text


def dump(image, begin, end):
    for address, _, text in disassemble(begin, end):
        print(f"{address:x}:  {annotate(image, text)}")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("disasm")
    x = sub.add_parser("xref")
    x.add_argument("text", nargs="+")
    f = sub.add_parser("fn")
    f.add_argument("addr", nargs="+")
    f.add_argument("--max", type=lambda v: int(v, 0), default=0x2000)
    r = sub.add_parser("range")
    r.add_argument("addr")
    r.add_argument("length")
    w = sub.add_parser("where")
    w.add_argument("addr", nargs="+")
    o = p.parse_args()

    if o.cmd == "disasm":
        os.makedirs(os.path.dirname(ASM), exist_ok=True)
        with open(ASM, "wb") as out:
            subprocess.run([objdump(), "-d", "--no-show-raw-insn", "--section=.text", EXE], stdout=out, check=True)
        print("wrote", ASM, os.path.getsize(ASM))
        return

    image = Image()
    if o.cmd == "xref":
        wanted = {}
        for text in o.text:
            for va in image.strings_at(text):
                wanted[va] = text
        print({hex(k): v for k, v in wanted.items()})
        for at, target in image.lea_refs(wanted):
            fn = image.function_at(at)
            print(f"{at:x}  {wanted[target]}  in {fn[0]:x}-{fn[1]:x}" if fn else f"{at:x}  {wanted[target]}")
    elif o.cmd == "fn":
        for a in o.addr:
            fn = image.function_at(int(a, 16))
            if not fn:
                print("no function at", a, "(a leaf function? try range)")
                continue
            print(f"--- function {fn[0]:x}-{fn[1]:x} ({fn[1] - fn[0]} bytes)")
            dump(image, fn[0], min(fn[1], fn[0] + o.max))
    elif o.cmd == "range":
        va = int(o.addr, 16)
        dump(image, va, va + int(o.length, 16))
    elif o.cmd == "where":
        for a in o.addr:
            fn = image.function_at(int(a, 16))
            print(a, f"{fn[0]:x}-{fn[1]:x}" if fn else None)


if __name__ == "__main__":
    main()
