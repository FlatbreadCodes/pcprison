# The Yard

A modern-day, third-person multiplayer prison sandbox, built in **Godot 4.5** (GDScript, Compatibility renderer).

- **Milestone 1:** the multiplayer foundation. Host or join a session and see the other players move around a small corner of the prison: the yard and one cell block.
- **Milestone 9 (this): the first scavenging raid.** Runs now have loot: 35 searchable containers (lockers, toolboxes, cabinets, crates, washers, shelves...) and items on the floor across a workshop, laundry, maintenance office, kitchen stores and loading dock, made fresh by the server for every run. Search (a few seconds), take what fits in your backpack, and leave through one of three extraction points by holding E for 3 s. What you carry is saved only when you extract; disconnect and you have 3 minutes to come back. See [docs/INSTANCES.md](docs/INSTANCES.md#raids-milestone-9) and [docs/TESTING-M9.md](docs/TESTING-M9.md).
- **Milestone 8: items and inventory.** A 12-slot backpack (saved in your player profile) and, for inmates, a 24-slot cell stash in a footlocker in your own cell in the new player wing (saved with the prison). Pick up test items at the supply shelf in the yard; move, stack, split, combine and store them. The server checks every change, a player can only be active on one server at a time (leases), and moves between backpack and stash survive crashes (a journal). See [docs/INVENTORY.md](docs/INVENTORY.md) and [docs/TESTING-M8.md](docs/TESTING-M8.md).
- **Milestone 7: playable scavenging instance prototype.** A service-tunnel hatch in the prison yard opens a menu of scavenging runs (start a new one, or join one with room, up to 20 players). Each run is a separate copy of a test area (the Old Workshops), isolated from the prison and from other runs at the network level; leave through its exit. No loot, combat or timer yet. See [docs/INSTANCES.md](docs/INSTANCES.md) and [docs/TESTING-M7.md](docs/TESTING-M7.md).
- **Milestone 6: foundation and project safety.** No gameplay changes. The map generator, navigation-mesh baker, NPC data builder and every test now live in the repository (`tools/`, `tests/`, one command runs all tests); world saves have a version and are migrated with a backup (never silently discarded); each player has a profile kept separately from world saves; setup, server, tools, tests, backup and save docs are in `docs/`.
- **Milestone 5: inmate discipline and consequences.** Officers give verbal warnings and formal write-ups, always for a real incident, checked by the server. Every inmate (NPC or player) has a saved disciplinary record; NPCs react by personality and remember it; repeat offenders are flagged. Player identities now persist across restarts.
- **Milestone 4: playable officer duties.** Officer players work a shift with a shared duty board: inmate counts run from the officer station, a patrol of five checkpoints, welfare checks, verbal instructions to inmates, and incident reports that the server stores and every officer can review.
- **Milestone 3 polish:** NPCs see with line of sight and a field of view, track awareness states per player, remember encounters in ways that shape later reactions, talk less repetitively, and politely leave when they're due elsewhere. The cell block entrance has a sliding door that shuts for lock-in.
- **Milestone 3: NPC awareness and interactions.** NPCs notice nearby players and react in character, officers call out suspicious behaviour, and players can talk to NPCs (E), with results remembered on the server.
- **Milestone 2, first slice:** a living population. 10 inmates (two gangs and three independents) and 3 correctional officers follow the prison's daily schedule on a shared clock that runs at 3x. The server runs them and saves them.

## Run it
1. Install **Godot 4.5.1** (standard edition, not .NET).
2. In the Project Manager, choose **Import**, pick this folder's `project.godot`, then press **Run** (F5).

**Developer docs:** [setup and dedicated servers](docs/SETUP.md) · [raids](docs/INSTANCES.md#raids-milestone-9) · [testing M9](docs/TESTING-M9.md) · [items and inventory](docs/INVENTORY.md) · [testing M8](docs/TESTING-M8.md) · [scavenging instances](docs/INSTANCES.md) · [testing the prototype](docs/TESTING-M7.md) · [tools](tools/README.md) · [tests](tests/README.md) · [backups](docs/BACKUP_AND_RESTORE.md) · [saves and profiles](docs/SAVES_AND_PROFILES.md)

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
WASD or the arrow keys move · Shift sprint · Space jump · mouse look · **E** talk to the NPC in front of you (number keys pick an answer, E again leaves) · **F3** shows or hides what each NPC is doing · Esc frees the mouse (click to capture it again) · **Officers:** **C** run an inmate count (at the officer station desk) · **R** file an incident report from what you observed (number keys pick one) · **L** recent reports · **V** discipline the inmate in front of you (warning, write-up, their record) · **Inmates:** **H** your disciplinary record (**A** acknowledges it) · **E** at the service-tunnel hatch: scavenging runs (number keys join, **N** starts one); in a run: **E** search a container or pick up an item (the container opens beside your backpack: click a stack to take it, **T** takes all), **hold E** for 3 s in an extraction point to leave with what you carry · **Tab** or **I** your backpack (click a stack then a slot to move it, right-click picks up half, Shift+click sends it to your stash) · **E** at your cell's footlocker: your cell stash · **E** at the test supply shelf: a test bundle (**X** hands an item back there) · **Leave session** (top right) appears while the mouse is free.

## Launch options
Put them after `--` on the command line, or in **Debug > Customize Run Instances** in the editor.

| Option | What it does |
|---|---|
| `--host` / `--join=ADDRESS` / `--server` | Host and play / join / run a dedicated server with no player (also used automatically when the game runs headless) |
| `--port=N`, `--name=NAME` | Port (default 7777) and your player name |
| `--world=NAME` | Which saved world the server loads and saves (default `default`) |
| `--fresh` | Start that world over from the starting population (the old save is moved to `saves/backups/`, not deleted) |
| `--timescale=N` | **Testing only:** prison time runs N times faster (e.g. 60 = a prison hour per real minute) |
| `--start=HH:MM` | **Testing only:** a *fresh* world starts at this prison time on Day 1 (e.g. `--start=17:30` for recreation, `--start=22:10` for lock-in) |
| `--role=officer` | Play as a correctional officer (default `inmate`; also in the menu) |
| `--instance-capacity=N` | **Testing only:** players per scavenging run (default 20), e.g. 2 to try "full" with three players |
| `--max-instances=N` | How many scavenging runs may exist at once (default 8) |
| `--lease-seconds=N` | **Testing only:** a player's lease lasts N s without renewal (default 60), to test crash recovery quickly |
| `--test-crash-at=POINT` | **Testing only:** the server stops dead at that point in an inventory or raid save (see `scripts/persistence/crash_points.gd`) |
| `--raid-reconnect-seconds=N` | **Testing only:** how long a disconnected player's place and carry are held in a run (default 180) |
| `--loot-seed=N` | **Testing only:** repeatable loot (run *k* uses seed `N*1000+k`) |
| `--player=NAME` | Which local player profile to use (default `player`). Each profile is a separate identity: give each window on one PC its own when testing |

## How it's organised
```
project.godot                 settings: renderer, input map, Network autoload
scripts/network/network.gd    Network autoload: host / join / leave, version handshake, player list
scenes/main/                  Main scene: menu, HUD, and the Level node with its spawner
scenes/ui/                    main menu and in-game HUD (duty panel, notices, report panels)
scripts/officer/officer_duties.gd    shifts, the shared duty board, counts, patrol, welfare checks, inmate players' cells
scripts/officer/incident_reports.gd  what officer players observe, filed reports, the report log
scripts/officer/discipline.gd        warnings, write-ups, every inmate's disciplinary record, reviews
scripts/persistence/                 world saves (versioned), player profiles, crash-safe JSON
tools/                               map generator, navmesh baker, NPC data builder (see tools/README.md)
tests/                               test driver, scenarios, checks, save fixtures (see tests/README.md)
docs/                                setup, servers, backups, saves and profiles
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
scripts/npc/npc_awareness.gd  which NPCs notice which players: range, field of view, line of sight, awareness states (server, twice a second)
scenes/door/                  the sliding cell block door (server-controlled; officers can work it)
scripts/npc/npc_dialogue.gd   reaction rules and NPC lines
scripts/npc/npc_interactions.gd  talking to NPCs over the network (server checks every request)
scripts/persistence/world_save.gd   reading and writing a server's world file (versioned, migrated)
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

## NPC awareness and interactions (Milestone 3)
**Player identity (since Milestone 5).** There are no accounts yet. Each copy of the game keeps a random *player key* in `user://profiles/<profile>.key` (made the first time) and sends it when joining. The server turns it into an identity (`player-<hash>`) and never stores or shows the key. So the same game is the same person on any server and after restarts: NPC memories, relationships and disciplinary records follow them.
- Two windows on one PC share a profile unless given different `--player=NAME`s. If a key is already in use on the server, the server checks whether that connection is still there: if it doesn't answer within 4 s (the game crashed or lost its network), the new connection takes the player over with their saved profile and inventory; if it answers, the second player gets a session-only identity (`session-…`) and the server says so in its console. See [docs/SAVES_AND_PROFILES.md](docs/SAVES_AND_PROFILES.md).
- Anyone who copies a key file can be that player. Real accounts will replace this; `Network._identity_for()` is the one place to change.

**Roles.** Pick Inmate or Correctional officer in the menu (or `--role=officer`). The server checks the value. Officer players wear the navy uniform and cap. Anyone can pick officer for now.

**Noticing (server, twice a second, cheapest checks first).**
1. **Range:** inmates notice players within 7 m, officers within 10 m.
2. **Facing:** the player must be in front of the NPC (a 120° view for inmates, 150° for officers). Very close (1.5 m) or sprinting nearby (6 m, they hear it) always counts.
3. **Line of sight:** one ray from the NPC's eyes to the player's chest against the prison's solid geometry. Walls and the shut door block it; open doorways don't.

Asleep NPCs notice nothing. Walking past is never recorded as a memory.

**Awareness states.** Each NPC keeps a state per player. With F3, the NPC's label shows it to every player (e.g. "Shooting hoops · Watching Jon").

| State | Meaning |
|---|---|
| Unaware | Hasn't noticed them |
| Noticed | Has spotted them, maybe nodded |
| Watching | Keeps turning to keep an eye on them |
| Engaging | Walking over, or talking with them |
| Lost interest | Done with them |

- **First sight** produces at most one reaction per 90 s per NPC and player.
- **Watching** lasts longer for sharp, wary or hostile NPCs, and longest for officers watching a known offender.
- **Losing track:** out of sight for 5 s means lost interest; 30 s more and the NPC can react afresh.
- **Leaving:** a player who leaves the game is dropped from every NPC at once, including mid-conversation.

**The cell block door.**
- **Night:** it shuts for lock-in once every inmate and the on-duty officer are inside (by 22:45 at the latest), and opens at 06:00. The night patrol stays indoors while it's shut.
- **Officer players** can open or shut it with **E**. Inmates are told it's locked.
- **Line of sight:** it blocks movement and sight while shut.

**Inmate reactions** come from attitude and personality.
- **Attitude:** the NPC's own relationship with the player, plus how their gang mates feel about the player, minus how friendly the player is with the rival gang. Independents use only their own relationship.
- **Asleep:** never reacts.
- **Eating, working, at a count or walking somewhere:** at most a nod, and only to people they like.
- **Free time:** friends walk over and greet you, the wary or unfamiliar watch you, the hostile and aggressive walk up and confront you, others nod or ignore you. Then they go back to what they were doing.
- **Towards officer players:** inmates mostly keep their heads down.

**Officers** recognise inmates and officers.
- **What they notice** in inmate players: standing in the staff area (desk, staff door), being out of a cell after lock-in, and sprinting inside the cell block.
- **How they respond:** they turn and call it out, but never leave their desk or patrol route. Lenient Banks ignores running. Corruptible Whitaker looks the other way for inmates he likes.
- **Records:** each kind of incident is logged once per prison day per player.

**Talking.** Walk up to an NPC: **[E] Talk to …** appears.

| Who you talk to | As an inmate | As an officer |
|---|---|---|
| An inmate | Greet, What's going on?, Who runs things here?, Show respect, Mouth off, Leave | Greet, Everything alright here?, Leave |
| An officer | Greet, What's next on the schedule?, Mouth off, Leave | Greet, Anything to report?, What's next?, Leave |

- **Busy NPCs** brush you off ("Not now, I'm busy"), and asleep NPCs snore.
- **Everyone sees the same thing:** the NPC turns to you, and its line appears as a speech bubble for every player.

**Memories and what changes relationships** (server only, saved). Repeating something strengthens the existing memory (a count and a little more weight) instead of adding another. When memory is full, the weakest memory goes.

| Action | Effect |
|---|---|
| Greeting | First time: +2 liking and a "met" memory. Counts once per prison day; from the third day on, +1 liking per day, up to +15 (familiarity). |
| Show respect | Once per prison day: +4 liking at first, less as the relationship grows (down to +1). Only +1 while they hold a grudge. |
| Mouth off | −6 liking and −4 respect, once per prison hour. The second insult becomes a **grudge**: −15 to their attitude for good, and a different greeting. |
| Officer incident | −2 liking and −3 respect, once per day per kind. Known offenders are watched on sight, and a repeat offender gets no leniency (Banks stops ignoring running, Whitaker stops looking away). |
| Questions, repeat greetings, leaving | Nothing |

**Dialogue.**
- **Variety:** NPCs don't repeat their last few lines. Small talk follows temperament (tough, nervous, warm, calm), and greetings reflect familiarity and grudges.
- **Repeats:** the same question twice gets "I just told you".
- **Busy NPCs:** eating or working means a short exchange (greet or leave) for people they don't dislike. Walking somewhere, at a count, or on rounds means they brush you off.
- **Leaving:** if their next activity starts mid-conversation, they say so ("Count's on. Gotta go.") and the conversation closes.

**Anti-cheat.** A client can only send "talk to NPC X" and "I chose option Y in conversation N". The server checks:
- the sender is a registered player
- they are within 3 m
- the conversation number is theirs
- the option was actually offered
- they aren't sending too fast.

## Discipline (Milestone 5)
The server decides everything. Clients only ask ("warn this inmate for incident r3"); the server checks every part.

**Always for a reason.** Every warning and write-up points at a real incident: an incident report on file that names that inmate, or one of the acting officer's own observations of them (filed as a report on the spot). Incidents only ever come from what the server saw (Milestone 4), so an officer can't make one up, and can't use someone else's incident against an inmate who wasn't in it.

**Verbal warnings** (V near an inmate, pick the incident, then *Verbal warning*):
- The officer must be within 3.5 m of the inmate, and the incident must be less than an hour old (prison time).
- Recorded with the officer, inmate, reason, place and prison time. It isn't a write-up.
- NPC officers' call-outs (Milestone 3) now count as verbal warnings on a player's record.

**Formal write-ups** (the same panel, *Write-up: <category>*), with four categories:

| Category | Fits |
|---|---|
| Staff area violation | in a staff area |
| Out of bounds | in a staff area, out after lock-in, missing at a count |
| Disorderly conduct | running on the block, squaring up, refusing an instruction |
| Disobeying an order | refusing an instruction, out after lock-in |

- Up to a day after the incident. The category must fit the incident.
- *Minor* incidents (running, missing at a count, squaring up) can only be written up as a repeat: the inmate was already warned or written up for the same kind of thing in an earlier incident in the last 3 days. A later incident never makes an earlier one worse.

**No double punishment.** Per incident and inmate: at most one warning and one write-up (a write-up may follow a warning), whoever gives them, however many times the request is sent, even after a restart.

**Records.** Each inmate has a record (NPCs by id, players by identity) with every warning, write-up and review: the type, category, reason, place, issuing officer, prison date and time, and whether it was acknowledged.
- **Officers:** V on an inmate shows their summary, flags ("RECORD UNDER REVIEW", "Repeat offender: 2 write-ups in the last 7 days", "Running on the block: 2 separate incidents in 3 days") and their latest entries. Every officer with that panel open sees changes at once.
- **Inmate players:** a notice for every warning and write-up (with the reason), a line on the HUD ("Record: 1 warning, 1 write-up · 2 to acknowledge (H)"), and **H** for the full record. **A** acknowledges it. That is the only thing an inmate can change, and only on their own record.
- NPCs "acknowledge" by accepting it.

**Consequences** (nothing automatic happens to a player):
- **NPC inmates** decide whether it was fair from their personality (fearful and reliable accept more, aggressive less), how they feel about that officer, any grudge, and how often that officer has disciplined them. They accept it, dispute it, or turn hostile, say so, and remember it (`disciplined`). Relationship with that officer: warning −1/−3/−5 affinity (accepted/disputed/hostile), write-up −3/−6/−10. A hostile reaction to a write-up, or to repeated discipline, becomes a grudge. All of this feeds the existing systems: they obey that officer's instructions less, tell them less, and watch an officer they resent.
- **Staff:** a write-up lowers every NPC officer's opinion of the inmate a little, and NPC officers treat a recent write-up as a sign of a repeat offender ("You again").
- **Review:** 3 write-ups in 7 prison days flag the record for review. All officers and the inmate are told, and it shows on the record. Nothing else happens yet.

## Testing Milestone 5
One dedicated server and three windows, each with its own profile:
```
godot --headless --path . -- --server --world=m5 --fresh --timescale=12 --start=06:10
godot --path . -- --join=127.0.0.1 --name=Morgan --role=officer --player=morgan
godot --path . -- --join=127.0.0.1 --name=Reyes --role=officer --player=reyes
godot --path . -- --join=127.0.0.1 --name=Dex --player=dex
```
1. **A warning.** Dex stays in the yard; Morgan runs the morning count (C at the desk): Dex is missing. Morgan walks up to Dex and presses **V**: the incident list shows "Missing at count · seen by you · Minor: warning only". Press 1, then 1 (Verbal warning). Dex gets a notice; Reyes gets one too.
2. **A write-up.** Dex walks to the staff door; Sgt. Morrow calls him out (a warning on his record). Reyes walks up, V, picks the incident, then *Write-up: Staff area violation*. Dex: "WRITE-UP from Reyes…".
3. **Refusals.** Pick the same incident again: "Already written up". Step 4 m away: "Get closer". As Dex, press V: nothing (the server refuses inmates).
4. **The record.** Dex presses **H**: both entries, marked NEW. **A** acknowledges them. Morgan's V panel on Dex shows the same history and "acknowledged".
5. **NPCs.** Start with `--start=11:26` and run the 11:30 count early (C at about 11:31): several inmates are missing. Warn a few (V near each). Fearful ones accept ("Okay, okay. It won't happen again."), others dispute. Tell an aggressive inmate to move along at lunch until one refuses ("Make me."), then write them up: they may turn hostile and hold a grudge. F3 and later conversations show the change.
6. **Repeat rule.** Sprint through the day room in front of an officer twice, more than 30 prison minutes apart: the first is warning-only, the second can be written up.
7. **Review.** At lock-in (`--start=22:20 --timescale=30`), stay out in the yard next to an officer, who writes up each new incident (every 30 prison minutes). The third flags the record for review.
8. **Restart.** Close the server and start it again without `--fresh`; rejoin with the same `--player` names. The records, the review flag, NPC memories and relationships, reports, duties and the clock are all as they were.

## Known limits (Milestone 5)
- **Player identity is a key file.** Copy it and you're that player; delete it and you're someone new with a clean record. Accounts will fix this.
- **One long violation can become several incidents.** Staying out after lock-in for an hour is two or three incidents (a new one every 30 prison minutes), so it can be written up two or three times. Each one needs the officer to have seen it again.
- **Reviews only inform.** No hearings, appeals, solitary or loss of privileges yet (out of scope for this milestone).
- **NPC officers only warn** (their call-outs). They don't give write-ups, and NPC inmates are only disciplined by officer players.
- **Fairness is a quick personality roll, not a judgement of the facts:** every incident is real, so "unfair" means the inmate *feels* it was unfair.

## Officer duties (Milestone 4)
Everything here is decided by the server. Clients only ask ("run a count", "file observation 3"), and the server checks the role, where the player is and the time.

**Shifts.** The prison's three officer shifts (06:00 day, 14:00 evening, 22:00 night) each get one **duty board**, shared by every officer player on the server. A duty is done once and credited to whoever did it, so two officers never both "complete" the same count, and the HUD of every officer shows the same board.

| Duty | How it's done |
|---|---|
| **Inmate counts** | The shift's scheduled counts (day: 06:15 and 11:30; evening: 16:00 and 21:30; night: one *overnight cell count* between 00:00 and 05:00). While a count is due, stand at the officer station desk and press **C**. A count not run before the next schedule block starts is marked *missed*. |
| **Patrol** | Visit the five checkpoints in any order: Day room, Cell row, Yard tables, Basketball court, Guard tower. The server notices you within 2.5 m. The HUD lists what's left. |
| **Welfare checks** | Talk to 3 different inmates and ask "How are you doing?". |

**How a count works.** The server looks at every NPC inmate and every inmate player:
- During a count block, they're *present* at their own cell door or in their own cell. During lock-in and wake-up, in their own cell. At other times C runs a plain headcount.
- Inmate players get a spare bunk when they join (C4 upper, then C6 upper; session only, like their identity). With no bunk free, anywhere in the cell block counts.
- The result ("10 of 11 accounted for; not where expected: Dex (the yard tables)") goes to every officer and is kept with the last 10 counts. Being missing only means "not where expected": nothing else happens to them. Each missing inmate is an observation the counting officer can report.

**Talking to inmates as an officer.** Inmates stop and answer an officer whatever they're doing. Options: Greet, *How are you doing?* (a welfare check; they may mention who they're scared of), *Anything I should know?* (they might name rivals about to fight, or a player who has been mouthing off; loyal gang members say nothing), an instruction that fits the time (*Line up for count*, *Back to your cell*, *Move along*), and Leave. Whether they obey is decided on the server from their personality, how they feel about you and any grudge (the same answer on every server). They walk off to do it, or refuse ("Make me."), which you can report.

**Observations and reports.** The server notices, once a second, what each officer player can actually see (within 12 m, in front of their camera, nothing in the way): inmates in a staff area, out after lock-in or running on the block, rivals squaring up, refusals, and inmates missing at a count. Each appears as a notice, and **R** lists them; pick one to file a report (type, people involved, place, prison time, who filed it). A client can only file its own observations, so it can't invent incidents. The same incident reported again within 30 prison minutes, by another officer or by an NPC officer's call-out, adds a witness instead of a duplicate. **L** shows the 8 most recent reports. NPC officers' call-outs are filed too, under their name.

**Inmate players** see their cell on the HUD and can't use any of this: the server refuses counts, report filing and the report log from them (they see "Officers only.").

## Testing Milestone 4
Quickest: one dedicated server and three game windows.
```
godot --headless --path . -- --server --world=m4 --fresh --timescale=12 --start=06:10
godot --path . -- --join=127.0.0.1 --name=Morgan --role=officer
godot --path . -- --join=127.0.0.1 --name=Reyes --role=officer
godot --path . -- --join=127.0.0.1 --name=Dex
```
With `--timescale=12` a prison minute takes under 2 real seconds; the morning count is due at 06:15 (about 10 s after start) until 06:30.
1. **Duty board.** Both officers see "ON DUTY · Day shift" with the same duties. Dex sees "Your cell: C4, upper bunk".
2. **Count with someone missing.** Dex stays in the yard. Morgan walks to the officer station desk (inside the cell block, on the right) and presses **C** while the count is due. Both officers get "10 of 11 accounted for; not where expected: Dex (…)", and the morning count is ticked "done by Morgan".
3. **Recount.** Dex walks to cell C4's door. Reyes presses C at the desk: "11 of 11". The duty stays credited to Morgan.
4. **Patrol.** Each officer visits some checkpoints; the counter goes up on both HUDs with who checked what, and reaches 5/5 once.
5. **Talking.** Morgan asks three inmates "How are you doing?" (welfare 3/3), asks one "Anything I should know?", and gives an instruction during breakfast ("Move along").
6. **Reports.** Dex walks to the staff door (east end of the day room) while both officers look at him: Sgt. Morrow calls him out and files a report; each officer gets an observation, presses **R**, then **1** (or 2): they're added as witnesses to the same report. **L** shows the list.
7. **Inmates can't.** Dex presses C, R or L: nothing (or "Officers only.").
8. **Restart.** Close the server window (it saves) and run it again without `--fresh`: the duty board, count result and reports are still there.
9. **Night shift.** A fresh world with `--start=21:20 --timescale=120`: the evening count is missed at 22:00, the night shift's overnight cell count is due from 00:00.

## Known limits (Milestone 4)
- **Anyone can choose the officer role** (no accounts or permissions yet), and inmate players' cells are session-only (a reconnect from the same running game keeps the same identity and gets a free bunk again).
- **Observations use one sight ray** from the officer's head, like the NPCs' (see Milestone 3).
- **Instructions are short-lived:** an inmate who moved along follows the schedule again after about an hour, and nothing happens to an inmate who refuses besides the report and a worse relationship (discipline comes later).
- **Reports are a record only.** There's no status change, investigation or punishment yet.
- **Counts read positions at the moment C is pressed**; there's no walk-along count or count clearing, and missing inmates aren't searched for.

## Saving
- The server saves its world to `user://saves/<world>.json`. On Windows that's `%APPDATA%\Godot\app_userdata\The Yard\saves\`.
- It saves every 2 real minutes, when the session ends, and when the window is closed.
- What's saved: the clock, every NPC's state (activity, position, reputation, memories), relationship changes, the current shift's duty board, the last 10 counts, the last 100 incident reports and every inmate's disciplinary record (up to 60 entries each).
- When the server isn't running, the clock is paused. On restart it continues from the save (`--fresh` starts over, keeping the old save in `saves/backups/`).
- A dedicated server keeps the prison running while nobody is connected.
- Since Milestone 6 saves have a version: older ones are updated on load (keeping the original), and a save that's damaged or from a newer game is refused and left untouched. Players' own data lives in separate profiles. See [docs/SAVES_AND_PROFILES.md](docs/SAVES_AND_PROFILES.md).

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

## Testing Milestone 3
1. **Two players, two roles.** Run 2 instances: `--host --start=17:30 --timescale=10` and `--join=127.0.0.1 --role=officer`. The second player appears in navy.
2. **Reactions.** Once inmates are in the yard (about 17:45), walk the inmate player towards the basketball court. Some nod, some watch; asleep or busy NPCs ignore you. Both windows show the same speech bubbles.
3. **Talking.** Stand next to an inmate, press **E**, then pick options with the number keys.
   - Show respect twice: the second time they say "you said that already".
   - Mouth off to Moss (aggressive): he answers back.
   - Ask Pops who runs things: he stays neutral. Ask Deacon or Gauge.
4. **Officers.** Start a fresh world with `--start=22:10`. As an inmate, walk into the cell block and towards the desk.
   - CO Whitaker calls out "It's lock-in" and "staff area". Sprinting inside gets "Walk, don't run".
   - Then, as an officer player, ask him "Anything to report?". He lists those incidents.
5. **Remembering and saving.** After talking, click Leave (the server saves) and host the same world again (`--world=NAME`).
   - Open `saves/<world>.json`: NPC memories show `met`, `respected`, `disrespected` or `incident_…` with the player's name, and `relationships` has `npc|session-…` entries.
   - Since Milestone 5, players keep their identity across restarts (see above), so NPCs recognise them again.
6. **Schedules still run.** With players standing around, the day carries on as before. Speed it up with `--timescale=240` to watch a whole day in 6 minutes.

## Testing Milestone 3 polish
1. **Sight through a doorway.** As an inmate, stand in the yard in line with the open entrance while an NPC inside faces it. They notice you (F3 shows "Noticed …").
2. **Shut door.** Start a fresh world with `--start=22:05` and stay outside. The door shuts at about 22:06; nobody inside reacts to you. An officer player inside presses **E** at the door, and once you step in, the night officer calls you out.
3. **Wall.** Stand in the yard behind the cell block wall, close to an NPC inside: no reaction.
4. **From behind.** Walk up behind an NPC who faces away: nothing until you're within 1.5 m, or you sprint nearby.
5. **Leaving.** Walk away: F3 shows "Lost interest in …" after about 5 s, then nothing.
6. **Friendly, hostile, busy.** Talk to and greet the same NPC on different days (or across a long session) to see familiarity grow. Mouth off twice an hour apart to start a grudge. Talk to someone at lunch for a short exchange.
7. **Two players.** Both windows show the same bubbles, the same F3 attention text, and the same door.
8. **Save and restart.** Leave and host the same world again. Memories (with counts and any grudge) and relationships are restored.

## Known limits (Milestone 3)
- **Identity was session-only** until Milestone 5 (see above). Anyone can pick the officer role.
- **Sight is one ray** from the eyes to the chest. A player half behind a corner may count as hidden, and thin cell bars occasionally block it (in testing, a player outside cell C1 was seen from 8 of 9 corridor spots).
- **Sound is simple:** it isn't blocked by walls, but sight still needs a clear line, so NPCs never notice through walls.
- **NPCs walk through a shut door** if one ever has to (normally nobody does, because it only shuts when everyone is in). They don't collide with players either.
- **An inmate player outside at lock-in stays outside** until an officer opens the door or it opens at 06:00. The door's open or shut state isn't saved; it is set from the schedule.
- **No gangs for players yet:** gang reactions to players come only from how the player treats gang members.
- **Fixed lines:** NPC lines come from a small fixed set, so some repeat.
- **No combat yet:** a confrontation is words only.
- **Speed checks don't scale yet:** awareness checks every player against every NPC. That's fine for dozens of NPCs, but hundreds need grouping by area first.

## Known limits (Milestone 2 first slice)
- Players and NPCs walk through each other (no collision between them yet), and NPCs don't avoid each other.
- Poses are simple (sitting, lying, bobbing); there are no animations yet.
- The map has no canteen or workplaces yet, so meals use the day room and jobs use the yard and day room.
- Officers don't enforce anything yet (they observe and call out; see Milestone 3), and players aren't counted or locked in.
- Relationships are mutual (A likes B as much as B likes A), and memories are recorded but don't drive decisions yet.
- Name labels overlap in crowds (F3 hides the activity line).

## Known limits (Milestone 1)
- **No client-side prediction yet.** Your own movement shows up one round trip late: unnoticeable on the host and on a LAN, noticeable at 100 ms+ online.
- **The level is a CSG block-out** for layout and testing, not final art.
- **Nothing is saved yet:** no accounts or persistence.
- **No anti-cheat beyond the server owning movement.** Names are cleaned and inputs clamped.
