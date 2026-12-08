# World saves and player profiles

Two separate kinds of saved data, both written only by the server:

| | World save | Player profile |
|---|---|---|
| Belongs to | one prison (one `--world`) | one player, everywhere |
| File | `user://saves/<world>.json` | `user://player_profiles/<identity>.json` |
| Code | `scripts/persistence/world_save.gd` | `scripts/persistence/profile_store.gd`, `profiles.gd` |
| Version field | `save_version` (now 3) | `profile_version` (now 3) |
| Holds | the clock, NPCs, their relationships and memories (of NPCs and of players), the duty board and counts, incident reports, disciplinary records, which player has which cell; plus one **stash file** per player (`user://saves/<world>.stashes/<identity>.json`) | identity, names used, first/last seen, sessions, play time, worlds visited, **the backpack**, the raid marker and raid log, the realm |

**Rule:** if it should follow a player to another prison (their backpack; money, unlocks, career
progress later), it goes in the profile. If it's about this prison (an NPC's grudge, a write-up, a
cell, the cell stash), it goes with the world. The world save refers to players only by identity.

Since Milestone 8 a player's lease (below) protects both their profile and their stash files:
only the server holding it writes either.

Both are written with the same crash-safe method (`safe_json.gd`): write a `.tmp`, keep the old
file as `.bak`, swap, then delete the `.bak`. Loading falls back to the `.bak`.

## World lock (one server per world)
Only one server process may run a world at a time (`scripts/persistence/world_lock.gd`). Before a
server (dedicated or host) starts a world it takes `user://saves/<world>.lock/`, a folder holding
`owner.json` (pid, machine, program, process start time, world, mode, port, start time). The folder
is built complete under a temporary name and renamed into place, so exactly one server gets it.
- A second server on the same world is **refused** ("the world is already running on this
  computer ..."): a dedicated server exits with code 1, a host goes back to the menu. Other worlds
  run alongside as before.
- A lock is taken over **only** when its owner is certainly gone: same machine, and its process has
  stopped (or its pid now belongs to another program: on Linux the process start time is compared,
  on Windows the program name). Anything uncertain (another computer, an unreadable lock, a process
  check that can't tell) refuses, and the message names the folder to delete once you're sure no
  server is running. A running server, even a frozen one, is never mistaken for a stopped one.
- Released when the server stops normally (it quits, its window is closed, the host leaves). A
  crashed server (or Ctrl+C, which isn't a clean stop for Godot) leaves it; the next server on that
  world sees the process is gone and takes it over.
- `scripts/persistence/process_check.gd` does the process check (`/proc` on Linux, `tasklist` on
  Windows; Godot's own `OS.is_process_running()` only knows processes the game started).

## Player identity
Each copy of the game keeps a random key in `user://profiles/<profile>.key` (the `--player=NAME`
option picks the profile; default `player`). When joining, it sends the key; the server makes the
identity `player-` + the first 16 hex digits of the key's SHA-256, and never stores or shows the key.
- Same key → same identity on any server, after any restart.
- A key already in use on that server: the server first checks whether the connection using it is
  still there (it asks it to answer, and every client sends a heartbeat each second):
  - **no answer within 4 s** (the old game crashed or lost its network, and ENet hasn't timed it out
    yet, which takes 5–30 s): the old connection is **retired** (it leaves as if disconnected: its
    profile is saved and its lease released; it's disconnected and anything it still sends is
    ignored) and the new connection gets the player's own identity, profile, backpack and stash;
  - **an answer** (two games really running with one key): the new one gets a session-only identity
    (`session-<run>-<n>`) with **no profile**, as before, so two games never write one profile.
  The code is `_resolve_duplicate` and `_retire` in `network.gd`.
- Anyone with a copy of the key file *is* that player (no accounts yet).

## World save layout (save_version 3)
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
  "player_cells": { "<identity>": { "cell": "W3", "name": "Ann", "last_seen_unix": 0 } },  Milestone 8
  "migrations": [ { "from": 1, "to": 2, "by_game": "0.6.0", "at_unix": 0, "backup": "..." } ]
}
```
Version 1 is everything written by Milestones 2–5 (no `save_version` key). Version 2 guarantees the
`relationships`, `officer`, `reports` and `discipline` sections exist, and records migrations.
Version 3 (Milestone 8) adds `player_cells` (empty for an older save: players get a cell in the new
player wing when they next join). `--fresh` also moves the world's stash folder into `saves/backups`.

### Stash files (Milestone 8)
`user://saves/<world>.stashes/<identity>.json`:
`{"stash_version": 1, "identity", "world", "rev", "lease_epoch", "saved_at_unix", "stash": <container>}`.
One per player per world, written at once on every change (crash-safe), never by a server without
the player's lease. A damaged one, one from a newer game, or one naming another player or world is
never overwritten: that player's stash is closed for the session. See [INVENTORY.md](INVENTORY.md).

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

## Player profile layout (profile_version 3)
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
  "lease": { "server": "<run id>", "epoch": 3, "heartbeat_unix": 0 }   a copy for reading ({} when offline); the real lease is its own file
  "lease_epoch": 3,               the lease epoch of the server that last wrote this file
  "inventory": { "rev": 12, "backpack": <container, see INVENTORY.md> }    Milestone 8
  "raid": {} or { "raid_id", "server", "world", "instance", "epoch", "started_unix" }   Milestone 9: in a run
  "raid_log": [ { "raid_id", "outcome": "extracted"/"abandoned", "unix", "untold"? } ]   newest last, up to 20
  "realm": "local"                 Milestone 9: a profile from another realm is refused
}
```
Saved when the player joins (created on the first join), every 60 s while connected, when they
leave, when the server stops, and at once whenever their backpack changes. Version 1 (Milestones
6–7) is updated to 2 when its player joins: a copy goes to `player_profiles/backups/<identity>-v1-<time>.json`
and an empty backpack is added; nothing else changes. Version 2 (Milestone 8) is updated to 3 the same way
(a copy to `...-v2-<time>.json`): not in a raid, an empty raid log, realm `local`; the backpack is unchanged.

**Raids (Milestone 9).** Deploying writes the raid marker (the backpack isn't touched). Extracting writes the
carried items as the backpack, clears the marker and adds a `raid_log` entry in **one** guarded, crash-safe
write; so does abandoning a run (the backpack stays as it was). A profile that loads with a marker for a raid
this server isn't holding for them (the server that ran it stopped or crashed) is abandoned on the spot. An
entry abandoned while the player was away is marked `untold` until they've been told. See
[INSTANCES.md](INSTANCES.md#raids-milestone-9). A profile from a newer game, a damaged one, or one whose
`identity` doesn't match its file name is **never written**: the player plays that session without
a profile and the server logs why.

## Leases (Milestone 8)
A player's saved data (profile, backpack, stashes) may only be changed by **one server at a time**.
`scripts/persistence/leases.gd`, files in `user://player_profiles/leases/`:
- `<identity>.json`: `{"server": <run id>, "epoch", "world", "heartbeat_unix", "expires_unix"}`.
- `<identity>.lock/`: a folder that exists for a few milliseconds while a server reads or changes that
  lease or writes that player's data. Making a folder is atomic on Windows and Linux, so it's a
  mutex between server processes. One left by a crashed server is cleared after 10 s.

| When | What happens |
|---|---|
| A player joins | `admit()` takes their lease, with `epoch + 1`. If another server's lease hasn't expired, they're **refused**: "this character is in play on another server ... you can join in N s". |
| Every 15 s | the lease is renewed (expires 60 s later). |
| Every save of their data | runs inside `guard()`: lock, check the lease is still this server run's and this epoch's and not expired, write, unlock. Otherwise **nothing is written**. |
| They leave / the server stops cleanly | the lease is released (Milestone 9: unless they left mid-raid, while their place is held for 3 minutes). |
| The server crashes | nothing releases it; it expires within 60 s, then any server can take it over (epoch + 1). |
| A server froze and lost its lease | its next renewal or save finds out: it writes nothing more for that player and disconnects them. |

Files also record the epoch that wrote them (`lease_epoch`); a profile written by a newer epoch than
ours pauses that player's inventory for the session.

Testing option: `--lease-seconds=N` (shorter leases). Tests: `tests/driver/m8_unit.gd` (simulated) and
`tests/scenarios/m8_leases.sh` (two real servers).

**Scope:** leases coordinate servers that share this machine's profile folder. Servers on other
machines have separate profile folders anyway (a player has a separate profile on each). A shared
profile service later would replace `profile_store.gd`, `stash_store.gd` and `leases.gd` with a
database and its transactions.

### Not in profiles yet (planned)
Money, CO locker, unlocks, escape fund, bigger backpacks. `profile_store.gd` is still the only place
that reads or writes profiles.
