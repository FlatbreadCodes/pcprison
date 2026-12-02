extends Node3D
## The deployment point in the prison: a service-tunnel hatch on the yard's east
## wall. Standing at it, [E] opens the scavenging menu (hud.gd); the server checks
## the player really is here (instance_manager.gd) before letting them in.
## Players coming back from an instance arrive just in front of it.
##
## Visual only (no collision), so it changes nothing for NPCs or the navigation
## mesh. Its front faces the node's +Z; the map places it turned to face the yard.

## Where a player stands to use it, in front of the hatch (metres).
const USE_DISTANCE := 1.2


func _ready() -> void:
	add_to_group("deploy_points")
	_build()


## The spot in front of the hatch.
func use_position() -> Vector3:
	return global_transform * Vector3(0, 0, USE_DISTANCE)


func near(pos: Vector3, metres: float) -> bool:
	var spot := use_position()
	return Vector2(pos.x - spot.x, pos.z - spot.z).length() <= metres


## Where players come back to: a row of spots in front of the hatch.
func arrival_positions() -> Array:
	var spots: Array = []
	for row in [1.8, 2.8]:
		for side in [0.0, -1.0, 1.0, -2.0, 2.0]:
			spots.append(global_transform * Vector3(side, 0.05, row))
	return spots


func _build() -> void:
	var metal := _mat(Color(0.26, 0.28, 0.3), 0.5, 0.6)
	var dark := _mat(Color(0.05, 0.06, 0.07), 1.0, 0.0)
	var hazard := _mat(Color(0.9, 0.72, 0.1), 0.8, 0.0)
	_box(Vector3(2.6, 2.8, 0.1), Vector3(0, 1.4, 0.02), dark)          # the opening
	_box(Vector3(0.2, 3.0, 0.3), Vector3(-1.4, 1.5, 0.1), metal)       # frame
	_box(Vector3(0.2, 3.0, 0.3), Vector3(1.4, 1.5, 0.1), metal)
	_box(Vector3(3.0, 0.25, 0.3), Vector3(0, 3.0, 0.1), metal)
	for i in 6:                                                        # hazard stripes on the floor
		_box(Vector3(0.22, 0.02, 1.6), Vector3(-1.25 + i * 0.5, 0.01, 1.0), hazard)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.35)
	light.light_energy = 1.2
	light.omni_range = 5.0
	light.position = Vector3(0, 3.4, 0.8)
	add_child(light)
	var label := Label3D.new()
	label.text = "SERVICE TUNNELS\nscavenging runs"
	label.font_size = 56
	label.pixel_size = 0.01
	label.outline_size = 10
	label.modulate = Color(1.0, 0.85, 0.35)
	label.position = Vector3(0, 3.6, 0.2)
	add_child(label)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = mat
	mesh.position = pos
	add_child(mesh)


func _mat(color: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m
