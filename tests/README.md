# Automated tests

Godot ignores this folder (`.gdignore`); nothing here ships in the game.
Logs, screenshots and results go to `tests/out/` (not in git).

## Run everything
```
GODOT=/path/to/Godot_v4.5.1 tests/run_all.sh          # about 35 minutes
GODOT=/path/to/Godot_v4.5.1 tests/run_all.sh quick    # parse check, save/profile tests, instance test: about 3 minutes
```
Needs bash (Linux, macOS, Git Bash or WSL on Windows) and Python 3. It prints a summary and
exits 1 if anything failed. Run the full suite before every commit that touches gameplay or saves.

The scenarios start real headless servers and clients on 127.0.0.1 (ports 7861–7895) and write
test worlds (`m4test`, `m5test`, `t6-*`, ...) and test player keys (`morgan`, `dex`, `t6ann`, ...)
into Godot's user folder. They don't touch other worlds or keys.

## What's in here
| Path | What |
|---|---|
| `driver/parse_check.gd` | Loads and compiles every script in scripts/, scenes/ and tools/ |
| `driver/drive.gd` | The test driver: runs the real game (host, join or server from its command line) and performs timed actions: move, talk, choose, run counts, file reports, discipline, teleport (server only), dumps of state. See its header for every option |
| `driver/npc_drive.gd` | Logs the prison clock and every NPC's activity |
| `driver/sight_test.gd` | Line-of-sight checks on the real map (PASS/FAIL per spot) |
| `driver/userdir.gd` | Prints Godot's user data folder |
| `scenarios/m4*.sh` | Officer duties: counts, patrol, welfare, reports, persistence, night shift, host-as-officer |
| `scenarios/m5*.sh` | Discipline: warnings, write-ups, refusals, NPC reactions, repeat rule, review, restarts |
| `scenarios/m6_saves.sh` | Save versions: old saves (M2–M5 fixtures) migrate with a backup; newer, damaged and unmigratable saves are refused and untouched; `--fresh` archives |
| `scenarios/m7_instances.sh` | Scavenging instances with 5 real clients: shared run, separate runs, prison player, late join, forged cross-space requests, returns, closing, re-creating |
| `scenarios/m7_capacity.sh` | 21 real clients (21 game processes): 20 fit in a run, the 21st is refused, the run closes, a fresh one starts |
| `driver/m8_unit.gd` | **Simulated** (one process, no network): item rules (stacks, splits, combines, swaps, 2-slot items, partial moves, full, refusals, replays, audits), leases (refusal, expiry, takeover, stale server can't write, stale lock folder), the journal's recovery after an interruption at every step, the crash-safe writer's fallback |
| `scenarios/m8_inventory.sh` | 3 **real clients** (Ann, Cal, Bea): bundles, filling, stack limits, combine, split, partial moves, full, stash in/out, privacy (another inmate and an officer at Ann's footlocker), forged/repeated/replayed requests, reconnect, server restart (checker: `m8_inventory_check.py`) |
| `scenarios/m8_host.sh` | Host mode (the host plays) with a real client: both take items, each uses their own stash, the host restarts and keeps everything |
| `driver/maint_unit.gd` | **Simulated**: the world lock's decisions on hand-made lock files (a live owner, a stopped one, a reused process id, another computer, an unreadable or uncheckable owner) and the process check |
| `scenarios/maint_worldlock.sh` | **Real servers**: one server per world (a second dedicated server and a host refused, another world allowed, a frozen server still respected, a killed one taken over, clean release) |
| `scenarios/maint_reconnect.sh` | **Real clients** with one player key: reconnect right after a crash (handover before the timeout), after the timeout, a second connection while the first plays (session-only identity), and a network cut with delayed messages from the old connection (needs root for iptables) |
| `scenarios/m8_leases.sh` | Two **real server processes** sharing the profile folder and real clients with one player key: refusal while leased, clean handover, `kill -9` and expiry/takeover, a frozen (SIGSTOP) server that wakes up after losing its lease and writes nothing |
| `scenarios/m8_crash.sh` | **Real servers** stopped dead (`--test-crash-at`) at 9 points inside inventory saves, then restarted: the items are always in exactly one place, once, and each change fully done or not at all |
| `driver/m9_unit.gd` | **Simulated**: loot table validation (good and broken tables), loot generation (same seed same loot, ids unique, only the six items, container sizes, one stack per floor spot, timing), takes (first wins, made-up ids, a full carry), the profile's version 2 → 3 update, another realm and a broken raid section refused |
| `scenarios/m9_raid.sh` | 3 **real clients** in one raid and a 4th in a second run (loot seed 7): the second run's loot is its own (no shared items), timed search, take, take all, pick up (far: refused; near: done; again: someone already took it), forged/replayed/flooded requests, the prison shelf refused in a raid, a late joiner gets the current loot, the container closes when you walk away, extraction cancelled by releasing E and by leaving the zone, extraction via two different points, the profile on disk unchanged mid-raid and written once at extraction |
| `scenarios/m9_host.sh` | Host mode (the host plays) with a **real client** in one raid: the host's own screen gets the loot state, both loot and extract via different points, the host restarts and keeps what they carried |
| `scenarios/m9_reconnect.sh` | **Real clients** (window shortened to 10 s): a held place counts toward capacity, rejoining within the window puts you back with your carry, a second server refuses the player meanwhile, the window runs out (abandoned: the pre-raid backpack, told on the next join) |
| `scenarios/m9_extract_crash.sh` | **Real servers** killed mid-raid and stopped dead at 6 points in the extraction and abandonment saves: after a restart the backpack is always either the pre-raid one or exactly the carry, every item id once, no raid marker left |
| `visual/m9shots.sh` | Screenshots: the run banner and search prompt, searching, a container beside the carry, after Take all, the extraction prompt, extracting, back in the prison |
| `visual/m8shots.sh` | Screenshots: the supply shelf, the backpack screen, splitting, the player wing, a cell's footlocker, backpack and stash |
| `perf/m7_perf.sh` | Server CPU and memory with 21 clients: all in the prison, 20 in one run, three runs of 7 (Linux; not in run_all) |
| `scenarios/m6_profiles.sh` | Player profiles: create, rejoin, restart, shared key, damaged profile, kept out of world saves |
| `check.py` | Reads the M4/M5 scenario logs and checks what must have happened (`python3 tests/check.py m5run`) |
| `fixtures/saves/` | Real world saves from Milestones 2–5, and three deliberately bad ones |
| `visual/*.sh` | Screenshot runs (need a display; on a headless Linux box they start Xvfb) |

## Running one scenario
```
GODOT=... tests/scenarios/m5run.sh && python3 tests/check.py m5run
```
`m4persist` needs `m4run` first, and `m5persist` needs `m5run` (they restart those worlds).

## Writing a new test
Copy a scenario: start a server and clients with `"$G" --headless --path . -s "$D" -- ...`,
give the driver timed actions (`--do=12,count`, `--talk=5,kevin`, `--tp=4,Name:x:z` ...), send
each process's output to `$OUT/<name>.log`, then add a function to `check.py` (or check inline,
like the m6 scripts) for what must be true. Check outcomes the server decides the same way every
run; things that depend on the exact prison minute (which NPC refuses an order) vary.
