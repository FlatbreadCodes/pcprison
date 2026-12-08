# Scavenging instances and raids (Milestones 7 and 9)

A *scavenging instance* (a "run") is a separate copy of a raid area that players enter
from the prison and leave through an extraction point. Milestone 7 built the instances
(movement, isolation, capacity); **Milestone 9 made them raids**: loot to search and pick
up, three extraction points with a 3-second hold, the carry saved only when you extract,
and a 3-minute window to reconnect. No combat, NPCs or timer in runs.

## For players
- **Deploy:** the service-tunnel hatch on the prison yard's east wall (lit, signposted). Stand at it and press **E**:
  a menu lists every running run with its players (`3/20`, `FULL`). Number keys join one; **N** starts a new one.
- **In a run:** a banner at the top says which run you're in, how many are inside, how full your backpack
  is, and the three extraction points with their distance and direction. The area ("the Old Workshops", a
  disused industrial wing, 64 × 48 m) has a workshop (machine hall), a laundry, a maintenance office, kitchen
  stores, a loading dock and a central corridor.
- **Loot:** containers (lockers, toolboxes, cabinets, crates, desk drawers, washers, shelf bins, cold stores,
  workbench drawers) have a small floating tag: **amber** not searched by you, **green** searched (still has
  items), **grey** empty. Stand next to one: `[E] Search ...`. A search takes 1–3 s (moving away stops it),
  then the container opens beside your backpack: click a stack to take it, **T** takes everything that fits.
  Items on the floor have a label: `[E] Pick up ...`.
- **Leave:** stand in one of the three extraction points (the green-lit **East gate**, the red **Loading dock
  shutter** on the dock, the **Laundry drain hatch**) and **hold E** for 3 s. Releasing E or stepping out
  cancels it. You arrive back in front of the hatch with what you carried.

## Raids (Milestone 9)
### The carry: nothing is saved until you extract (decisions D1–D3)
| When | Your saved backpack (profile) | What happens |
|---|---|---|
| You deploy | unchanged; the profile gets a **raid marker** (`raid`: raid id, server, world, instance) | the server copies your backpack into memory: the **carry** |
| In the run | **unchanged** (loot is never written) | takes, pickups and moves change only the carry |
| You extract | the carry becomes your backpack, the marker is cleared and a `raid_log` entry added, **in one crash-safe write** | back to the prison |
| You disconnect | unchanged | your place and carry are **held for 3 minutes** (your lease too). Rejoin in time: you're back where you were, with your carry |
| The 3 minutes run out, the server stops, or it crashes | unchanged (the backpack you took in) | the run is **abandoned**: the carry is lost; `raid_log` says so and you're told the next time you join |

So a crash can never duplicate or lose anything: at any moment the saved backpack is either the one you
took in (abandoned) or exactly what you carried out (extracted). `tests/scenarios/m9_extract_crash.sh`
kills real servers mid-raid and at every point of those writes to check it.

Other rules: you need a usable profile to deploy (an empty backpack is fine; D7). Profiles carry a
**realm** (`"local"`; D4): a profile from another realm is refused. Raid loot is **take-only** (D6): you
can't put things into containers or drop them. The prison's supply shelf and stash don't work in a run.

### Loot (decision D6)
- **Tables:** `data/raids/loot_tables.json`: container kinds (name, slots, search seconds) and loot tables
  (`rolls`, `empty` chance, weighted entries `[item, weight, [min, max]]`). Only the six M8 test items.
  `scripts/raid/loot_tables.gd` checks the file when a server starts: an unknown item, a weight of 0 or
  less, a quantity outside 1..stack limit, bad rolls or no entries, and **the server refuses to start**,
  saying what's wrong. The file is part of the data fingerprint (clients and server must match).
- **Spots:** `LootSpots/` markers in the map (`tools/map/gen_raid_test.py`): 35 containers and 14 floor spots,
  each naming its table (and container kind).
- **Generation:** when a run is created, the server fills every spot from its table with a random generator
  (`scripts/raid/raid_loot.gd`; about 2 ms). Each run has its own loot; nothing carries over; it's never saved.
  Testing option `--loot-seed=N` makes run *k*'s loot repeatable (seed `N*1000 + k`).
- **Who sees what:** loot state goes only to players in that run (per player: which containers *you*
  searched). A container's contents go only to the player who opened it, while they're next to it.
  A player joining late gets the current state (what's been taken is gone).
- **Taking** is an ordinary M8 move from the container into the carry (`Inventory.quick_move`): stack ids
  kept, totals checked, audited. Two players taking the same stack: the first request wins, the second
  gets "Someone already took that."
- **Checked on the server, every request:** in this run, request number newer than the last (no replays),
  at most 15 a second, the container searched by you and open, within 2 m, the stack id in that slot.

### Capacity with reconnecting players (D8)
A held place counts: a run is full when players inside **plus** players who may still reconnect reach 20.
A run closes only when nobody is inside **and** nobody can come back. Testing option
`--raid-reconnect-seconds=N` shortens the 3-minute window.

## Rules (all checked by the server)
| Rule | Where |
|---|---|
| At most 20 players a run (`CAPACITY`) | `instance_manager.gd` `_request_join` |
| Anyone may join a run that has room, however long it has been running | same |
| You must be in the prison, at the hatch, to see the list, join or start a run | `_at_deploy_point` |
| You must be in an extraction point, holding E for 3 s, to leave | `raid_sessions.gd` `_req_extract`, `_process` |
| A run closes when nobody is in it and nobody can reconnect. **No timer.** | `_close_if_empty` |
| Starting a run always makes a fresh one | `_create_instance` |
| At most 8 runs at once (`MAX_INSTANCES`) | `_request_create` |

Testing-only server options: `--instance-capacity=N` (e.g. 2, to try "full" with three players) and
`--max-instances=N`. A server started with a non-default capacity says so in its log.

## How isolation works
Every player is in one **space**: 0 is the prison, any other number is a run. The server sets
`player.space` (replicated, so each game knows where its own player is).

1. **Network (the real isolation).** Every player's, NPC's and run's MultiplayerSynchronizer has a
   *visibility filter*: a peer only gets a node in its own space (a player always has their own
   character). A peer that doesn't have a node receives nothing about it: no spawn, no position
   updates, no state. When anyone changes space the server re-checks every filter **for each peer**
   (`refresh_visibility`). Godot's "all peers" update doesn't evaluate filters for publicly visible
   nodes (it only adds, never removes), which testing caught; the per-peer update spawns and despawns exactly.
2. **Gameplay.** Prison systems only accept players whose space is 0: NPC awareness, talking to NPCs,
   doors, counts, patrol checkpoints, observations, discipline. These are checked explicitly, not left to distance.
3. **Space.** Each run is a copy of `scenes/raid/raid_test.tscn` in its own slot, 1 km from the prison
   and 200 m from the next (`SLOT_ORIGIN`, `SLOT_SPACING`). Nothing is shared between copies. Runs have
   no navigation mesh and no NPCs, so a run costs the server only its collision boxes and its players.
   The raid map uses plain static bodies (not CSG), so its collision exists the moment it's created.
4. **What you see.** Clients never receive other spaces' players or runs. They keep the prison's
   map (part of the world scene) but hide it while in a run. A *host* (player and server in one) has every
   node, so its screen also hides players and runs outside its own space; its gameplay still goes through
   the server checks above.

Moving to separate server processes later: the instance manager is the only place that creates
runs and moves players; a version that hands players to another process would replace it and leave the
rest alone.

## Files
- `scripts/raid/instance_manager.gd`: spaces, rules, transfers, visibility, the local view (`World/Instances`).
- `scripts/raid/raid_instance.gd`: one run (start points, extraction points, loot spots, the loot tags and floor items it shows, its visibility filter).
- `scripts/raid/raid_sessions.gd`: Milestone 9: raid sessions, the carry, loot state, search/take/pickup, extraction, the reconnect window (`World/Instances/Raid`).
- `scripts/raid/raid_loot.gd`, `scripts/raid/loot_tables.gd`, `data/raids/loot_tables.json`: loot generation and tables.
- `scripts/raid/deploy_point.gd`: the hatch in the prison.
- `scenes/raid/raid_test.tscn`: the test area, generated by `tools/map/gen_raid_test.py`.
- `tools/map/gen_world.py`: places the hatch, the `Instances` node and its spawner in the prison scene.
- `scenes/player/player.gd`: `space`, `in_hub()`, `place_in_space()`, the player's visibility filter.
- `scenes/npc/npc.gd`: NPCs only for peers in the prison.
- `scenes/ui/hud.gd`: hatch prompt, run menu, run banner, search/pickup/extraction prompts and progress.
- `scenes/ui/inventory_panel.gd`: the opened container beside the carry.

## Tests
- `tests/scenarios/m7_instances.sh`: 5 real clients.
- `tests/scenarios/m7_capacity.sh`: 21 real clients (20 fit, the 21st is refused).
- `tests/perf/m7_perf.sh`: server CPU and memory with 21 clients in three layouts.
- `tests/driver/m9_unit.gd` (simulated), `tests/scenarios/m9_raid.sh`, `m9_reconnect.sh`, `m9_extract_crash.sh` (real processes), `tests/visual/m9shots.sh`.
