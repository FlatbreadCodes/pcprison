extends Node3D
## The test supply shelf in the yard (Milestone 8 only: there's no loot yet).
## Standing at it, [E] asks the server for the test bundle (items.json
## "test_supplies"); with the backpack open, X hands the selected stack back
## (it's thrown away). The server checks the player really is here
## (inventory_service.gd).
##
## A shelf of crates against the yard's east wall. Its front faces the node's +Z.
## Its collision box isn't part of the navigation mesh, so NPC routes don't change.

## Where a player stands to use it (metres in front of the shelf).
const USE_DISTANCE := 1.0


func _ready() -> void:
	add_to_group("supply_shelves")
	_build()


func use_position() -> Vector3:
	return global_transform * Vector3(0, 0, USE_DISTANCE)


func near(pos: Vector3, metres: float) -> bool:
	var spot := use_position()
	return Vector2(pos.x - spot.x, pos.z - spot.z).length() <= metres


func _build() -> void:
	var wood := _mat(Color(0.45, 0.33, 0.2), 0.9, 0.0)
	var metal := _mat(Color(0.26, 0.28, 0.3), 0.5, 0.6)
	var crate_colors := [Color(0.5, 0.38, 0.22), Color(0.36, 0.42, 0.3), Color(0.55, 0.5, 0.42), Color(0.42, 0.3, 0.26)]
	for side in [-0.85, 0.85]:
		_box(Vector3(0.08, 2.0, 0.5), Vector3(side, 1.0, 0.0), metal)
	for level in 3:
		var y := 0.15 + level * 0.65
		_box(Vector3(1.8, 0.05, 0.5), Vector3(0, y, 0.0), wood)
		for i in 3:
			var c: Color = crate_colors[(level * 3 + i) % crate_colors.size()]
			_box(Vector3(0.42, 0.34, 0.36), Vector3(-0.55 + i * 0.55, y + 0.2, 0.0), _mat(c, 0.9, 0.0))
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 2.0, 0.55)
	shape.shape = box
	shape.position = Vector3(0, 1.0, 0)
	body.add_child(shape)
	add_child(body)
	var label := Label3D.new()
	label.text = "TEST SUPPLIES\n[E] take a bundle"
	label.font_size = 48
	label.pixel_size = 0.01
	label.outline_size = 10
	label.modulate = Color(0.75, 0.95, 1.0)
	label.position = Vector3(0, 2.4, 0.1)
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
