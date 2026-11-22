# Vehicle Customizer: plan

Installed: the build of 2026-11-11 on the user's PC, on co-op protocol 4, with the paint archive rebuilt on 2026-11-08 at 23:17.
The dev harness (`mods/vehicle-customizer/dev/`) is installed too.
The crew: in the 2026-11-19 session, Bleack's and Bossun's mod files matched the user's by hash, the scripts, archives, and tweaks alike (their `nightcoop-mods.txt`); protocol 4 needs everyone in a session on it.
Not yet checked in the game:

- The garage following ownership ([log](log.md), 2026-11-10, "The garage follows ownership (compiles; nothing tried in the game)").
- The game's own names, the parts the game repaints, and the wrench's Extra parts row ([log](log.md), 2026-11-08, "The game's own names, and every part the game repaints (compiles; nothing tried in the game)").
- Paint finishes ([log](log.md), 2026-11-08, "Paint finishes (compiles; nothing tried in the game)").
- F7 cut down to what the tools can't do, and the shared colour stand ([log](log.md), 2026-11-08, "F7 is what the tools can't do, and the colour stand is shared (compiles; nothing tried in the game)").
- By the user's eye, the paint pictures of the test runs ([log](log.md), 2026-11-08, "Paint at scale, far-away paint, and the tool's keys (test runs, pictures read by me, not yet by the user)").
- The wrench's screen in direct sun with the glass settings, whether its panel holds its size across fields of view, and partners seeing the tools in co-op ([log](log.md), 2026-11-08, "Our own held tools: a pistol hold, a real screen, a placeholder body (built, nothing seen in the game)", which lists the rest).
- The paint tool's screen ([log](log.md), 2026-11-08, "The paint tool (installed by the test runs of 19:18 and 19:20; passes its test, per-corner test to redo with the game in front)").
- How the wheels look from the front or back ([log](log.md), 2026-11-08, "A new rim or tire fits itself, then the player adjusts").
- What the rim and tire widths look like, and F7's Wheel fit tab ([log](log.md), 2026-11-07, "Rims and tires apart, every option on the part it changes").
- The add-ons on the wrench ([log](log.md), 2026-11-07, "The tool, first version: aim at a part, change it from a HUD panel").
- Whether the wrench and the paint tool never fire, since `Tool.reds` wraps `ShouldShoot` (same entry).
- The twin-look archive loading from its folder, `archive/pc/mod/vehiclecustomizer/` ([log](log.md), 2026-11-06, "A customization screen for the co-op test, and how the crew gets the mod").
- Whether a turned kit looks right ([log](log.md), 2026-11-06, "The engine runs in the game; what the self-running suite found").
- The four catalogs added on 2026-11-07, which no sweep sheet has: the Arch Nazare family, Johnny's Porsche, the Semimaru, and the Legatus.
- "Fresh from garage" bringing lost parts back, and how painted rims look up close ([log](log.md), 2026-11-06, "Wheels on every axle, and rim paint per axle").
- Co-op on the shared-state sync beyond the guest's join of 2026-11-10: late joiners, two owners of one car, and the screen's wording ([log](log.md), 2026-11-07, "Co-op sync on NightCoop's shared state: one build per car, kept by its owners, shared copies").

## Next

1. The first in-world shop, in place of F7's panel, as moment 1 of [01-experience.md](01-experience.md) describes: done when the user buys and customizes a car in it in the game.

A solid station for tools and colors will replace the wire-rack colour stand, designed with the user in a session of its own.

## Later

Nice to have, in no order (user, 2026-11-07):

- Part pictures rendered outside the game ([01-experience.md](01-experience.md)); the first step, the WolvenKit Blender add-on, needs the user's go-ahead to download.
- Boxes for every part, windows, mirrors, and lights included, from each look's whole component list; `experiments/areas/vehicle-customizer/tool/part-bounds.py` reads only the catalog's meshes.

After v1 (user, 2026-11-07):

- Keeping the Aerondight's CrystalCoat as part of the car.
- The cars whose entity files the generator couldn't find: the Porsche cabrio and the Delamain.
- Taking out the popup screen's setup switch.
