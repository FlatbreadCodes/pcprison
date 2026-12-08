extends Node3D
## One scavenging instance (a copy of a raid map, e.g. scenes/raid/raid_test.tscn).
##
## The server's instance manager (instance_manager.gd) creates it, places it far
## from the prison (each instance in its own slot), and frees it when its last
## player has left and no disconnected player can still come back (Milestone 9). Its
## InstanceSync node replicates it, with a visibility filter: a client only ever has
## this instance while its own player is inside it, so nobody else receives anything
## about it.
##
## Map scenes need: StartPoints/ (Marker3D children), Extractions/ (Marker3D children
## with metadata label and radius), LootSpots/ (Marker3D children with metadata kind,
## table and, for containers, container), InstanceSync (MultiplayerSynchronizer, root
## "..", replicating instance_id, player_count and position: without the position a
## client's copy would sit at the origin instead of in its slot), and their geometry as
## plain static bodies (collision must exist the moment the instance is created).
##
## Loot (Milestone 9): the server keeps what each spot holds (raid_loot.gd, owned by
## raid_sessions.gd); this node only *shows* it: a small tag above each container
## (amber: not searched by you, green: searched, still has items, grey: empty) and the
## items lying on the floor. Their state arrives from the server (show_loot).

## The default extraction radius (metres, on the ground) if a marker doesn't give one.
const EXIT_RANGE := 3.0
## How high above its spot a container's tag floats, per container kind.
const TAG_HEIGHT := {"locker": 2.15, "toolbox": 0.65, "cabinet": 1.85, "crate": 1.35, "drawer": 1.05, "washer": 1.25,
		"shelf": 2.9, "fridge": 2.25, "bench": 1.15}
const TAG_COLORS := {"new": Color(1.0, 0.72, 0.2), "searched": Color(0.35, 0.95, 0.45), "empty": Color(0.3, 0.3, 0.32)}

## Replicated (InstanceSync): which instance this is, and how many are inside.
var instance_id := 0
var player_count := 0

## Set by the manager before the instance enters the tree.
var manager: Node = null

var _tags := {}       # spot name -> MeshInstance3D (clients and hosts)
var _floor := {}      # spot name -> Node3D showing what lies there


func _enter_tree() -> void:
	add_to_group("raid_instances")
	if multiplayer.is_server() and manager:
		# Only peers whose player is inside this instance get it at all.
		$InstanceSync.add_visibility_filter(func(peer: int) -> bool: return manager.space_of_peer(peer) == instance_id)


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_build_tags()
	if not multiplayer.is_server():
		# This game now has the instance: ask for what its loot looks like right now.
		var raid := get_tree().get_first_node_in_group("raid_sessions")
		if raid:
			raid.request_snapshot.call_deferred(instance_id)


## World positions of the start points.
func start_positions() -> Array:
	var points: Array = []
	for marker: Node3D in $StartPoints.get_children():
		points.append(marker.global_position)
	return points


## [{name, label, pos (world), radius}] in map order (the first is the main exit).
func extractions() -> Array:
	var out: Array = []
	for marker: Node3D in $Extractions.get_children():
		out.append({"name": String(marker.name), "label": str(marker.get_meta("label", marker.name)),
				"pos": marker.global_position, "radius": float(marker.get_meta("radius", EXIT_RANGE))})
	return out


## The extraction point a position is inside ("" = none). On the ground, within 2 m of its height.
func extraction_at(pos: Vector3) -> String:
	for e: Dictionary in extractions():
		var p: Vector3 = e.pos
		if Vector2(pos.x - p.x, pos.z - p.z).length() <= float(e.radius) and absf(pos.y - p.y) < 2.0:
			return e.name
	return ""


func extraction_label(name: String) -> String:
	var marker := $Extractions.get_node_or_null(name)
	return str(marker.get_meta("label", name)) if marker else name


## The main exit (the first extraction point): where M7's tests send players.
func exit_position() -> Vector3:
	return extractions()[0].pos


func near_exit(pos: Vector3) -> bool:
	return extraction_at(pos) != ""


## [{name, kind ("container"/"floor"), table, container (kind or ""), pos (world)}].
func loot_spots() -> Array:
	var out: Array = []
	for marker: Node3D in $LootSpots.get_children():
		out.append({"name": String(marker.name), "kind": str(marker.get_meta("kind", "")), "table": str(marker.get_meta("table", "")),
				"container": str(marker.get_meta("container", "")), "pos": marker.global_position})
	return out


func spot_position(name: String) -> Vector3:
	var marker: Node3D = $LootSpots.get_node_or_null(name)
	return marker.global_position if marker else Vector3.INF


func spot_container(name: String) -> String:
	var marker: Node3D = $LootSpots.get_node_or_null(name)
	return str(marker.get_meta("container", "")) if marker else ""


# --- Showing the loot (games with a screen) -------------------------------------------------

func _build_tags() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.16, 0.16, 0.16)
	for spot: Dictionary in loot_spots():
		if spot.kind != "container":
			continue
		var tag := MeshInstance3D.new()
		tag.name = "Tag_" + spot.name
		tag.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = TAG_COLORS.new
		tag.material_override = mat
		tag.rotation = Vector3(0.6, 0.0, 0.785)
		tag.position = $LootSpots.get_node(NodePath(spot.name)).position + Vector3(0, TAG_HEIGHT.get(spot.container, 1.5), 0)
		add_child(tag)
		_tags[spot.name] = tag


## Shows the server's loot state. containers: {spot: "new"/"searched"/"empty"} (as this
## player sees it); floor: {spot: [item id, qty, item name, colour] or null (nothing there)}.
func show_loot(containers: Dictionary, floor_items: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for name: String in containers:
		var tag: MeshInstance3D = _tags.get(name)
		if tag:
			(tag.material_override as StandardMaterial3D).albedo_color = TAG_COLORS.get(containers[name], TAG_COLORS.new)
	for name: String in floor_items:
		var item: Variant = floor_items[name]
		var node: Node3D = _floor.get(name)
		if item == null:
			if node:
				node.queue_free()
				_floor.erase(name)
			continue
		if node == null:
			node = _make_floor_item(name)
			_floor[name] = node
		(node.get_node("Box") as MeshInstance3D).material_override.albedo_color = item[3]
		(node.get_node("Label") as Label3D).text = "%s  x%d" % [item[2], int(item[1])] if int(item[1]) > 1 else str(item[2])


func _make_floor_item(name: String) -> Node3D:
	var node := Node3D.new()
	node.name = "Floor_" + name
	node.position = $LootSpots.get_node(NodePath(name)).position
	var box := MeshInstance3D.new()
	box.name = "Box"
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.4, 0.14, 0.32)
	box.mesh = mesh
	box.position.y = 0.07
	var mat := StandardMaterial3D.new()
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.22, 0.12)
	box.material_override = mat
	node.add_child(box)
	var label := Label3D.new()
	label.name = "Label"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.006
	label.font_size = 40
	label.outline_size = 8
	label.modulate = Color(1, 0.93, 0.65)
	label.position.y = 0.5
	label.visibility_range_end = 9.0
	node.add_child(label)
	add_child(node)
	return node
