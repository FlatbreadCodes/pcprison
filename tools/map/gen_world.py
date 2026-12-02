"""Map generator: writes scenes/world/test_yard.tscn, the prison map (a CSG block-out
of the yard and one cell block), plus its spots (named Marker3D places NPCs use),
patrol checkpoints and the Simulation nodes.

This script is the source of the map: test_yard.tscn has never been edited by hand.
To change the map, edit this file, run it, then re-bake the navigation mesh:
    python3 tools/map/gen_world.py
    godot --headless --path . -s res://tools/map/bake_nav.gd
If someone does edit test_yard.tscn in the editor later, running this again
overwrites those edits: move the change into this script first.

Usage: python3 tools/map/gen_world.py [output.tscn]   (default: the real scene)
Needs only Python 3 (no packages). If test_yard_navmesh.res sits next to the
output, the scene links to it; otherwise it gets an unbaked mesh to bake."""
import math, os, sys

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "..", "scenes", "world", "test_yard.tscn")

mats = {
    "asphalt": ("0.33, 0.33, 0.32", 1.0, 0.0),
    "concrete": ("0.62, 0.6, 0.56", 1.0, 0.0),
    "floor": ("0.5, 0.49, 0.45", 0.7, 0.0),
    "paint": ("0.78, 0.76, 0.66", 0.9, 0.0),
    "metal": ("0.24, 0.26, 0.28", 0.5, 0.5),
    "mattress": ("0.55, 0.6, 0.66", 1.0, 0.0),
    "white": ("0.88, 0.88, 0.86", 0.8, 0.0),
    "line": ("0.86, 0.72, 0.18", 0.9, 0.0),
    "dirt": ("0.36, 0.33, 0.26", 1.0, 0.0),
    "locker": ("0.32, 0.4, 0.3", 0.6, 0.3),
}

nodes = []  # (name, type, parent, props list)

def node(name, typ, parent, *props):
    nodes.append((name, typ, parent, list(props)))

def box(parent, name, size, pos, mat):
    node(name, "CSGBox3D", parent,
         f"transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {pos[0]:g}, {pos[1]:g}, {pos[2]:g})",
         f"size = Vector3({size[0]:g}, {size[1]:g}, {size[2]:g})",
         f'material = SubResource("mat_{mat}")')

def span(parent, name, x0, x1, y0, y1, z0, z1, mat):
    """A box given by its min/max corners (easier to read than centre + size)."""
    box(parent, name, (x1 - x0, y1 - y0, z1 - z0), ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), mat)

def group(name, parent="Structure"):
    node(name, "CSGCombiner3D", parent)
    return f"{parent}/{name}"

# ---- Structure: everything solid, merged into one mesh with collision ----
node("Structure", "CSGCombiner3D", ".", "use_collision = true", '__groups="navmesh_source"')

g = group("Ground")
span(g, "YardGround", -18, 18, -0.4, 0, -14, 14, "asphalt")
span(g, "CellBlockFloor", -12, 12, -0.4, 0, -26, -14, "floor")

g = group("YardWalls")
H = 5
span(g, "SouthWall", -18.6, 18.6, 0, H, 14, 14.6, "concrete")
span(g, "WestWall", -18.6, -18, 0, H, -14.6, 14, "concrete")
span(g, "EastWall", 18, 18.6, 0, H, -14.6, 14, "concrete")
span(g, "NorthWallWest", -18.6, -12, 0, H, -14.6, -14, "concrete")
span(g, "NorthWallEast", 12, 18.6, 0, H, -14.6, -14, "concrete")

g = group("CellBlock")
B = 4.5
span(g, "SouthWallWest", -12, -1.5, 0, B, -14.6, -14, "concrete")
span(g, "SouthWallEast", 1.5, 12, 0, B, -14.6, -14, "concrete")
span(g, "DoorLintel", -1.5, 1.5, 3, B, -14.6, -14, "concrete")
span(g, "NorthWall", -12, 12, 0, B, -26, -25.4, "concrete")
# West wall with the doorway into the player wing (Milestone 8).
span(g, "WestWallNorth", -12, -11.4, 0, B, -26, -19.6, "concrete")
span(g, "WestWallSouth", -12, -11.4, 0, B, -17.7, -14, "concrete")
span(g, "WestDoorLintel", -12, -11.4, 2.6, B, -19.6, -17.7, "concrete")
span(g, "EastWall", 11.4, 12, 0, B, -26, -14, "concrete")
span(g, "Roof", -12.2, 12.2, B, B + 0.4, -26.2, -13.8, "concrete")
span(g, "CellHeader", -11.4, 11.4, 3, B, -22.15, -21.85, "paint")
span(g, "OfficerDesk", 7.5, 10, 0, 1.1, -16.6, -15.8, "concrete")

# Six cells along the north wall, each 3.8 m wide and 3.4 m deep, open doors on the east side.
g = group("Cells")
x_edges = [-11.4 + 3.8 * k for k in range(7)]
for k in range(1, 6):
    x = x_edges[k]
    span(g, f"Divider{k}", x - 0.15, x + 0.15, 0, B, -25.4, -22, "paint")
for c in range(6):
    x0, x1 = x_edges[c] + 0.15, x_edges[c + 1] - 0.15
    if c == 0: x0 = x_edges[0]
    if c == 5: x1 = x_edges[6]
    n = c + 1
    door_x0 = x1 - 1.0
    bx = x0 + 0.12
    i = 0
    while bx < door_x0 - 0.05:
        i += 1
        span(g, f"Cell{n}Bar{i}", bx - 0.025, bx + 0.025, 0, 3, -22.025, -21.975, "metal")
        bx += 0.2
    span(g, f"Cell{n}DoorPost", door_x0 - 0.05, door_x0, 0, 3, -22.05, -21.95, "metal")
    span(g, f"Cell{n}Rail", x0, door_x0, 1.15, 1.21, -22.05, -21.95, "metal")
    span(g, f"Cell{n}DoorTop", door_x0, x1, 2.95, 3, -22.05, -21.95, "metal")
    # Bunk bed and toilet.
    bx0 = x0 + 0.1
    span(g, f"Cell{n}LowerBunk", bx0, bx0 + 0.9, 0, 0.42, -25.4, -23.4, "metal")
    span(g, f"Cell{n}LowerMattress", bx0 + 0.05, bx0 + 0.85, 0.42, 0.52, -25.35, -23.45, "mattress")
    span(g, f"Cell{n}UpperBunk", bx0, bx0 + 0.9, 1.45, 1.53, -25.4, -23.4, "metal")
    span(g, f"Cell{n}UpperMattress", bx0 + 0.05, bx0 + 0.85, 1.53, 1.63, -25.35, -23.45, "mattress")
    span(g, f"Cell{n}BunkPost", bx0 + 0.84, bx0 + 0.9, 0.42, 1.45, -23.46, -23.4, "metal")
    span(g, f"Cell{n}Toilet", x1 - 0.55, x1 - 0.1, 0, 0.45, -25.4, -24.85, "white")


# ---- The player wing (Milestone 8): one single cell for each inmate player. ----
# West of the cell block, through a doorway in its west wall (from the day room).
# A corridor runs west with 12 cells on each side: W1-W12 on the north side and
# W13-W24 on the south side, numbered from the day-room end. Each cell has a bunk
# and a footlocker (the player's cell stash). Its own combiner, so the prison's
# CSG doesn't get bigger; it has collision and is part of the navigation mesh.
WING_CELLS = 12            # per side
CW = 2.4                   # cell width (between divider centres)
WX1 = -12.0                # the cell block's outer west wall
WX0 = WX1 - CW * WING_CELLS
WH = 3.6
NZ0, NZ1 = -23.1, -20.05   # north row: back wall outer edge .. front wall inner edge (cell interior -22.95..-20.05)
SZ0, SZ1 = -17.25, -14.6   # south row: front wall .. back wall outer edge (interior -17.25..-14.75)
CZ0, CZ1 = -19.9, -17.4    # corridor
node("PlayerWing", "CSGCombiner3D", ".", "use_collision = true", '__groups="navmesh_source"')
w = "PlayerWing"
span(w, "WingFloor", WX0 - 0.15, WX1, -0.4, 0, NZ0, SZ1, "floor")
span(w, "WingRoof", WX0 - 0.35, WX1, WH, WH + 0.3, NZ0 - 0.2, SZ1 + 0.1, "concrete")
span(w, "WingNorthWall", WX0 - 0.15, WX1, 0, WH, NZ0, NZ0 + 0.15, "concrete")
span(w, "WingSouthWall", WX0 - 0.15, WX1, 0, WH, SZ1 - 0.15, SZ1, "concrete")
span(w, "WingEndWall", WX0 - 0.15, WX0, 0, WH, NZ0, SZ1, "concrete")
player_cells = []   # (id, row, x0, x1) interior x range
for k in range(WING_CELLS):
    xb = WX1 - CW * k          # east edge (day-room side)
    xa = xb - CW
    span(w, f"WingDividerN{k}", xa - 0.075, xa + 0.075, 0, WH, NZ0 + 0.15, -19.9, "paint")
    span(w, f"WingDividerS{k}", xa - 0.075, xa + 0.075, 0, WH, CZ1, SZ1 - 0.15, "paint")
    for row, fz0, fz1 in (("N", -20.05, -19.9), ("S", -17.4, -17.25)):
        n = k + 1 if row == "N" else k + 1 + WING_CELLS
        cid = f"W{n}"
        ix0, ix1 = xa + 0.075, xb - (0.075 if k > 0 else 0.0)
        door0 = ix1 - 1.0
        span(w, f"{cid}Front", ix0, door0, 0, WH, fz0, fz1, "paint")
        span(w, f"{cid}Lintel", door0, ix1, 2.4, WH, fz0, fz1, "paint")
        if row == "N":
            bz0, bz1, lz0, lz1 = -22.95, -22.05, -22.05, -21.6
        else:
            bz0, bz1, lz0, lz1 = -15.65, -14.75, -16.1, -15.65
        span(w, f"{cid}Bunk", ix0 + 0.05, ix0 + 2.0, 0, 0.42, bz0, bz1, "metal")
        span(w, f"{cid}Mattress", ix0 + 0.1, ix0 + 1.95, 0.42, 0.52, bz0 + 0.05, bz1 - 0.05, "mattress")
        span(w, f"{cid}Locker", ix0 + 0.1, ix0 + 0.75, 0, 0.5, lz0, lz1, "locker")
        span(w, f"{cid}LockerLid", ix0 + 0.08, ix0 + 0.77, 0.5, 0.55, lz0 - 0.02, lz1 + 0.02, "metal")
        player_cells.append((cid, row, ix0, ix1, door0, lz0, lz1))

# Day room tables (steel, bolted down).
g = group("DayRoom")
for t, x in enumerate((-6, 0, 6), start=1):
    span(g, f"Table{t}Top", x - 0.8, x + 0.8, 0.72, 0.78, -18.95, -18.05, "metal")
    span(g, f"Table{t}Post", x - 0.08, x + 0.08, 0, 0.72, -18.58, -18.42, "metal")
    s = 0
    for dz in (-0.85, 0.85):
        for dx in (-0.45, 0.45):
            s += 1
            span(g, f"Table{t}Stool{s}", x + dx - 0.16, x + dx + 0.16, 0, 0.46, -18.5 + dz - 0.16, -18.5 + dz + 0.16, "metal")

# Yard props.
g = group("YardProps")
for t, z in enumerate((-6, -1, 4), start=1):
    x = -9
    span(g, f"PicnicTable{t}Top", x - 1.1, x + 1.1, 0.72, 0.8, z - 0.45, z + 0.45, "concrete")
    span(g, f"PicnicTable{t}Base", x - 0.2, x + 0.2, 0, 0.72, z - 0.8, z + 0.8, "concrete")
    span(g, f"PicnicTable{t}BenchA", x - 1.1, x + 1.1, 0.4, 0.46, z - 0.95, z - 0.65, "concrete")
    span(g, f"PicnicTable{t}BenchB", x - 1.1, x + 1.1, 0.4, 0.46, z + 0.65, z + 0.95, "concrete")
# Pull-up bars by the west wall.
span(g, "PullUpPostA", -16.6, -16.48, 0, 2.4, -7.9, -7.78, "metal")
span(g, "PullUpPostB", -16.6, -16.48, 0, 2.4, -6.22, -6.1, "metal")
span(g, "PullUpBar", -16.57, -16.51, 2.3, 2.36, -7.9, -6.1, "metal")
# Basketball hoop on the south wall.
span(g, "HoopPole", 9.92, 10.08, 0, 3.4, 13.6, 13.76, "metal")
span(g, "HoopArm", 9.95, 10.05, 3.0, 3.1, 13.1, 13.76, "metal")
span(g, "Backboard", 9.1, 10.9, 2.7, 3.75, 13.0, 13.06, "white")
span(g, "RimFront", 9.78, 10.22, 3.03, 3.05, 12.52, 12.55, "metal")
span(g, "RimLeft", 9.78, 9.81, 3.03, 3.05, 12.55, 13.0, "metal")
span(g, "RimRight", 10.19, 10.22, 3.03, 3.05, 12.55, 13.0, "metal")

# Guard tower in the south-west corner.
g = group("GuardTower")
tx, tz = -15.4, 11.4
for i, (dx, dz) in enumerate(((-1, -1), (1, -1), (-1, 1), (1, 1)), start=1):
    span(g, f"Leg{i}", tx + dx - 0.12, tx + dx + 0.12, 0, 6, tz + dz - 0.12, tz + dz + 0.12, "metal")
    span(g, f"RoofPost{i}", tx + dx * 1.3 - 0.06, tx + dx * 1.3 + 0.06, 6.2, 8.3, tz + dz * 1.3 - 0.06, tz + dz * 1.3 + 0.06, "metal")
span(g, "Platform", tx - 1.4, tx + 1.4, 6, 6.2, tz - 1.4, tz + 1.4, "concrete")
span(g, "ParapetN", tx - 1.4, tx + 1.4, 6.2, 7.2, tz - 1.4, tz - 1.3, "concrete")
span(g, "ParapetS", tx - 1.4, tx + 1.4, 6.2, 7.2, tz + 1.3, tz + 1.4, "concrete")
span(g, "ParapetW", tx - 1.4, tx - 1.3, 6.2, 7.2, tz - 1.3, tz + 1.3, "concrete")
span(g, "ParapetE", tx + 1.3, tx + 1.4, 6.2, 7.2, tz - 1.3, tz + 1.3, "concrete")
span(g, "TowerRoof", tx - 1.6, tx + 1.6, 8.3, 8.5, tz - 1.6, tz + 1.6, "concrete")

# ---- Markings: paint on the ground, no collision ----
node("Markings", "CSGCombiner3D", ".")
m = "Markings"
y0, y1 = 0, 0.01
L = 0.08
span(m, "CourtBaseline", 4, 16, y0, y1, 13.2 - L, 13.2, "line")
span(m, "CourtHalfLine", 4, 16, y0, y1, 1, 1 + L, "line")
span(m, "CourtSideW", 4, 4 + L, y0, y1, 1, 13.2, "line")
span(m, "CourtSideE", 16 - L, 16, y0, y1, 1, 13.2, "line")
span(m, "KeyW", 8.2, 8.2 + L, y0, y1, 7.4, 13.2, "line")
span(m, "KeyE", 11.8 - L, 11.8, y0, y1, 7.4, 13.2, "line")
span(m, "KeyTop", 8.2, 11.8, y0, y1, 7.4, 7.4 + L, "line")
span(m, "DoorLineW", -2.5, -2.5 + L, y0, y1, -14, -11, "line")
span(m, "DoorLineE", 2.5 - L, 2.5, y0, y1, -14, -11, "line")
span(m, "DoorLineS", -2.5, 2.5, y0, y1, -11, -11 + L, "line")
# Light panels in the cell block ceiling (glow only; the OmniLights do the lighting).
node("CeilingLights", "CSGCombiner3D", ".")
for i, x in enumerate((-6, 6), start=1):
    span("CeilingLights", f"Panel{i}", x - 0.7, x + 0.7, B - 0.06, B, -18.65, -18.35, "lamp")

# ---------------------------------------------------------------- write
def euler_basis(rx, ry, rz):
    # Godot's default YXZ order: R = Ry * Rx * Rz.
    cx, sx, cy, sy, cz, sz = math.cos(rx), math.sin(rx), math.cos(ry), math.sin(ry), math.cos(rz), math.sin(rz)
    Rx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    Ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    Rz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]
    mul = lambda A, B: [[sum(A[i][k] * B[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    return mul(mul(Ry, Rx), Rz)

def tf(basis, origin):
    r = basis
    vals = [r[0][0], r[0][1], r[0][2], r[1][0], r[1][1], r[1][2], r[2][0], r[2][1], r[2][2], *origin]
    return "Transform3D(" + ", ".join(f"{v:.4g}" for v in vals) + ")"

out = []
out.append('[gd_scene format=3]\n')
out.append('[ext_resource type="Script" path="res://scenes/world/world.gd" id="1_world"]\n')
out.append('[ext_resource type="Script" path="res://scripts/sim/game_clock.gd" id="2_clock"]\n')
out.append('[ext_resource type="Script" path="res://scripts/npc/npc_director.gd" id="3_director"]\n')
out.append('[ext_resource type="Script" path="res://scripts/npc/npc_interactions.gd" id="5_interactions"]\n')
out.append('[ext_resource type="PackedScene" path="res://scenes/door/door.tscn" id="6_door"]\n')
out.append('[ext_resource type="Script" path="res://scripts/officer/officer_duties.gd" id="7_duties"]\n')
out.append('[ext_resource type="Script" path="res://scripts/officer/incident_reports.gd" id="8_reports"]\n')
out.append('[ext_resource type="Script" path="res://scripts/officer/discipline.gd" id="9_discipline"]\n')
out.append('[ext_resource type="Script" path="res://scripts/raid/deploy_point.gd" id="10_deploy"]\n')
out.append('[ext_resource type="Script" path="res://scripts/raid/instance_manager.gd" id="11_instances"]\n')
out.append('[ext_resource type="Script" path="res://scripts/items/inventory_service.gd" id="12_inventory"]\n')
out.append('[ext_resource type="Script" path="res://scripts/items/supply_shelf.gd" id="13_shelf"]\n')
import os
NAVMESH = os.path.join(os.path.dirname(os.path.abspath(OUT)), "test_yard_navmesh.res")
HAVE_NAV = os.path.exists(NAVMESH)
if HAVE_NAV:
    out.append('[ext_resource type="NavigationMesh" path="res://scenes/world/test_yard_navmesh.res" id="4_navmesh"]\n')
for k, (col, rough, metal) in mats.items():
    out.append(f'[sub_resource type="StandardMaterial3D" id="mat_{k}"]\nalbedo_color = Color({col}, 1)\nroughness = {rough}' + (f"\nmetallic = {metal}" if metal else "") + "\n")
out.append('[sub_resource type="StandardMaterial3D" id="mat_lamp"]\nshading_mode = 0\nalbedo_color = Color(1, 0.97, 0.88, 1)\n')
out.append('[sub_resource type="ProceduralSkyMaterial" id="sky_material"]\nsky_top_color = Color(0.36, 0.5, 0.68, 1)\nsky_horizon_color = Color(0.66, 0.68, 0.7, 1)\nground_bottom_color = Color(0.2, 0.19, 0.17, 1)\nground_horizon_color = Color(0.66, 0.68, 0.7, 1)\n')
out.append('[sub_resource type="Sky" id="sky"]\nsky_material = SubResource("sky_material")\n')
out.append('[sub_resource type="Environment" id="environment"]\nbackground_mode = 2\nsky = SubResource("sky")\nambient_light_source = 2\nambient_light_color = Color(0.55, 0.58, 0.64, 1)\nambient_light_energy = 0.55\ntonemap_mode = 2\n')
if not HAVE_NAV:
    out.append('[sub_resource type="NavigationMesh" id="navmesh"]\ngeometry_parsed_geometry_type = 0\ngeometry_source_geometry_mode = 1\ngeometry_source_group_name = &"navmesh_source"\ncell_size = 0.1\ncell_height = 0.1\nagent_height = 1.8\nagent_radius = 0.3\nagent_max_climb = 0.3\n')
out.append('[sub_resource type="PlaneMesh" id="outer_ground_mesh"]\nmaterial = SubResource("mat_dirt")\nsize = Vector2(200, 200)\n')

out.append('[node name="TestYard" type="Node3D"]\nscript = ExtResource("1_world")\n')
out.append('[node name="WorldEnvironment" type="WorldEnvironment" parent="."]\nenvironment = SubResource("environment")\n')
out.append(f'[node name="Sun" type="DirectionalLight3D" parent="."]\ntransform = {tf(euler_basis(math.radians(-52), math.radians(-35), 0), (0, 20, 0))}\nlight_energy = 0.85\nshadow_enabled = true\ndirectional_shadow_mode = 1\ndirectional_shadow_max_distance = 40.0\n')
for i, x in enumerate((-6, 6), start=1):
    out.append(f'[node name="CellBlockLight{i}" type="OmniLight3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, 4.0, -19.5)\nlight_color = Color(1, 0.95, 0.85, 1)\nlight_energy = 1.4\nomni_range = 9.0\n')
for i, x in enumerate((-15.5, -22.5, -29.5, -36.5), start=1):
    out.append(f'[node name="WingLight{i}" type="OmniLight3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, 3.1, -18.65)\nlight_color = Color(1, 0.95, 0.85, 1)\nlight_energy = 1.2\nomni_range = 7.0\n')
out.append('[node name="OuterGround" type="MeshInstance3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, -0.05, 0)\ncast_shadow = 0\nmesh = SubResource("outer_ground_mesh")\n')
for name, typ, parent, props in nodes:
    groups = "".join(p[9:] for p in props if p.startswith("__groups="))
    props = [p for p in props if not p.startswith("__groups=")]
    head = f'[node name="{name}" type="{typ}" parent="{parent}"' + (f' groups=[{groups}]' if groups else '') + ']\n'
    out.append(head + "".join(p + "\n" for p in props))
out.append('[node name="SpawnPoints" type="Node3D" parent="."]\n')
i = 0
for z in (-9.5, -7.5):
    for x in (-3, -1, 1, 3):
        i += 1
        out.append(f'[node name="Spawn{i}" type="Marker3D" parent="SpawnPoints"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, 0.05, {z})\n')
out.append('[node name="Players" type="Node3D" parent="."]\n')
out.append('[node name="PlayerSpawner" type="MultiplayerSpawner" parent="."]\n_spawnable_scenes = PackedStringArray("res://scenes/player/player.tscn")\nspawn_path = NodePath("../Players")\n')

# ---- The cell block's entrance door (closes for lock-in) ----
out.append('[node name="EntranceDoor" parent="." instance=ExtResource("6_door")]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, -14.3)\n')

# ---- Navigation ----
out.append('[node name="Navigation" type="NavigationRegion3D" parent="."]\nnavigation_mesh = ' + ('ExtResource("4_navmesh")' if HAVE_NAV else 'SubResource("navmesh")') + '\n')

# ---- Spots: named places NPCs go to. Spots/<area>/<name>. Optional seat = where they sit or lie. ----
def face(px, pz, tx, tz):
    return math.atan2(-(tx - px), -(tz - pz))
spot_areas = {}
def spot(area, name, x, z, yaw=0.0, seat=None, label=None):
    spot_areas.setdefault(area, []).append((name, x, z, yaw, seat, label, None, None, None))

for c in range(6):
    cid = f"C{c+1}"
    x0, x1 = x_edges[c] + 0.15, x_edges[c + 1] - 0.15
    if c == 0: x0 = x_edges[0]
    if c == 5: x1 = x_edges[6]
    bx0 = x0 + 0.1
    door_x0 = x1 - 1.0
    for b, (sz, seat_y) in enumerate(((-24.7, 0.52), (-23.4, 1.63))):
        spot("cell_stand", f"{cid}_{b}", bx0 + 1.35, sz, math.pi / 2)
        spot("cell_bunk", f"{cid}_{b}", bx0 + 1.35, -24.0, math.pi / 2, (bx0 + 0.45, seat_y, -24.4))
        spot("cell_door", f"{cid}_{b}", door_x0 + 0.5 - b * 1.0, -21.35, math.pi)
for t, x in enumerate((-6, 0, 6), start=1):
    i = 0
    for dz, sz in ((-0.85, -19.75), (0.85, -17.25)):
        for dx in (-0.45, 0.45):
            i += 1
            spot("dayroom_seats", f"T{t}_{i}", x + dx, sz, face(x + dx, sz, x + dx, -18.5), (x + dx, 0.46, -18.5 + dz))
for i, (x, z) in enumerate(((-10.3, -15.4), (-8.6, -15.3), (-3.6, -15.4), (3.6, -15.4), (10.6, -19.2), (-10.6, -19.6)), start=1):
    spot("dayroom_hang", f"H{i}", x, z, face(x, z, 0, -18.5))
for i, (x, z) in enumerate(((-4, -20.9), (2, -20.9), (9, -20.6), (-9, -17.0)), start=1):
    spot("dayroom_work", f"W{i}", x, z, face(x, z, x, -18.5))
spot("officer_station", "Desk", 8.75, -15.2, 0.0)
spot("staff_door", "Exit", 11.0, -17.6, -math.pi / 2)
patrol = [(8.75, -17.4), (4, -20.7), (-4, -20.7), (-10.6, -20.7), (-10.6, -16.2), (0, -15.8), (0, -12), (-6, -4),
          (-12, 4), (-2, 9), (8, 6), (13, -6), (2, -11), (0, -16)]
for i, (x, z) in enumerate(patrol, start=1):
    nx, nz = patrol[i % len(patrol)]
    spot("patrol", f"P{i:02d}", x, z, face(x, z, nx, nz))
for i, (x, z) in enumerate(((6, 10), (9, 9), (12, 10.5), (10, 6.5), (7, 4), (13, 5)), start=1):
    spot("yard_court", f"B{i}", x, z, face(x, z, 10, 13))
i = 0
for z in (-6, -1, 4):
    for dz in (-1.3, 1.3):
        for dx in (-0.6, 0.6):
            i += 1
            seat = (-9 + dx, 0.46, z + (0.8 if dz > 0 else -0.8))
            spot("yard_tables", f"S{i:02d}", -9 + dx, z + dz, face(-9 + dx, z + dz, -9 + dx, z), seat)
for i, (x, z) in enumerate(((-15.9, -7.0), (-15.6, -5.2), (-14.4, -8.6), (-14.4, -4.6)), start=1):
    spot("yard_workout", f"X{i}", x, z, -math.pi / 2 if i == 1 else face(x, z, -16.5, -7))
for i, (x, z) in enumerate(((17.3, -10), (17.3, -6), (17.3, -2), (17.3, 2), (-10, 13.3), (-4, 13.3), (0, 13.3)), start=1):
    spot("yard_wall", f"L{i}", x, z, face(x, z, 0, 0))
for i, (x, z) in enumerate(((-5, -6), (3, -3), (-2, 5), (6, -9), (-12, 9), (14, -2)), start=1):
    spot("yard_work", f"Y{i}", x, z, face(x, z, 0, 0))
# Officer patrol checkpoints (free order; the label is what the HUD shows).
for name, label, x, z in (("DayRoom", "Day room", 0.0, -16.2), ("CellRow", "Cell row", -6.0, -20.8),
                          ("YardTables", "Yard tables", -6.8, 1.5), ("Court", "Basketball court", 10.0, 7.0),
                          ("Tower", "Guard tower", -13.2, 9.2)):
    spot("checkpoints", name, x, z, 0.0, None, label)
# The player wing's cells: one marker per cell where a player stands to open the
# footlocker (their stash), with the cell's inside as a box and its door spot.
for cid, row, ix0, ix1, door0, lz0, lz1 in player_cells:
    north = row == "N"
    lx, lz = ix0 + 0.43, (lz1 + 0.45) if north else (lz0 - 0.45)
    box = (ix0, -22.95 if north else -17.25, ix1, -20.05 if north else -14.75)
    door = (door0 + 0.5, -19.3 if north else -17.95)
    spot_areas.setdefault("player_cells", []).append((cid, lx, lz, 0.0 if not north else math.pi, None, None, box, door, ((ix0 + 0.425), (lz0 + lz1) / 2)))
spot("zone_wing", "Min", WX0, CZ0 - 3.1)
spot("zone_wing", "Max", WX1, CZ1 + 2.7)
# The cell block's inside, as two corner markers (used to tell inside from outside).
spot("zone_cellblock", "Min", -11.4, -25.4)
spot("zone_cellblock", "Max", 11.4, -14.6)

out.append('[node name="Spots" type="Node3D" parent="."]\n')
for area, items in spot_areas.items():
    out.append(f'[node name="{area}" type="Node3D" parent="Spots"]\n')
    for name, x, z, yaw, seat, label, cbox, cdoor, locker in items:
        b = euler_basis(0, yaw, 0)
        extra = f"\nmetadata/seat = Vector3({seat[0]:.3f}, {seat[1]:.3f}, {seat[2]:.3f})" if seat else ""
        extra += f'\nmetadata/label = "{label}"' if label else ""
        if cbox:
            extra += f"\nmetadata/box = Vector4({cbox[0]:.3f}, {cbox[1]:.3f}, {cbox[2]:.3f}, {cbox[3]:.3f})"
            extra += f"\nmetadata/door = Vector3({cdoor[0]:.3f}, 0, {cdoor[1]:.3f})"
            extra += f"\nmetadata/locker = Vector3({locker[0]:.3f}, 0.5, {locker[1]:.3f})"
        out.append(f'[node name="{name}" type="Marker3D" parent="Spots/{area}"]\ntransform = {tf(b, (round(x, 3), 0.0, round(z, 3)))}{extra}\n')

# ---- Simulation (server logic) and NPC bodies ----
out.append('[node name="Simulation" type="Node" parent="."]\n')
out.append('[node name="Clock" type="Node" parent="Simulation"]\nscript = ExtResource("2_clock")\n')
out.append('[node name="NpcDirector" type="Node" parent="Simulation"]\nscript = ExtResource("3_director")\n')
out.append('[node name="Interactions" type="Node" parent="Simulation"]\nscript = ExtResource("5_interactions")\n')
out.append('[node name="OfficerDuties" type="Node" parent="Simulation"]\nscript = ExtResource("7_duties")\n')
out.append('[node name="IncidentReports" type="Node" parent="Simulation"]\nscript = ExtResource("8_reports")\n')
out.append('[node name="Discipline" type="Node" parent="Simulation"]\nscript = ExtResource("9_discipline")\n')
out.append('[node name="Inventory" type="Node" parent="Simulation"]\nscript = ExtResource("12_inventory")\n')
out.append('[node name="Npcs" type="Node3D" parent="."]\n')
out.append('[node name="NpcSpawner" type="MultiplayerSpawner" parent="."]\n_spawnable_scenes = PackedStringArray("res://scenes/npc/npc.tscn")\nspawn_path = NodePath("../Npcs")\n')

# ---- Scavenging (Milestone 7): the deployment hatch on the yard's east wall, and the
# instances (each a copy of scenes/raid/raid_test.tscn, placed 1 km+ away by the manager).
# The hatch has no collision, so the navigation mesh and NPC routes are unchanged.
out.append(f'[node name="DeployPoint" type="Node3D" parent="."]\ntransform = {tf(euler_basis(0, -math.pi / 2, 0), (17.9, 0.0, 11.0))}\nscript = ExtResource("10_deploy")\n')
out.append('[node name="Instances" type="Node3D" parent="."]\nscript = ExtResource("11_instances")\n')
out.append('[node name="InstanceSpawner" type="MultiplayerSpawner" parent="."]\n_spawnable_scenes = PackedStringArray("res://scenes/raid/raid_test.tscn")\nspawn_path = NodePath("../Instances")\n')
# ---- Milestone 8: the test supply shelf by the east wall, near the hatch (test items only;
# there's no loot yet). Built in code (supply_shelf.gd); its collision box isn't in the
# navigation mesh's source group, so NPC routes are unchanged.
out.append(f'[node name="SupplyShelf" type="Node3D" parent="."]\ntransform = {tf(euler_basis(0, -math.pi / 2, 0), (17.75, 0.0, 6.6))}\nscript = ExtResource("13_shelf")\n')
print("spots:", {a: len(v) for a, v in spot_areas.items()})

with open(OUT, "w") as f:
    f.write("\n".join(out))
print("nodes:", len(nodes), "boxes:", sum(1 for n in nodes if n[1] == "CSGBox3D"))
