# Development tools

These rebuild project data from source. They're the source of truth for the map and the
starting NPC data: the generated files in `scenes/` and `data/` are their output. Godot
ignores this folder (`.gdignore`), so none of it ships in the game.

Run them from the project folder (`godot` = your Godot 4.5.1 executable).

| Tool | Makes | Run |
|---|---|---|
| `map/gen_world.py` | `scenes/world/test_yard.tscn`: the prison map (CSG blocks), its spots (where NPCs stand, sit, sleep, patrol), patrol checkpoints, spawn points, and the Simulation nodes | `python3 tools/map/gen_world.py` |
| `map/bake_nav.gd` | `scenes/world/test_yard_navmesh.res`: where NPCs can walk | `godot --headless --path . -s res://tools/map/bake_nav.gd` |
| `data/build_data.gd` | `data/roster/starting_roster.tres` (13 NPCs, 2 gangs, starting relationships) and `data/schedule/standard_day.tres` (the day and officer shifts) | `godot --headless --path . -s res://tools/data/build_data.gd` |

## Changing the map
1. Edit `tools/map/gen_world.py` (boxes are `span(parent, name, x0, x1, y0, y1, z0, z1, material)`;
   places are `spot(area, name, x, z, yaw, seat, label)`).
2. `python3 tools/map/gen_world.py` (prints how many spots of each kind it wrote).
3. `godot --headless --path . -s res://tools/map/bake_nav.gd` (prints the polygon count; exits 1 on failure).
4. Run the game or the tests (`tests/run_all.sh quick` at least).

`test_yard.tscn` has never been edited by hand. If you edit it in the Godot editor, running
the generator again overwrites that: put the change into the generator instead.

`gen_world.py` links the scene to `test_yard_navmesh.res` only when that file exists next to
its output; otherwise it writes an unbaked mesh, and `bake_nav.gd` bakes a new one with the
same settings (cell 0.1, agent radius 0.3, height 1.8).

## Changing the starting NPCs or the schedule
Edit `tools/data/build_data.gd`, run it, then commit the two `.tres` files. (Or edit the
`.tres` files in the Godot inspector, but then also make the change in `build_data.gd`, or the
next run undoes it.) Changing this data changes `GameData.fingerprint()`: servers and players
must all have the same data to play together, and existing world saves warn that they were made
with different starting data (they still load).

## Checked (Milestone 6)
Run from these locations, all three tools reproduce what's committed: the map scene byte for
byte; the navigation mesh with identical vertices and polygons (312 and 304), including when
its file is missing; the roster and schedule with identical content and the same data
fingerprint (only Godot's random internal resource ids differ).

## Not kept
`gen_world_m1.py` (the Milestone 1 map) was superseded by `gen_world.py` and isn't in the
repository; a copy is in the Milestone 6 backup (`scratch-tools.tgz`).
