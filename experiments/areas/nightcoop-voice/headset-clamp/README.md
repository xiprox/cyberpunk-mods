# Headset clamp on recordings

Two tools try a headset-style clamp on the game's sound, outside the game, for the headset idea in [NightCoop Voice's log](../../../../record/areas/nightcoop-voice/log.md), 2026-11-07, before Headset became a mod of its own.
They need Visual Studio and CMake 3.25 or newer, and run from this folder.

1. Build them:

   ```bash
   cmake -S . -B build
   ```

   ```bash
   cmake --build build --config Release
   ```

2. Record the game: `build/Release/record_game.exe` records what the default output plays into `recordings/`, one file per start.
   Page Up starts and stops it, with two rising beeps for recording and two falling ones for stopped, neither recorded, and while it runs the game doesn't get Page Up.
3. Clamp a recording: `build/Release/headset_clamp.exe <recording.wav>` writes `-limiter`, `-headset`, `-headset2`, and `-headset3` versions next to it, at the same level, to compare by ear.
   `--at <dB>` sets one clamp level for every recording.

The five recordings of 2026-11-07 are in `recordings/`, out of git.
