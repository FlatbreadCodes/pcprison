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
@onready var controls_label: Label = %ControlsLabel
@onready var duty_panel: PanelContainer = %DutyPanel
@onready var duty_label: Label = %DutyLabel
@onready var notice_label: Label = %NoticeLabel
@onready var report_panel: PanelContainer = %ReportPanel
@onready var report_title: Label = %ReportTitle
@onready var report_body: Label = %ReportBody

const CONTROLS := "WASD move  ·  Shift sprint  ·  Space jump  ·  Mouse look  ·  E talk  ·  F3 NPC info  ·  Esc free the mouse"
const OFFICER_CONTROLS := "WASD move  ·  Shift sprint  ·  Mouse look  ·  E talk / door  ·  C run count (at the desk)  ·  R report  ·  L report log  ·  F3 NPC info  ·  Esc mouse"
const COUNT_PROMPT_RANGE := 2.6

## A little shorter than the server's talking range, so a prompt never shows
## for an NPC the server would refuse.
const PROMPT_RANGE := 2.6
const CLOSING_SECONDS := 3.0

var _prompt_npc: Node3D = null
var _prompt_door: Node3D = null
var _closing_until := 0.0
## "" (closed), "file" (choose an observation to report) or "log" (recent reports).
var _report_mode := ""
var _log_asked := 0.0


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
	_update_duty()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("toggle_npc_info"):
		NpcBody.show_details = not NpcBody.show_details
	if _officer_input(event):
		get_viewport().set_input_as_handled()
		return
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


# --- Officer duties and reports (Milestone 4) -------------------------------------

func _duties() -> Node:
	return get_tree().get_first_node_in_group("officer_duties")


func _reports() -> Node:
	return get_tree().get_first_node_in_group("incident_reports")


## C, R, L and the report panel's number keys. Only officers get these; the
## server would refuse an inmate anyway.
func _officer_input(event: InputEvent) -> bool:
	if _local_role() != "officer" or not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var reports := _reports()
	var duties := _duties()
	if reports == null or duties == null:
		return false
	if _report_mode == "file":
		var index: int = event.keycode - KEY_1
		if index >= 0 and index < reports.my_observations.size():
			reports.request_file(int(reports.my_observations[index].id))
			_report_mode = ""
			return true
	if event.is_action_pressed("file_report"):
		_report_mode = "" if _report_mode == "file" else "file"
		return true
	if event.is_action_pressed("report_log"):
		_report_mode = "" if _report_mode == "log" else "log"
		if _report_mode == "log":
			reports.request_list()
		return true
	if event.is_action_pressed("start_count") and _interactions() and _interactions().active.is_empty():
		duties.request_count()
		return true
	if _report_mode != "" and event.keycode == KEY_ESCAPE:
		_report_mode = ""
		return true
	return false


func _update_duty() -> void:
	var duties := _duties()
	var role := _local_role()
	controls_label.text = OFFICER_CONTROLS if role == "officer" else CONTROLS
	if duties == null or duties.my_state.is_empty():
		duty_panel.visible = false
		notice_label.text = ""
		report_panel.visible = false
		return
	var state: Dictionary = duties.my_state
	var lines := PackedStringArray()
	if state.role == "officer":
		var reports := _reports()
		lines.append("ON DUTY  ·  " + str(state.shift))
		lines.append("Now: " + str(state.duty_now))
		lines.append("")
		for duty: Array in state.duties:
			lines.append(("[x]  " if duty[0] else "[  ]  ") + str(duty[1]))
		lines.append("")
		lines.append("Last count: " + (str(state.last_count) if state.last_count != "" else "none yet this shift"))
		if reports and not reports.my_observations.is_empty():
			lines.append("Observed: %d to report (R)" % reports.my_observations.size())
	else:
		lines.append(str(state.cell))
	duty_label.text = "\n".join(lines)
	duty_panel.visible = true
	duty_panel.size = Vector2.ZERO  # shrink to fit the text
	var now := Time.get_ticks_msec() / 1000.0
	var shown := PackedStringArray()
	for n: Array in duties.notices:
		if n[1] > now:
			shown.append(n[0])
	notice_label.text = "\n".join(shown)
	_update_report_panel()
	# The count prompt, at the officer station.
	if role == "officer" and not prompt_label.visible and not talk_panel.visible and _near_desk(duties):
		prompt_label.visible = true
		prompt_label.text = "[C]  Run an inmate count"


func _near_desk(duties: Node) -> bool:
	var me := _local_player()
	var desk: Node3D = duties.owner.get_node_or_null("Spots/officer_station/Desk")
	return me != null and desk != null and me.global_position.distance_to(desk.global_position) < COUNT_PROMPT_RANGE


func _update_report_panel() -> void:
	var reports := _reports()
	if _report_mode == "" or reports == null or _local_role() != "officer":
		report_panel.visible = false
		return
	report_panel.visible = true
	var lines := PackedStringArray()
	if _report_mode == "file":
		report_title.text = "File an incident report"
		for i in reports.my_observations.size():
			var o: Dictionary = reports.my_observations[i]
			lines.append("%d   %s  ·  %s  ·  %s" % [i + 1, o.label, o.place, o.time])
		if lines.is_empty():
			lines.append("Nothing observed to report. You can report what you see yourself: inmates in staff areas, out after lock-in, running on the block, refusing instructions, rivals squaring up, or missing at a count.")
		lines.append("\nNumber keys to file  ·  R to close")
	else:
		var now := Time.get_ticks_msec() / 1000.0
		if now - _log_asked > 3.0:  # keep the open log fresh
			_log_asked = now
			reports.request_list()
		report_title.text = "Recent incident reports"
		lines.append_array(reports.report_list if not reports.report_list.is_empty() else ["No reports yet."])
		lines.append("\nL to close")
	report_body.text = "\n".join(lines)
