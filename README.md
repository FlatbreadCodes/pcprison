# The Yard

A modern-day, third-person multiplayer prison sandbox, built in **Godot 4.5** (GDScript, Compatibility renderer).

- **Milestone 1:** the multiplayer foundation. Host or join a session and see the other players move around a small corner of the prison: the yard and one cell block.
- **Milestone 3 polish (this):** NPCs see with line of sight and a field of view, track awareness states per player, remember encounters in ways that shape later reactions, talk less repetitively, and politely leave when they're due elsewhere. The cell block entrance has a sliding door that shuts for lock-in.
- **Milestone 3: NPC awareness and interactions.** NPCs notice nearby players and react in character, officers call out suspicious behaviour, and players can talk to NPCs (E), with results remembered on the server.
- **Milestone 2, first slice:** a living population. 10 inmates (two gangs and three independents) and 3 correctional officers follow the prison's daily schedule on a shared clock that runs at 3x. The server runs them and saves them.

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
WASD or the arrow keys move · Shift sprint · Space jump · mouse look · **E** talk to the NPC in front of you (number keys pick an answer, E again leaves) · **F3** shows or hides what each NPC is doing · Esc frees the mouse (click to capture it again) · **Leave session** (top right) appears while the mouse is free.

## Launch options
Put them after `--` on the command line, or in **Debug > Customize Run Instances** in the editor.

| Option | What it does |
|---|---|
| `--host` / `--join=ADDRESS` / `--server` | Host and play / join / run a dedicated server with no player (also used automatically when the game runs headless) |
| `--port=N`, `--name=NAME` | Port (default 7777) and your player name |
| `--world=NAME` | Which saved world the server loads and saves (default `default`) |
| `--fresh` | Start that world over from the starting population |
| `--timescale=N` | **Testing only:** prison time runs N times faster (e.g. 60 = a prison hour per real minute) |
| `--start=HH:MM` | **Testing only:** a *fresh* world starts at this prison time on Day 1 (e.g. `--start=17:30` for recreation, `--start=22:10` for lock-in) |
| `--role=officer` | Play as a correctional officer (default `inmate`; also in the menu) |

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
scripts/npc/npc_awareness.gd  which NPCs notice which players: range, field of view, line of sight, awareness states (server, twice a second)
scenes/door/                  the sliding cell block door (server-controlled; officers can work it)
scripts/npc/npc_dialogue.gd   reaction rules and NPC lines
scripts/npc/npc_interactions.gd  talking to NPCs over the network (server checks every request)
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

## NPC awareness and interactions (Milestone 3)
**Player identity (temporary).** There are no player accounts yet, so the server gives each player a *session identity* (`session-<server run>-<n>`). It is not the network connection id, and it is not permanent:
- It survives a quick reconnect from the same running game, which sends the same random token.
- Restarting either the game or the server gives a new identity.

NPC memories and relationships with players are saved, but after a restart the NPCs won't recognise the same person. When accounts exist, `Network._identity_for()` is the one place to change.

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
   - Restarting gives players new session identities, so NPCs don't recognise them again (see above).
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
- **Identity is session-only** until accounts exist (see above). Anyone can pick the officer role.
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
