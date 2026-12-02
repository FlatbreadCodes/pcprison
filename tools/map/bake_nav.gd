extends SceneTree
## Bakes the prison map's navigation mesh (where NPCs can walk) from its CSG
## geometry and saves it as scenes/world/test_yard_navmesh.res, which the map
## scene links to. Run after changing the map (tools/map/gen_world.py):
##     godot --headless --path . -s res://tools/map/bake_nav.gd
## (In the editor, the same is Navigation > Bake NavigationMesh, then save the mesh.)
##
## If the mesh file is missing (a fresh checkout that lost it), a new mesh with
## the project's settings is baked instead. Exits with code 1 on any failure.

const SCENE := "res://scenes/world/test_yard.tscn"
const OUT := "res://scenes/world/test_yard_navmesh.res"

var world: Node3D
var frames := 0


func _initialize() -> void:
	var packed: PackedScene = load(SCENE)
	if packed == null:
		_fail("can't load %s" % SCENE)
		return
	world = packed.instantiate()
	world.get_node("Simulation").free()  # don't run the prison while baking
	root.add_child(world)


func _process(_d: float) -> bool:
	if world == null:
		return true
	frames += 1
	if frames < 5:
		return false  # let CSG build its shapes
	var region: NavigationRegion3D = world.get_node("Navigation")
	if region.navigation_mesh == null:
		print("No navigation mesh linked (missing file?): baking a new one with the project's settings.")
		region.navigation_mesh = _new_mesh()
	region.bake_navigation_mesh(false)
	var nm := region.navigation_mesh
	if nm.get_polygon_count() == 0:
		_fail("the bake produced no polygons")
		return true
	print("polygons: ", nm.get_polygon_count(), " vertices: ", nm.get_vertices().size())
	var err := ResourceSaver.save(nm, OUT)
	print("saved %s: %s" % [OUT, error_string(err)])
	quit(0 if err == OK else 1)
	return true


## The same settings the map generator gives an unbaked mesh (tools/map/gen_world.py).
func _new_mesh() -> NavigationMesh:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"navmesh_source"
	nm.cell_size = 0.1
	nm.cell_height = 0.1
	nm.agent_height = 1.8
	nm.agent_radius = 0.3
	nm.agent_max_climb = 0.3
	return nm


func _fail(why: String) -> void:
	push_error("bake_nav: " + why)
	quit(1)
