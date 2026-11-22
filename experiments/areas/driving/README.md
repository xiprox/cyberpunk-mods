# Reading Mafia's handling data

`mafia.py` reads the handling data out of an installed Mafia: Definitive Edition, for the Driving idea in [record/areas/driving](../../../record/areas/driving/plan.md).
It expects the game at `H:\SteamLibrary\steamapps\common\Mafia Definitive Edition` (the `MAFIA` constant).
It decompresses the game's archives with the game's own Oodle DLL, and writes JSON to `build/` beside it, which stays out of git.
What it read is in [mafia.md](../../../record/areas/driving/mafia.md).

1. Read every car's setup:

   ```bash
   python -I experiments/areas/driving/mafia.py cars
   ```

   It ends with `52 vehicles to …\build\mafia-cars.json`.
   The 11 `no setup found` lines before that are the bikes, boats, and other vehicles it can't read.
2. Read the tire tables:

   ```bash
   python -I experiments/areas/driving/mafia.py tires
   ```

   It prints `12 presets and 313 tire-by-surface rows to …\build\mafia-tires.json`.
3. After step 1, print a line per car:

   ```bash
   python -I experiments/areas/driving/mafia.py summary
   ```

To look into other data, `dump` writes every resource of one archive to a folder:

```bash
python -I experiments/areas/driving/mafia.py dump "H:\SteamLibrary\steamapps\common\Mafia Definitive Edition\sds_retail\tables\tables.sds" experiments/areas/driving/build/tables
```
