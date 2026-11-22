# Vehicle Customizer

A mod for Cyberpunk 2077: an in-world mechanic shop where V buys a car or bike in a style and customizes its parts and paints, with wheels and add-ons from any car, and co-op partners see it on NightCoop.
Its area in the record holds [the experience it aims for](../../record/areas/vehicle-customizer/01-experience.md), [the garages that could become the shop](../../record/areas/vehicle-customizer/02-shops.md), [where things stand](../../record/areas/vehicle-customizer/plan.md), and [what we found and decided](../../record/areas/vehicle-customizer/log.md).

## How it works

The engine (`mod/r6/scripts/VehicleCustomizer`) puts a build on a car: a style, then layers of parts, paints, wheels, and add-ons, each an ID from a catalog generated from the game's own files.
The wrench and the paint tool change the part under the crosshair, and F7 opens a native panel beside the car for what they can't do (`Shop.reds`, `Screen.reds`), with Workshop, Garage, Style, Extra parts, Wheel fit, and Add-ons tabs.
The Workshop tab hands over the two tools and places the colour stand (`Stand.reds`).
In co-op, NightCoop's shared state carries one build per car, kept by its owners.

## Where things are

- `mod/` is the mod itself, laid out like the game folder: the engine, the catalogs, the shared wheel list, and the pools of copies (`r6/tweaks/vehiclecustomizer`, generated), and the twin looks (`archive/pc/mod/vehiclecustomizer/vehiclecustomizer.archive` and `.xl`, generated).
- `catalog/` makes the generated parts.
  `scan-paths.py`, then `parts.py`, list the game's vehicle files into `catalog/data/`, out of git.
  `make-catalogs.py` writes every car's and bike's catalog from the game's own vehicle records (dumped by a test run), those lists, and the game's files, with summaries in `catalog/out/`.
  `make-twins.py` builds the twin-look archive, with WolvenKit.
  They read the game's files with the repository's readers, `tools/rdar.py` and `tools/pkg.py`.
- `paint/` makes the shop's paints, in its scripts' numbered steps, from `list-parts.py` (0) and `extract.py` (1) to `make-paints.py` (4), which writes the paint archives and `shop-paints.yaml` into `mod/`.
  `make-palette-data.py` writes the paint tool's palette from `catalog/shop-palette.json`.
  What they read out of the game stays in `paint/cache/`, out of git.
- `tool-models/` makes the held tools: `make-tools.py` reads the Lexington's files out of the game, puts in the meshes from `blockout.py` (Blender, headless), and writes `vehiclecustomizer_tools.archive` and its `.xl` into `mod/`.
  What it reads and makes stays in `tool-models/work/`, out of git.
- `dev/` is the development harness, installed with the mod.
  Its CET window, "Vehicle Customizer (dev)", works the engine directly: style, paints, parts, wheels per axle with size, width, and rim paint, add-ons with coarse and fine moves, repair, rebuild, verify, and spawning or calling a pool copy.
  Its "Shop scouting" window visits the shop candidates, and `tools/capture-watcher.ps1` saves its pictures in `experiments/areas/vehicle-customizer/shop-scouting/captures/` at the repository's root.
  Only while a test run's flag is set, it also runs the test runner, a main-menu auto-continue, and a lock on saving.
- `test/` is the earlier in-game test (a CET window, TweakXL copies, a redscript service, and an ArchiveXL archive), superseded by `mod/` and out of the game.
  What was taken out of the game, logs included, is in `experiments/areas/vehicle-customizer/old-test/` at the repository's root, laid out like the game folder.
- The probes are in [experiments/areas/vehicle-customizer](../../experiments/areas/vehicle-customizer) at the repository's root.
  Its `game-files/run-all.ps1` runs every probe, the catalog's `scan-paths.py` and `parts.py` first, and saves dated output to `game-files/results/`; `sectors.py` and `garages.py` there read the world's sectors to find garages.

## Building and testing

Run these from `mods/vehicle-customizer`, with `python -I` for the Python, from the first step whose input changed.

1. After a game patch, list the game's vehicle files: `catalog/scan-paths.py`, then `catalog/parts.py`.
2. Make the catalogs: `catalog/make-catalogs.py`, then `catalog/make-twins.py`.
3. Make the paints: the `paint/` scripts in their numbered steps, then `paint/make-palette-data.py`.
4. Make the held tools: `tool-models/make-tools.py`.
5. Check the redscript of `mod/`, `dev/`, and `test/` beside the installed mods, without touching the game: `powershell -File ../../tools/check-scripts.ps1 -Mod vehicle-customizer`.
6. If the game is closed, install `mod/` and `dev/`: `powershell -File tools/install.ps1`, or `-ModOnly` without the dev harness.

`tools/run-autotest.ps1 -Job <job>` runs one test in the game with nobody at the PC, and keeps its report, pictures, and the game's logs in `dev/runs/`, out of git; a report the log cites is copied into the area's [results](../../record/areas/vehicle-customizer/results).
The main jobs are `suite` (the engine on a Hella pool copy, start to finish), `sweep` and `sweep_b` (every catalog in turn, with two sets of choices), `wheels`, `repair`, `persist_save` then `persist_check` (a build and a garage unlock through a quicksave and a restart), `prepare` (copy 1 built and called to V, the game left open for the user, with `-KeepGameOpen`), and `dump` (every vehicle record, for the catalog).
`tools/contact-sheet.ps1 -Run <run folder>` puts a run's close-ups on labeled sheets.

## How the crew gets it

The user installs, then shares three folders through Choom Collector's Mods tab: `r6/scripts/VehicleCustomizer`, `r6/tweaks/vehiclecustomizer`, and `archive/pc/mod/vehiclecustomizer`.
The dev harness isn't among them.
