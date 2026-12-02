extends Node3D
## An NPC's body: what players see. It never makes decisions.
##
## The server's NpcDirector fills in the sync_* values ten times a second;
## the StateSync node sends them to clients only when they change. Every game
## (host and clients alike) smooths its copy toward them. Identity (name, looks,
## gang) isn't sent at all: each game reads it from its own copy of the roster,
## using npc_id.

const GameData := preload("res://scripts/data/game_data.gd")
const Brain := preload("res://scripts/npc/npc_brain.gd")

const SMOOTHING := 12.0
const SNAP_DISTANCE := 4.0

## Toggled with F3: show what each NPC is doing under their name.
static var show_details := true

static var _inmate_material: StandardMaterial3D
static var _officer_material: StandardMaterial3D
static var _cap_material: StandardMaterial3D
static var _gang_materials := {}

# --- Replicated from the server (see StateSync) ---
var npc_id: StringName
var sync_position := Vector3.ZERO
var sync_yaw := 0.0
var activity: StringName = &""
var pose: StringName = &"stand"
var present := true

var def: NpcDefinition
var _bob := 0.0

@onready var model: Node3D = $Model
@onready var label: Label3D = $Label


func _ready() -> void:
	add_to_group("npcs")
	def = GameData.ROSTER.get_npc(npc_id)
	if def == null:
		push_error("NPC body '%s' has no roster entry." % npc_id)
		return
	_dress()
	global_position = sync_position
	rotation.y = sync_yaw
	_bob = float(String(npc_id).hash() % 100) / 10.0


## Server: copy a mind's state into the replicated values.
func show_state(mind: RefCounted) -> void:
	sync_position = mind.position
	sync_yaw = mind.yaw
	activity = mind.activity
	pose = mind.pose
	present = mind.present


func _process(delta: float) -> void:
	visible = present
	if not present:
		global_position = sync_position
		return
	var weight := 1.0 - exp(-SMOOTHING * delta)
	if global_position.distance_to(sync_position) > SNAP_DISTANCE:
		global_position = sync_position
	else:
		global_position = global_position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
	_show_pose(delta)
	if def:
		label.text = def.display_name() + ("\n" + Brain.label(activity) if show_details else "")


## Simple poses for capsule bodies; real animations come later.
func _show_pose(delta: float) -> void:
	_bob += delta
	var target_pos := Vector3.ZERO
	var target_rot := Vector3.ZERO
	match pose:
		&"sit":
			target_pos = Vector3(0, -0.38, 0)
		&"sleep":
			target_pos = Vector3(0, 0.12, 0.85)
			target_rot = Vector3(-PI / 2, 0, 0)
		&"walk":
			target_pos = Vector3(0, absf(sin(_bob * 8.0)) * 0.04, 0)
		&"work":
			target_pos = Vector3(0, absf(sin(_bob * 3.0)) * 0.05, 0)
			target_rot = Vector3(-0.25, 0, 0)
		&"active":
			target_pos = Vector3(0, absf(sin(_bob * 5.0)) * 0.12, 0)
	model.position = model.position.lerp(target_pos, 1.0 - exp(-10.0 * delta))
	model.rotation = model.rotation.lerp(target_rot, 1.0 - exp(-10.0 * delta))
	label.position.y = 0.9 if pose == &"sleep" else 2.05 * def.build


## Looks come from the roster: officers in navy with a cap, inmates in orange,
## a coloured band for gang members, and their own skin tone and build.
func _dress() -> void:
	if _inmate_material == null:
		_inmate_material = _flat(Color(0.86, 0.38, 0.1))
		_officer_material = _flat(Color(0.12, 0.17, 0.3))
		_cap_material = _flat(Color(0.06, 0.07, 0.09))
	var officer := def.is_officer()
	$Model/Body.material_override = _officer_material if officer else _inmate_material
	$Model/Head.material_override = _flat(def.skin_tone)
	$Model/Cap.visible = officer
	$Model/Cap.material_override = _cap_material
	var gang := GameData.ROSTER.get_gang(def.gang)
	$Model/Band.visible = gang != null
	if gang:
		if not _gang_materials.has(gang.id):
			_gang_materials[gang.id] = _flat(gang.color)
		$Model/Band.material_override = _gang_materials[gang.id]
	model.scale = Vector3.ONE * def.build
	label.modulate = Color(0.75, 0.85, 1.0) if officer else Color.WHITE


static func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material
