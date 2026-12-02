extends Node
## Discipline: verbal warnings, formal write-ups and every inmate's disciplinary
## record. Server decides everything.
##
## Every action points at a real incident: an incident report on file, or one
## of the acting officer's own observations (which is filed as a report first).
## Nobody can discipline for something the server didn't see happen.
##
## Rules (checked on the server, whatever the client sends):
##   - Only officer players act, and only on an inmate (NPC or player) within
##     3.5 m: discipline is given in person.
##   - The incident must name that inmate. A warning must come within an hour
##     (prison time) of the incident, a write-up within a day.
##   - Per incident and inmate: at most one warning and one write-up, whoever
##     gives them (a write-up may follow a warning: escalation). Never twice.
##   - A write-up needs a category that fits the incident. Minor incidents
##     (running, missing at a count, squaring up) can only be written up when
##     the inmate already had a warning or write-up for the same kind of thing
##     in the last 3 days.
##   - Inmates can read their own record and acknowledge it, nothing else.
##
## Consequences (no punishment in this milestone): NPC inmates react by
## personality and relationship, remember it and like the officer less (more
## if they think it was unfair), which changes how they treat that officer
## later. NPC officers think less of anyone written up, and treat a recent
## write-up as a sign of a repeat offender. Three write-ups in 7 prison days
## flag the record for review, and everyone concerned is told.
##
## Lives at Simulation/Discipline, the same path on every peer (RPCs).

## Client: the open panel or my record changed (HUD redraws).
signal changed

const Brain := preload("res://scripts/npc/npc_brain.gd")
const Dialogue := preload("res://scripts/npc/npc_dialogue.gd")
const Reports := preload("res://scripts/officer/incident_reports.gd")

const CATEGORIES := {
	"staff_area": "Staff area violation",
	"out_of_bounds": "Out of bounds",
	"disorderly": "Disorderly conduct",
	"disobeying": "Disobeying an order",
}
## Which write-up categories fit each incident type (the usual one first).
const FITS := {
	"restricted": ["staff_area", "out_of_bounds"],
	"after_lock_in": ["out_of_bounds", "disobeying"],
	"missing_at_count": ["out_of_bounds"],
	"running": ["disorderly"],
	"tension": ["disorderly"],
	"defiance": ["disobeying", "disorderly"],
}
## Minor on their own: a write-up needs an earlier warning or write-up for the same kind of thing.
const MINOR := ["running", "missing_at_count", "tension"]
const ACTION_RANGE := 3.5
const WARN_WITHIN := 60          # prison minutes after the incident
const WRITEUP_WITHIN := 1440
const REPEAT_DAYS := 3
const REVIEW_WRITEUPS := 3
const REVIEW_DAYS := 7
const MAX_ENTRIES := 60          # per inmate, oldest dropped
const HISTORY_SHOWN := 6

## Client: the discipline panel an officer has open (see _panel_for), or {}.
var panel := {}
## Client: an inmate player's own record {"entries": [...], "summary": String, "unread": int, "review": bool}.
var my_record := {}

var _records := {}      # server: inmate key -> {"name", "entries": [...], "review": minute or -1}
var _next := 1
var _open := {}         # server: officer peer -> target they have a panel open on
var _last_request := {}

@onready var director: Node = $"../NpcDirector"
@onready var reports: Node = $"../IncidentReports"
@onready var duties: Node = $"../OfficerDuties"
@onready var clock: Node = $"../Clock"
@onready var players_root: Node3D = owner.get_node("Players")


func _ready() -> void:
	add_to_group("discipline")
	if not multiplayer.is_server():
		_request_record.rpc_id(1)
		return
	var saved: Dictionary = director.loaded_save.get("discipline", {})
	_records = saved.get("records", {})
	_next = int(saved.get("next", 1))
	Network.player_registered.connect(func(peer: int, _info: Dictionary) -> void: _push_record(peer))
	Network.player_departed.connect(func(peer: int, _info: Dictionary) -> void: _open.erase(peer))


func to_save() -> Dictionary:
	return {"records": _records, "next": _next}


# --- Server: questions other systems ask ----------------------------------------

## Write-ups on an inmate's record in the last `days` prison days.
func writeup_count(key: String, days: int) -> int:
	var since := int(clock.total_minutes) - days * 1440
	var n := 0
	for e: Dictionary in _records.get(key, {}).get("entries", []):
		if e.kind == "writeup" and int(e.minute) >= since:
			n += 1
	return n


## An NPC officer called out an inmate player (npc_director.gd): on the record
## as a verbal warning from that officer, once per incident.
func npc_warning(mind, player: Node3D, report: Dictionary) -> void:
	var key: String = player.identity
	if _has(key, int(report.id), "warning") or _has(key, int(report.id), "writeup"):
		return
	var entry := _entry("warning", "", report, mind.def.display_name(), String(mind.id))
	_add(key, player.display_name, entry)
	print("[Discipline] %s gives %s a warning: %s (report #%d)." % [entry.officer, player.display_name, entry.reason, entry.report])
	_tell_inmate(key, "Verbal warning from %s: %s (%s). H to see your record." % [entry.officer, entry.reason, entry.place])
	_tell_officers("%s warned %s: %s (report #%d)." % [entry.officer, player.display_name, entry.reason, entry.report])


# --- Server: the rules -------------------------------------------------------------

## What an officer may do about one incident for one inmate, and why not.
func _rules(key: String, type: String, report_id: int, minute: int) -> Dictionary:
	var age := int(clock.total_minutes) - minute
	var warned := report_id >= 0 and _has(key, report_id, "warning")
	var written := report_id >= 0 and _has(key, report_id, "writeup")
	var repeat := _repeat(key, type, report_id, minute)
	var can_warn := not warned and not written and age <= WARN_WITHIN
	var can_writeup := not written and age <= WRITEUP_WITHIN and (type not in MINOR or repeat)
	var note := ""
	if written:
		note = "Already written up for this."
	elif warned:
		note = "Already warned for this." + ("" if can_writeup else " A write-up needs a repeat.")
	elif not can_writeup and type in MINOR:
		note = "Minor: warning only (a write-up needs an earlier warning for this)."
	elif not can_warn:
		note = "Too long ago for a warning."
	return {"can_warn": can_warn, "can_writeup": can_writeup, "repeat": repeat, "note": note}


func _has(key: String, report_id: int, kind: String) -> bool:
	for e: Dictionary in _records.get(key, {}).get("entries", []):
		if e.kind == kind and int(e.report) == report_id:
			return true
	return false


## Was this inmate disciplined for the same kind of thing in an *earlier*
## incident (within 3 days before this one)? A later incident never makes an
## earlier one worse.
func _repeat(key: String, type: String, report_id: int, minute: int) -> bool:
	for e: Dictionary in _records.get(key, {}).get("entries", []):
		var when := int(e.get("incident_minute", e.minute))
		if e.kind in ["warning", "writeup"] and e.incident == type and int(e.report) != report_id \
				and when < minute and when >= minute - REPEAT_DAYS * 1440:
			return true
	return false


## The inmate an officer is pointing at, checked on the server: {"key", "name", "pos", "mind" | "player"}.
func _resolve(target: Variant) -> Dictionary:
	if typeof(target) != TYPE_DICTIONARY:
		return {}
	if target.has("npc") and typeof(target.npc) in [TYPE_STRING, TYPE_STRING_NAME]:
		var mind = director.mind_by_id(StringName(target.npc))
		if mind == null or mind.def.is_officer() or not mind.present:
			return {}
		return {"key": "npc:" + String(mind.id), "name": mind.def.display_name(), "pos": mind.position, "mind": mind}
	if target.has("player") and typeof(target.player) == TYPE_INT:
		var player: Node3D = players_root.get_node_or_null(str(target.player))
		if player == null or player.role != "inmate" or not player.in_hub():
			return {}
		return {"key": player.identity, "name": player.display_name, "pos": player.global_position, "player": player}
	return {}


func _close_enough(officer: Node3D, pos: Vector3, metres: float) -> bool:
	return Vector2(officer.global_position.x - pos.x, officer.global_position.z - pos.z).length() <= metres


# --- Server: the officer's panel -----------------------------------------------------

## What the panel shows an officer about one inmate: their record and the
## incidents they can act on (reports on file, then their own unfiled observations).
func _panel_for(officer: Node3D, target: Dictionary, t: Dictionary) -> Dictionary:
	var incidents: Array = []
	for r: Dictionary in reports.reports_about(t.key, WRITEUP_WITHIN):
		incidents.append(_row("r%d" % int(r.id), r.type, int(r.id), int(r.minute), r.place, r.time, "report #%d" % int(r.id), t.key))
	for o: Dictionary in reports.observations_about(officer, t.key):
		if reports.matching(o.type, o.involved).is_empty():  # already listed as a report otherwise
			incidents.append(_row("o%d" % int(o.id), o.type, -1, int(o.minute), o.place, o.time, "seen by you", t.key))
	return {"target": target, "name": t.name, "summary": _summary(t.key), "flags": _flags(t.key),
			"history": _history_lines(t.key, HISTORY_SHOWN), "incidents": incidents}


func _row(ref: String, type: String, report_id: int, minute: int, place: String, time: String, source: String, key: String) -> Dictionary:
	var rules := _rules(key, type, report_id, minute)
	var categories: Array = []
	for c: String in FITS.get(type, []):
		categories.append([c, CATEGORIES[c]])
	return {"ref": ref, "label": Reports.TYPES.get(type, type), "place": place, "time": time, "source": source,
			"can_warn": rules.can_warn, "can_writeup": rules.can_writeup, "categories": categories, "note": rules.note}


func _summary(key: String) -> String:
	var warnings := 0
	var writeups := 0
	for e: Dictionary in _records.get(key, {}).get("entries", []):
		if e.kind == "warning":
			warnings += 1
		elif e.kind == "writeup":
			writeups += 1
	if warnings + writeups == 0:
		return "Clean record."
	return "%d warning%s, %d write-up%s on record" % [warnings, "" if warnings == 1 else "s", writeups, "" if writeups == 1 else "s"]


## What officers should know first: repeat offending and reviews.
func _flags(key: String) -> Array:
	var flags: Array = []
	var record: Dictionary = _records.get(key, {})
	if int(record.get("review", -1)) >= 0:
		flags.append("RECORD UNDER REVIEW since %s" % _time_text(int(record.review)))
	var recent := writeup_count(key, REVIEW_DAYS)
	if recent >= 2:
		flags.append("Repeat offender: %d write-ups in the last %d days" % [recent, REVIEW_DAYS])
	var by_type := {}   # reason -> the incidents (report ids) disciplined for it
	var since := int(clock.total_minutes) - REPEAT_DAYS * 1440
	for e: Dictionary in record.get("entries", []):
		if e.kind in ["warning", "writeup"] and int(e.minute) >= since:
			var seen: Dictionary = by_type.get(e.reason, {})
			seen[int(e.report)] = true
			by_type[e.reason] = seen
	for reason: String in by_type:
		if by_type[reason].size() >= 2:
			flags.append("%s: %d separate incidents in %d days" % [reason, by_type[reason].size(), REPEAT_DAYS])
	return flags


func _history_lines(key: String, count: int) -> Array:
	var lines: Array = []
	var entries: Array = _records.get(key, {}).get("entries", [])
	for i in range(entries.size() - 1, maxi(-1, entries.size() - 1 - count), -1):
		lines.append(_entry_text(entries[i]))
	return lines


func _entry_text(e: Dictionary) -> String:
	match e.kind:
		"review":
			return "%s  ·  RECORD FLAGGED FOR REVIEW (%s)" % [e.time, e.reason]
		"writeup":
			return "%s  ·  WRITE-UP: %s  ·  %s, %s  ·  by %s  ·  %s" % [e.time, e.category_label, e.reason, e.place, e.officer, _ack_text(e)]
	return "%s  ·  Warning: %s, %s  ·  by %s  ·  %s" % [e.time, e.reason, e.place, e.officer, _ack_text(e)]


func _ack_text(e: Dictionary) -> String:
	match e.get("response", ""):
		"accepted":
			return "accepted"
		"disputed":
			return "disputed"
		"hostile":
			return "disputed, angrily"
	return "acknowledged" if e.acknowledged else "not acknowledged"


# --- Server: acting ------------------------------------------------------------------

func _act(peer: int, target: Variant, ref: Variant, action: Variant, category: Variant) -> void:
	var officer := _officer(peer)
	if officer == null:
		return
	var t := _resolve(target)
	if t.is_empty():
		_refuse(peer, "There's no inmate there.", "no such inmate")
		return
	if not _close_enough(officer, t.pos, ACTION_RANGE):
		_refuse(peer, "Get closer to %s first." % t.name, "too far from %s" % t.name)
		return
	if typeof(ref) != TYPE_STRING or not (action in ["warning", "writeup"]) or typeof(category) != TYPE_STRING:
		_refuse(peer, "That isn't a valid action.", "malformed request")
		return
	# The incident: a report on file naming this inmate, or one of this officer's own observations of them.
	var report := {}
	var observation := {}
	if ref.begins_with("r") and ref.substr(1).is_valid_int():
		report = reports.report_by_id(int(ref.substr(1)))
		if report.is_empty() or t.key not in report.get("keys", []):
			report = {}
	elif ref.begins_with("o") and ref.substr(1).is_valid_int():
		for o: Dictionary in reports.observations_about(officer, t.key):
			if int(o.id) == int(ref.substr(1)):
				observation = o
	if report.is_empty() and observation.is_empty():
		_refuse(peer, "There's no incident on file for %s like that." % t.name, "no matching incident (%s)" % ref)
		return
	var source: Dictionary = report if not report.is_empty() else observation
	var rules := _rules(t.key, source.type, int(report.get("id", -1)), int(source.minute))
	if action == "warning" and not rules.can_warn:
		_refuse(peer, "Can't warn for that: " + rules.note, "warning not allowed (%s)" % rules.note)
		return
	if action == "writeup":
		if not rules.can_writeup:
			_refuse(peer, "Can't write up for that: " + rules.note, "write-up not allowed (%s)" % rules.note)
			return
		if category not in FITS.get(source.type, []):
			_refuse(peer, "That category doesn't fit the incident.", "category %s doesn't fit %s" % [category, source.type])
			return
	if report.is_empty():
		report = reports.file_observation(officer, int(observation.id))
		if report.is_empty() or _has(t.key, int(report.id), action):
			_refuse(peer, "That's already been dealt with.", "already dealt with")
			return
	var entry := _entry(action, category, report, officer.display_name, officer.identity)
	_add(t.key, t.name, entry)
	print("[Discipline] %s gives %s a %s: %s (report #%d%s)." % [officer.display_name, t.name, "write-up" if action == "writeup" else "warning",
			entry.reason, entry.report, ", " + entry.category_label if action == "writeup" else ""])
	if t.has("mind"):
		_npc_react(t.mind, officer, entry)
	else:
		var text := "Verbal warning from %s: %s (%s). H to see your record." % [entry.officer, entry.reason, entry.place]
		if action == "writeup":
			text = "WRITE-UP from %s: %s. %s at %s, %s. Press H to read and acknowledge it." % [entry.officer, entry.category_label, entry.reason, entry.place, entry.incident_time]
		_tell_inmate(t.key, text)
	var verb := "wrote up" if action == "writeup" else "warned"
	_tell_officers("%s %s %s: %s%s." % [officer.display_name, verb, t.name, entry.reason, (" (" + entry.category_label + ")") if action == "writeup" else ""])
	if action == "writeup":
		_after_writeup(t, entry)
	_refresh_panels(t.key)


func _entry(kind: String, category: String, report: Dictionary, officer_name: String, officer_key: String) -> Dictionary:
	var now := int(clock.total_minutes)
	return {"id": 0, "kind": kind, "category": category, "category_label": CATEGORIES.get(category, ""),
			"incident": report.type, "reason": Reports.TYPES.get(report.type, report.type), "report": int(report.id),
			"officer": officer_name, "officer_key": officer_key, "place": report.place, "incident_time": report.time,
			"incident_minute": int(report.minute),
			"minute": now, "time": _time_text(now), "acknowledged": false, "response": ""}


func _add(key: String, inmate_name: String, entry: Dictionary) -> void:
	entry.id = _next
	_next += 1
	var record: Dictionary = _records.get(key, {"name": inmate_name, "entries": [], "review": -1})
	record.name = inmate_name
	record.entries.append(entry)
	while record.entries.size() > MAX_ENTRIES:
		record.entries.pop_front()
	_records[key] = record
	_push_record_for(key)


## Write-ups make NPC officers think less of the inmate; three in a week flag the record for review.
func _after_writeup(t: Dictionary, entry: Dictionary) -> void:
	var other := StringName(t.key.trim_prefix("npc:"))
	for mind in director.minds:
		if mind.def.is_officer():
			director.relationships.change(mind.id, other, -2, -1)
	var record: Dictionary = _records[t.key]
	var recent := writeup_count(t.key, REVIEW_DAYS)
	if recent >= REVIEW_WRITEUPS and int(record.review) < 0:
		var now := int(clock.total_minutes)
		record.review = now
		var reason := "%d write-ups in %d days" % [recent, REVIEW_DAYS]
		record.entries.append({"id": _next, "kind": "review", "reason": reason, "minute": now, "time": _time_text(now),
				"incident": "", "report": -1, "officer": "", "acknowledged": false, "response": ""})
		_next += 1
		print("[Discipline] %s's record is flagged for review: %s." % [t.name, reason])
		_tell_officers("REVIEW: %s has %s. Their record is flagged for review." % [t.name, reason])
		_tell_inmate(t.key, "Your record has been flagged for review (%s). Nothing happens yet, but staff are watching." % reason)
		_push_record_for(t.key)


## How an NPC inmate takes it: whether they think it was fair depends on their
## personality, how they feel about this officer, any grudge and how often this
## officer has disciplined them before (the same roll on every server).
func _npc_react(mind, officer: Node3D, entry: Dictionary) -> void:
	var def: NpcDefinition = mind.def
	var writeup: bool = entry.kind == "writeup"
	var attitude: float = director.player_attitude(mind, officer.identity)
	var grudge: bool = not mind.last_memory(&"grudge", officer.identity).is_empty()
	var before: int = mind.memory_count(&"disciplined", officer.identity)
	var fair := 0.55 + 0.35 * (def.trait01(&"fear") - 0.5) + 0.3 * (def.trait01(&"reliability") - 0.5) \
			- 0.6 * maxf(0.0, def.trait01(&"aggression") - 0.5) + clampf(attitude / 100.0, -0.3, 0.25) \
			- (0.3 if grudge else 0.0) - 0.08 * mini(before, 3) + (-0.05 if writeup else 0.15)
	var minute := int(clock.total_minutes)
	var roll := Brain.roll(mind.id, minute / 1440 + 1, minute, "discipline|%s|%d" % [officer.identity, entry.report])
	var response := "accepted"
	if roll > clampf(fair, 0.1, 0.95):
		response = "hostile" if grudge or def.trait01(&"aggression") > 0.65 else "disputed"
	entry.response = response
	entry.acknowledged = response == "accepted"
	# Relationship: [affinity, respect] change towards this officer.
	var delta: Array = {"accepted": [-1, 1], "disputed": [-3, -1], "hostile": [-5, -2]}[response]
	if writeup:
		delta = {"accepted": [-3, 2], "disputed": [-6, -2], "hostile": [-10, -4]}[response]
	director.relationships.change(mind.id, StringName(officer.identity), delta[0], delta[1])
	mind.remember(&"disciplined", StringName(officer.identity), minute / 1440 + 1, 2 if writeup else 1, officer.display_name, minute)
	if response == "hostile" and (writeup or before >= 1) and not grudge:
		mind.remember(&"grudge", StringName(officer.identity), minute / 1440 + 1, 5, officer.display_name, minute)
		print("[Memory] %s now holds a grudge against %s." % [mind.id, officer.display_name])
	director.say(mind, Dialogue.discipline_reply(def, entry.kind, response), officer)
	director.face(mind, officer, 8.0)
	print("[Discipline] %s's response: %s (fairness %.2f, roll %.2f, affinity %+d, respect %+d)." % [mind.id, response, fair, roll, delta[0], delta[1]])


# --- Network ---------------------------------------------------------------------------

## Officer: open the panel on an inmate ({"npc": id} or {"player": peer id}).
func open_panel(target: Dictionary) -> void:
	_request_panel.rpc_id(1, target)


func act(ref: String, action: String, category := "") -> void:
	_request_act.rpc_id(1, panel.get("target", {}), ref, action, category)


func close_panel() -> void:
	panel = {}
	_request_close.rpc_id(1)
	changed.emit()


## Inmate: acknowledge everything on my record I haven't yet.
func acknowledge() -> void:
	_request_acknowledge.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _request_panel(target: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var officer := _officer(peer)
	if officer == null:
		return
	var t := _resolve(target)
	if t.is_empty():
		_refuse(peer, "There's no inmate there.", "panel on nobody")
		return
	if not _close_enough(officer, t.pos, ACTION_RANGE + 1.5):
		_refuse(peer, "Get closer to %s first." % t.name, "panel too far")
		return
	_open[peer] = target
	_panel_state.rpc_id(peer, _panel_for(officer, target, t))


@rpc("any_peer", "call_local", "reliable")
func _request_act(target: Variant, ref: Variant, action: Variant, category: Variant) -> void:
	if multiplayer.is_server():
		_act(_sender(), target, ref, action, category)


@rpc("any_peer", "call_local", "reliable")
func _request_close() -> void:
	if multiplayer.is_server():
		_open.erase(_sender())


@rpc("any_peer", "call_local", "reliable")
func _request_record() -> void:
	if multiplayer.is_server():
		_push_record(_sender())


## Only ever the sender's own record, and only the acknowledged flag.
@rpc("any_peer", "call_local", "reliable")
func _request_acknowledge() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var info: Dictionary = Network.players.get(peer, {})
	if info.get("role", "") != "inmate" or not _rate_ok(peer):
		return
	var count := 0
	for e: Dictionary in _records.get(info.identity, {}).get("entries", []):
		if e.kind != "review" and not e.acknowledged:
			e.acknowledged = true
			count += 1
	if count > 0:
		print("[Discipline] %s acknowledged %d record entr%s." % [info.name, count, "y" if count == 1 else "ies"])
		duties.notice(peer, "You acknowledged %d entr%s on your record." % [count, "y" if count == 1 else "ies"])
		_push_record(peer)
		_refresh_panels(info.identity)


@rpc("authority", "call_local", "reliable")
func _panel_state(state: Dictionary) -> void:
	panel = state
	changed.emit()


@rpc("authority", "call_local", "reliable")
func _record_state(state: Dictionary) -> void:
	my_record = state
	changed.emit()


# --- Server: telling people -------------------------------------------------------------

func _push_record(peer: int) -> void:
	var info: Dictionary = Network.players.get(peer, {})
	if info.is_empty() or info.role != "inmate" or not (peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers()):
		return
	var key: String = info.identity
	var entries: Array = _records.get(key, {}).get("entries", [])
	var lines: Array = []
	var unread := 0
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		lines.append({"text": _entry_text(e), "id": int(e.id), "kind": e.kind, "acknowledged": e.acknowledged})
		if e.kind != "review" and not e.acknowledged:
			unread += 1
	_record_state.rpc_id(peer, {"entries": lines, "summary": _summary(key), "unread": unread,
			"review": int(_records.get(key, {}).get("review", -1)) >= 0})


func _push_record_for(key: String) -> void:
	var peer := Network.peer_for_identity(key)
	if peer != 0:
		_push_record(peer)


## Every officer with a panel open on this inmate sees the change (so two officers agree).
func _refresh_panels(key: String) -> void:
	for peer in _open.keys():
		var officer: Node3D = players_root.get_node_or_null(str(peer))
		var t := _resolve(_open[peer])
		if officer == null or t.is_empty():
			_open.erase(peer)
		elif t.key == key and (peer in multiplayer.get_peers() or peer == multiplayer.get_unique_id()):
			_panel_state.rpc_id(peer, _panel_for(officer, _open[peer], t))


func _tell_inmate(key: String, text: String) -> void:
	var peer := Network.peer_for_identity(key)
	if peer != 0:
		duties.notice(peer, text)


func _tell_officers(text: String) -> void:
	for peer in Network.players:
		if Network.players[peer].role == "officer":
			duties.notice(peer, text)


func _refuse(peer: int, text: String, why: String) -> void:
	print("[Discipline] Refused from %s: %s." % [Network.players.get(peer, {}).get("name", str(peer)), why])
	duties.notice(peer, text)


## The sender if they're a registered officer with a character (rate limited); otherwise refuse.
func _officer(peer: int) -> Node3D:
	if not _rate_ok(peer):
		return null
	var info: Dictionary = Network.players.get(peer, {})
	if info.get("role", "") != "officer":
		_refuse(peer, "Only officers can discipline inmates.", "not an officer")
		return null
	var officer: Node3D = players_root.get_node_or_null(str(peer))
	if officer and not officer.in_hub():
		_refuse(peer, "Discipline happens in the prison.", "officer not in the hub")
		return null
	return officer


func _rate_ok(peer: int) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_request.get(peer, -INF) < 0.3:
		return false
	_last_request[peer] = now
	return true


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


func _time_text(minute: int) -> String:
	return "Day %d %02d:%02d" % [minute / 1440 + 1, (minute % 1440) / 60, minute % 60]
