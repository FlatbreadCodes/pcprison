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
## What the NPC last said, and a counter so a repeated line shows again.
var say_text := ""
var say_seq := 0
## What the NPC is paying attention to, e.g. "Watching Jon" (shown with F3).
var attention := ""

const SPEECH_SECONDS := 5.0
var _shown_seq := 0
var _speech_until := 0.0

var def: NpcDefinition

@onready var model: Node3D = $Model  # the shared humanoid (scenes/characters/humanoid.tscn)
@onready var label: Label3D = $Label
@onready var speech: Label3D = $Speech


func _enter_tree() -> void:
	if multiplayer.is_server():
		# NPCs live in the prison hub: only peers whose player is in the hub get them.
		$StateSync.visibility_update_mode = MultiplayerSynchronizer.VISIBILITY_PROCESS_NONE
		$StateSync.add_visibility_filter(func(peer: int) -> bool:
			var manager := get_tree().get_first_node_in_group("instance_manager")
			return manager == null or manager.space_of_peer(peer) == 0)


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
	# While turned towards someone (talking, watching), stand up straight
	# instead of shooting hoops or sweeping; sitting and lying stay as they are.
	var attending: bool = mind.focus != null and not mind.is_moving()
	pose = &"stand" if attending and mind.pose in [&"active", &"work"] else mind.pose
	present = mind.present
	say_text = mind.say_text
	say_seq = mind.say_seq
	attention = mind.attention_text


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
	_show_speech()
	var details := Brain.label(activity) + ("  ·  " + attention if attention != "" else "")
	label.text = def.display_name() + ("\n" + details if show_details else "")


## Poses come from the shared humanoid model. Standing and walking are worked
## out from movement (as for players); sitting, sleeping, working and
## recreation come from the NPC's synced pose.
func _show_pose() -> void:
	model.pose = &"" if pose in [&"stand", &"walk"] else pose
	label.position.y = 0.9 if pose == &"sleep" else 2.05 * def.build


## A speech bubble for a few seconds whenever the server makes the NPC say something.
func _show_speech() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if say_seq != _shown_seq:
		_shown_seq = say_seq
		speech.text = say_text
		_speech_until = now + SPEECH_SECONDS
	speech.visible = now < _speech_until and say_text != ""
	speech.position.y = label.position.y + (0.45 if show_details else 0.3)


## Looks come from the roster: officers in navy with a cap, inmates in orange,
## a coloured headband for gang members, and their own skin tone and build.
func _dress() -> void:
	var gang := GameData.ROSTER.get_gang(def.gang)
	var clothes := OFFICER_UNIFORM if def.is_officer() else INMATE_JUMPSUIT
	model.set_look(clothes, def.skin_tone, HAIR, gang.color if gang else null, def.is_officer(), def.build)
	label.modulate = Color(0.75, 0.85, 1.0) if def.is_officer() else Color.WHITE
