extends Node
## OfficerDuties: the correctional officer career. Server decides everything.
##
## Shifts follow the schedule's officer shifts (06:00 day, 14:00 evening, 22:00
## night). Each shift has one *duty board*, shared by every officer player on
## the server, so duties are done once and credited to whoever did them:
##   - Inmate counts: the shift's scheduled counts (the night shift has one
##     overnight cell count). Run with C at the officer station while it's due.
##   - Patrol: check in at 5 checkpoints around the prison, in any order (the
##     server notices when you're there).
##   - Welfare checks: ask 3 different inmates how they're doing.
## Clients only ask ("run a count"); the server checks the role, where the
## officer is and the time, then works out the result itself.
##
## Inmate players have their own single cell in the player wing (Milestone 8),
## kept for them in this prison's world save ("player_cells"): the same cell every
## time they join, with their cell stash in its footlocker. Counts account for
## them like NPC inmates. If every cell is taken, the cell of the player who has
## been away longest is given to the newcomer (their stash is theirs, not the
## cell's: they get it back in whichever cell they're given next).
##
## Lives at Simulation/OfficerDuties, the same path on every peer (RPCs).

## Client: this game's officer or inmate state changed (HUD redraws).
signal changed

const GameData := preload("res://scripts/data/game_data.gd")

const SHIFT_NAMES := ["Day shift", "Evening shift", "Night shift"]
const SHIFT_MINUTES := 8 * 60
## The overnight count may be run between these minutes after the night shift starts.
const NIGHT_COUNT_FROM := 120   # 00:00
const NIGHT_COUNT_TO := 420     # 05:00
## A count is run within this distance of the officer station desk.
const COUNT_RANGE := 3.0
const CHECKPOINT_RANGE := 2.5
const WELFARE_TARGET := 3
const MAX_COUNTS := 10
const NOTICE_SECONDS := 8.0

## Client: what this game's HUD shows (see _state_for). Empty until the server sends it.
var my_state := {}
## Client: recent notices [[text, until]].
var notices: Array = []

var _board := {}          # server: the current shift's duty board (see _new_board)
var _counts: Array = []   # server: recent count results, newest last
var _cells := {}          # server: online inmate player identity -> {"cell", "bunk"}
## Server, saved: identity -> {"cell": "W3", "name": String, "last_seen_unix": int}.
var _assigned := {}
var _checkpoints: Array = []  # server: [{"id", "label", "position"}]
var _desk := Vector3.ZERO
var _timer := 0.0
var _last_request := {}

@onready var director: Node = $"../NpcDirector"
@onready var reports: Node = $"../IncidentReports"
@onready var clock: Node = $"../Clock"
@onready var players_root: Node3D = owner.get_node("Players")


func _ready() -> void:
	add_to_group("officer_duties")
	set_process(multiplayer.is_server())
	if not multiplayer.is_server():
		_request_state.rpc_id(1)
		return
	for marker: Node3D in owner.get_node("Spots/checkpoints").get_children():
		_checkpoints.append({"id": String(marker.name), "label": str(marker.get_meta("label", marker.name)), "position": marker.global_position})
	_desk = owner.get_node("Spots/officer_station/Desk").global_position
	var saved_cells: Variant = director.loaded_save.get("player_cells", {})
	if saved_cells is Dictionary:
		for identity in saved_cells:
			var a: Variant = saved_cells[identity]
			if a is Dictionary and str(a.get("cell", "")) in director.player_cell_ids():
				_assigned[identity] = {"cell": str(a.cell), "name": str(a.get("name", "")), "last_seen_unix": int(a.get("last_seen_unix", 0))}
	var saved: Dictionary = director.loaded_save.get("officer", {})
	_board = saved.get("board", {})
	_counts = saved.get("counts", [])
	Network.player_registered.connect(_on_player_registered)
	Network.player_departed.connect(_on_player_departed)
	clock.minute_passed.connect(func(_m: int) -> void: _update_board())
	for peer in Network.players:  # the host, registered before the world existed
		_on_player_registered(peer, Network.players[peer])
	_update_board()


func to_save() -> Dictionary:
	return {"board": _board, "counts": _counts}


## The player cells, for the world save (a section of its own, "player_cells").
func cells_to_save() -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	for identity in _cells:
		if _assigned.has(identity):
			_assigned[identity].last_seen_unix = now
	return _assigned.duplicate(true)


## Server: an inmate player's cell ("W3"), or "".
func cell_of(identity: String) -> String:
	return str(_cells.get(identity, {}).get("cell", ""))


# --- Shifts and the duty board ---------------------------------------------------

## The shift running now: [index, prison minute it started].
func current_shift() -> Array:
	var schedule: Schedule = GameData.SCHEDULE
	var now: float = clock.total_minutes
	for i in SHIFT_NAMES.size():
		var start := schedule.shift_start_minute(i)
		var started := floorf((now - start) / 1440.0) * 1440.0 + start
		if now - started < SHIFT_MINUTES:
			return [i, int(started)]
	return [0, int(now)]


## Makes a new board when a shift starts, and marks counts missed once their time passes.
func _update_board() -> void:
	var shift := current_shift()
	var now := int(clock.total_minutes)
	if _board.get("started", -1) != shift[1]:
		_mark_counts(_board, INF)  # anything left undone on the last shift's board was missed
		_board = _new_board(shift[0], shift[1])
		# A server started (or restored) mid-shift doesn't list counts that were already over.
		_board.duties = _board.duties.filter(func(d: Dictionary) -> bool: return d.kind != "count" or now < d.to)
		print("[Duty] %s started (Day %d)." % [SHIFT_NAMES[shift[0]], shift[1] / 1440 + 1])
	_mark_counts(_board, now)
	_push_all()


func _mark_counts(board: Dictionary, now: float) -> void:
	for duty: Dictionary in board.get("duties", []):
		if duty.kind == "count" and duty.status == "upcoming" and now >= duty.from and now < duty.to:
			duty.status = "due"
			_tell_officers("%s is due. Run it at the officer station (C)." % duty.label)
		if duty.kind == "count" and duty.status in ["upcoming", "due"] and now >= duty.to:
			duty.status = "missed"
			print("[Duty] %s was missed." % duty.label)
			_tell_officers("%s was missed: nobody ran it in time." % duty.label)


func _new_board(shift: int, started: int) -> Dictionary:
	var schedule: Schedule = GameData.SCHEDULE
	var duties: Array = []
	var blocks := schedule.blocks
	for i in blocks.size():
		var block: ScheduleBlock = blocks[i]
		if block.kind != ScheduleBlock.Kind.COUNT:
			continue
		# This count's time within this shift, if it falls in it.
		var offset := posmod(block.start_minute() - started % 1440, 1440)
		if offset < SHIFT_MINUTES:
			var end_offset := posmod(blocks[(i + 1) % blocks.size()].start_minute() - started % 1440, 1440)
			duties.append(_count_duty("%s (%s)" % [block.label, block.start], started + offset, started + end_offset))
	if duties.is_empty():
		duties.append(_count_duty("Overnight cell count", started + NIGHT_COUNT_FROM, started + NIGHT_COUNT_TO))
	duties.append({"kind": "patrol", "label": "Patrol checkpoints", "progress": 0, "target": _checkpoints.size(), "visited": {}, "status": "open", "by": []})
	duties.append({"kind": "welfare", "label": "Welfare checks", "progress": 0, "target": WELFARE_TARGET, "checked": {}, "status": "open", "by": []})
	return {"shift": shift, "started": started, "duties": duties}


func _count_duty(label: String, from: int, to: int) -> Dictionary:
	return {"kind": "count", "label": label, "from": from, "to": to, "status": "upcoming", "by": [], "result": ""}


func _duty(kind: String) -> Dictionary:
	for duty: Dictionary in _board.get("duties", []):
		if duty.kind == kind:
			return duty
	return {}


# --- Patrol (checked by the server every half second) ---------------------------

func _process(delta: float) -> void:
	_timer += delta
	if _timer < 0.5:
		return
	_timer = 0.0
	var patrol := _duty("patrol")
	if patrol.is_empty() or patrol.status == "done":
		return
	for player in players_root.get_children():
		if player.role != "officer" or not player.in_hub():
			continue
		for checkpoint: Dictionary in _checkpoints:
			if not patrol.visited.has(checkpoint.id) and player.global_position.distance_to(checkpoint.position) <= CHECKPOINT_RANGE:
				patrol.visited[checkpoint.id] = player.display_name
				patrol.progress = patrol.visited.size()
				if player.display_name not in patrol.by:
					patrol.by.append(player.display_name)
				var finished: bool = patrol.progress >= patrol.target
				if finished:
					patrol.status = "done"
				_tell_officers("%s checked the %s (%d/%d)%s" % [player.display_name, checkpoint.label.to_lower(), patrol.progress, patrol.target, ". Patrol complete." if finished else "."])
				_push_all()


# --- Welfare checks (from conversations, see npc_director.gd) ------------------

## Server: an officer asked an inmate how they're doing. Counts once per inmate per shift.
func welfare_check(officer: Node3D, mind) -> void:
	var welfare := _duty("welfare")
	if welfare.is_empty() or officer.role != "officer" or welfare.checked.has(String(mind.id)):
		return
	welfare.checked[String(mind.id)] = officer.display_name
	welfare.progress = welfare.checked.size()
	if officer.display_name not in welfare.by:
		welfare.by.append(officer.display_name)
	if welfare.progress >= welfare.target and welfare.status != "done":
		welfare.status = "done"
	_tell_officers("%s checked on %s (%d/%d welfare checks)." % [officer.display_name, mind.def.display_name(), mini(welfare.progress, welfare.target), welfare.target])
	_push_all()


# --- Inmate counts ---------------------------------------------------------------

## Any game: ask to run an inmate count (officers, at the officer station).
func request_count() -> void:
	_request_count.rpc_id(Network.SERVER_ID)


@rpc("any_peer", "call_local", "reliable")
func _request_count() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if not _rate_ok(peer):
		return
	var info: Dictionary = Network.players.get(peer, {})
	var officer: Node3D = players_root.get_node_or_null(str(peer))
	if info.get("role", "") != "officer" or officer == null:
		notice(peer, "Only officers can run a count.")
		return
	if not officer.in_hub():
		return
	if officer.global_position.distance_to(_desk) > COUNT_RANGE:
		notice(peer, "Counts are run from the officer station.")
		return
	_run_count(officer)


## Works out who is where, on the server. During a count inmates are expected at
## their cell door (or in their cell); during lock-in, in their cell; at other
## times it's a headcount of where everyone is. Missing means "not where
## expected", nothing more.
func _run_count(officer: Node3D) -> void:
	var block: ScheduleBlock = GameData.SCHEDULE.block_at(int(clock.total_minutes) % 1440)
	var expect := "door" if block.kind == ScheduleBlock.Kind.COUNT else ("cell" if block.kind in [ScheduleBlock.Kind.LOCK_IN, ScheduleBlock.Kind.WAKE_UP] else "anywhere")
	var entries: Array = []
	for mind in director.minds:
		if mind.def.is_officer():
			continue
		entries.append(_count_entry(mind.def.display_name(), "npc:" + String(mind.id), String(mind.def.cell), mind.def.bunk, mind.position, expect))
	for player in players_root.get_children():
		if player.role != "inmate":
			continue
		var cell: Dictionary = _cells.get(player.identity, {})
		var entry := _count_entry(player.display_name, player.identity, cell.get("cell", ""), cell.get("bunk", 0), player.global_position, expect)
		if not player.in_hub():  # away in a scavenging instance: not here
			entry.where = "out on a scavenging run"
			entry.ok = false
		entries.append(entry)
	var present := entries.filter(func(e: Dictionary) -> bool: return e.ok).size()
	var missing: Array = entries.filter(func(e: Dictionary) -> bool: return not e.ok)
	var result := {"time": _time_text(), "by": officer.display_name, "kind": block.label if expect == "door" else ("Cell count" if expect == "cell" else "Headcount"),
			"present": present, "total": entries.size(),
			"missing": missing.map(func(e: Dictionary) -> String: return "%s (%s)" % [e.name, e.where]),
			"players": entries.filter(func(e: Dictionary) -> bool: return not e.key.begins_with("npc:")).map(func(e: Dictionary) -> String: return "%s: %s" % [e.name, e.where])}
	_counts.append(result)
	while _counts.size() > MAX_COUNTS:
		_counts.pop_front()
	var summary := "%s at %s by %s: %d of %d accounted for%s" % [result.kind, result.time, result.by, present, entries.size(),
			("; not where expected: " + ", ".join(result.missing)) if not missing.is_empty() else "."]
	print("[Count] " + summary)
	# A due count (or the overnight count) is done by the first officer who runs it.
	var now := int(clock.total_minutes)
	for duty: Dictionary in _board.duties:
		if duty.kind == "count" and duty.status in ["due", "upcoming"] and now >= duty.from and now < duty.to:
			duty.status = "done"
			duty.by = [officer.display_name]
			duty.result = "%d/%d" % [present, entries.size()]
	for e: Dictionary in missing:
		if expect != "anywhere":
			reports.observe(officer, "missing_at_count", [e.name], e.where, [e.key])
	_tell_officers(summary)
	_push_all()


func _count_entry(who: String, key: String, cell: String, bunk: int, pos: Vector3, expect: String) -> Dictionary:
	var where: String = director.place_name(pos)
	var ok := true
	match expect:
		"door":
			ok = cell == "" and director.in_cell_block(pos) or cell != "" and (director.at_cell_door(cell, pos) or director.in_cell(cell, pos))
		"cell":
			ok = cell == "" and director.in_cell_block(pos) or cell != "" and director.in_cell(cell, pos)
	if cell == "":
		where += " (no cell assigned)"
	return {"name": who, "key": key, "where": where, "ok": ok}


# --- Inmate players' cells (the player wing, saved with the world) -------------------

func _on_player_registered(peer: int, info: Dictionary) -> void:
	if info.role == "inmate":
		var cell := _assign_cell(info.identity, info.name)
		if cell != "":
			_cells[info.identity] = {"cell": cell, "bunk": 0}
			print("[Duty] %s is in cell %s." % [info.name, cell])
		else:
			print("[Duty] %s has no cell: all %d player cells are in use by players who are here." % [info.name, director.player_cell_ids().size()])
	_push(peer)


func _on_player_departed(_peer: int, info: Dictionary) -> void:
	if _cells.has(info.identity):
		_cells.erase(info.identity)
		if _assigned.has(info.identity):
			_assigned[info.identity].last_seen_unix = int(Time.get_unix_time_from_system())


## Their cell from before, else a free one, else the cell of whoever has been away longest.
func _assign_cell(identity: String, player_name: String) -> String:
	var now := int(Time.get_unix_time_from_system())
	if _assigned.has(identity):
		_assigned[identity].name = player_name
		_assigned[identity].last_seen_unix = now
		return _assigned[identity].cell
	var taken := {}
	for id in _assigned:
		taken[_assigned[id].cell] = id
	var cell := ""
	for c in director.player_cell_ids():
		if not taken.has(c):
			cell = c
			break
	if cell == "":
		var oldest := ""
		for id in _assigned:
			if not _cells.has(id) and (oldest == "" or int(_assigned[id].last_seen_unix) < int(_assigned[oldest].last_seen_unix)):
				oldest = id
		if oldest == "":
			return ""
		cell = _assigned[oldest].cell
		print("[Duty] Cell %s goes to %s; %s (away the longest) will get another cell next time (their stash stays theirs)." % [cell, player_name, _assigned[oldest].name])
		_assigned.erase(oldest)
	_assigned[identity] = {"cell": cell, "name": player_name, "last_seen_unix": now}
	return cell


# --- Sending state to players ------------------------------------------------------

func _state_for(peer: int) -> Dictionary:
	var info: Dictionary = Network.players.get(peer, {})
	if info.get("role", "") != "officer":
		var cell: Dictionary = _cells.get(info.get("identity", ""), {})
		return {"role": "inmate", "cell": ("Your cell: %s (player wing, through the day room's west door)" % cell.cell) if not cell.is_empty() else "Your cell: none free (every player cell is taken)"}
	var lines: Array = []
	for duty: Dictionary in _board.get("duties", []):
		match duty.kind:
			"count":
				var when := "%02d:%02d" % [(int(duty.from) % 1440) / 60, int(duty.from) % 60]
				var status: String = {"upcoming": "at %s" % when, "due": "DUE now", "missed": "missed",
						"done": "done by %s (%s)" % [", ".join(duty.by), duty.result]}[duty.status]
				lines.append([duty.status == "done", "%s: %s" % [duty.label, status]])
			"patrol":
				var left: Array = []
				for cp: Dictionary in _checkpoints:
					if not duty.visited.has(cp.id):
						left.append(cp.label)
				lines.append([duty.status == "done", "Patrol %d/%d%s" % [duty.progress, duty.target, ("  ·  next: " + ", ".join(left)) if not left.is_empty() else "  ·  " + ", ".join(duty.by)]])
			"welfare":
				lines.append([duty.status == "done", "Welfare checks %d/%d" % [mini(duty.progress, duty.target), duty.target]])
	var last: Dictionary = _counts.back() if not _counts.is_empty() else {}
	var count_text := ""
	if not last.is_empty():
		count_text = "%s %s: %d/%d%s" % [last.kind, last.time.right(5), last.present, last.total,
				("  ·  missing: " + ", ".join(last.missing)) if not last.missing.is_empty() else ""]
	var shift := current_shift()
	var ends: int = shift[1] + SHIFT_MINUTES
	return {"role": "officer", "shift": "%s  ·  until %02d:%02d" % [SHIFT_NAMES[shift[0]], (ends % 1440) / 60, ends % 60],
			"duties": lines, "last_count": count_text, "duty_now": _current_duty_text()}


## The duty to do now: a due count first, then whatever is unfinished.
func _current_duty_text() -> String:
	for duty: Dictionary in _board.get("duties", []):
		if duty.kind == "count" and duty.status == "due":
			return "Run the %s at the officer station (C)." % duty.label.to_lower()
	for duty: Dictionary in _board.get("duties", []):
		if duty.kind != "count" and duty.status != "done":
			return "Patrol the checkpoints." if duty.kind == "patrol" else "Check on inmates (talk to them, \"How are you doing?\")."
	return "All duties done. Keep an eye on the yard."


func _push(peer: int) -> void:
	if peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers():
		_state.rpc_id(peer, _state_for(peer))


func _push_all() -> void:
	for peer in Network.players:
		_push(peer)


func _tell_officers(text: String) -> void:
	for peer in Network.players:
		if Network.players[peer].role == "officer":
			notice(peer, text)


## Server: a short message for one player's HUD.
func notice(peer: int, text: String) -> void:
	if multiplayer.is_server() and (peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers()):
		_notice.rpc_id(peer, text)


@rpc("any_peer", "call_remote", "reliable")
func _request_state() -> void:
	if multiplayer.is_server():
		_push(multiplayer.get_remote_sender_id())


@rpc("authority", "call_local", "reliable")
func _state(state: Dictionary) -> void:
	my_state = state
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _notice(text: String) -> void:
	notices.append([text, Time.get_ticks_msec() / 1000.0 + NOTICE_SECONDS])
	while notices.size() > 4:
		notices.pop_front()
	changed.emit()


func _rate_ok(peer: int) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_request.get(peer, -INF) < 1.0:
		return false
	_last_request[peer] = now
	return true


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


func _time_text() -> String:
	return "Day %d %s" % [clock.day(), clock.time_text()]
