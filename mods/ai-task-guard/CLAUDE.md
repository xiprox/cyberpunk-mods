# AI Task Guard

A RED4ext plugin that keeps an AI behavior task alive while the game calls one of its script functions, against the crash after NightCoop pairs a guest's NPC twice; [README.md](README.md) says what it does, its [log](../../record/areas/ai-task-guard/log.md) why, and its [plan](../../record/areas/ai-task-guard/plan.md) where it stands.

## Building and installing

```bash
cmake --build build --config Release --target AITaskGuard -- /m /v:minimal /nologo
```

```bash
cmake --install build --config Release --prefix build/stage
```

- While the game runs, never install. Install by copying `build/stage` over the game folder, then compare file hashes.
- Read its log first for anything in the game: `red4ext/logs/AITaskGuard-*.log`, with "guarding N of 2", every "kept … alive" and every "skipped …".

## In the code

- Each `Target` in `src/main.cpp` holds an address library hash and two offsets read in the 2.5 exe; after a game patch, check them with the exe's disassembly before changing anything, because `Verify` leaves a helper alone when they don't match.
- `GameGuardsCall` mirrors the game's guard at `exe+0x1b9278`; acting on a static or const function would treat a non-object as an object, so keep the two in step.
- `Probe` runs under SEH and may hold only plain values: MSVC refuses `__try` in a function with objects that need unwinding.

## Commits

Conventional Commits, scope `guard`, one change per commit inside this folder.
Claude commits only when asked, and proposes every commit's title and description first.
