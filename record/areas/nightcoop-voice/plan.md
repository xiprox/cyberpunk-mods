# NightCoop Proximity Voice + Radio: plan

Installed: the toggle build after 0.10.0 on the user's PC since 2026-11-17, reporting 0.10.0 as test builds do, on protocol 7, with 368 tests passing with audio devices.
The crew: in the 2026-11-19 session, Bleack's and Bossun's `NightCoopVoice.dll` matched the user's by hash (their `nightcoop-mods.txt`).
Not yet checked in the game:

- The toggle with its hold, the co-op menu item, the 250 ms tail, and hearing a close partner twice, in the air and on the radio, while their radio mic is on ([log](log.md), 2026-11-17, "The radio mic is a switch again, and nothing else turns it on").
- 0.8.2's murmur from a shut car ([log](log.md), 2026-11-14, "A shut car lets a murmur through").
- All of 0.8.0's car gaps and seated heads, and whether a NightCoop partner's body reads its head ([log](log.md), 2026-11-13, "Car windows, doors and roofs let voices through", says what to listen for).
- 0.7.6's quieter own echo ([log](log.md), 2026-11-10, "Your own echo a touch quieter").
- 0.7.3's softer bend for distance ([log](log.md), 2026-11-09, "A softer bend for distance").
- 0.7.2's link to Headset's version 2 interface ([log](log.md), 2026-11-08, "The radio no longer puts the headset on").
- 0.7.1's fade from 40 to 50 m ([log](log.md), 2026-11-08, "Voices now carry to 50 m").
- 0.7.0's link to Headset ([log](log.md), 2026-11-08, "0.7.0, the headset moves to its own mod").
- All of 0.5.0's Relay ([log](log.md), 2026-11-07, "0.5.0, the Relay as built", says what to look for).
- 0.4.5 as a whole, the build that removed solo mode ([log](log.md), 2026-11-05, "Solo mode came and went; the tuning file stays for now"); the log lists none of its other changes.
- Partners' reverb and echoes, last heard on 0.4.0.
- Partners' rooms, corners, and doors, by ear.
- On the user's own voice since the room-measure fixes: the open street, alley, mattress alcove, ramp recess, tunnel, and soft materials ([log](log.md), 2026-11-04 to 05, "The room measure was wrong in most places that aren't rooms").
- Whether voices at 10-30 m are too quiet.
- Whispering.
- Car muffling timing, and radio grit and level.

## Next

- Once levels are settled by ear, put them in the constants and remove `LiveTuning` and `ReadLiveTuning` ([log](log.md), 2026-11-05, "Solo mode came and went; the tuning file stays for now").
- Before publishing, ask the NightCoop team about the direct links, which the SDK's `SECURITY.md` bars ([log](log.md), 2026-11-07, "A Relay fallback, for sharing with the community").
