# Milestone 9 implementation plan: First Scavenging Raid

Status: **plan only, not approved, nothing implemented.** Written against `main` at `7b0e621`
(Milestone 8). Milestone 8 has not been play-tested by the owner yet; that comes first (see §2).

Contents
1. Summary
2. Before M9 starts: what must happen first
3. Decisions the owner needs to make
4. What exists today (inspection)
5. Proposed architecture
6. Data structures and persistence
7. Multiplayer synchronisation
8. Duplication and crash prevention
9. Files to change and files to add
10. Implementation steps with acceptance criteria
11. Tests
12. Performance risks
13. Windows build considerations
14. M7 and M8 weaknesses found
15. The first coding task

---

## 1. Summary

M9 turns the M7 test area into a real raid: each new instance gets fresh, server-generated loot in
shared containers and on the floor. Everyone in that instance sees the same loot, and other
instances have their own. Players pick loot up into their backpack *for the raid*, and it becomes
theirs for keeping only when they **extract** at one of several exits. Instances still hold 20,
accept late joiners, have no timer and close when empty.

The central idea that keeps this safe:

> **During a raid, nothing about the player's items is written to disk.** The profile keeps the
> backpack exactly as it was at deployment, plus a small "in a raid" marker. The raid's changes
> live only in the server's memory (a *raid carry*). **Extraction is one crash-safe write of one file**
> (the profile): new backpack + marker cleared + raid id recorded as extracted.

Because extraction touches one file, it needs no journal. A crash before that write means the raid
never happened (loot lost, nothing duplicated). A crash after it means the extraction happened. A
second extraction of the same raid is refused by the recorded raid id. Every write stays inside
the existing player lease.

---

## 2. Before M9 starts: what must happen first

1. **The owner plays M8 (0.8.0) and approves it.** M9 builds directly on the backpack, the lease
   and the profile format. A change requested after testing M8 is far cheaper before M9 than after.
2. **The owner answers the decisions in §3** (D1–D8). The plan below assumes the recommended
   answer each time; a different answer changes steps S4, S8 and S9.
3. **Fix the pre-M9 items in §14 marked "before M9"** (P1–P3). They're small, and each one otherwise
   becomes a duplication or lost-item path once raids carry loot.

---

## 3. Decisions the owner needs to make

Each has a recommendation; none can be guessed safely.

| # | Question | Options | Recommendation |
|---|---|---|---|
| D1 | What goes into a raid with the player? | (a) their backpack (risked; later lost on death, ARC Raiders-style); (b) an empty raid bag, backpack stays home | **(a) the backpack goes in.** It matches the design (death drops everything carried). On deploy the profile keeps the pre-raid backpack untouched; the raid works on an in-memory copy. |
| D2 | A player disconnects mid-raid | (a) raid abandoned: back to the pre-raid backpack, raid loot lost; (b) their carry drops as a lootable bag (like death); (c) a reconnect window: their character stays (invisible, out of play) for N minutes and they can rejoin the same instance with their carry; after that, (a) | **(c) with a 3-minute window, then (a).** (b) is unfair to network drops while there's no death system yet. When death exists (later milestone), "window expires" becomes "drop the bag". |
| D3 | The server crashes mid-raid | follows from D1/D2: profile still holds the pre-raid backpack and the marker | **Raid treated as abandoned:** pre-raid backpack kept, raid loot lost, nothing duplicated. Logged, and the player is told on their next join. |
| D4 | **Items moving between worlds.** M8 put the backpack in the account-wide profile (as the M8 brief required), so today a player can carry items from world `prototype` to world `prototype2` on the same machine and stash them there. The M9 brief says to prevent transfers between unrelated worlds. | (a) accept: all worlds on one machine are one "realm", the backpack is account-wide in it; (b) make the backpack per world (reverses M8's rule); (c) add a **realm id**: each world belongs to a realm, profiles and items record their realm, and a server only accepts a backpack from its own realm | **(c), with every world defaulting to realm `local` for now**, so nothing changes until a second realm exists. Raid loot can only reach the backpack of a player whose lease is held by the server that generated it, so raids themselves can't leak items. |
| D5 | How extraction is triggered | instant on entering the zone; press E; hold E for N seconds | **Stand in the zone and hold E for 3 s** (cancelled by leaving the zone). Prevents accidental extraction, gives a clear moment for the single save. |
| D6 | Can players put items into raid containers or drop them? | yes; no | **No, take only, in M9.** Putting items down is trading between players through the world (out of scope) and doubles the duplication surface. Comes with death drops later. |
| D7 | Players with no saved inventory (a session-only identity: same player key twice) | may deploy without looting; can't deploy | **Can't deploy**, with a clear message. |
| D8 | Does an instance stay open while a disconnected player is in their reconnect window? | yes; no | **Yes:** "closes when everyone has left or died". A player in their window hasn't left yet. |

---

## 4. What exists today (inspection)

### Instances (M7): `scripts/raid/instance_manager.gd`, `raid_instance.gd`, `deploy_point.gd`
- One server process hosts the prison (space 0) and up to 8 instances (`MAX_INSTANCES`), each a copy
  of `scenes/raid/raid_test.tscn` placed in its own slot from x = 1000 (`_create_instance`, line 182).
- `player.space` (replicated) says where each player is; `place_in_space` (player.gd:83) moves them.
- Isolation is at the network level: every player, NPC and instance synchroniser has a visibility
  filter, re-applied **per peer** by `refresh_visibility` (line 265). That per-peer loop matters:
  Godot's all-peers update never removes a node (found and fixed in M7).
- Join, create and return requests are checked on the server (`_at_deploy_point`, `near_exit`,
  capacity, `_rate_ok`). `_transfer` (line 203) does every move; `_close_if_empty` (line 236) frees an
  empty instance; `_on_departed` (line 246) removes a disconnected member.
- A raid map has `StartPoints/`, **one** `Extraction` node (`raid_instance.gd:42`), an
  `InstanceSync` (instance_id, player_count, position) and plain StaticBody boxes (instant collision).
  It's generated by `tools/map/gen_raid_test.py`.
- Instance ids count from 1 **per server run**, so they aren't unique across restarts.

### Items and inventory (M8): `scripts/items/*`, `data/items/items.json`
- `item_db.gd`: definitions from JSON; `new_uid()` makes globally unique stack ids (time, counter,
  48 random bits). The JSON is part of the join fingerprint (`game_data.gd`).
- `inventory.gd`: pure, copy-on-write container rules: `move`, `quick_move`, `add`, `take`,
  `audit` (validity + no uid twice), `totals` (conservation). Reusable as-is for raid containers.
- `inventory_service.gd` (`Simulation/Inventory`): RPCs with request numbers (replay protection),
  rate limit, uid-and-slot checks, stash location checks, then `_apply` (line 385): audit,
  conservation check, then save, then go live. Container "bp" always resolves to the **profile**
  backpack (`_container`, line 368).
- Today a player **in a raid** can still rearrange their backpack, and each change is written to
  the profile at once. That's harmless in M8 but must change in M9 (step S4).

### Persistence and leases (M6/M8): `scripts/persistence/*`
- Profiles (version 2) hold the backpack; stash files are per world per player; both are crash-safe
  (`safe_json.gd`: tmp, bak, rename).
- `leases.gd`: one server at a time per player (lock folder + epoch + 60 s expiry, renewed every
  15 s, dead local server processes taken over at once). Every write goes through `Leases.guard`.
- `inventory_journal.gd`: makes the two-file backpack↔stash move all-or-nothing. It only knows
  "profile + one stash"; M9 extraction is designed so it **doesn't need** the journal (one file).
- `profiles.gd`: loads on join (with journal recovery), saves every 60 s and on leave, and
  **releases the lease on `player_departed`** (line 212). It's connected before the instance manager
  and inventory service, so it runs first. That ordering matters for D2 (see S9).

### Networking (M1+): `scripts/network/network.gd`
- Server-authoritative; clients send inputs and requests. `_register` checks version and data
  fingerprint, then takes the lease (`Profiles.admit`, line 205).
- **The same player key connecting while its old connection still exists gets a session-only
  identity** (`_identity_for`). ENet takes 5–30 s to notice a dead client, so a player reconnecting
  quickly after a drop gets no saved inventory (see P1).

### Map
- The prison map (`tools/map/gen_world.py` → `scenes/world/test_yard.tscn`) has the deployment
  hatch (17.9, 0, 11), the supply shelf and the player wing. **M9 needs no prison map change.**
- Raid maps are separate scenes; changing or adding them doesn't touch the prison.

### Tests and build
- `tests/run_all.sh`: parse check, M4–M8 scenarios (real headless clients), unit test, lease and
  crash tests. Scenario tests use fixed ports 7861–7899 and must not run at the same time.
- Windows export: `export_presets.cfg`, one .exe with an embedded pack plus a console wrapper.
  **Godot only packs non-resource files listed in `include_filter`, which is `data/items/*.json`
  today**, so any new JSON data file must be added there or it silently won't exist in the .exe.

---

## 5. Proposed architecture

```
Prison (space 0)                 Instance #N (space N)                     Disk
----------------                 ---------------------                     ----
DeployPoint --deploy-->  RaidSessions (one per player in a raid) ----extract----> profile.json
                         - carry: copy of backpack at deploy                 (backpack + raid marker,
                         - raid_id, instance, deadline (if disconnected)      one crash-safe write)
                         RaidLoot (one per instance)
                         - containers {cid: container}, floor {pid: stack}
                         - generated from LootTables when the instance is created
                         Extraction points (2-3 per map)
```

New server-side pieces (all under the world, `Simulation/` or `Instances/`, so RPC paths match):

1. **`LootTables`** (`scripts/raid/loot_tables.gd`, static): reads `data/raids/loot_tables.json`;
   `roll(table_id, rng) -> [[def, qty], ...]`. Pure, unit-tested, seeded RNG.
2. **`RaidLoot`** (`scripts/raid/raid_loot.gd`): a node inside each instance. On the server it holds
   that instance's loot state: containers (each an M8 container from `inventory.gd`) and floor
   pickups. It generates everything once, in `_ready`, from the map's `LootSpots/` markers and a
   random seed (logged; `--loot-seed=N` for tests). It never touches disk.
3. **`RaidSessions`** (`scripts/raid/raid_sessions.gd`, `Simulation/RaidSessions`): one record per
   player in a raid: `{raid_id, identity, peer, instance, carry, deployed_unix, disconnected_until}`.
   It owns deploy (write the raid marker), extraction (the one write), abandon (clear the marker),
   and the reconnect window (D2), and it holds the player's lease for the whole raid.
4. **Inventory routing:** `inventory_service.gd` asks `RaidSessions` whether the player is in a raid.
   If so, "bp" means **the carry** (memory only, no disk write), stash and shelf are refused, and
   loot requests (`take from container`, `pick up`) are handled. Same checks, same `_apply`
   conservation and audit, different commit (memory instead of `commit_backpack`).
5. **Extraction points:** the raid map gets `Extractions/` (2–3 `Marker3D`s, each with a radius and
   a name). `raid_instance.gd` gets `extraction_at(pos) -> String` instead of `near_exit`.

### Flows

**Deploy** (hatch → instance): `instance_manager._request_create/_request_join` → check (D7: has
saved inventory; not already in a raid) → `RaidSessions.begin(peer, instance)`: guarded write of the
profile with `raid = {raid_id, server, world, instance, started_unix}` (the backpack isn't changed)
→ only if that succeeded, `_transfer` into the instance. `raid_id = "<server run id>-<instance id>-<peer>-<counter>"`.

**Pick up**: client asks `take(cid, slot, uid, qty)` or `pickup(pid)` → server checks: in this raid,
in range of that container or pickup, the uid is still there, the carry has room → `Inventory.move`
from the container to the carry (conservation and audit as in M8) → loot state updated →
broadcast the delta to that instance's members.

**Extract**: hold E in an extraction zone for 3 s (server measures the time; client only asks to
start and cancel) → `RaidSessions.extract(peer)`: guarded write of the profile with
`backpack = carry`, `inventory.rev + 1`, `raid = {}`, `raid_log` += raid_id → only on success:
discard the session, `_transfer` to the prison. If the write fails, the player stays in the raid
and is told.

**Leave without extracting** (only possible by disconnecting in M9): reconnect window (D2), then
abandon: guarded write `raid = {}` (backpack untouched = pre-raid), session discarded.

**Join (any server, any time)**: after journal recovery (M8), `Profiles` sees `raid` not empty:
- held by **this** server run and the session still exists (reconnect window): resume, and put the
  player back into their instance with their carry;
- anything else (server restarted or crashed, another server, window expired): abandoned (D3):
  clear the marker in a guarded write, keep the backpack, tell the player.

---

## 6. Data structures and persistence

### Loot tables: `data/raids/loot_tables.json` (new, part of the data fingerprint)
```json
{
  "tables": {
    "workbench": {"rolls": [2, 4], "entries": [["metal_scrap", 40, [2, 6]], ["electronics", 25, [1, 3]], ["basic_tool", 5, [1, 1]]]},
    "locker":    {"rolls": [1, 3], "entries": [["fabric", 35, [1, 4]], ["food_supplies", 30, [1, 2]], ["bandage", 25, [1, 2]]]},
    "floor":     {"rolls": [1, 1], "entries": [["metal_scrap", 60, [1, 3]], ["fabric", 40, [1, 2]]]}
  },
  "container_slots": {"workbench": 6, "locker": 8, "crate": 4}
}
```
Entries are `[item id, weight, [min qty, max qty]]`. Every item id must exist in `items.json`
(checked at load; a bad table stops a dedicated server with a clear error, like a bad world save).

### Raid map markers (`scenes/raid/*.tscn`, generated)
- `LootSpots/<name>` (`Marker3D`): `metadata/kind` (`container` or `floor`), `metadata/table`,
  `metadata/container` (workbench, locker or crate). About 25–40 spots per map.
- `Extractions/<name>` (`Marker3D`): `metadata/radius`, `metadata/label` ("Loading dock",
  "Boiler room hatch", "East gate"). 3 per map.

### Server memory (never written)
```
RaidLoot (per instance):
  seed: int
  containers: { "c07": {"kind": "locker", "pos": Vector3, "c": <inventory.gd container>, "searched_by": [identity...]} }
  floor:      { "p12": {"pos": Vector3, "stack": {"uid", "def", "qty"}} }
  seq: int    (bumped on every change; deltas carry it)

RaidSessions (per player in a raid):
  { identity: {"raid_id", "peer", "instance", "carry": <container>, "deployed_unix",
               "disconnected_until": 0 or unix time, "extracting": {"point", "since_msec"}} }
```

### Profile: version 2 → **3** (`profile_store.gd`, migration with backup as in M8)
```
"raid": {},                         {} when not in a raid; else {"raid_id", "server", "epoch", "world", "instance", "started_unix"}
"raid_log": ["<raid_id>", ...]      the last 20 raids that ended (extracted or abandoned), for idempotency and support
"realm": "local"                    (D4) the realm this profile's items belong to
```
The backpack on disk is **not written while `raid` is set**, except by extraction. `Profiles._save`
(the 60 s save) writes the in-memory profile, which still holds the pre-raid backpack: the carry is
a separate object, never stored in the profile dictionary.

### World save: no change needed for M9
The loot isn't persisted, and raids don't touch stashes. (The realm id for D4 goes into the world
save as `"realm": "local"` with a version 3 → 4 migration, only if the owner picks D4 (c).)

---

## 7. Multiplayer synchronisation

**Recommendation: RPC snapshots and deltas to the instance's members, not one
MultiplayerSynchronizer per container.**

Why not a synchroniser per container: child synchronisers of an instance node need their own
visibility filters (the instance's filter only covers `InstanceSync`'s spawn). Getting that wrong
sends updates to peers that don't have the node: errors, or worse, loot information leaking to other
instances. With 30–40 containers per instance it's also many objects re-evaluated by
`refresh_visibility` on every space change.

How it works instead:
- The **containers and pickup markers are part of the map** (visual nodes built from `LootSpots/`,
  identical on every peer), so no spawning is needed. Their *state* comes by RPC from `RaidLoot`:
  - `_loot_snapshot(seq, {cid: {"searched": bool, "empty": bool}}, {pid: [pos, def, qty]})` sent to
    one peer when they enter the instance (including late joiners) **after the client says it's
    ready** (same pattern as M8's `_clients_ready`: the instance node must exist on the client first).
  - `_loot_delta(seq, changes)` sent to **every member of that instance and nobody else**, using the
    server's member list (`instance_manager._instances[id].members`). A client that sees a gap in
    `seq` asks for a fresh snapshot.
- **Container contents are only sent to the player who opens it, while they're in range**
  (`_container_view(cid, container)`), and refreshed to everyone who has it open when it changes. This
  keeps traffic small and stops clients knowing every container's contents (no loot "wallhack").
- Instances never share anything: `RaidLoot` lives inside the instance node and only ever sends to
  that instance's members. Two instances have two `RaidLoot`s with different seeds.
- The carry is shown with the existing M8 view (`_view_for` in `inventory_service.gd`), where "bp"
  is the carry while in a raid.

---

## 8. Duplication and crash prevention

| Threat | How it's prevented | Tested by |
|---|---|---|
| Two players take the same item | The server is single-threaded; `take` names the uid and slot; `Inventory.move` refuses if it's gone. The first request wins, the second gets "already taken". | M9 real-client race test (two clients, same container, same frame) |
| A repeated or replayed pick-up request | M8 request numbers (must increase) + uid-and-slot check | forged-request test (as M8) |
| Loot appearing in two instances | Each `RaidLoot` is created inside its own instance node with fresh uids; nothing is shared | test: two instances, disjoint uid sets, different seeds |
| Crash mid-raid duplicates or loses brought items | Nothing is written during a raid; the profile still holds the pre-raid backpack | crash test: kill the server mid-raid; rejoin shows the pre-raid backpack and "raid abandoned" |
| Crash during extraction | Extraction is **one** `SafeJson.write` of the profile (tmp → bak → rename). A crash leaves either the old file (not extracted) or the new one (extracted). Never both, never neither. | crash points `extract_before_write`, `write_after_tmp:player_profiles`, `write_after_bak:player_profiles`, `extract_after_write` (CrashPoints, as M8) |
| Extracting the same raid twice (repeated request, reconnect, two servers) | The session is removed once the write succeeds; the write itself clears `raid` and appends `raid_id` to `raid_log`; extraction requires `profile.raid.raid_id == session.raid_id`; the lease means only one server can write | tests: double extract request; disconnect at the moment of extraction then rejoin; extract after reconnect |
| Reconnecting to get the pre-raid items back **and** keep the loot | A disconnected player's carry stays in the server's memory; the profile still says "in raid", so on rejoin they resume the same session or (window over) get only the pre-raid backpack. Never both. | reconnect test: pick up, drop the connection, rejoin within the window (carry back) and after it (pre-raid backpack, loot gone) |
| Joining another server during the reconnect window to use the pre-raid backpack there | The raiding server **keeps the lease** while the session exists (S9 changes `Profiles._on_departed` to not release it); the other server refuses ("in play on another server") | two-server test (as M8 leases) |
| Stale or frozen server extracts after losing the lease | Extraction runs inside `Leases.guard`; an expired or taken-over lease means no write, and the player is told | frozen-server test (as M8) |
| Using the M8 backpack/stash tools during a raid to write loot to disk | In a raid, "bp" resolves to the carry (memory) and stash/shelf are refused | test: try a stash move and a shelf hand-back from inside a raid |
| A malformed or edited loot table | Validated at load (every id exists, quantities ≤ max stack); a bad table refuses to start the server | unit test |
| Items from another world (D4) | Raid loot can only be committed by the server that made it, under the player's lease; realm check on load if D4 (c) | unit + two-world test |
| Cell stash affected | Raids never touch stashes; stash access is prison-only (M8) | M8 tests unchanged |

**Single-file extraction is the key choice.** The alternative (extracting into a separate raid file
and then into the profile) needs a two-file journal and gains nothing.

---

## 9. Files to change and files to add

### Change
| File | Why |
|---|---|
| `scripts/raid/instance_manager.gd` | deploy gating (D7, already-in-raid), call `RaidSessions.begin` before `_transfer`, extraction requests, close rule with reconnect windows (D8), raid ids unique across runs, put a resuming player back into their instance |
| `scripts/raid/raid_instance.gd` | several extraction points (`extraction_at`), loot spot list, hosts `RaidLoot` |
| `tools/map/gen_raid_test.py` (or a new generator) | loot spot markers, 3 extraction zones, container and pickup visuals; map stays separate from the prison |
| `scripts/items/inventory_service.gd` | route "bp" to the carry in a raid; refuse stash and shelf; loot requests (or delegate to a new `raid_loot_service`); view shows container contents |
| `scripts/persistence/profiles.gd` | don't release the lease on departure while a raid session exists; raid marker handling on join (resume or abandon); expose a guarded write for `RaidSessions` |
| `scripts/persistence/profile_store.gd` | version 3: `raid`, `raid_log`, `realm` (migration with backup) |
| `scripts/network/network.gd` | P1: a reconnecting key replaces a stale old connection instead of getting a session identity |
| `scripts/data/game_data.gd` | loot tables in the data fingerprint |
| `scenes/ui/hud.gd`, `scenes/ui/inventory_panel.gd` | container panel next to the carry, extraction prompt and 3 s progress, "raid abandoned" notice |
| `export_presets.cfg` | include `data/raids/*.json` (or widen to `data/*/*.json`) |
| `tests/driver/drive.gd`, `tests/run_all.sh`, `tests/README.md` | new test actions and suites |
| `project.godot` | version 0.9.0, input action for extraction if separate from E |
| `docs/INSTANCES.md`, `docs/INVENTORY.md`, `docs/SAVES_AND_PROFILES.md`, `README.md` | document it |

### Add
| File | What |
|---|---|
| `data/raids/loot_tables.json` | loot tables, container sizes |
| `scripts/raid/loot_tables.gd` | read and validate tables, seeded rolls |
| `scripts/raid/raid_loot.gd` | per-instance loot state, generation, take/pick-up, snapshots and deltas |
| `scripts/raid/raid_sessions.gd` | per-player raid session: carry, deploy, extract, abandon, reconnect window, lease holding |
| `scripts/raid/loot_container.gd` | the visual container (opened/empty look), built from a marker |
| `scripts/raid/extraction_point.gd` | the visual zone (light, sign, ring) |
| `scenes/ui/loot_panel.gd` (or a mode of `inventory_panel.gd`) | the container's slots beside the carry |
| `tests/driver/m9_unit.gd` | simulated: tables, rolls, take rules, extraction state machine |
| `tests/scenarios/m9_raid.sh` (+ checker) | real clients: shared loot, independent instances, races, late join, extraction |
| `tests/scenarios/m9_extract_crash.sh` | real servers killed at each extraction point |
| `tests/scenarios/m9_reconnect.sh` | disconnect/rejoin inside and after the window; second server during the window |
| `tests/visual/m9shots.sh` | screenshots |
| `docs/TESTING-M9.md` | owner's checklist |

---

## 10. Implementation steps with acceptance criteria

Each step is small, leaves the game playable, and ends with `tests/run_all.sh` passing.

**S0. Pre-work** (no gameplay change): the owner approves M8; record D1–D8; fix P1–P3 (§14).
*Accept:* decisions written into this file; P1–P3 have tests; full suite passes.

**S1. Loot tables (data only).** `data/raids/loot_tables.json`, `loot_tables.gd`, fingerprint,
export include filter, unit tests.
*Accept:* rolls are deterministic for a seed; every table validates; a broken table refuses to start
the server with a clear message; the exported pack contains the file (checked as in M8).

**S2. Raid map with loot spots and 3 extraction points.** Generator change only; the instance still
uses one exit in code. Containers and pickups are visual only.
*Accept:* map regenerates reproducibly; M7 tests still pass; screenshots show containers and three
lit exits; the prison map is byte-for-byte unchanged.

**S3. Multiple extraction points, no loot yet.** `extraction_at()`, hold-to-extract on the server
(D5), every exit returns the player to the prison, others stay.
*Accept:* real clients leave from each of the 3 exits; leaving early cancels; a player in the
zone for < 3 s doesn't leave; forged "extract" requests away from a zone are refused.

**S4. Raid sessions and the carry (no loot yet).** Profile version 3; deploy writes the marker; in a
raid "bp" is the carry (memory); extraction is the single write; stash and shelf refused in a raid;
crash mid-raid restores the pre-raid backpack.
*Accept:* M8 behaviour in the prison is unchanged (M8 suites pass); rearranging in a raid writes
nothing to disk until extraction; kill -9 mid-raid → rejoin shows the pre-raid backpack and "raid
abandoned"; crash points around extraction never duplicate or lose a stack; version 2 profiles
migrate with a backup.

**S5. Loot generation per instance (server only).** `RaidLoot` generates from the spots on
instance creation; a debug dump (test builds) lists containers and uids.
*Accept:* every instance gets fresh loot with a different seed; uids unique across instances; a
closed instance's loot is gone; generation takes < 5 ms per instance.

**S6. Loot sync.** Snapshot on entering (after "ready"), deltas to members only, container
contents only to the opener in range.
*Accept:* two clients in one instance see identical state; a client in another instance receives
nothing about it (checked from its own log); a late joiner gets the current state (already emptied
containers show empty).

**S7. Taking loot.** Take from containers, pick up from the floor, into the carry; carry-full
refusals; partial takes.
*Accept:* two clients racing for the same stack: exactly one gets it; totals across containers,
floor and carries are conserved; replayed and forged requests refused; full carry refuses
cleanly.

**S8. Extraction with loot.** The carry (with loot) becomes the backpack in one write; the player
returns to the prison; the others stay; idempotent.
*Accept:* extracted loot is in the backpack and survives a server restart; a second extraction
request does nothing; crash at each extraction point gives either before or after, never both; the
stash, other players and other instances are unaffected.

**S9. Disconnect and reconnect window (D2, D8).** Hold the lease and the session while
disconnected; resume on rejoin; abandon after the window; the instance stays open meanwhile.
P1 (reconnect key takeover) must be in place.
*Accept:* rejoin within 3 min puts the player back in the same instance with their carry; after it,
the pre-raid backpack and a notice; a second server refuses the player during the window; the
instance closes once the last window expires.

**S10. UI and polish.** Container panel next to the carry, extraction progress bar, exit labels,
loot sounds optional, owner checklist and screenshots.
*Accept:* screenshots of each screen; an untrained player can follow `TESTING-M9.md`.

**S11. Scale, Windows build, release.** 20 clients in one instance looting; 8 instances; export;
run the exported pack with a real server and client; docs; owner test.
*Accept:* 21-client test passes with loot (20 fit, 21st refused, late joiner gets the snapshot);
server CPU and bandwidth recorded; the .exe runs the raid end to end (owner).

---

## 11. Tests

**Simulated (unit, `m9_unit.gd`):** table validation and seeded rolls; generation fills spots and
makes unique uids; take/pick-up rules (gone, partial, full); extraction state machine (begin,
extract, abandon, resume, double extract); profile v2→v3 migration; raid-id uniqueness across runs.

**Real clients (headless, like M7/M8):**
- `m9_raid.sh`: 4 clients, 2 instances: shared state inside one, nothing across; a pick-up race;
  late join sees the current state; each of 3 exits; one player extracts while others stay; the
  last one out closes the instance; loot in the backpack after a server restart.
- `m9_reconnect.sh`: drop and rejoin inside the window, after the window, and a second server during it.
- `m9_extract_crash.sh`: real servers stopped dead (CrashPoints) before, during and after the
  extraction write, and mid-raid; every case checked for "exactly once or not at all".
- Forged requests: take from a container out of range or in another instance, replayed takes,
  extract away from a zone, stash and shelf from inside a raid.
- M7 capacity (21 clients) re-run with loot; host mode re-run.

**Everything older:** `run_all.sh` must still pass (M4–M8 unchanged).

**Visual (Xvfb):** containers closed/opened/empty, the container panel with the carry, extraction
progress, two players seeing the same emptied container.

Lessons from M8 to apply: wait for log lines instead of fixed sleeps; launch background servers
with `exec` so `kill` hits the game process; use a fresh player key per test; never run two
scenario suites at once (fixed ports).

---

## 12. Performance risks

| Risk | Expected size | Mitigation |
|---|---|---|
| Loot state per instance | ~40 containers × ≤ 8 stacks; 8 instances | trivial in memory |
| Snapshot on entering | ~40 container flags + ~20 floor items ≈ 2–3 KB | once per entry |
| Deltas with 20 players looting | a few small RPCs per pick-up to ≤ 20 members | members only, no per-frame sync |
| Range checks for 20 players × 40 spots | on request only, plus the 0.3 s view loop | already cheap in M8 |
| Visual containers and pickups | +40–60 meshes per raid map on clients | simple boxes; only that instance on the client |
| Extraction writes | one profile write per extraction (estimated a few ms to ~20 ms) | rare; inside the lease lock |
| Reconnect windows keep instances alive | ≤ 3 min per dropped player | bounded by `MAX_INSTANCES` |
| `refresh_visibility` cost | unchanged (no new synchronisers) | RPC approach in §7 |

Measure again with `tests/perf/m7_perf.sh` (extended with looting) at S11.

---

## 13. Windows build considerations

- **Add `data/raids/*.json` to the export include filter**, or change it to `data/*/*.json`. Then
  check the pack (`grep -a` for the path, as in M8) and run the exported pack with a real server
  and client. A missing data file isn't an export error; it only shows up as a broken game.
- `Leases.process_state` uses `tasklist` on Windows (untested there). If it misbehaves, a crashed
  server's players wait up to 60 s; it must never cause a takeover of a live server (it treats
  "unknown" as alive). The owner's first Windows test of 0.8.0 should confirm it (see P4).
- The reconnect window (D2) has to be explained in `HOW TO PLAY.txt`: closing a game window mid-raid
  now keeps your character in the raid for 3 minutes.
- New launchers for testing: a raid-only server option `--loot-seed=N` (testing) and a
  capacity-2 server, as for M7.

---

## 14. M7 and M8 weaknesses found

| # | Where | Problem | Severity | When to fix |
|---|---|---|---|---|
| P1 | `network.gd` `_identity_for` | A player reconnecting before the server notices their old connection died (5–30 s, ENet) gets a **session-only identity**: no saved inventory and no lease, while the dead connection still holds both. In M8 it's an inconvenience; with M9 reconnect windows it breaks resuming a raid. | High for M9 | **Before M9** (S0): if the same key connects while an old connection exists, end the old one (save, then hand over) instead of giving a session identity. Keep the session identity for two *live* windows (testing) by only replacing a connection that hasn't sent anything for, e.g., 5 s. |
| P2 | `profiles.gd` `_on_departed` | Releases the lease as soon as a player disconnects. Correct today; wrong once a raid session must outlive the connection. | High for M9 | In S9, by design (listed so it isn't missed). |
| P3 | World saves | Two server processes can run the **same world** at once on one machine; their world saves overwrite each other (NPC state, player cells). Stashes are safe (per-player leases), but it's a data-loss trap the owner could hit with the launchers. | Medium | **Before M9**: a world lock (same lock-folder technique as leases) so a second server refuses to start a world that's already running. |
| P4 | `leases.gd` `process_state` on Windows | Uses `tasklist`; untested on Windows. Safe if it fails (waits for expiry), but the "rejoin at once after a crash" promise depends on it. | Medium | Owner's 0.8.0 test (checklist step F); fix if it doesn't work. |
| P5 | Profiles, stashes | Files are written and renamed but not forced to disk (`fsync`), so a **power cut** (not a process crash) could lose the last writes. Godot has no fsync call. | Low | Document; revisit if a shared database replaces local files. |
| P6 | `leases.gd` | A damaged lease file blocks that player from joining until someone fixes it by hand (deliberately: nothing is guessed). | Low | Add a clear admin note or a repair command later. |
| P7 | Instance ids | Restart at 1 every server run, so "instance #1" isn't unique. | Low now | In S4 (raid ids include the server run id). |
| P8 | Old scenario tests (M4/M5/M7, and M8's `m8_inventory.sh`) | Timed with fixed sleeps, so they could fail on a slow or busy machine (they passed in every M8 run). The M8 lease and crash tests already wait for log lines instead. | Low | Convert to log waits when they next change. |
| P9 | `inventory_service.gd` | In a raid the backpack can still be rearranged and is saved at once. Harmless in M8 (no loot); must change before loot exists. | High for M9 | S4, by design. |

No M7 or M8 change is needed to keep 0.8.0 playable. None of these is a bug in M8's own scope; P1
and P3 should still be fixed before M9 so the raid work builds on solid ground.

---

## 15. The first coding task

After the owner approves M8 and answers D1–D8: **S0's P1 fix, the reconnect handover in
`network.gd`**, with a real-client test: a client is killed and a new one with the same key joins
within 3 s, and gets the same identity, profile, backpack and lease. It's small, it improves M8
straight away, and S9 depends on it.

The first M9 feature step after that is **S1 (loot tables)**: pure data and code with unit tests,
with no effect on gameplay until S5.
