# AI Task Guard: log

What we found and decided while building AI Task Guard, newest entry first.
Paths in entries are from `mods/ai-task-guard/`, unless they start with `record/` or `experiments/`.

## 2026-11-22: The record moves into record/areas

Until this entry the log was `mods/ai-task-guard/RECORD.md`, and its first lines held the mod's status.
The status moved into [plan.md](plan.md), cut to what holds now, and the lines as they stood are kept here:

> Installed: nowhere on xip's PC since 2026-11-16 (0.1.0 stays in `build/stage`); Choom Collector's Mods tab had also put it on Bleack's and Bobson's, and whether xip's removal reached theirs is unverified.
> Not yet checked in the game: whether it ever prevents a crash; it skipped one freed task on Bleack's PC, which may not have crashed anyway (2026-11-17 entry), and the user chose on 2026-11-17 to leave it out until NightCoop fixes the double pairing.

## 2026-11-17: it skipped one freed task, on Bleack's PC

Building the NightCoop report turned up that the Mods tab had shared the plugin with Bleack and Bobson on 2026-11-16, which the entry below didn't know.
On Bleack's PC it logged "skipped AIbehaviorconditionScript.Activate: the object was already freed (script call by name, exe+0x1bad20; 1 so far)" at 23:42:21.352 (Bleack's clock), 1.0 s after NightCoop paired Bleack's npc 0x896e5f with net id 0x00536883 and then 0x00536885, and Bleack's game kept running past 23:47 (measured, Bleack's `aitaskguard-*.log` and NightCoop logs).
That shows the game calling a freed task right after a double pairing, but not that the plugin prevented a crash.
`Probe` calls an object freed when its vtable word lies outside every module or when its reference count is gone, and the log doesn't say which; with the vtable still intact, the game's call would have ended in a plain `ret` (read for the game's classes we checked) and no crash.
Bleack's 22 double pairings never crashed Bleack's game, against about 1 in 5 for xip and Ecto, so the user treats the plugin's effect as unknown (user, 2026-11-17).
Either way it's no fix, because xip's crash at `exe+0x196a7ec` the same evening came from the same trigger further into the tree.
Bobson's copy, on the host, logged nothing beyond loading; Bobson's three crashes that day were `exe+0x55f64f`, the first of them before the plugin reached him.
The report for NightCoop's author is in `Documents/CP77 Collected Logs/_reports/2026-11-16 one npc paired twice`.

## 2026-11-16: removed, because the same trigger crashed the game past it

The user asked whether the crashes of the evening were the same kind and, if so, to uninstall the plugin.
0.1.0 loaded in all 7 launches of 2026-11-16 ("guarding 2 of 2 script call helpers") and logged no "kept … alive" or "skipped" line, so it never stepped in (measured, xip's `aitaskguard-*.log`).
xip crashed 3 times that evening (measured, `nightcoop-crash.log` and the game's dumps):
- 22:54:44.033 at `exe+0x196a7ec`: the same trigger and path as shapes A to C, with a new crash point.
  NightCoop made xip's npc 0x896e5e "a puppet of net id 0x0053718e" at 22:54:42.851 and "of net id 0x00537194" at 22:54:43.015, and the dump's job frame holds entity 0x896e5e.
  The stack goes through `exe+0x1b974a`, `exe+0x1bafde` and `exe+0x7c5d25` like shape B, then `exe+0x1aaee5` into native behavior-tree nodes instead of the script call at `exe+0x1bad20`, so neither guarded helper is on it.
  The collected run log missed these last lines; NightCoop's `nightcoop-last-…-crash.log` has them.
- 23:07:14 and 23:35:17 at `exe+0x2fa84e6`, in another job with no AI event on the stack and no double pairing before it; xip had it once before, on 2026-10-28, so it predates this plugin.

So the double pairing frees more of the NPC's behavior tree than the script tasks the plugin guards, and guarding call sites one at a time can't keep up with where it lands next.
Removed; the fix has to come from NightCoop not pairing one NPC twice.

## 2026-11-15: the plugin, after finding what the +0x1b974a crash is

The user asked what crashed their game at 22:14:26 (xip, NightCoop 5a51ea59, 3 players, Bobson hosting) and whether NightCoop's part could be patched.
The game's own minidump (`AppData/Local/REDEngine/ReportQueue/<report>/Cyberpunk2077.dmp`, not collected by Choom Collector) gave the full stack, unwound with the exe's `.pdata`.

What the stack is (read in the exe, Cyberpunk 2077 2.5, 3.0.5813403; names from `bin/x64/cyberpunk2077_addresses.json`, the NightCoop SDK's `do-not-hook.md`, and the dump):
- A job worker processes queued events per entity (`exe+0x2a83728`, entity id in `rbx`).
- `exe+0x1a6b28`, the `AIHumanComponent`'s event entry (hash 269162020, "AI component event" in NightCoop's table, where NightCoop's hook is log-only and wasn't on the stack), hands a `senseStimuliEvent` to the behavior tree's listeners (`exe+0x1b9648`).
- A listener switches the tree's running branch (`exe+0x7c7030`): it deactivates the old branch, then activates the new one.
- Shape A crashes in the deactivation, in the cached script call `exe+0x7c5fe4` (a task's `Deactivate;ScriptExecutionContext`).
- Shapes B and C crash in the activation, in the script call by name `exe+0x1bad20`, reached from `exe+0x1a9eb0`, which takes the task's instance from the tree's per-node slot and creates it if the slot is empty.
  In two dumps (2026-11-11 22:47, 2026-11-15 22:14) the task is `SetPendingReactionBB.Activate`, whose script only sets `PuppetState.InPendingBehavior` (read in `cyberpunk/ai/Tasks/aiStatusEffectTask.script`).
- Both helpers take a guard (`exe+0x1b9278`) that holds no reference; its end calls the object's virtual at `+0xF8`, a plain `ret` for the game's classes.

What happened to the object (measured in the 2026-11-15 dump): the slot the task came from held a different handle than the object being called, so the tree replaced the node's instance during the call; the old object's only strong reference went, and it was freed.
Its vtable word pointed into the heap, the heap block held 0 at `+0xF8`, and the guard's end jumped to 0 (shape C).
In shape A (2026-11-11 22:38 dump) the object's vtable word was a heap pointer, `ref.instance` still pointed at itself, and `ref.refCount` was 0: destroyed.

What NightCoop does first (measured in NightCoop's logs, xip and Ecto): before every one of the 7 crashes through `exe+0x1b974a` with logs (xip 2026-11-11 22:38:00.840, 22:47:01.128, 23:07:43.839, 2026-11-15 22:14:26.250; Ecto 2026-11-11 23:08:20, 2026-11-13 21:16:25, 21:24:24), NightCoop made one of the guest's own NPCs the puppet of two different host NPCs 100 to 200 ms apart ("our own npc 0x8971c8 became a puppet of net id 0x00b8d158", then "… of net id 0x00b8d15e"), and the crash came 0.9 to 2.7 s later.
After the second pairing NightCoop drives the one body as both: both net ids get "high level -1 -> 5 on its PuppetState board" and an animation stream, and on 2026-11-11 22:38 both started a different workspot on it.
The NPC in the dump's job frame is that twice-paired NPC each time (entity ids 0x897b05, 0x8966ad, 0x897ac0, 0x8971c8).
Double pairings are rare: 21 in 18,011 pairings in all of xip's logs since 2026-10-28, and 16 in 6,324 in Ecto's; 5 of xip's 21 and 3 of Ecto's 16 were followed by a crash within 3 s.
NightCoop's matcher (NightCoop.dll `0x1803f5c20`, the one that logs "net id … of peer … matched our own npc …") gives a body up when another peer claims it, but nothing in its log text says it checks whether the body is already the puppet of another host NPC (read in NightCoop.dll, build 5a51ea59; unverified beyond the strings).
None of NightCoop's switches turns this pairing off (read in NightCoop.dll's switch names).

Which thread replaces the instance is unknown: NightCoop's game-thread pass and the AI job could overlap, or a listener could reset the tree inside the call.
The dump couldn't settle it, because the crash handler overwrote the stack below the crash.
The plugin doesn't depend on which: its strong reference is taken with a compare-and-swap before the call, so a release from either place leaves the object alive.

Decided: patch the game's side, since NightCoop is closed source and its double pairing is for its author to fix.
The plugin detours both helpers by address library hash (3224646252 and 1640969110), checks that each still calls `rtti::Function::CallFunction` (hash 3850641639) and ends the guard where the crashes were, and acts only where the game's guard does (flags without 0x2 or 0x2000).
Not covered: the fourth shape, `exe+0x2347fe` reading `0x10` (2026-11-11 23:07, also after a double pairing), and xip's 2026-11-12 20:45:23 crash in the job system at `exe+0x273588`, 1 s after a double pairing, whose link is unverified.
