"""Raid map generator: writes scenes/raid/raid_test.tscn, the scavenging area
("the Old Workshops": a disused industrial wing, 64 x 48 m). Milestone 7 made the
shell; Milestone 9 adds named rooms (workshop, laundry, maintenance office, kitchen
stores, loading dock), searchable containers and floor loot spots (LootSpots/), and
three extraction points (Extractions/).

LootSpots/<name> (Marker3D) carry metadata: kind ("container" or "floor"), table (a
table in data/raids/loot_tables.json) and, for containers, container (a container
kind there). Containers are solid boxes in Geometry; floor loot is drawn by the game.
Extractions/<name> (Marker3D) carry metadata: label and radius (metres, on the ground).
The first extraction is the east gate where M7's single exit was (its tests use it).

Unlike the prison map it uses plain StaticBody3D boxes (a visible box plus a
collision box each), not CSG: collision exists the moment an instance is created,
so a player sent in at once can't fall through a floor that hasn't built yet.
There is no navigation mesh (no NPCs in raids yet).

Every instance is a copy of this scene, placed far from the prison by the
server's instance manager (scripts/raid/instance_manager.gd). Everything here
is relative to the scene's own origin: floor at y = 0, centred on (0, 0, 0).

Usage: python3 tools/map/gen_raid_test.py [output.tscn]   (default: the real scene)
"""
import math, os, sys

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "..", "scenes", "raid", "raid_test.tscn")

mats = {
    "floor": ("0.36, 0.35, 0.33", 0.95, 0.0),
    "concrete": ("0.52, 0.5, 0.47", 1.0, 0.0),
    "brick": ("0.45, 0.3, 0.25", 1.0, 0.0),
    "rust": ("0.42, 0.26, 0.16", 0.8, 0.3),
    "metal": ("0.3, 0.32, 0.34", 0.5, 0.5),
    "crate": ("0.5, 0.38, 0.22", 0.9, 0.0),
    "hazard": ("0.85, 0.7, 0.12", 0.8, 0.0),
    "red": ("0.6, 0.12, 0.1", 0.6, 0.2),
    "white": ("0.78, 0.8, 0.78", 0.5, 0.1),
}

boxes = []  # (name, size, centre, yaw_degrees, material)


def box(name, x0, x1, y0, y1, z0, z1, mat, yaw=0.0):
    boxes.append((name, (x1 - x0, y1 - y0, z1 - z0), ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), yaw, mat))


# Floor and outer walls (64 x 48, 6 m high), with the entrance and exit gaps.
W, D, H = 32, 24, 6
box("Floor", -W, W, -0.4, 0, -D, D, "floor")
box("NorthWall", -W - 0.5, W + 0.5, 0, H, -D - 0.5, -D, "brick")
box("SouthWall", -W - 0.5, W + 0.5, 0, H, D, D + 0.5, "brick")
box("WestWall", -W - 0.5, -W, 0, H, -D, D, "brick")
box("EastWallNorth", W, W + 0.5, 0, H, -D, -2.5, "brick")
box("EastWallSouth", W, W + 0.5, 0, H, 2.5, D, "brick")
box("ExitLintel", W, W + 0.5, 3.4, H, -2.5, 2.5, "brick")
box("ExitBack", W + 3, W + 3.5, 0, H, -3, 3, "concrete")       # the exit passage, closed at the end
box("ExitSideA", W + 0.5, W + 3.5, 0, H, -3.0, -2.5, "concrete")
box("ExitSideB", W + 0.5, W + 3.5, 0, H, 2.5, 3.0, "concrete")
box("ExitFloor", W, W + 3.5, -0.4, 0, -3, 3, "floor")

# A central corridor (x -20..20, z -3..3) between a north and a south wing.
for side, z0, z1 in (("North", -3.4, -3.0), ("South", 3.0, 3.4)):
    # walls with three doorways each
    box(f"Corridor{side}A", -20, -13, 0, 4, z0, z1, "concrete")
    box(f"Corridor{side}B", -10, 1, 0, 4, z0, z1, "concrete")
    box(f"Corridor{side}C", 4, 14, 0, 4, z0, z1, "concrete")
    box(f"Corridor{side}D", 17, 20, 0, 4, z0, z1, "concrete")

# North wing: a machine hall (rows of heavy machines) and a small office.
for i, x in enumerate((-16, -10, -4, 2, 8)):
    box(f"Machine{i + 1}", x - 1.2, x + 1.2, 0, 1.8, -15, -11, "metal")
    box(f"Machine{i + 1}Top", x - 0.4, x + 0.4, 1.8, 2.6, -14, -12, "rust")
box("OfficeWallSouth", 14, 28, 0, 3.2, -12.2, -11.8, "concrete")
box("OfficeWallWest", 13.8, 14.2, 0, 3.2, -24, -15, "concrete")
box("OfficeDesk", 20, 23, 0, 0.8, -20, -18.8, "crate")
box("OfficeCabinet", 26.5, 27.5, 0, 2, -23.5, -21, "metal")

# South wing: a storage hall with shelving rows and stacked crates.
for i, z in enumerate((8, 12, 16)):
    box(f"Shelf{i + 1}", -24, -8, 0, 2.6, z - 0.4, z + 0.4, "rust")
for i, (x, z, s) in enumerate(((2, 8, 1.2), (3.4, 8.2, 1.0), (2.6, 9.4, 1.0), (10, 14, 1.4), (11.6, 14.4, 1.0),
                                (-28, 20, 1.2), (-26.6, 20.4, 1.0), (24, 9, 1.2), (25.5, 9.2, 1.0), (24.6, 10.6, 1.0))):
    box(f"Crate{i + 1}", x - s / 2, x + s / 2, 0, s, z - s / 2, z + s / 2, "crate")
box("CrateStacked1", 2.0, 3.0, 1.2, 2.2, 7.6, 8.6, "crate")
# A raised loading dock with a ramp (south-east).
box("LoadingDock", 14, 30, 0, 1.2, 16, 23.5, "concrete")
box("DockEdge", 14, 30, 1.2, 1.3, 15.9, 16.1, "hazard")
boxes.append(("DockRamp", (6.2, 0.3, 4), (11.1, 0.55, 19.5), 0.0, "concrete"))  # tilted below
box("DockRail", 14, 30, 1.2, 2.2, 23.4, 23.5, "metal")

# Corridor clutter: barrels and a fallen beam.
for i, (x, z) in enumerate(((-6, -1.5), (-5.2, -1.9), (7, 1.6), (12, -1.8))):
    box(f"Barrel{i + 1}", x - 0.35, x + 0.35, 0, 1.0, z - 0.35, z + 0.35, "rust")
box("FallenBeam", -2, 3, 0, 0.4, 1.2, 1.6, "metal")

# --- Milestone 9: rooms and containers ---------------------------------------------
# The laundry: the north-west corner, walled off from the workshop (x = -20) and from
# the start hall (z = -3.4), with a door at x -26..-23.
box("LaundryWallEast", -20.2, -19.8, 0, 4, -24, -3.4, "concrete")
box("LaundryWallSouthA", -32, -26, 0, 4, -3.4, -3.0, "concrete")
box("LaundryWallSouthB", -23, -20.2, 0, 4, -3.4, -3.0, "concrete")

spots = []        # (name, kind, table, container kind or None, x, y, z)
CONTAINER_LOOK = {   # size (w along x, h, d along z) and material per container kind
    "locker": ((0.5, 1.9, 0.7), "metal"), "toolbox": ((0.7, 0.4, 0.4), "red"), "cabinet": ((0.6, 1.6, 1.2), "metal"),
    "crate": ((1.1, 1.0, 1.1), "crate"), "washer": ((0.8, 1.0, 0.8), "white"), "shelf": None, "fridge": ((1.1, 2.0, 0.8), "white"),
    "bench": ((2.4, 0.9, 0.9), "rust"), "drawer": None,
}


def container(name, kind, table, x, z, y=0.0, size=None, solid=True):
    """A searchable container: a solid box (unless it's part of existing furniture) and its spot."""
    look = CONTAINER_LOOK.get(kind)
    if solid and look:
        (w, h, d), mat = look
        if size:
            w, h, d = size
        box("Loot_" + name, x - w / 2, x + w / 2, y, y + h, z - d / 2, z + d / 2, mat)
    spots.append((name, "container", table, kind, x, y, z))


def floor(name, table, x, z, y=0.0):
    spots.append((name, "floor", table, None, x, y, z))


# Workshop (the machine hall): benches on the north wall, toolboxes by the machines,
# staff lockers against the laundry wall.
container("WsBench1", "bench", "workshop_bench", -12, -23.2)
container("WsBench2", "bench", "workshop_bench", 0, -23.2)
container("WsBench3", "bench", "workshop_bench", 9, -23.2)
container("WsToolbox1", "toolbox", "workshop_toolbox", -13, -9)
container("WsToolbox2", "toolbox", "workshop_toolbox", -1, -9.5)
container("WsToolbox3", "toolbox", "workshop_toolbox", 5, -17)
for i, z in enumerate((-22.0, -21.2, -20.4)):
    container("WsLocker%d" % (i + 1), "locker", "staff_locker", -19.55, z)
# Laundry: washing machines on the west wall, a staff locker on the north wall.
for i, z in enumerate((-22.0, -20.8, -19.6, -18.4)):
    container("Washer%d" % (i + 1), "washer", "laundry_washer", -31.5, z)
container("LaundryLocker", "locker", "staff_locker", -24, -23.6, size=(0.7, 1.9, 0.5))
container("LaundryBasket", "crate", "laundry_washer", -21, -10, size=(0.9, 0.7, 0.9))
# Maintenance office (north-east): the desk's drawer, the old cabinet, another cabinet, a toolbox.
container("OfficeDrawer", "drawer", "office_drawer", 21.5, -19.4, solid=False)
container("OfficeCabinet1", "cabinet", "maintenance_cabinet", 27, -22.25, solid=False)
container("OfficeCabinet2", "cabinet", "maintenance_cabinet", 14.6, -21, size=(0.6, 1.6, 1.2))
container("OfficeToolbox", "toolbox", "workshop_toolbox", 30, -14)
# Kitchen stores (the shelving hall): shelf bins on the shelves, cold stores on the south wall.
for i, (x, z) in enumerate(((-20, 8), (-12, 12), (-18, 16), (-10, 8))):
    container("Shelf%d" % (i + 1), "shelf", "stores_shelf", x, z, solid=False)
for i, x in enumerate((-22.0, -20.6, -19.2)):
    container("Fridge%d" % (i + 1), "fridge", "kitchen_fridge", x, 23.5)
# Storage and the loading dock: crates (some of the old ones), crates on the dock, staff lockers.
container("Crate1", "crate", "dock_crate", 2, 8, solid=False)
container("Crate4", "crate", "dock_crate", 10, 14, solid=False)
container("Crate8", "crate", "dock_crate", 24, 9, solid=False)
container("Crate6", "crate", "dock_crate", -28, 20, solid=False)
container("DockCrate1", "crate", "dock_crate", 18, 21, y=1.2, size=(1.2, 1.2, 1.2))
container("DockCrate2", "crate", "dock_crate", 21.5, 18, y=1.2, size=(1.2, 1.2, 1.2))
for i, x in enumerate((0.0, 0.8, 1.6)):
    container("DockLocker%d" % (i + 1), "locker", "staff_locker", x, 23.6, size=(0.7, 1.9, 0.5))

# Floor loot: odd bits lying about (no box; the game draws them).
floor("FloorCorridorW", "floor_scrap", -15, 0)
floor("FloorCorridorM", "floor_supplies", 0, -1)
floor("FloorCorridorE", "floor_scrap", 15, 1)
floor("FloorWorkshop1", "floor_scrap", -7, -7)
floor("FloorWorkshop2", "floor_scrap", 4, -20)
floor("FloorLaundry1", "floor_supplies", -26, -10)
floor("FloorLaundry2", "floor_supplies", -23, -20)
floor("FloorOffice", "floor_supplies", 18, -14)
floor("FloorStores1", "floor_supplies", -16, 10)
floor("FloorStores2", "floor_supplies", -14, 14)
floor("FloorStores3", "floor_scrap", -6, 20)
floor("FloorDock1", "floor_scrap", 16.5, 18.5, y=1.2)
floor("FloorSouth1", "floor_scrap", 20, 6)
floor("FloorSouth2", "floor_supplies", -4, 6)

# Extraction points: the east gate (M7's exit), a shutter on the loading dock and a
# drain hatch in the laundry. Players stand within the radius and hold E for 3 s.
extractions = [("EastGate", "East gate", 31.0, 0.0, 0.0, 3.0),
               ("DockShutter", "Loading dock shutter", 27.0, 1.2, 21.0, 2.5),
               ("DrainHatch", "Laundry drain hatch", -26.0, 0.0, -15.0, 2.0)]
box("ShutterFrame", 24.6, 29.4, 1.2, 4.4, 23.55, 23.95, "metal")
box("ShutterSlats", 25, 29, 1.2, 4.0, 23.45, 23.55, "hazard")
box("DrainHatchPlate", -27, -25, 0.0, 0.03, -16, -14, "metal")
box("DrainHatchRim", -27.2, -24.8, 0.0, 0.02, -16.2, -13.8, "hazard")

# Hazard stripes marking the start and the exit.
box("StartStripe", -31.8, -26, 0.0, 0.02, -3, 3, "hazard")
box("ExitStripe", 27, 31.9, 0.0, 0.02, -3, 3, "hazard")

starts = [(-29.5, z) for z in (-2.25, -0.75, 0.75, 2.25)] + [(-27.5, z) for z in (-2.25, -0.75, 0.75, 2.25)]


def rot_basis(yaw_deg, pitch_deg=0.0):
    y, p = math.radians(yaw_deg), math.radians(pitch_deg)
    cy, sy, cp, sp = math.cos(y), math.sin(y), math.cos(p), math.sin(p)
    # R = Ry(yaw) * Rz(pitch): Godot Transform3D basis columns written row-major as xx, xy, xz, yx, ...
    m = [[cy * cp, -cy * sp, sy], [sp, cp, 0.0], [-sy * cp, sy * sp, cy]]
    return m


def tf(m, pos):
    return "Transform3D(%s, %s, %s, %s, %s, %s, %s, %s, %s, %g, %g, %g)" % tuple(
        ["%.5f" % m[r][c] for r in range(3) for c in range(3)] + list(pos))


out = []
sizes = {}
for name, size, centre, yaw, mat in boxes:
    key = ("%.3f_%.3f_%.3f" % size).replace(".", "p")
    sizes.setdefault(key, size)
n_sub = len(mats) + 2 * len(sizes) + 1
out.append(f'[gd_scene load_steps={n_sub + 2} format=3]\n\n')
out.append('[ext_resource type="Script" path="res://scripts/raid/raid_instance.gd" id="1_raid"]\n\n')
for m, (col, rough, metal) in mats.items():
    out.append(f'[sub_resource type="StandardMaterial3D" id="mat_{m}"]\nalbedo_color = Color({col}, 1)\nroughness = {rough}\nmetallic = {metal}\n\n')
for key, s in sizes.items():
    out.append(f'[sub_resource type="BoxMesh" id="mesh_{key}"]\nsize = Vector3({s[0]:g}, {s[1]:g}, {s[2]:g})\n\n')
    out.append(f'[sub_resource type="BoxShape3D" id="shape_{key}"]\nsize = Vector3({s[0]:g}, {s[1]:g}, {s[2]:g})\n\n')
out.append('[sub_resource type="SceneReplicationConfig" id="sync_config"]\n'
           'properties/0/path = NodePath(".:instance_id")\nproperties/0/spawn = true\nproperties/0/replication_mode = 0\n'
           'properties/1/path = NodePath(".:player_count")\nproperties/1/spawn = true\nproperties/1/replication_mode = 2\n'
           # Where the server placed this copy (its slot): sent once, when it spawns on a client.
           'properties/2/path = NodePath(".:position")\nproperties/2/spawn = true\nproperties/2/replication_mode = 0\n\n')

out.append('[node name="RaidTest" type="Node3D"]\nscript = ExtResource("1_raid")\n\n')
out.append('[node name="InstanceSync" type="MultiplayerSynchronizer" parent="."]\nroot_path = NodePath("..")\n'
           'replication_config = SubResource("sync_config")\nvisibility_update_mode = 2\n\n')
out.append('[node name="Geometry" type="StaticBody3D" parent="."]\n\n')
for name, size, centre, yaw, mat in boxes:
    key = ("%.3f_%.3f_%.3f" % size).replace(".", "p")
    m = rot_basis(yaw, 11.0 if name == "DockRamp" else 0.0)  # the ramp rises towards the dock (+x)
    out.append(f'[node name="{name}" type="MeshInstance3D" parent="Geometry"]\ntransform = {tf(m, centre)}\n'
               f'mesh = SubResource("mesh_{key}")\nsurface_material_override/0 = SubResource("mat_{mat}")\n\n')
    out.append(f'[node name="{name}Shape" type="CollisionShape3D" parent="Geometry"]\ntransform = {tf(m, centre)}\n'
               f'shape = SubResource("shape_{key}")\n\n')

out.append('[node name="StartPoints" type="Node3D" parent="."]\n\n')
for i, (x, z) in enumerate(starts, start=1):
    out.append(f'[node name="Start{i}" type="Marker3D" parent="StartPoints"]\n'
               f'transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x:g}, 0.05, {z:g})\n\n')

# The extraction points: a marker each, with a light and a sign.
out.append('[node name="Extractions" type="Node3D" parent="."]\n\n')
for name, label, x, y, z, radius in extractions:
    out.append(f'[node name="{name}" type="Marker3D" parent="Extractions"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x:g}, {y:g}, {z:g})\n'
               f'metadata/label = "{label}"\nmetadata/radius = {radius:g}\n\n')
    out.append(f'[node name="Light" type="OmniLight3D" parent="Extractions/{name}"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3, 0)\n'
               'light_color = Color(0.4, 1, 0.5, 1)\nlight_energy = 2.0\nomni_range = 8.0\n\n')
    out.append(f'[node name="Sign" type="Label3D" parent="Extractions/{name}"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 3.6, 0)\n'
               'billboard = 1\npixel_size = 0.01\nmodulate = Color(0.55, 1, 0.6, 1)\noutline_size = 10\nfont_size = 56\n'
               'visibility_range_begin = 4.0\n'
               f'text = "EXTRACT: {label.upper()}\\nhold E here (3 s)"\n\n')

# Loot spots (containers and floor loot), read by scripts/raid/raid_instance.gd.
out.append('[node name="LootSpots" type="Node3D" parent="."]\n\n')
for name, kind, table, ckind, x, y, z in spots:
    meta = f'metadata/kind = "{kind}"\nmetadata/table = "{table}"\n'
    if ckind:
        meta += f'metadata/container = "{ckind}"\n'
    out.append(f'[node name="{name}" type="Marker3D" parent="LootSpots"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x:g}, {y:g}, {z:g})\n{meta}\n')

# Room signs.
for i, (text, x, y, z) in enumerate((("WORKSHOP", -6, 4.6, -18), ("LAUNDRY", -26, 3.6, -12), ("MAINTENANCE OFFICE", 21, 3.6, -16),
                                     ("KITCHEN STORES", -16, 3.8, 12), ("LOADING DOCK", 22, 4.4, 17))):
    out.append(f'[node name="RoomSign{i + 1}" type="Label3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x:g}, {y:g}, {z:g})\n'
               f'billboard = 1\npixel_size = 0.01\nmodulate = Color(1, 0.9, 0.6, 1)\noutline_size = 10\nfont_size = 48\ntext = "{text}"\n\n')
out.append('[node name="EntrySign" type="Label3D" parent="."]\ntransform = Transform3D(0, 0, 1, 0, 1, 0, -1, 0, 0, -31.4, 4.0, 0)\n'
           'pixel_size = 0.01\nmodulate = Color(1, 0.85, 0.4, 1)\noutline_size = 10\nfont_size = 48\n'
           'text = "THE OLD WORKSHOPS\nscavenging area (test)"\n\n')

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
with open(OUT, "w") as f:
    f.write("".join(out))
print("boxes: %d, sizes: %d, start points: %d, loot spots: %d (%d containers), extractions: %d" % (len(boxes), len(sizes), len(starts), len(spots),
      len([sp for sp in spots if sp[1] == "container"]), len(extractions)))
