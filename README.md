# The Yard

A modern-day, third-person multiplayer prison sandbox, built in **Godot 4.5** (GDScript, Compatibility renderer).

- **Milestone 1:** the multiplayer foundation. Host or join a session and see the other players move around a small corner of the prison: the yard and one cell block.
- **Milestone 2 (this), first slice:** a living population. 10 inmates (two gangs and three independents) and 3 correctional officers follow the prison's daily schedule on a shared clock that runs at 3x. The server runs them and saves them.

## Run it
1. Install **Godot 4.5** (standard edition, not .NET).
2. In the Project Manager, choose **Import**, pick this folder's `project.godot`, then press **Run** (F5).

## Test two players on one PC
**From the editor (easiest)**
1. Open **Debug > Customize Run Instances…**
2. Tick **Enable Multiple Instances** and set the count to **2**. Optionally, give instance 1 the argument `--host` and instance 2 the argument `--join=127.0.0.1`, so they connect by themselves.
3. Press **Run**. Two windows open. If you didn't set the arguments: click **Host** in one window, then **Join** in the other (address `127.0.0.1`).

**From the command line**
```
godot --path . -- --host --name=Alice
godot --path . -- --join=127.0.0.1 --name=Bob
godot --headless --path . -- --server      # dedicated server, no player
```

**Two PCs on the same network:** host on one PC, then join from the other using the host's local IP address (for example `192.168.1.20`). Allow Godot through the host's firewall on **UDP port 7777**. Playing over the internet needs port forwarding on the host's router (or a hosted server later).

## Controls
WASD or the arrow keys move · Shift sprint · Space jump · mouse look · **F3** shows or hides what each NPC is doing · Esc frees the mouse (click to capture it again) · **Leave session** (top right) appears while the mouse is free.

## Launch options
Put them after `--` on the command line, or in **Debug > Customize Run Instances** in the editor.

| Option | What it does |
|---|---|
| `--host` / `--join=ADDRESS` / `--server` | Host and play / join / run a dedicated server with no player (also used automatically when the game runs headless) |
| `--port=N`, `--name=NAME` | Port (default 7777) and your player name |
| `--world=NAME` | Which saved world the server loads and saves (default `default`) |
| `--fresh` | Start that world over from the starting population |
| `--timescale=N` | **Testing only:** prison time runs N times faster (e.g. 60 = a prison hour per real minute) |

## How it's organised
```
project.godot                 settings: renderer, input map, Network autoload
scripts/network/network.gd    Network autoload: host / join / leave, version handshake, player list
scenes/main/                  Main scene: menu, HUD, and the Level node with its spawner
scenes/ui/                    main menu and in-game HUD
scenes/world/                 the test prison (CSG block-out) and player spawning
scenes/player/                player character, input syncing, third-person camera
                              (the model itself is scenes/characters/: shared with NPCs)
scenes/characters/            humanoid.tscn/.gd: the temporary humanoid model shared by players and NPCs, and its poses
scenes/npc/                   NPC body: looks, poses, name label (what players see)
scripts/data/                 resource types: NpcDefinition, GangDefinition, RelationshipSeed, Roster, Schedule, ScheduleBlock
data/roster/starting_roster.tres   the starting population (edit it in the inspector)
data/schedule/standard_day.tres    the official daily schedule
scripts/sim/game_clock.gd     the shared prison clock (3x)
scripts/npc/npc_director.gd   server: runs every NPC (decisions, movement, bodies, saving)
scripts/npc/npc_brain.gd      the decision rules (activities and scoring)
scripts/npc/npc_state.gd      one NPC's changing state (what gets saved)
scripts/npc/relationships.gd  relationships and how they change
scripts/persistence/world_save.gd   reading and writing a server's world file
```

## How the multiplayer works
- **The server is the authority.** Peer 1 is either the host, who also plays, or a dedicated server. Only the server runs movement physics and decides where every character is.
- **Clients send inputs, not positions.** Each player's `PlayerInput` node (a `MultiplayerSynchronizer` owned by that player) sends the movement keys, sprint and camera direction to the server only. A jump is sent as a reliable RPC. The server clamps whatever it receives.
- **The server sends state back.** Each player's `StateSync` node sends the server's position and facing to everyone about 30 times a second. Every game smooths its copies toward those values.
- **Spawning.** `LevelSpawner` (in Main) copies the world to each client, and `PlayerSpawner` (in the world) copies each character. Late joiners get everything that already exists.
- **Same start everywhere.** Every server loads the same map scene and uses the same fixed, ordered spawn points. On joining, the client sends its game version (Project Settings > Application > Config > Version), and the server refuses anyone whose version doesn't match.

## The prison population (Milestone 2)
**Who's there** (`data/roster/starting_roster.tres`; the same on every fresh server, never random):

| Group | Members |
|---|---|
| Ironwood Crew (green band) | Marcus "Deacon" Hale (leader), Tyrell Moss, Danny "Spoke" Kowalski, Luis Ortega |
| Harbor Line (red band) | Victor "Gauge" Reyes (leader), Sean Callahan, Andre "Fifty" Price |
| Independents | Walter "Pops" Greene, Kevin Liu, Ray "Static" Dunn |
| Officers (navy, cap) | Sgt. Linda Morrow (day, 06:00–14:00), CO Derek Banks (evening, 14:00–22:00), CO Paul Whitaker (night, 22:00–06:00) |

Each has 8 personality traits (loyalty, ambition, fear, respect, intelligence, aggression, greed, reliability), a reputation, a cell and bunk, and a job (yard crew or unit orderly) or none. Officers also have a shift and an attitude to the rules. There are nine starting relationships on top of gang defaults (same gang: friendly; rival gangs: hostile). One of them, Whitaker's arrangement with Gauge, is hidden.

**The day** (`data/schedule/standard_day.tres`): wake-up 06:00, counts at 06:15, 11:30, 16:00 (standing) and 21:30, meals at 06:30, 12:00 and 16:30, work 07:30 and 13:00, recreation 17:30, lock-in 22:00. A prison minute is 20 real seconds; a day is 8 real hours. Every fresh world starts on Day 1 at 06:00, with inmates asleep in their bunks.

**How NPCs decide** (`npc_brain.gd`): for each block they score the allowed activities: how much the schedule pushes it, what their personality likes, who's already there (friends pull, enemies push, gang members follow their leader), and a small variation that's the same every time for the same NPC, day and time. Counts and lock-in are mandatory, but unreliable NPCs drift in a few minutes late. In free blocks they reconsider about once an hour. Officers follow their shift: counts, desk duty and patrols.

**Relationships change:** NPCs who spend a block together and get along grow slightly closer; enemies with a temper grow further apart. Crossing a big line (+50 or −60) becomes a memory (each NPC keeps their 8 most important).

**Server only:** decisions, relationships and memories never leave the server. Players receive only each NPC's id, position, facing, activity and pose. Names and looks come from each game's own copy of the roster, and the join check refuses a player whose roster or schedule differs from the server's.

**Bodies only when needed:** with nobody connected, a dedicated server keeps simulating the NPCs' minds (cheap) but spawns no bodies and sends nothing.

## Saving
- The server saves its world to `user://saves/<world>.json`. On Windows that's `%APPDATA%\Godot\app_userdata\The Yard\saves\`.
- It saves every 2 real minutes, when the session ends, and when the window is closed.
- What's saved: the clock, every NPC's state (activity, position, reputation, memories) and relationship changes.
- When the server isn't running, the clock is paused. On restart it continues from the save (`--fresh` starts over).
- A dedicated server keeps the prison running while nobody is connected.

## Testing Milestone 2
**1. Two players see the same NPCs**
1. In **Debug > Customize Run Instances**, set 2 instances. Give instance 1 `--host --timescale=60` and instance 2 `--join=127.0.0.1`.
2. Run, and walk both players into the cell block. Both windows should show the same NPCs in the same places doing the same things (press **F3** for activity labels), and the clock at the top should match.

**2. Time moves through the day**
1. Host with `--timescale=60` (a prison hour per real minute). Watch the clock and NPCs: wake-up, the 06:15 count at the cell doors (the officer walks the row), breakfast at the day-room tables at 06:30, then work at 07:30.
2. At 14:00 Morrow goes off duty and Banks comes on.
3. With `--timescale=240`, a whole day takes 6 real minutes: lock-in at 22:00, everyone in their bunks, Whitaker on night rounds.

**3. Save and restore**
1. Host with `--world=test --fresh --timescale=60` and play until, say, lunch. Note the clock and where people are.
2. Click **Leave session** (or close the window): the console prints `[World] Saved 'test' at Day 1, …`.
3. Host again with `--world=test` (no `--fresh`). The console prints `Restored world 'test'` at the same time, and NPCs are where they were.
4. Delete the file in the saves folder, or use `--fresh`, to start over.

**4. Dedicated server keeps running**
1. Run `godot --headless --path . -- --server --timescale=60`, and join from the editor or another copy.
2. Leave, wait a minute, and join again: the clock has moved on and the NPCs have carried on with their day.

## Known limits (Milestone 2 first slice)
- Players and NPCs walk through each other (no collision between them yet), and NPCs don't avoid each other.
- Poses are simple (sitting, lying, bobbing); there are no animations yet.
- The map has no canteen or workplaces yet, so meals use the day room and jobs use the yard and day room.
- Officers don't enforce anything yet, players aren't counted or locked in, and NPCs don't react to players.
- Relationships are mutual (A likes B as much as B likes A), and memories are recorded but don't drive decisions yet.
- Name labels overlap in crowds (F3 hides the activity line).

## Known limits (Milestone 1)
- **No client-side prediction yet.** Your own movement shows up one round trip late: unnoticeable on the host and on a LAN, noticeable at 100 ms+ online.
- **The level is a CSG block-out** for layout and testing, not final art.
- **Nothing is saved yet:** no accounts or persistence.
- **No anti-cheat beyond the server owning movement.** Names are cleaned and inputs clamped.
