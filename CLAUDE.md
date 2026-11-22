# Cyberpunk 2077 mods

Each folder in `mods/` is its own mod project. Before working on one, read its CLAUDE.md and README.md, and its plan and log in `record/areas/<mod>/`. This file holds what all of them share.
How everything is written, from a README to a commit message, and when to run the `doc-reviewer` agent, is in [.claude/rules/writing.md](.claude/rules/writing.md).

## Layout

- `mods/<mod>/` holds a mod's code, the tools that build, test, or install it, its `README.md`, and its `CLAUDE.md`.
  A new mod starts with a README without being asked: what it does for a player, and how it's built, installed, and shared with the crew.
  It gets a CLAUDE.md once it has rules of its own: its build and test commands, what must stay in step in its code, and its commit scopes.
  What this file says isn't repeated there.
- `record/` holds the plans, logs, design docs, decisions, references, and reports agents write, in the kinds [writing.md](.claude/rules/writing.md#kinds-of-document) describes, and [record/index.md](record/index.md) is the map.
  Keep its top level to `index.md`, `decisions/`, and `areas/`, so the areas don't bury the rest.
  Each mod has an area under its folder name, started with a `plan.md` and a `log.md` without being asked.
  Add a log entry for each finding, decision, and game test, and keep the plan's status current.
  When you add or move a document in `record/`, change its line in [record/index.md](record/index.md).
  Something several mods share gets an area of its own, such as `nightcoop`, when its first finding arrives.
  A mod idea that was scouted but not started is an area with a log and a plan that says so, and no folder in `mods/`; when the mod starts, its folder in `mods/` uses the area's name.
- `experiments/areas/<area>/` holds probes and prototypes, and their raw output, under the area's name in `record/`.
  A mod's code and build never read from `experiments/`: a script whose output the mod ships, or that its build needs, lives in the mod's folder, so a probe's shortcuts never ship.
- Where raw output goes is in [writing.md](.claude/rules/writing.md#plan-log-and-design): what a log entry cites is committed in its area's `results/`.
  Build output, zips, test-run pictures, recordings, and dumps of game files that no log entry cites stay on disk but out of git; the scouting pictures in `experiments/` are the exception.

## The game and the crew

- The game is in `C:\Program Files (x86)\Steam\steamapps\common\Cyberpunk 2077` (2.5, with Cyber Engine Tweaks, Codeware, TweakXL, ArchiveXL, RED4ext and NightCoop). Look game APIs up before using them: `<game>/tools/redmod/scripts`, and Codeware's `Scripts/Codeware.Global.reds`.
- The crew: `xip` is the user, on this PC. Bossun's log folder is `bossun` in Choom Collector, and `Bobson` or `bossun` in the old collector; his NightCoop name is `B`, and his clock is 7 h behind; he hosts from North America. Bleack runs Linux (CachyOS, GOG), clock 1 h ahead. Ecto plays some sessions, with the log folder `Ecto`.
- For anything in the game, read the logs first. The user's log collector is Choom Collector (`C:\Users\wayne\dev\tools\choom-collector`, a rewrite of CP77 Log Collector), which writes one folder per session with a folder per player inside: `C:\Users\wayne\Documents\Choom Collector Logs\<YYYY-MM-DD> <code>\<player>`. Logs from before the switch (2026-11-13) stay in the old app's `C:\Users\wayne\Documents\CP77 Collected Logs\<player>`, with no session level. In a player's folder, NightCoop's log is at `game\red4ext\plugins\NightCoop\nightcoop.log` and its crashes in `nightcoop-crash.log`.
- The crew gets mods through the collector's Mods tab: it shares folders only, from a fixed list of places, so an archive goes in a folder of its own inside `archive/pc/mod` (the game loads it from there). Don't change either collector's code unless plainly asked.

## While the game runs

- Never install while the game runs, and never close it without being asked. While the user is testing in the game, edit code only and wait for "install and restart".
- Running the game unattended needs the user's permission for that day. The game takes keys only while its window is in front, and the loading screen after a save waits for one, so an automated run needs the game in front after the save loads; the user keeps it there.
- After CET's Reload All Mods, NightCoop's hooks are gone until a restart, so restart before judging co-op behavior.

## Lessons that cost a crash or an evening

- **Redscript calls' results:** never index one (`f(x)[n]`) or pass one straight to an `Array*` function (`ArraySize(f(x))`, `ArrayFindFirst(f(x), …)`); put it in a local first. The script machine treats the argument as an address, which crashed the game (vehicle customizer, 2026-11-06).
- **Codeware natives:** don't pass a `script_ref` parameter straight to one. That corrupted the game's allocator and crashed all three players (NightCoop Voice 0.3.0).
- **NightCoop's SDK, game thread only:** call it only from `NightCoopSdk.ListenFrame` (every frame) and `Listen` (events). DelaySystem callbacks and a Codeware popup's clicks and refreshes aren't reliably on the game thread, and NightCoop refuses such calls as -2 (NotNow), logging "a mod called a game-thread function of the SDK from another thread". Before reading a -2 as "not now", look for that line. From anywhere else, queue the write for the next frame (vehicle customizer, 2026-11-07).
- **NightCoop's SDK, docs and protocol:** its docs are in `vendor/nightcoop-sdk/docs` (start with `concepts.md`), and `vendor/nightcoop-sdk/include/nightcoop_sdk.h` is the source of truth. Mod data passes only between players with the same protocol number, so raising it means everyone updates together.
- **Vehicles in NightCoop:** players' vehicles of one TweakDB record become one car in a session. That's why the vehicle customizer gives each player a copy of their own.

## Tools

- Parse Lua with `luajit -bl <file>` after changing it; only the game runs it.
- Run Python that reads game files with `-I`.
- WolvenKit 9.1.0 is at `H:\WolvenKit`, its command line at `H:\WolvenKit\Console\WolvenKit.CLI.exe`.
- `tools/` holds what more than one mod uses or what isn't about any one mod: `check-scripts.ps1 -Mod <mod>`, `ncre.py`, `fetch-red4ext-sdk.ps1`, the publishing tools `package-mod.ps1`, `nexus-page.py`, and `render-html.ps1` (README), and the game-file readers `rdar.py` (archives, with the game's own Oodle) and `pkg.py` (CR2W files and the packages cooked into them), which a script imports by putting `tools/` on `sys.path`.
  A mod's own tools stay in its `tools/` folder, and a tool moves here when a second mod needs it.
- `deps/` holds libraries the mods share, fetched and out of git; `vendor/` is third-party code that is in git. RED4ext.SDK is in `deps/`, pinned in `tools/fetch-red4ext-sdk.ps1`; raise the pin after a game patch that changes its types.

## The repo

- This folder is one git repo for all the mods, private on GitHub as `xiprox/cyberpunk-mods`. Claude commits and pushes only when asked, and proposes every commit's title and description first.
- The mods in `release-please-config.json` are released from here, as the README's "Releases" section says, and the `publish-mod` skill adds a mod to them.
  Outside that skill, don't edit `.release-please-manifest.json`, or a released mod's `version.txt` or `CHANGELOG.md`, by hand.
  Keep each commit to one mod: its folder in `mods/`, and its areas in `record/` and `experiments/`.
  release-please reads only the commits that touch a released mod's folder, so a commit to the record alone never reaches a changelog.
  Each mod's CLAUDE.md has its commit rules; changes to the repo itself, and to an area no mod owns, use the scope `repo`.
- Mods moved into `mods/` and the SDK into `vendor/` on 2026-11-08, and each mod's `RECORD.md` was split into its area's plan and log on 2026-11-22, so older log entries name the old paths.

## Compacting

- When the user says "let's compact", reply with the instructions for the compaction in one code block, saying what to keep, without the `/compact` itself, so they can copy and paste it.
