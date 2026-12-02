"""Raid map generator: writes scenes/raid/raid_test.tscn, the Milestone 7 test
scavenging area ("the Old Workshops": a disused industrial wing, 64 x 48 m).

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

# The exit: a lit doorway in the east wall. Players stand inside (x 29..34) to use it.
out.append('[node name="Extraction" type="Node3D" parent="."]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 31, 0, 0)\n\n')
out.append('[node name="Light" type="OmniLight3D" parent="Extraction"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1.5, 3, 0)\n'
           'light_color = Color(0.4, 1, 0.5, 1)\nlight_energy = 2.0\nomni_range = 8.0\n\n')
out.append('[node name="Sign" type="Label3D" parent="Extraction"]\ntransform = Transform3D(0, 0, -1, 0, 1, 0, 1, 0, 0, -0.6, 4.2, 0)\n'
           'pixel_size = 0.01\nmodulate = Color(0.55, 1, 0.6, 1)\noutline_size = 10\nfont_size = 64\n'
           'text = "EXIT\nback to the prison"\n\n')
out.append('[node name="EntrySign" type="Label3D" parent="."]\ntransform = Transform3D(0, 0, 1, 0, 1, 0, -1, 0, 0, -31.4, 4.0, 0)\n'
           'pixel_size = 0.01\nmodulate = Color(1, 0.85, 0.4, 1)\noutline_size = 10\nfont_size = 48\n'
           'text = "THE OLD WORKSHOPS\nscavenging area (test)"\n\n')

os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
with open(OUT, "w") as f:
    f.write("".join(out))
print("boxes: %d, sizes: %d, start points: %d" % (len(boxes), len(sizes), len(starts)))
