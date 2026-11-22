# AI Task Guard

Adds a guard against a co-op crash in NightCoop sessions: a guest's game crashing about a second after NightCoop pairs one of the guest's NPCs with two of the host's NPCs at once.
The crash happens inside the NPC's AI, while it reacts to something nearby, such as your car driving past.

- **The NPC's AI task stays alive until it's done.** When the game runs a task of an NPC's AI, the plugin holds on to the task until the task returns, so the AI can't throw it away halfway.
- **A task that's already gone is skipped** instead of run.
- Each time it steps in, it writes a line to its log, so you can see whether it ever had to.

## What it needs

- Cyberpunk 2077 2.5
- RED4ext

## Installing and removing

1. Copy the `red4ext/plugins/AITaskGuard` folder into the game folder.
2. To remove it, delete that folder.

## What it works with

- **NightCoop:** made for it, and it changes nothing in NightCoop.
  Only guests need it, since the crash happens to the player whose NPC NightCoop pairs twice.
- **Other mods:** NightCoop doesn't hook the two game functions it guards, and another mod's hook on them still runs, since this plugin passes every call on except one on a task that's already gone.
- **A game patch:** if a patch changes those functions, the plugin leaves them alone and says so in its log.
- **Linux:** it's built with the C++ runtime inside, as Manual Shifting is, but nobody has run it on Proton yet.

## Known limits

- It stops the crash, not its cause: NightCoop still pairs the NPC twice, so for a second or two that NPC may jump between two spots.
- One of the crash's four shapes (a missing reference in the AI's reaction code) isn't covered.

## Bug reports

Send `red4ext/logs/AITaskGuard-*.log` with NightCoop's `nightcoop-crash.log`.
The first line says which build ran, and the second whether both guards are on.

## How it works

The game calls a script function of an object, such as an AI behavior task's `Activate` or `Deactivate`, through two helpers, `exe+0x1bad20` and `exe+0x7c5fe4`.
Each takes a guard on the object, calls `rtti::Function::CallFunction`, and then ends the guard by calling the object's virtual at `+0xF8`, but neither holds a reference to the object.
NightCoop's double pairing resets the NPC's behavior tree while the tree is running a task, so the task's last handle goes during the call, and the guard's end jumps through a freed vtable.
The plugin detours both helpers through RED4ext and, around each guarded call, takes a strong reference with the game's own compare-and-swap rule, so the object outlives the call and is freed afterwards by the game's delete.
[The log in record/areas/ai-task-guard](../../record/areas/ai-task-guard/log.md) has the evidence.

## Building

```bash
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
```

```bash
cmake --build build --config Release --target AITaskGuard -- /m /v:minimal /nologo
```

```bash
cmake --install build --config Release --prefix build/stage
```

The crew gets it through Choom Collector's Mods tab, which shares `red4ext/plugins/AITaskGuard` as a mod.
