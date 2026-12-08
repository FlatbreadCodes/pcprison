extends Control
## In-game overlay: prison time, session status, player count, ping, controls,
## a Leave button, and talking to NPCs (the "[E] Talk to" prompt and the
## conversation panel; the conversation itself runs on the server, see
## scripts/npc/npc_interactions.gd).

signal leave_requested

const GameData := preload("res://scripts/data/game_data.gd")
const NpcBody := preload("res://scenes/npc/npc.gd")
const InventoryPanel := preload("res://scenes/ui/inventory_panel.gd")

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
@onready var raid_label: Label = %RaidLabel

const CONTROLS := "WASD move  ·  Shift sprint  ·  Space jump  ·  Mouse look  ·  E talk  ·  Tab backpack  ·  F3 NPC info  ·  Esc free the mouse"
const OFFICER_CONTROLS := "WASD move  ·  Mouse look  ·  E talk / door  ·  Tab backpack  ·  C count (at the desk)  ·  R report  ·  L report log  ·  V discipline  ·  F3 NPC info  ·  Esc mouse"
const INMATE_CONTROLS := "WASD move  ·  Shift sprint  ·  Space jump  ·  Mouse look  ·  E talk  ·  Tab backpack  ·  H my record  ·  F3 NPC info  ·  Esc free the mouse"
const DISCIPLINE_RANGE := 3.0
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
## Discipline panel: which incident is picked (-1 = choosing one).
var _disc_sel := -1
var _disc_target := {}
## Scavenging (Milestone 7): what [E] does here ("deploy" at the hatch, "exit" at an
## instance's exit, "" otherwise), and when the open menu last asked for the list.
var _space_prompt := ""
var _deploy_asked := 0.0


## Milestone 8: the inventory screen, and what [E] does for items here ("locker", "shelf" or "").
var inventory_panel: Control
var _item_prompt := ""

# Raids (Milestone 9)
const LootTables := preload("res://scripts/raid/loot_tables.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const SEARCH_REACH := 1.9   # a little inside the server's 2 m, so a prompt is never refused
const PICKUP_REACH := 1.9
var _raid_target := ""
var _holding_extract := false
var _raid_bar: ProgressBar
var _last_view_spot := ""


func _ready() -> void:
	leave_button.pressed.connect(func() -> void: leave_requested.emit())
	inventory_panel = InventoryPanel.new()
	inventory_panel.name = "InventoryPanel"
	add_child(inventory_panel)
	_raid_bar = ProgressBar.new()
	_raid_bar.name = "RaidProgress"
	_raid_bar.show_percentage = false
	_raid_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_raid_bar.offset_left = -200
	_raid_bar.offset_right = 200
	_raid_bar.offset_top = -116
	_raid_bar.offset_bottom = -104
	_raid_bar.visible = false
	add_child(_raid_bar)


func _process(_delta: float) -> void:
	var count := get_tree().get_nodes_in_group("players").size()
	var text := "%s  ·  %d %s" % [role_text, count, "in the yard" if _my_space() == 0 else "here"]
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
	_update_space()
	_update_items()
	var raid := _raid()
	if raid:
		var spot: String = raid.loot_view.get("spot", "")
		if spot != "" and spot != _last_view_spot and not inventory_panel.is_open:
			inventory_panel.set_open(true)   # a search finished: show what's inside, beside the carry
		_last_view_spot = spot


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("toggle_npc_info"):
		NpcBody.show_details = not NpcBody.show_details
	if _items_input(event):
		get_viewport().set_input_as_handled()
		return
	if _deploy_input(event) or _officer_input(event) or _inmate_input(event):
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
	var disc := _discipline()
	if _report_mode == "disc" and disc:
		if event.is_action_pressed("discipline") or event.keycode == KEY_ESCAPE:
			_close_report_mode()
			return true
		if event.keycode == KEY_BACKSPACE and _disc_sel >= 0:
			_disc_sel = -1
			return true
		var pick: int = event.keycode - KEY_1
		var incidents: Array = disc.panel.get("incidents", [])
		if _disc_sel < 0 and pick >= 0 and pick < incidents.size():
			_disc_sel = pick
			return true
		if _disc_sel >= 0 and _disc_sel < incidents.size():
			var actions := _disc_actions(incidents[_disc_sel])
			if pick >= 0 and pick < actions.size():
				disc.act(incidents[_disc_sel].ref, actions[pick][1], actions[pick][2])
				_disc_sel = -1
				return true
	if event.is_action_pressed("discipline") and disc:
		var target := _nearest_inmate()
		if target.is_empty():
			duties.notices.append(["Stand in front of an inmate to discipline them (V).", Time.get_ticks_msec() / 1000.0 + 4.0])
		else:
			_report_mode = "disc"
			_disc_sel = -1
			disc.panel = {}
			disc.open_panel(target)
		return true
	if _report_mode == "file":
		var index: int = event.keycode - KEY_1
		if index >= 0 and index < reports.my_observations.size():
			reports.request_file(int(reports.my_observations[index].id))
			_report_mode = ""
			return true
	if event.is_action_pressed("file_report"):
		var was := _report_mode
		_close_report_mode()
		_report_mode = "file" if was != "file" else ""
		return true
	if event.is_action_pressed("report_log"):
		var was := _report_mode
		_close_report_mode()
		_report_mode = "" if was == "log" else "log"
		if _report_mode == "log":
			reports.request_list()
		return true
	if event.is_action_pressed("start_count") and _interactions() and _interactions().active.is_empty():
		duties.request_count()
		return true
	if _report_mode != "" and event.keycode == KEY_ESCAPE:
		_close_report_mode()
		return true
	return false


## H opens my record; A (while it's open) acknowledges it. Inmates only.
func _inmate_input(event: InputEvent) -> bool:
	if _local_role() != "inmate" or not (event is InputEventKey and event.pressed and not event.echo):
		return false
	var disc := _discipline()
	if disc == null:
		return false
	if event.is_action_pressed("my_record"):
		_report_mode = "" if _report_mode == "record" else "record"
		return true
	if _report_mode == "record" and event.keycode == KEY_A:
		disc.acknowledge()
		return true
	if _report_mode == "record" and event.keycode == KEY_ESCAPE:
		_report_mode = ""
		return true
	return false


func _discipline() -> Node:
	return get_tree().get_first_node_in_group("discipline")


func _close_report_mode() -> void:
	if _report_mode == "disc" and _discipline():
		_discipline().close_panel()
	_report_mode = ""
	_disc_sel = -1


## The actions an officer may take on one incident, as [label, action, category].
func _disc_actions(incident: Dictionary) -> Array:
	var actions: Array = []
	if incident.can_warn:
		actions.append(["Verbal warning", "warning", ""])
	if incident.can_writeup:
		for c: Array in incident.categories:
			actions.append(["Write-up: " + str(c[1]), "writeup", c[0]])
	return actions


## The inmate (NPC or player) right in front of me, as the server's target, or {}.
func _nearest_inmate() -> Dictionary:
	var me := _local_player()
	if me == null:
		return {}
	var forward := Vector3.FORWARD.rotated(Vector3.UP, me.get_camera_yaw())
	var best := {}
	var best_distance := DISCIPLINE_RANGE
	var candidates: Array = []
	for npc: Node3D in get_tree().get_nodes_in_group("npcs"):
		if npc.visible and npc.def and not npc.def.is_officer():
			candidates.append([npc, {"npc": String(npc.npc_id)}, npc.def.display_name()])
	for player: Node3D in get_tree().get_nodes_in_group("players"):
		if player != me and player.role == "inmate":
			candidates.append([player, {"player": int(str(player.name))}, player.display_name])
	for c: Array in candidates:
		var offset: Vector3 = c[0].global_position - me.global_position
		offset.y = 0.0
		var distance := offset.length()
		if distance < best_distance and (distance < 1.0 or forward.dot(offset / distance) > 0.3):
			best_distance = distance
			best = c[1].merged({"name": c[2]})
	return best


func _update_duty() -> void:
	var duties := _duties()
	var role := _local_role()
	controls_label.text = OFFICER_CONTROLS if role == "officer" else (INMATE_CONTROLS if role == "inmate" else CONTROLS)
	if duties == null or duties.my_state.is_empty() or _my_space() != 0:
		duty_panel.visible = false   # (in a scavenging run the run banner takes the top of the screen)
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
		var disc := _discipline()
		if disc and not disc.my_record.is_empty():
			var record: Dictionary = disc.my_record
			var text := "Record: " + str(record.summary)
			if int(record.unread) > 0:
				text += "  ·  %d to acknowledge (H)" % int(record.unread)
			lines.append(text)
			if record.review:
				lines.append("Your record is flagged for review.")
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
	elif role == "officer" and not talk_panel.visible and _report_mode != "disc":
		var target := _nearest_inmate()
		if not target.is_empty():
			if prompt_label.visible and prompt_label.text.begins_with("[E]"):
				prompt_label.text += "   ·   [V]  Discipline"
			elif not prompt_label.visible:
				prompt_label.visible = true
				prompt_label.text = "[V]  Discipline %s" % target.name


func _near_desk(duties: Node) -> bool:
	var me := _local_player()
	var desk: Node3D = duties.owner.get_node_or_null("Spots/officer_station/Desk")
	return me != null and desk != null and me.global_position.distance_to(desk.global_position) < COUNT_PROMPT_RANGE


func _update_report_panel() -> void:
	var reports := _reports()
	if _report_mode == "deploy":
		report_panel.visible = true
		_deploy_menu_text()
		return
	var wanted := "officer" if _report_mode in ["file", "log", "disc"] else "inmate"
	if _report_mode == "" or reports == null or _local_role() != wanted:
		report_panel.visible = false
		return
	report_panel.visible = true
	var lines := PackedStringArray()
	if _report_mode == "disc":
		_discipline_panel_text(lines)
	elif _report_mode == "record":
		_record_text(lines)
	elif _report_mode == "file":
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


func _discipline_panel_text(lines: PackedStringArray) -> void:
	var panel: Dictionary = _discipline().panel
	if panel.is_empty():
		report_title.text = "Discipline"
		lines.append("Looking up their record...")
		return
	if panel.target != _disc_target:  # a different inmate: start from their incident list
		_disc_target = panel.target
		_disc_sel = -1
	report_title.text = "Discipline: " + str(panel.name)
	lines.append(str(panel.summary))
	for flag: String in panel.flags:
		lines.append("!  " + flag)
	for h: String in panel.history.slice(0, 3):
		lines.append("   " + h)
	lines.append("")
	var incidents: Array = panel.incidents
	if incidents.is_empty():
		lines.append("No incident on file for them you can act on. Discipline needs a reason: something you or another officer saw them do.")
		lines.append("\nV to close")
		return
	if _disc_sel < 0 or _disc_sel >= incidents.size():
		lines.append("Incidents (pick one):")
		for i in incidents.size():
			var inc: Dictionary = incidents[i]
			lines.append("%d   %s  ·  %s  ·  %s  ·  %s%s" % [i + 1, inc.label, inc.place, inc.time, inc.source, ("  ·  " + inc.note) if inc.note != "" else ""])
		lines.append("\nNumber keys to pick  ·  V to close")
		return
	var chosen: Dictionary = incidents[_disc_sel]
	lines.append("%s  ·  %s  ·  %s" % [chosen.label, chosen.place, chosen.time])
	var actions := _disc_actions(chosen)
	for i in actions.size():
		lines.append("%d   %s" % [i + 1, actions[i][0]])
	if actions.is_empty():
		lines.append("Nothing more can be done for this: " + str(chosen.note))
	lines.append("\nNumber keys to choose  ·  Backspace back  ·  V to close")


func _record_text(lines: PackedStringArray) -> void:
	var record: Dictionary = _discipline().my_record
	report_title.text = "My disciplinary record"
	if record.is_empty() or record.entries.is_empty():
		lines.append("Clean record. Nothing on file.")
		lines.append("\nH to close")
		return
	lines.append(str(record.summary) + ("  ·  FLAGGED FOR REVIEW" if record.review else ""))
	lines.append("")
	for e: Dictionary in record.entries.slice(0, 8):
		lines.append(("NEW  " if e.kind != "review" and not e.acknowledged else "") + str(e.text))
	lines.append("\n%sH to close" % ("A to acknowledge  ·  " if int(record.unread) > 0 else ""))


# --- Scavenging instances (Milestone 7) ----------------------------------------------
# The server decides everything (scripts/raid/instance_manager.gd); this only shows
# the hatch prompt, the run menu, the in-raid banner and the exit prompt.

func _instances() -> Node:
	return get_tree().get_first_node_in_group("instance_manager")


func _my_space() -> int:
	var me := _local_player()
	return int(me.space) if me else 0


## [E] at the hatch or the exit; in the run menu: number keys join, N starts a new run.
func _deploy_input(event: InputEvent) -> bool:
	var manager := _instances()
	if manager and _holding_extract and event.is_action_released("interact"):
		_holding_extract = false
		manager.request_return_cancel()   # let go of E before the 3 s: cancelled
		return true
	if not (event is InputEventKey and event.pressed and not event.echo):
		return false
	if manager == null:
		return false
	if _report_mode == "deploy":
		if event.is_action_pressed("interact") or event.keycode == KEY_ESCAPE:
			_report_mode = ""
			return true
		if event.keycode == KEY_N and manager.get_meta("can_create", true):
			manager.request_create()
			return true
		var pick: int = event.keycode - KEY_1
		if pick >= 0 and pick < manager.menu_list.size():
			manager.request_join(int(manager.menu_list[pick].id))
			return true
		return false
	if event.is_action_pressed("interact") and _space_prompt == "deploy":
		_close_report_mode()
		_report_mode = "deploy"
		manager.menu_list = []
		manager.request_list()
		_deploy_asked = Time.get_ticks_msec() / 1000.0
		return true
	if event.is_action_pressed("interact") and _space_prompt == "exit":
		manager.request_return()   # hold E: the server times 3 s (releasing E cancels, below)
		_holding_extract = true
		return true
	var raid := _raid()
	if raid and event.is_action_pressed("interact") and _space_prompt == "search":
		raid.request_search(_raid_target)
		return true
	if raid and event.is_action_pressed("interact") and _space_prompt == "pickup":
		raid.request_pickup(_raid_target)
		return true
	return false


func _update_space() -> void:
	var me := _local_player()
	var space := _my_space()
	_space_prompt = ""
	_raid_bar.visible = false
	if me == null:
		raid_label.visible = false
		return
	if space == 0:
		raid_label.visible = false
		var point: Node3D = get_tree().get_first_node_in_group("deploy_points")
		if point and point.near(me.global_position, PROMPT_RANGE) and not talk_panel.visible:
			_space_prompt = "deploy"
			if _report_mode != "deploy":
				prompt_label.visible = true
				prompt_label.text = "[E]  Service tunnels: scavenging runs"
		elif _report_mode == "deploy":
			_report_mode = ""  # walked away from the hatch
		if _report_mode == "deploy" and Time.get_ticks_msec() / 1000.0 - _deploy_asked > 1.0:
			_deploy_asked = Time.get_ticks_msec() / 1000.0
			_instances().request_list()  # keep the counts fresh while the menu is open
		return
	# In a scavenging instance (Milestone 9): the run banner with the extraction points,
	# then one prompt: extracting / searching progress, extraction, pick up, search.
	if _report_mode == "deploy":
		_report_mode = ""
	var inst: Node3D = null
	for node in get_tree().get_nodes_in_group("raid_instances"):
		if node.instance_id == space:
			inst = node
	var raid := _raid()
	raid_label.visible = true
	prompt_label.visible = false
	_raid_bar.visible = false
	if inst == null or raid == null:
		raid_label.text = "SCAVENGING RUN  ·  #%d  ·  joining..." % space
		return
	var lines := PackedStringArray()
	lines.append("SCAVENGING RUN  ·  The Old Workshops #%d  ·  %d in this run  ·  no timer: leave when you like" % [space, inst.player_count])
	var bp: Variant = _inventory().view.get("bp") if _inventory() else null
	if bp is Dictionary and bp.has("size"):
		lines.append("Carrying %d / %d slots  ·  saved only when you extract" % [Inventory.used_slots(bp), int(bp.size)])
	var exits := PackedStringArray()
	for e: Dictionary in inst.extractions():
		var to: Vector3 = e.pos - me.global_position
		exits.append("%s %d m %s" % [e.label, int(Vector2(to.x, to.z).length()), _direction(me, to)])
	lines.append("Extraction:  " + "   ·   ".join(exits))
	raid_label.text = "\n".join(lines)
	var now := Time.get_ticks_msec()
	if not raid.extracting.is_empty():
		_show_progress("Extracting via %s... keep holding E and stay in the zone" % raid.extracting.label, raid.extracting, now)
		return
	_holding_extract = false
	if not raid.searching.is_empty():
		_show_progress("Searching %s... stay close (moving away stops it)" % raid.searching.label, raid.searching, now)
		return
	var point: String = inst.extraction_at(me.global_position)
	if point != "":
		_space_prompt = "exit"
		prompt_label.visible = true
		prompt_label.text = "[Hold E]  Extract via %s: back to the prison with what you carry" % inst.extraction_label(point)
		return
	if talk_panel.visible:
		return
	# The nearest floor item, then the nearest container, within reach.
	var item_spot := ""
	var item_d := 99.0
	var box_spot := ""
	var box_d := 99.0
	for spot: Dictionary in inst.loot_spots():
		if absf(spot.pos.y - me.global_position.y) > 2.0:
			continue
		var d := Vector2(spot.pos.x - me.global_position.x, spot.pos.z - me.global_position.z).length()
		if spot.kind == "floor" and raid.floor_items.get(spot.name) != null and d <= PICKUP_REACH and d < item_d:
			item_spot = spot.name; item_d = d
		elif spot.kind == "container" and d <= SEARCH_REACH and d < box_d:
			box_spot = spot.name; box_d = d
	var kind := "pickup" if item_spot != "" else ("search" if box_spot != "" else "")
	var best := item_spot if item_spot != "" else box_spot
	_raid_target = best
	if kind == "pickup":
		var item: Array = raid.floor_items[best]
		_space_prompt = "pickup"
		prompt_label.visible = true
		prompt_label.text = "[E]  Pick up %s%s" % [item[2], ("  x%d" % int(item[1])) if int(item[1]) > 1 else ""]
	elif kind == "search":
		var label: String = LootTables.container(inst.spot_container(best)).get("name", "container")
		var state: String = raid.spot_states.get(best, "new")
		if raid.loot_view.get("spot", "") == best and inventory_panel.is_open:
			return
		_space_prompt = "search"
		prompt_label.visible = true
		prompt_label.text = {"new": "[E]  Search %s", "searched": "[E]  Open %s (searched)", "empty": "[E]  %s (empty)"}.get(state, "[E]  Search %s") % label


func _show_progress(text: String, what: Dictionary, now: int) -> void:
	prompt_label.visible = true
	prompt_label.text = text
	_raid_bar.visible = true
	_raid_bar.value = clampf((now - int(what.started)) / (float(what.seconds) * 1000.0), 0.0, 1.0) * 100.0


## "ahead", "left", "behind"... from where the camera looks.
func _direction(me: Node3D, to: Vector3) -> String:
	var cam := get_viewport().get_camera_3d()
	if cam == null or Vector2(to.x, to.z).length() < 2.0:
		return ""
	var fwd := -cam.global_basis.z
	var a := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z)))
	if absf(a) < 35.0:
		return "ahead"
	if absf(a) > 145.0:
		return "behind"
	return "right" if a > 0.0 else "left"


func _raid() -> Node:
	return get_tree().get_first_node_in_group("raid_sessions")


func _deploy_menu_text() -> void:
	var manager := _instances()
	report_title.text = "Service tunnels: scavenging runs"
	var lines := PackedStringArray()
	lines.append("Each run is a separate copy of the Old Workshops (test area). Up to 20 players each; join any time there's room.")
	lines.append("")
	if manager.menu_list.is_empty():
		lines.append("No runs active right now.")
	for i in manager.menu_list.size():
		var run: Dictionary = manager.menu_list[i]
		lines.append("%d   %s  ·  %d/%d players%s" % [i + 1, run.name, int(run.players), int(run.capacity), "  ·  FULL" if run.full else ""])
	lines.append("")
	if manager.get_meta("can_create", true):
		lines.append("N   Start a new run")
	else:
		lines.append("(All run slots are in use: join one, or wait for one to close.)")
	lines.append("\nNumber keys to join  ·  E or Esc to close")
	report_body.text = "\n".join(lines)


# --- Items (Milestone 8) -------------------------------------------------------------------

func _inventory() -> Node:
	return get_tree().get_first_node_in_group("inventory_service")


## Tab/I opens the backpack; [E] at your footlocker opens it with your stash; [E] at the
## test supply shelf takes a bundle.
func _items_input(event: InputEvent) -> bool:
	if not (event is InputEventKey and event.pressed and not event.echo) or _inventory() == null:
		return false
	var talk := _interactions()
	if talk and not talk.active.is_empty():
		return false
	if event.is_action_pressed("inventory") and _report_mode == "":
		inventory_panel.toggle()
		return true
	if event.is_action_pressed("interact") and _item_prompt == "locker":
		inventory_panel.set_open(true)
		return true
	if event.is_action_pressed("interact") and _item_prompt == "shelf":
		_inventory().take_supplies()
		return true
	return false


func _update_items() -> void:
	_item_prompt = ""
	var me := _local_player()
	var inv := _inventory()
	if me == null or inv == null or _my_space() != 0 or prompt_label.visible or talk_panel.visible:
		return
	for shelf in get_tree().get_nodes_in_group("supply_shelves"):
		if shelf.near(me.global_position, 1.8):
			_item_prompt = "shelf"
			prompt_label.visible = true
			prompt_label.text = "[E]  Take a test supply bundle   ·   Tab  open your backpack (X hands an item back here)"
			return
	var cell := str(inv.view.get("cell", ""))
	var marker: Node3D = _cell_marker(cell) if cell != "" else null
	if marker and Vector2(marker.global_position.x - me.global_position.x, marker.global_position.z - me.global_position.z).length() < 1.4:
		_item_prompt = "locker"
		prompt_label.visible = not inventory_panel.is_open
		prompt_label.text = "[E]  Open your footlocker (cell stash)"


func _cell_marker(cell: String) -> Node3D:
	for player in get_tree().get_nodes_in_group("players"):
		var world := player.get_parent().get_parent()
		if world and world.has_node("Spots/player_cells/" + cell):
			return world.get_node("Spots/player_cells/" + cell)
	return null
