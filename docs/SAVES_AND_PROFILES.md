# World saves and player profiles

Two separate kinds of saved data, both written only by the server:

| | World save | Player profile |
|---|---|---|
| Belongs to | one prison (one `--world`) | one player, everywhere |
| File | `user://saves/<world>.json` | `user://player_profiles/<identity>.json` |
| Code | `scripts/persistence/world_save.gd` | `scripts/persistence/profile_store.gd`, `profiles.gd` |
| Version field | `save_version` (now 2) | `profile_version` (now 1) |
| Holds | the clock, NPCs, their relationships and memories (of NPCs and of players), the duty board and counts, incident reports, disciplinary records | identity, names used, first/last seen, sessions, play time, worlds visited, lease |

**Rule:** if it should follow a player to another prison (money, stash, unlocks, career progress,
later), it goes in the profile. If it's about what happened in this prison (an NPC's grudge, a
write-up, a cell), it goes in the world save. The world save refers to players only by identity.

Both are written with the same crash-safe method (`safe_json.gd`): write a `.tmp`, keep the old
file as `.bak`, swap, then delete the `.bak`. Loading falls back to the `.bak`.

## Player identity
Each copy of the game keeps a random key in `user://profiles/<profile>.key` (the `--player=NAME`
option picks the profile; default `player`). When joining, it sends the key; the server makes the
identity `player-` + the first 16 hex digits of the key's SHA-256, and never stores or shows the key.
- Same key → same identity on any server, after any restart.
- A key already in use on that server → a session-only identity (`session-<run>-<n>`), which has
  **no profile**, so two games can never write one profile at the same time on one server.
- Anyone with a copy of the key file *is* that player (no accounts yet).

## World save layout (save_version 2)
```
{
  "format": 1,                    file envelope (unchanged since Milestone 2)
  "save_version": 2,              data layout
  "game_version": "0.6.0",        the game that wrote it
  "data_fingerprint": "...",      starting roster + schedule it was made with
  "saved_at_unix": 0,
  "clock_minutes": 436.9,         prison time since Day 1 00:00
  "npcs": { "<npc id>": { activity, position, memories, reputation, ... } },
  "relationships": { "<a>|<b>": [affinity, respect] },     changes from the starting values
  "officer":    { "board": {...}, "counts": [...] },       Milestone 4
  "reports":    { "list": [...], "next": 3 },              Milestone 4
  "discipline": { "records": { "<npc:id or identity>": {...} }, "next": 5 },   Milestone 5
  "migrations": [ { "from": 1, "to": 2, "by_game": "0.6.0", "at_unix": 0, "backup": "..." } ]
}
```
Version 1 is everything written by Milestones 2–5 (no `save_version` key). Version 2 guarantees the
`relationships`, `officer`, `reports` and `discipline` sections exist, and records migrations.

## Loading a world, and migration
`WorldSave.load_world()` decides, `npc_director.gd` acts on it:

| The save is | What happens |
|---|---|
| missing | a new world starts |
| the current version | it loads |
| an older version | a copy goes to `saves/backups/<world>-v<old>-<time>.json`, the migrations run **in memory**, the world loads and says `Updated from save version 1 to 2`; the file is rewritten in the new version at the next save |
| from a newer game | **refused**: not loaded, not written, the reason printed; a dedicated server exits with code 1, a host returns to the menu with the reason |
| damaged (not JSON, or a different `format`), with no readable `.bak` | **refused**, untouched |
| older, but its migration fails | **refused**, untouched (the backup copy is there too) |
| damaged, but its `.bak` is fine | the `.bak` loads |

Nothing is ever silently discarded: a refused world can be fixed by hand, restored from a backup,
or loaded by a newer game. `--fresh` **moves** the old save to `saves/backups/<world>-replaced-<time>.json`.

### Adding a new save version
1. Bump `SAVE_VERSION` in `world_save.gd`.
2. Write `_migrate_N_to_N1(data) -> String` (change `data` in place; return "" or the problem) and
   add its case to `_migrate()`.
3. Copy a save made by the previous game into `tests/fixtures/saves/` and add it to `m6_saves.sh`.
4. Run `tests/run_all.sh quick`.

## Player profile layout (profile_version 1)
```
{
  "profile_version": 1,
  "identity": "player-628e440fd7341b25",
  "created_unix": 0, "last_seen_unix": 0,
  "names": ["Dex"],               most recent first, up to 5
  "last_role": "inmate",
  "sessions": 3,                  times they joined a server
  "play_seconds": 1234,
  "worlds": { "main": 0 },        world -> last time there
  "lease": { "server": "<run id>", "heartbeat_unix": 0 }   who has them online right now ({} when offline)
}
```
Saved when the player joins (created on the first join), every 60 s while connected, when they
leave and when the server stops. A profile from a newer game, a damaged one, or one whose
`identity` doesn't match its file name is **never written**: the player plays that session without
a profile and the server logs why.

### Not in profiles yet (planned)
Money, stash, CO locker, unlocks, escape fund. Before they're added:
- **The lease must be enforced.** A server must refuse a player whose profile has a fresh lease from
  another server run, so items can't be changed in two places at once (duplication).
- Items need unique ids and moves between profile and world must be one write (or one step that can
  be repeated safely), so a crash can't lose or duplicate them.
- `profile_store.gd` is the only place that reads or writes profiles: a shared service later
  replaces it without changing anything else.
