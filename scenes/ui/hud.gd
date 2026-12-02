extends Control
## In-game overlay: prison time, session status, player count, ping, controls,
## a Leave button, and talking to NPCs (the "[E] Talk to" prompt and the
## conversation panel; the conversation itself runs on the server, see
## scripts/npc/npc_interactions.gd).

signal leave_requested

const GameData := preload("res://scripts/data/game_data.gd")
const NpcBody := preload("res://scenes/npc/npc.gd")

## Set by main.gd, e.g. "Hosting on port 7777" or "Connected".
var role_text := ""

@onready var status_label: Label = %StatusLabel
@onready var leave_button: Button = %LeaveButton
@onready var clock_label: Label = %ClockLabel
@onready var prompt_label: Label = %PromptLabel
@onready var talk_panel: PanelContainer = %TalkPanel
@onready var talk_name: Label = %TalkName
@onready var talk_line: Label = %TalkLine
@onready var talk_options: Label = %TalkOptions

## A little shorter than the server's talking range, so a prompt never shows
## for an NPC the server would refuse.
const PROMPT_RANGE := 2.6
const CLOSING_SECONDS := 3.0

var _prompt_npc: Node3D = null
var _prompt_door: Node3D = null
var _closing_until := 0.0


func _ready() -> void:
	leave_button.pressed.connect(func() -> void: leave_requested.emit())


func _process(_delta: float) -> void:
	var count := get_tree().get_nodes_in_group("players").size()
	var text := "%s  ·  %d in the yard" % [role_text, count]
	var ping := Network.ping_ms()
	if ping >= 0:
		text += "  ·  ping %d ms" % ping
	status_label.text = text
	# The Leave button only shows while the mouse is free (press Esc).
	leave_button.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	var clock := get_tree().get_first_node_in_group("game_clock")
	if clock:
		var block := GameData.SCHEDULE.block_at(clock.minute_of_day())
		clock_label.text = "Day %d  ·  %s  ·  %s" % [clock.day(), clock.time_text(), block.label]
	_update_talk()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("toggle_npc_info"):
		NpcBody.show_details = not NpcBody.show_details
	var talk := _interactions()
	if talk == null:
		return
	if not talk.active.is_empty():
		# In a conversation: number keys pick an option, E leaves.
		if event is InputEventKey and event.pressed and not event.echo:
			var index: int = event.keycode - KEY_1
			if index >= 0 and index < talk.active.options.size():
				talk.choose(talk.active.options[index][0])
				get_viewport().set_input_as_handled()
				return
		if event.is_action_pressed("interact"):
			talk.choose("leave")
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") and _prompt_npc:
		talk.talk(_prompt_npc.npc_id)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") and _prompt_door and _local_role() == "officer":
		_prompt_door.request_toggle()
		get_viewport().set_input_as_handled()


func _interactions() -> Node:
	return get_tree().get_first_node_in_group("npc_interactions")


## The prompt for the nearest NPC in front of you, or the conversation panel.
func _update_talk() -> void:
	var talk := _interactions()
	var now := Time.get_ticks_msec() / 1000.0
	if talk and not talk.active.is_empty():
		prompt_label.visible = false
		talk_panel.visible = true
		talk_name.text = talk.active.name
		talk_line.text = talk.active.line
		var lines := PackedStringArray()
		for i in talk.active.options.size():
			lines.append("%d   %s" % [i + 1, talk.active.options[i][1]])
		talk_options.text = "\n".join(lines) + "\n\nNumber keys to choose  ·  E to leave"
		_closing_until = now + CLOSING_SECONDS
		return
	if talk and talk.closing_line != "" and now < _closing_until:
		talk_line.text = talk.closing_line
		talk_options.text = ""
		talk_panel.visible = true
	else:
		talk_panel.visible = false
	_prompt_npc = _nearest_npc()
	_prompt_door = null if _prompt_npc else _nearest_door()
	prompt_label.visible = (_prompt_npc != null or _prompt_door != null) and not talk_panel.visible
	if _prompt_npc:
		var npc_name: String = _prompt_npc.def.display_name() if _prompt_npc.def else String(_prompt_npc.npc_id)
		prompt_label.text = ("%s is asleep" if _prompt_npc.pose == &"sleep" else "[E]  Talk to %s") % npc_name
	elif _prompt_door:
		if _local_role() == "officer":
			prompt_label.text = "[E]  %s the %s" % ["Shut" if _prompt_door.open else "Open", _prompt_door.display_name.to_lower()]
		else:
			prompt_label.visible = not _prompt_door.open
			prompt_label.text = "The %s is locked" % _prompt_door.display_name.to_lower()


func _local_player() -> Node3D:
	for player in get_tree().get_nodes_in_group("players"):
		if player.is_local():
			return player
	return null


func _local_role() -> String:
	var me := _local_player()
	return me.role if me else ""


func _nearest_door() -> Node3D:
	var me := _local_player()
	if me == null:
		return null
	for door: Node3D in get_tree().get_nodes_in_group("doors"):
		# Measured from the doorway, not from where the open door slid to.
		var doorway: Vector3 = door.doorway()
		if Vector2(doorway.x - me.global_position.x, doorway.z - me.global_position.z).length() < PROMPT_RANGE:
			return door
	return null


func _nearest_npc() -> Node3D:
	var me: Node3D = null
	for player in get_tree().get_nodes_in_group("players"):
		if player.is_local():
			me = player
	if me == null:
		return null
	var forward := Vector3.FORWARD.rotated(Vector3.UP, me.get_camera_yaw())
	var best: Node3D = null
	var best_distance := PROMPT_RANGE
	for npc: Node3D in get_tree().get_nodes_in_group("npcs"):
		if not npc.visible:
			continue
		var offset := npc.global_position - me.global_position
		offset.y = 0.0
		var distance := offset.length()
		# Close enough, and roughly where you're looking (or right next to you).
		if distance < best_distance and (distance < 1.0 or forward.dot(offset / distance) > 0.3):
			best_distance = distance
			best = npc
	return best
