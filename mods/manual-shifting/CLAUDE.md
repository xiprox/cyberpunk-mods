# Manual Shifting

A manual gearbox, or an automatic with R, N and D, for the cars and bikes the player drives, as a RED4ext plugin hooking the game's gearbox and engine; [README.md](README.md) says what it does.
Its [plan](../../record/areas/manual-shifting/plan.md) says where it stands, and its [log](../../record/areas/manual-shifting/log.md) what we found and decided.

- The user approves a design before any building starts. Model the real thing: when the game's physics does something no real car would, find out why in the exe before changing anything.
- Say what went untested in the game. The tests check the drive model's rules, not how driving feels; only the user can judge that.
- Read the log first for anything in-game: the game's `red4ext/logs/ManualShifting-*.log`, with `patterns:`, `driving a car`, every shift, stall and refusal, and a `state:` line every 2 seconds.

## Building and installing

```bash
cmake --build build --config Release --target shifting_test ManualShifting -- /m /v:minimal /nologo
```

```bash
build/Release/shifting_test.exe
```

```bash
luajit -bl game/cet/init.lua
```

```bash
python -I tools/patterns.py check
```

```bash
powershell -File ../../tools/check-scripts.ps1 -Mod manual-shifting
```

```bash
cmake --install build --config Release --prefix build/stage
```

- While the user is testing in the game, edit code only, and build, test and install when they say so. Numbers can still change live through `tuning.ini` (README).
- While the game runs, never install, and never close it without being asked. Install by copying `build/stage` over the game folder, then compare file hashes.
- `tools/exe.py disasm` writes the exe's disassembly to `build/game.asm` (about 600 MB) for searching; `fn`, `range`, `where` and `xref` read parts of it straight from the exe.
- `tools/driving_keys.py` lists the keys the game's driving contexts use; check it before choosing a default key.

## In the code

- `src/game/patterns.hpp` is made and checked by `tools/patterns.py`: keep the two in step, the `{"Name", "BYTES"}` form `check` reads, and `Fn`'s order matching the first entries.
- Every offset is in `src/game/layout.hpp`, and each group has a witness pattern of the game's code that reads it. Adding an offset means adding or extending a witness in `tools/patterns.py`.
- `Tune` in `src/core/tuning.hpp` and the table in `tuning.cpp` are in the same order.
- The natives in `src/plugin/main.cpp`, their declarations in `game/scripts/ManualShiftingNative.reds`, and their calls in `game/cet/init.lua` ship together, and so do the two layouts (`kArrows` and `kWasd` against `LAYOUTS`).
- The hooks run on the vehicle's own update thread. Anything from the key thread or the CET side passes through atomics.
- The mod's shifts start only in `GearboxUpdateDetour`, where the game starts its own, before the torque step: a timed shift started from the RPM step crashed the game ([its log](../../record/areas/manual-shifting/log.md), 2026-11-14). Don't call `ChangeGear` anywhere else.
- `src/drive` knows nothing of the game, so `tools/shifting_test.cpp` can drive it; keep game memory in `src/plugin` and `src/game`.

## Commits

Conventional Commits, with a scope a player recognizes (`gearbox`, `clutch`, `stall`, `settings`, `hud`), never a file or a layer.
The title says what the player gets, not what the code does; the description says why, and what went unchecked in the game.
One change per commit, inside this folder. Claude commits only when asked, and proposes every commit's title and description first.
