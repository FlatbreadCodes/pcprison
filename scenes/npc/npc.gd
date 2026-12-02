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

const INMATE_JUMPSUIT := Color(0.86, 0.38, 0.1)
const OFFICER_UNIFORM := Color(0.12, 0.17, 0.3)
const HAIR := Color(0.16, 0.11, 0.08)

# --- Replicated from the server (see StateSync) ---
var npc_id: StringName
var sync_position := Vector3.ZERO
var sync_yaw := 0.0
var activity: StringName = &""
var pose: StringName = &"stand"
var present := true

var def: NpcDefinition

@onready var model: Node3D = $Model  # the shared humanoid (scenes/characters/humanoid.tscn)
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


## Server: copy a mind's state into the replicated values.
func show_state(mind: RefCounted) -> void:
	sync_position = mind.position
	sync_yaw = mind.yaw
	activity = mind.activity
	pose = mind.pose
	present = mind.present


func _process(delta: float) -> void:
	visible = present
	if def == null:
		return
	if not present:
		global_position = sync_position
		return
	var weight := 1.0 - exp(-SMOOTHING * delta)
	if global_position.distance_to(sync_position) > SNAP_DISTANCE:
		global_position = sync_position
	else:
		global_position = global_position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
	_show_pose()
	label.text = def.display_name() + ("\n" + Brain.label(activity) if show_details else "")


## Poses come from the shared humanoid model. Standing and walking are worked
## out from movement (as for players); sitting, sleeping, working and
## recreation come from the NPC's synced pose.
func _show_pose() -> void:
	model.pose = &"" if pose in [&"stand", &"walk"] else pose
	label.position.y = 0.9 if pose == &"sleep" else 2.05 * def.build


## Looks come from the roster: officers in navy with a cap, inmates in orange,
## a coloured headband for gang members, and their own skin tone and build.
func _dress() -> void:
	var gang := GameData.ROSTER.get_gang(def.gang)
	var clothes := OFFICER_UNIFORM if def.is_officer() else INMATE_JUMPSUIT
	model.set_look(clothes, def.skin_tone, HAIR, gang.color if gang else null, def.is_officer(), def.build)
	label.modulate = Color(0.75, 0.85, 1.0) if def.is_officer() else Color.WHITE
