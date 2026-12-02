extends Node
## IncidentReports: what officers observe and the reports they file.
##
## Server only decides anything. An *observation* is something a particular
## officer player actually saw (checked by the server: in range, in front of
## them, nothing in the way), such as an inmate in a staff area, an inmate
## refusing an instruction, or rivals squaring up. An officer can file a report
## only from one of their own observations, so a client can't invent incidents.
## The same incident reported by a second officer is added to the first report
## as a witness instead of becoming a duplicate.
##
## NPC officers' call-outs (which they already record as incidents in their
## memory) are filed as reports too. Reports are kept with the world save.
##
## Lives at Simulation/IncidentReports, the same path on every peer (RPCs).

## Client: this game's observations or the report list changed (HUD redraws).
signal changed

const TYPES := {
	"restricted": "In a staff area",
	"after_lock_in": "Out after lock-in",
	"running": "Running on the block",
	"tension": "Tension between inmates",
	"defiance": "Refused an instruction",
	"missing_at_count": "Missing at count",
}
## An observation can be reported for this long (prison minutes).
const OBSERVATION_MINUTES := 30
## The same thing seen again within this long is the same observation / incident.
const SAME_INCIDENT_MINUTES := 30
const MAX_OBSERVATIONS := 6
const MAX_REPORTS := 100
const LIST_SIZE := 8
## Officer players notice things up to this far away, in front of them, in plain sight.
const SIGHT_RANGE := 12.0
const SIGHT_COS := 0.5        # 120 degree view, centred on where their camera looks
const TENSION_RANGE := 3.0    # rivals this close are squaring up
const TENSION_AFFINITY := -45
const CHECK_INTERVAL := 1.0   # real seconds between observation checks

## Client: this officer's observations [{id, label, involved, place, time}] and the last report list.
var my_observations: Array = []
var report_list: Array = []

var _reports: Array = []          # server: newest last
var _next_report := 1
var _observations := {}           # server: officer identity -> Array of observations
var _next_observation := 1
var _last_request := {}
var _timer := 0.0
var _query := PhysicsRayQueryParameters3D.new()
var _rivals: Array = []           # server: [[npc a, npc b]] pairs who are close to blows
var _rivals_version := -1

@onready var director: Node = $"../NpcDirector"
@onready var clock: Node = $"../Clock"
@onready var players_root: Node3D = owner.get_node("Players")


func _ready() -> void:
	add_to_group("incident_reports")
	_query.collision_mask = 1
	set_process(multiplayer.is_server())
	if multiplayer.is_server():
		var saved: Dictionary = director.loaded_save.get("reports", {})
		_reports = saved.get("list", [])
		_next_report = int(saved.get("next", _reports.size() + 1))
		Network.player_departed.connect(func(_p: int, info: Dictionary) -> void: _observations.erase(info.identity))


func to_save() -> Dictionary:
	return {"list": _reports, "next": _next_report}


# --- Server: noticing --------------------------------------------------------

func _process(delta: float) -> void:
	_timer += delta
	if _timer < CHECK_INTERVAL:
		return
	_timer = 0.0
	var officers: Array = []
	var inmates: Array = []
	for player in players_root.get_children():
		if player.in_hub():  # only the prison hub is watched
			(officers if player.role == "officer" else inmates).append(player)
	if officers.is_empty():
		return
	_refresh_rivals()
	var space: PhysicsDirectSpaceState3D = director.world.get_world_3d().direct_space_state
	for officer: Node3D in officers:
		for inmate: Node3D in inmates:
			var kinds: Array = director.suspicious_behaviour(inmate)
			if not kinds.is_empty() and _officer_sees(officer, inmate.global_position, space):
				for kind: String in kinds:
					observe(officer, kind, [inmate.display_name], director.place_name(inmate.global_position), [inmate.identity])
		for pair: Array in _rivals:
			var a = pair[0]
			var b = pair[1]
			if a.present and b.present and a.activity != &"sleep" and b.activity != &"sleep" \
					and a.position.distance_to(b.position) <= TENSION_RANGE \
					and _officer_sees(officer, a.position, space):
				observe(officer, "tension", [a.def.display_name(), b.def.display_name()], director.place_name(a.position), ["npc:" + String(a.id), "npc:" + String(b.id)])


## Pairs of inmates who dislike each other enough to start something. Only
## recalculated when relationships change.
func _refresh_rivals() -> void:
	if _rivals_version == director.relationships.version:
		return
	_rivals_version = director.relationships.version
	_rivals.clear()
	var inmates: Array = director.minds.filter(func(m) -> bool: return not m.def.is_officer())
	for i in inmates.size():
		for j in range(i + 1, inmates.size()):
			if director.relationships.affinity(inmates[i].id, inmates[j].id) <= TENSION_AFFINITY:
				_rivals.append([inmates[i], inmates[j]])


func _officer_sees(officer: Node3D, target: Vector3, space: PhysicsDirectSpaceState3D) -> bool:
	var to_target := target - officer.global_position
	to_target.y = 0.0
	var distance := to_target.length()
	if distance > SIGHT_RANGE:
		return false
	if distance > 1.5:
		var yaw: float = officer.get_node("PlayerInput").cam_yaw
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		if forward.dot(to_target / distance) < SIGHT_COS:
			return false
	_query.from = officer.global_position + Vector3.UP * 1.55
	_query.to = target + Vector3.UP * 1.2
	return space.intersect_ray(_query).is_empty()


## Server: an officer player saw something. The same thing seen again soon is
## not a new observation. `keys` names the inmates involved for the discipline
## system ("npc:<id>" for NPCs, the identity for players), in `involved`'s order.
func observe(officer: Node3D, type: String, involved: Array, place: String, keys: Array = []) -> void:
	if not multiplayer.is_server() or officer.role != "officer":
		return
	var now := int(clock.total_minutes)
	var list: Array = _observations.get(officer.identity, [])
	list = list.filter(func(o: Dictionary) -> bool: return now - o.minute < OBSERVATION_MINUTES)
	for o: Dictionary in list:
		if o.type == type and o.involved == involved:
			return
	var label := "%s: %s" % [TYPES.get(type, type), ", ".join(involved)]
	list.append({"id": _next_observation, "type": type, "label": label, "involved": involved, "keys": keys, "place": place, "minute": now, "time": _time_text(now)})
	_next_observation += 1
	while list.size() > MAX_OBSERVATIONS:
		list.pop_front()
	_observations[officer.identity] = list
	var peer := int(str(officer.name))
	_push_observations(peer, list)
	get_node("../OfficerDuties").notice(peer, "Observed: %s (%s). Press R to report." % [label, place])


# --- Server: reports -----------------------------------------------------------

## An NPC officer's call-out, filed as a report under their name. Returns the report.
func file_npc_report(officer_name: String, type: String, involved: Array, place: String, keys: Array = []) -> Dictionary:
	return _add_report(type, involved, place, officer_name, keys)


## Server: an existing report for the same incident (same type and people, recent), or {}.
func matching(type: String, involved: Array) -> Dictionary:
	var now := int(clock.total_minutes)
	for i in range(_reports.size() - 1, -1, -1):
		var report: Dictionary = _reports[i]
		if report.type == type and report.involved == involved and now - int(report.minute) < SAME_INCIDENT_MINUTES:
			return report
	return {}


func report_by_id(id: int) -> Dictionary:
	for report: Dictionary in _reports:
		if int(report.id) == id:
			return report
	return {}


## Recent reports naming an inmate (by key), newest first.
func reports_about(key: String, within_minutes: int) -> Array:
	var now := int(clock.total_minutes)
	var found: Array = []
	for i in range(_reports.size() - 1, -1, -1):
		var report: Dictionary = _reports[i]
		if now - int(report.minute) > within_minutes:
			break
		if key in report.get("keys", []):
			found.append(report)
	return found


## An officer's own unfiled observations naming an inmate (by key).
func observations_about(officer: Node3D, key: String) -> Array:
	var now := int(clock.total_minutes)
	return _observations.get(officer.identity, []).filter(func(o: Dictionary) -> bool:
		return not o.get("filed", false) and key in o.get("keys", []) and now - int(o.minute) < OBSERVATION_MINUTES)


## Server: files one of an officer's observations (as R does) and returns the report, or {}.
func file_observation(officer: Node3D, observation_id: int) -> Dictionary:
	var list: Array = _observations.get(officer.identity, [])
	for o: Dictionary in list:
		if int(o.id) == observation_id and not o.get("filed", false):
			o.filed = true
			_push_observations(int(str(officer.name)), list)
			return _add_report(o.type, o.involved, o.place, officer.display_name, o.get("keys", []), int(o.minute))
	return {}


## `at` is when it happened (an observation's time), if not now.
func _add_report(type: String, involved: Array, place: String, by: String, keys: Array = [], at := -1) -> Dictionary:
	var now := int(clock.total_minutes) if at < 0 else at
	for report: Dictionary in _reports:
		if report.type == type and report.involved == involved and now - int(report.minute) < SAME_INCIDENT_MINUTES:
			if report.get("keys", []).is_empty() and not keys.is_empty():
				report.keys = keys
			if by not in report.by:
				report.by.append(by)  # a second officer: a witness, not a duplicate
				_announce("Report #%d: %s added as a witness." % [report.id, by])
			return report
	var report := {"id": _next_report, "type": type, "label": TYPES.get(type, type), "involved": involved, "keys": keys, "place": place,
			"minute": now, "time": _time_text(now), "by": [by], "status": "open"}
	_next_report += 1
	_reports.append(report)
	while _reports.size() > MAX_REPORTS:
		_reports.pop_front()
	print("[Report] #%d %s: %s at %s, %s (by %s)" % [report.id, report.label, ", ".join(involved), place, report.time, by])
	_announce("Report #%d filed by %s: %s, %s (%s)." % [report.id, by, report.label, ", ".join(involved), place])
	return report


## Officers on the server hear about every new report.
func _announce(text: String) -> void:
	var duties := get_node("../OfficerDuties")
	for peer in Network.players:
		if Network.players[peer].role == "officer":
			duties.notice(peer, text)


func _time_text(minute: int) -> String:
	return "Day %d %02d:%02d" % [minute / 1440 + 1, (minute % 1440) / 60, minute % 60]


# --- Network --------------------------------------------------------------------

## Any game: file a report from one of my observations.
func request_file(observation_id: int) -> void:
	_request_file.rpc_id(Network.SERVER_ID, observation_id)


func request_list() -> void:
	_request_list.rpc_id(Network.SERVER_ID)


@rpc("any_peer", "call_local", "reliable")
func _request_file(observation_id: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var officer := _officer(peer)
	if officer == null or typeof(observation_id) != TYPE_INT:
		return
	var list: Array = _observations.get(officer.identity, [])
	for o: Dictionary in list:
		if o.id == observation_id and not o.get("filed", false):
			# Kept (hidden) so the same thing still in view isn't observed again straight away.
			file_observation(officer, observation_id)
			return
	get_node("../OfficerDuties").notice(peer, "That observation can't be reported (too old, or not yours).")


@rpc("any_peer", "call_local", "reliable")
func _request_list() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if _officer(peer) == null:
		return
	var recent: Array = []
	for i in range(_reports.size() - 1, maxi(-1, _reports.size() - 1 - LIST_SIZE), -1):
		var r: Dictionary = _reports[i]
		recent.append("#%d  %s  ·  %s  ·  %s  ·  %s  ·  by %s" % [r.id, r.time, r.label, ", ".join(r.involved), r.place, ", ".join(r.by)])
	_list.rpc_id(peer, recent)


## The sender if they're a registered officer with a character; otherwise refuse.
func _officer(peer: int) -> Node3D:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_request.get(peer, -INF) < 0.3:
		return null
	_last_request[peer] = now
	var info: Dictionary = Network.players.get(peer, {})
	if info.get("role", "") != "officer":
		get_node("../OfficerDuties").notice(peer, "Officers only.")
		return null
	return players_root.get_node_or_null(str(peer))


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


func _push_observations(peer: int, list: Array) -> void:
	var shown: Array = []
	for o: Dictionary in list:
		if not o.get("filed", false):
			shown.append({"id": o.id, "label": o.label, "place": o.place, "time": o.time})
	if peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers():
		_observations_state.rpc_id(peer, shown)


@rpc("authority", "call_local", "reliable")
func _observations_state(list: Array) -> void:
	my_observations = list
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _list(lines: Array) -> void:
	report_list = lines
	changed.emit()
