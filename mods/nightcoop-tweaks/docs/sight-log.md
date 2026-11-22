# sight.log

What each line of Sight trace's `sight.log` means.
[RECORD.md](../RECORD.md), 2026-11-18, says why the tweak exists and what it has found.

Each line starts with the wall clock to the millisecond, then `st=` and NightCoop's shared session clock in ms, which is the same on every machine and 0 out of a session, then a tag:

```text
22:54:27.877 st=9710619 BLIND   npc 'Character.bls_se_wraiths_grunt1_ranged1_pulsar_wa' entity 9014927, ...
```

"Sight" is three rays to a player's head, chest, and knees, against the collision groups "Static" and "Terrain", from each of the NPC's head (the highest of its targeting parts) and the weapon in its hand; an NPC with neither has them from its senses component, or 1.6 m over its feet.
The NPC sees as much as its best origin does, and the line gives each origin's rays: "BLOCKED (from its head BLOCKED: ...; from its weapon BLOCKED: ...)".
"BLOCKED" means no ray from any origin reaches the player in this game.
The leader of an NPC is the player whose game runs its senses and decides its shots; in every other game the NPC is a copy.

## Tags

| Tag | Written when |
|---|---|
| `LOAD`, `CLOSE` | The mod loads or unloads |
| `TEST` | Once a load: whether a ray down from the player hits the floor, and the game's `player.stealth` heights. "NO GROUP HIT THE FLOOR" means no `BLOCKED` in this run can be believed |
| `SDK` | NightCoop's answers about the session, the partners, and the shared clock change |
| `PROBLEM` | A part of the tweak failed; it's written once |
| `HIT` | A hit event on a player's body in this game, with the attacker, the attack, and whether the hit was forwarded |
| `HITWALL` | A `HIT` from a weapon's shot whose attacker had no sight of the body |
| `DAMAGE` | Our player lost health with no hit event, which is how NightCoop delivers a partner's forwarded hit, listed with the NPCs seen shooting within 150 m in the last 3 s, or, with none, the NPCs in combat facing us within 20° |
| `DMGWALL` | A `DAMAGE` where NPCs seen shooting faced us within 20° and none had sight of us |
| `FIRE` | A nearby NPC starts or stops shooting, with its target and its sight of it |
| `BLIND` | An NPC we lead shoots at a player it has no sight of |
| `SEES` | An NPC we lead senses a player as visible while it has no sight of them |
| `DETECT` | An NPC we lead, not yet fighting, raises its detection of a player it has no sight of |
| `KNOWS` | An NPC we lead holds a player's place within 1.5 m in its threats, unseen for 3 s, with no sight of them |
| `COPY` | A copy shoots while it faces us within 20° and has no sight of us |
| `PEER`, `PEERHIT` | A partner's NPC aimed at, fired at, sensed, or hit our body in their game: where they had us, where we were at that moment, and its sight |
| `LAGWALL` | A `PEER` where their NPC had sight of where they had us, and our walls block its eyes from where we were |
| `NOSIGHT` | A `PEER` where their NPC had no sight of us in their game either |
| `MARK`, `DUMP`, `STATE` | A player marked the moment: every NPC within 70 m, its state, and its sight of every player |
| `REPORT` | NightCoop's own `NightCoopSenses`, `NightCoopThreats`, `NightCoopDamageStatus`, and `NightCoopEnemyStatus`, after a `BLIND`, `SEES`, `KNOWS`, `HITWALL`, `DMGWALL`, or mark, at most every 10 s |
| `SUMMARY` | Every 10 s in a fight: counts, the round trip, and every player's place |

## Reading the senses

Each NPC is named with its weapon and whether that weapon pierces walls (its `TechPierceEnabled` stat), as the game's Tech weapons and Guns Redone Overhauled's Grad and Kolac sniper rifles do.

An NPC we lead adds what its senses and threat list say of the player:

- `visible`, `detection`, `unseen`: its senses' verdict, detection from 0 to 100, and seconds since it last saw the player ("never seen" when it hasn't).
- "the game's sight trace ends ... from the body": the game's own sight trace; 0.0 m means it reached the player.
- `threat: visible`, `accuracy`, `shared accuracy`, and the distances of "its place", "last known", and "shared" from where the player is: what its threat list holds.
  A place within a metre while `unseen` grows means something told it where the player is.

## Messages between players

The leader's game sends a partner its NPC's view of that partner's body on channel 2 of the mod's messages: when the NPC aims or fires at the body, or when a `BLIND`, `SEES`, `DETECT`, or `KNOWS` concerns it.
Views go unreliable, at most one fire or aim view per NPC and partner every 0.5 s; hits and marks go reliable.
Only partners with 0.3.0 or later send or read them.
