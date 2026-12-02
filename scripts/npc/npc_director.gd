extends Node
## NpcDirector: runs the prison population. Server only (on clients it does nothing).
##
## Each NPC has two parts:
##   - a *mind* (NpcState): always simulated on the server, very cheap.
##   - a *body* (scenes/npc/npc.tscn): only exists while players are connected,
##     and is copied to every client by the world's NpcSpawner.
## With nobody connected (a dedicated server overnight), the minds keep living
## their routines and nothing is drawn or sent over the network.
##
## Each prison minute (every 20 real seconds) the director checks the schedule
## and lets NPCs decide what to do (npc_brain.gd). Ten times a second it moves
## them along their navigation paths and updates their bodies. Twice a second,
## while players are connected, it checks which NPCs notice which players
## (npc_awareness.gd); reactions and conversations are below ("Players").

const NPC_SCENE := preload("res://scenes/npc/npc.tscn")
const GameData := preload("res://scripts/data/game_data.gd")
const Brain := preload("res://scripts/npc/npc_brain.gd")
const NpcState := preload("res://scripts/npc/npc_state.gd")
const Relationships := preload("res://scripts/npc/relationships.gd")
const WorldSave := preload("res://scripts/persistence/world_save.gd")
const Dialogue := preload("res://scripts/npc/npc_dialogue.gd")
const Awareness := preload("res://scripts/npc/npc_awareness.gd")

const MOVE_STEP := 0.1          # real seconds between movement updates
const WALK_SPEED := 1.3         # metres per real second
const AUTOSAVE_SECONDS := 120.0 # real seconds
const AWARENESS_STEP := 0.5     # real seconds between awareness checks
## How long NPCs stay turned towards a player they react to (real seconds).
const GLANCE_SECONDS := 3.0
const WATCH_SECONDS := 8.0
const TALK_SECONDS := 20.0
## How long an NPC stays with a player they walked over to (real seconds).
const VISIT_SECONDS := 8.0
## How close an NPC stops when walking up to a player (metres).
const VISIT_DISTANCE := 1.3
## How much a grudge (two or more insults) lowers an NPC's attitude, for good.
const GRUDGE_DISTRUST := 15.0
## Familiarity: greetings count once per prison day; from this many days on,
## each adds a little liking, up to FAMILIAR_CAP.
const FAMILIAR_DAYS := 3
const FAMILIAR_CAP := 15
const REVIEW_MINUTES := 60      # how often NPCs reconsider in free time (prison minutes)
## Crossing these affinity lines is memorable (rival gangs start at -40, so -60 means it got personal).
const CLOSE_AT := 50
const BAD_BLOOD_AT := -60
## Activities where spending time together slowly changes relationships.
const SOCIAL := [&"meal", &"work_yard", &"work_orderly", &"yard_hoops", &"yard_tables", &"yard_workout", &"yard_wall", &"dayroom"]

var roster: Roster = GameData.ROSTER
var schedule: Schedule = GameData.SCHEDULE
var relationships: Relationships
## Every NPC's mind, in roster order (the order never changes, so behaviour is repeatable).
var minds: Array = []

var _by_id := {}          # npc id -> NpcState
var _spots := {}          # spot id -> {"position": Vector3, "yaw": float, "seat": Variant}
var _areas := {}          # area name -> Array of spot ids, in scene order
var _spot_owner := {}     # spot id -> npc id
var _members := {}        # activity -> Array of npc ids doing it or about to
var _block: ScheduleBlock
var _active := false
var _move_timer := 0.0
var _autosave_timer := 0.0
var _save_name := "default"
var _nav_map: RID
var _awareness: Awareness
var _awareness_timer := 0.0
var _attitude_cache := {}       # identity -> Array per NPC of [version stamp, attitude]
var _block_min := Vector3.ZERO  # cell block area (Spots/zone_cellblock)
var _block_max := Vector3.ZERO

@onready var clock: Node = $"../Clock"
@onready var world: Node3D = owner
@onready var npcs_root: Node3D = owner.get_node("Npcs")
@onready var players_root: Node3D = owner.get_node("Players")
@onready var entrance_door: Node = owner.get_node_or_null("EntranceDoor")

## The entrance door shuts for lock-in once every inmate is inside the cell block
## (or at this time at the latest), and opens at wake-up.
const DOOR_SHUT_BY := 22 * 60 + 45
var _door_should_shut := false
## Server: the world save this server started from (empty for a fresh world), so
## the officer duties and incident reports (siblings) can restore their part.
var loaded_save := {}
var _cells := {}          # cell id -> [min corner, max corner] (inside the bars)
## Milestone 8: the player wing's single cells, cell id ("W1"...) -> {"box": [min, max],
## "door": Vector3 (where to stand at the door for a count), "locker": Vector3 (the footlocker)}.
var _pcells := {}
var _wing_min := Vector3.INF  # the player wing's area (Spots/zone_wing)
var _wing_max := -Vector3.INF
var _duties: Node
var _reports: Node
var _discipline: Node


func _ready() -> void:
	if not multiplayer.is_server():
		set_process(false)
		set_physics_process(false)
		return
	_active = true
	var requested_name: Variant = world.get("save_name")
	_save_name = str(requested_name) if requested_name != null and str(requested_name) != "" else "default"
	_nav_map = world.get_world_3d().navigation_map
	relationships = Relationships.new(roster)
	_awareness = Awareness.new(self)
	_collect_spots()
	for def in roster.npcs:
		var mind := NpcState.new(def)
		minds.append(mind)
		_by_id[def.id] = mind

	if world.get("fresh_world"):
		var kept := WorldSave.archive(_save_name)  # never deleted: moved aside
		if kept != "":
			print("[World] Starting '%s' over: the old save was moved to %s." % [_save_name, kept])
	var loaded := WorldSave.load_world(_save_name)
	if loaded.result in [WorldSave.Load.TOO_NEW, WorldSave.Load.DAMAGED, WorldSave.Load.MIGRATION_FAILED]:
		_refuse_world(loaded.message)
		return
	if loaded.result == WorldSave.Load.MIGRATED:
		print("[World] Save '%s': %s" % [_save_name, loaded.message])
	var saved: Dictionary = loaded.data
	loaded_save = saved
	_duties = get_node_or_null("../OfficerDuties")
	_reports = get_node_or_null("../IncidentReports")
	_discipline = get_node_or_null("../Discipline")
	if saved.is_empty():
		var start := str(world.get("start_time"))
		if start.contains(":"):  # testing: --start=HH:MM
			clock.set_time(int(start.get_slice(":", 0)) * 60 + int(start.get_slice(":", 1)))
		_place_fresh()
		print("[World] New world '%s': Day 1, %s." % [_save_name, clock.time_text()])
	else:
		_apply_save(saved)
		print("[World] Restored world '%s': Day %d, %s." % [_save_name, clock.day(), clock.time_text()])

	var now := int(clock.total_minutes)
	_block = schedule.block_at(now % 1440)
	_door_should_shut = _block.kind == ScheduleBlock.Kind.LOCK_IN
	_rebuild_members()
	for mind in minds:
		_plan(mind, now)
	clock.minute_passed.connect(_on_minute)
	Network.player_departed.connect(_on_player_departed)
	# Leaving the hub for a scavenging instance: NPCs let go of them, as if they'd left.
	Network.player_space_changed.connect(func(peer: int, space: int) -> void:
		if space != 0 and Network.players.has(peer):
			_on_player_departed(peer, Network.players[peer]))
	Network.player_registered.connect(func(_id: int, _info: Dictionary) -> void: _sync_bodies.call_deferred())
	Network.player_left.connect(func(_id: int) -> void: _sync_bodies.call_deferred())
	_sync_bodies.call_deferred()


func _exit_tree() -> void:
	if _active:
		save_world()


## The world's save can't be loaded safely (damaged, from a newer game, or its
## update failed). Nothing runs and nothing is saved, so the file stays exactly
## as it is. A dedicated server stops; a host goes back to the menu with the reason.
func _refuse_world(message: String) -> void:
	_active = false
	set_process(false)
	set_physics_process(false)
	push_error("[World] Can't start world '%s': %s" % [_save_name, message])
	print("[World] REFUSED to start world '%s': %s" % [_save_name, message])
	if Network.dedicated:
		get_tree().quit.call_deferred(1)
	else:
		Network.leave_game.call_deferred("Can't start world '%s': %s" % [_save_name, message])


# --- Setup -------------------------------------------------------------------

## Reads every Spots/<area>/<name> marker in the world.
func _collect_spots() -> void:
	for area in world.get_node("Spots").get_children():
		var ids: Array = []
		for marker: Node3D in area.get_children():
			var sid := StringName("%s/%s" % [area.name, marker.name])
			_spots[sid] = {
				"position": marker.global_position,
				"yaw": marker.global_rotation.y,
				"seat": marker.get_meta("seat") if marker.has_meta("seat") else null,
			}
			ids.append(sid)
		_areas[String(area.name)] = ids
	var corners: Array = _areas.get("zone_cellblock", [])
	if corners.size() == 2:
		var a: Vector3 = _spots[corners[0]].position
		var b: Vector3 = _spots[corners[1]].position
		_block_min = Vector3(minf(a.x, b.x), 0, minf(a.z, b.z))
		_block_max = Vector3(maxf(a.x, b.x), 0, maxf(a.z, b.z))
	var wing: Array = _areas.get("zone_wing", [])
	if wing.size() == 2:
		var a: Vector3 = _spots[wing[0]].position
		var b: Vector3 = _spots[wing[1]].position
		_wing_min = Vector3(minf(a.x, b.x), 0, minf(a.z, b.z))
		_wing_max = Vector3(maxf(a.x, b.x), 0, maxf(a.z, b.z))
	# The player wing's cells (their boxes are given by the map).
	for marker: Node3D in (world.get_node("Spots/player_cells").get_children() if world.has_node("Spots/player_cells") else []):
		var box: Vector4 = marker.get_meta("box")
		var cell := String(marker.name)
		_pcells[cell] = {"box": [Vector3(box.x, 0, box.y), Vector3(box.z, 0, box.w)], "door": marker.get_meta("door"), "locker": marker.get_meta("locker")}
		_cells[cell] = _pcells[cell].box
	# Each cell's inside: from its lower bunk's wall to its door, back wall to bars.
	for sid in _areas.get("cell_door", []):
		var cell := String(sid).get_file().get_slice("_", 0)
		if _cells.has(cell):
			continue
		var door: Vector3 = _spots[StringName("cell_door/%s_0" % cell)].position
		var bunk = _spots[StringName("cell_bunk/%s_0" % cell)].seat
		_cells[cell] = [Vector3(bunk.x - 0.6, 0, _block_min.z), Vector3(door.x + 0.55, 0, door.z - 0.55)]


## A fresh server: everyone at their roster start spot. Inmates are asleep in
## their bunks (the day starts at 06:00, wake-up); officers on their shift state.
func _place_fresh() -> void:
	var minute_of_day := int(clock.total_minutes) % 1440
	for mind in minds:
		var spot: Dictionary = _spots.get(mind.def.start_spot, {})
		if spot.is_empty():
			push_error("NPC %s: start spot '%s' not found in the world." % [mind.id, mind.def.start_spot])
			continue
		mind.position = spot.position
		mind.yaw = spot.yaw
		if mind.def.is_officer():
			mind.on_duty = schedule.on_duty(mind.def.shift, minute_of_day)
			mind.activity = &"post" if mind.on_duty else &"off_duty"
		else:
			mind.activity = &"sleep"
			mind.seated = true
			mind.position = spot.seat if spot.seat != null else spot.position
		_begin(mind, mind.activity, true)


func _apply_save(data: Dictionary) -> void:
	if data.get("data_fingerprint", "") != GameData.fingerprint():
		push_warning("World save was made with different starting data; loading what still matches.")
	clock.set_time(float(data.get("clock_minutes", clock.total_minutes)))
	relationships.load_save(data.get("relationships", {}))
	var saved_npcs: Dictionary = data.get("npcs", {})
	for mind in minds:
		if saved_npcs.has(String(mind.id)):
			mind.load_save(saved_npcs[String(mind.id)])
		if mind.def.is_officer():
			mind.on_duty = schedule.on_duty(mind.def.shift, int(clock.total_minutes) % 1440)
		if mind.activity == &"":
			mind.activity = &"wake"
		_begin(mind, mind.activity, true)


# --- Saving ------------------------------------------------------------------

func save_world() -> void:
	var npc_data := {}
	for mind in minds:
		npc_data[String(mind.id)] = mind.to_save()
	var data := {
		"game_version": Network.game_version(),
		"data_fingerprint": GameData.fingerprint(),
		"clock_minutes": clock.total_minutes,
		"npcs": npc_data,
		"relationships": relationships.to_save(),
	}
	if _duties:
		data["officer"] = _duties.to_save()
	if _reports:
		data["reports"] = _reports.to_save()
	if _discipline:
		data["discipline"] = _discipline.to_save()
	if _duties:
		data["player_cells"] = _duties.cells_to_save()
	if loaded_save.has("migrations"):  # where this world's save came from (world_save.gd)
		data["migrations"] = loaded_save.migrations
	var err := WorldSave.write(_save_name, data)
	if err == OK:
		print("[World] Saved '%s' at Day %d, %s." % [_save_name, clock.day(), clock.time_text()])
	else:
		push_error("[World] Could not save '%s': %s" % [_save_name, error_string(err)])


# --- Each prison minute: decisions -------------------------------------------

func _on_minute(minute: int) -> void:
	var block := schedule.block_at(minute % 1440)
	if block != _block:
		_social_update(minute / 1440 + 1)
		_block = block
		_door_should_shut = block.kind == ScheduleBlock.Kind.LOCK_IN
		if block.kind == ScheduleBlock.Kind.WAKE_UP and entrance_door:
			entrance_door.set_open(true)
			print("[World] Wake-up: cell block door opened at %s." % clock.time_text())
		_rebuild_members()
		for mind in minds:
			_plan(mind, minute)
	else:
		for mind in minds:
			if mind.pending != &"":
				continue
			if mind.def.is_officer():
				var duty_changed: bool = schedule.on_duty(mind.def.shift, minute % 1440) != mind.on_duty
				if duty_changed or minute >= mind.next_review:
					_plan(mind, minute)
			elif not block.mandatory and minute >= mind.next_review:
				_plan(mind, minute)

	_update_door(minute)
	for mind in minds:
		if mind.pending != &"" and minute >= mind.start_at:
			var next: StringName = mind.pending
			mind.pending = &""
			if mind.talking_to != null:
				_dismiss(mind, next)
			_begin(mind, next)
		elif Brain.ACTIVITIES.get(mind.activity, {}).get("route", false) and not mind.is_moving() and minute >= mind.wait_until:
			mind.route_index = _next_route_stop(mind)
			_go_to(mind, _spots[mind.route[mind.route_index]].position)


## Shuts the entrance door for lock-in once nobody who belongs inside is still out.
func _update_door(minute: int) -> void:
	if not _door_should_shut or entrance_door == null or not entrance_door.open:
		return
	if minute % 1440 < DOOR_SHUT_BY:
		for mind in minds:
			var belongs_inside: bool = not mind.def.is_officer() or mind.on_duty
			if mind.present and belongs_inside and not in_cell_block(mind.position):
				return
	entrance_door.set_open(false)
	_door_should_shut = false
	print("[World] Lock-in: cell block door shut at %s." % clock.time_text())


func door_shut() -> bool:
	return entrance_door != null and not entrance_door.open


## The next stop on a route, skipping stops outside the cell block while its door is shut.
func _next_route_stop(mind: NpcState) -> int:
	var i := mind.route_index
	for step in mind.route.size():
		i = (i + 1) % mind.route.size()
		if not door_shut() or in_cell_block(_spots[mind.route[i]].position):
			return i
	return mind.route_index


## Decides what an NPC should do now, and when they'll get going.
func _plan(mind: NpcState, minute: int) -> void:
	var day := minute / 1440 + 1
	var choice: StringName
	var delay := 0.0
	if mind.def.is_officer():
		mind.on_duty = schedule.on_duty(mind.def.shift, minute % 1440)
		choice = Brain.choose_officer_activity(mind.def, _block, mind.on_duty, day, minute % 1440)
		delay = Brain.reaction_delay(mind.def, _block, day) * 0.3
	else:
		choice = Brain.choose_inmate_activity(mind.def, _block, day, minute, _company)
		delay = Brain.reaction_delay(mind.def, _block, day)
	mind.next_review = minute + REVIEW_MINUTES + int(Brain.roll(mind.id, day, minute, "review") * 30.0)
	if choice == mind.activity:
		mind.pending = &""
		return
	mind.pending = choice
	mind.start_at = minute + delay
	_set_member(mind.id, choice)


## The social pull of an activity for an NPC: friends there draw them in,
## rivals push them away (more so if they're fearful), and gang members follow their leader.
func _company(npc_id: StringName, activity: StringName) -> float:
	var me: NpcDefinition = _by_id[npc_id].def
	var members: Array = _members.get(activity, [])
	var cap: int = Brain.ACTIVITIES.get(activity, {}).get("cap", 999)
	if members.size() >= cap and npc_id not in members:
		return -100.0
	var pull := 0.0
	for other: StringName in members:
		if other == npc_id:
			continue
		var affinity := relationships.affinity(npc_id, other)
		pull += affinity / 12.0 * (1.0 if affinity >= 0 else 0.5 + me.trait01(&"fear"))
		var other_def: NpcDefinition = _by_id[other].def
		if me.gang != &"" and other_def.gang == me.gang and other_def.gang_rank == NpcDefinition.GangRank.LEADER:
			pull += me.trait01(&"loyalty") * 4.0
	return pull


func _rebuild_members() -> void:
	_members.clear()
	for mind in minds:
		_set_member(mind.id, mind.pending if mind.pending != &"" else mind.activity)


func _set_member(npc_id: StringName, activity: StringName) -> void:
	for list: Array in _members.values():
		list.erase(npc_id)
	if activity != &"":
		if not _members.has(activity):
			_members[activity] = []
		_members[activity].append(npc_id)


## Spending a block together slowly changes how NPCs feel about each other:
## people who get along grow closer; enemies with a temper grow further apart.
func _social_update(day: int) -> void:
	var groups := {}
	for mind in minds:
		if not mind.def.is_officer() and mind.present and not mind.is_moving() and mind.activity in SOCIAL:
			if not groups.has(mind.activity):
				groups[mind.activity] = []
			groups[mind.activity].append(mind)
	for group: Array in groups.values():
		for i in group.size():
			for j in range(i + 1, group.size()):
				var a: NpcState = group[i]
				var b: NpcState = group[j]
				var before := relationships.affinity(a.id, b.id)
				if before >= -10:
					relationships.change(a.id, b.id, 1, 0)
				elif maxf(a.def.trait01(&"aggression"), b.def.trait01(&"aggression")) > 0.6:
					relationships.change(a.id, b.id, -1, 0)
				var after := relationships.affinity(a.id, b.id)
				for limit in [CLOSE_AT, BAD_BLOOD_AT]:
					if (before < limit) != (after < limit):
						var kind := &"grew_close" if after > before else &"bad_blood"
						a.remember(kind, b.id, day, 2)
						b.remember(kind, a.id, day, 2)


# --- Starting an activity ----------------------------------------------------

func _begin(mind: NpcState, activity: StringName, resume := false) -> void:
	var info: Dictionary = Brain.ACTIVITIES.get(activity, {})
	if info.is_empty():
		push_warning("NPC %s: unknown activity '%s'." % [mind.id, activity])
		return
	if mind.seated and not resume:
		mind.position = _spots[mind.spot].position if _spots.has(mind.spot) else mind.position
		mind.seated = false
	_release_spot(mind)
	_set_member(mind.id, activity)
	mind.activity = activity
	mind.present = true
	mind.visit_state = 0
	mind.visit_player = null
	mind.focus = null

	if info.get("route", false):
		mind.route = _route_for(mind, info.area)
		mind.route_index = _nearest_index(mind.route, mind.position)
		_go_to(mind, _spots[mind.route[mind.route_index]].position)
		return

	mind.spot = _claim_spot(mind, activity)
	if mind.spot == &"":
		mind.pose = &"stand"
		return
	var spot: Dictionary = _spots[mind.spot]
	var already_there: bool = mind.seated or mind.position.distance_to(spot.position) < 0.3
	if resume and already_there:
		_arrive(mind)
	else:
		mind.seated = false
		_go_to(mind, spot.position)


func _claim_spot(mind: NpcState, activity: StringName) -> StringName:
	var area: String = Brain.ACTIVITIES[activity].area
	if area.begins_with("cell_"):
		var own := StringName("%s/%s_%d" % [area, mind.def.cell, mind.def.bunk])
		return own if _spots.has(own) else &""
	var candidates: Array = _areas.get(area, [])
	if candidates.is_empty():
		return &""
	var offset: int = absi(String(mind.id).hash()) % candidates.size()
	var best: StringName = &""
	var best_score := -INF
	for i in candidates.size():
		var sid: StringName = candidates[(i + offset) % candidates.size()]
		if _spot_owner.has(sid):
			continue
		# Prefer a spot next to someone they like (and away from someone they don't).
		var score := -i * 0.01
		var here: Vector3 = _spots[sid].position
		for other_sid in _spot_owner:
			if _spots[other_sid].position.distance_to(here) < 2.5:
				var affinity := relationships.affinity(mind.id, _spot_owner[other_sid])
				score += affinity / 50.0 * (1.0 if affinity >= 0 else 2.0)  # avoiding enemies matters more
		if score > best_score:
			best_score = score
			best = sid
	if best == &"":
		return candidates[offset]  # all taken: share (e.g. the staff exit)
	_spot_owner[best] = mind.id
	return best


func _release_spot(mind: NpcState) -> void:
	if mind.spot != &"" and _spot_owner.get(mind.spot) == mind.id:
		_spot_owner.erase(mind.spot)
	mind.spot = &""


func _route_for(mind: NpcState, area: String) -> Array[StringName]:
	var route: Array[StringName] = []
	for sid in _areas.get(area, []):
		route.append(sid)
	return route


func _nearest_index(route: Array[StringName], from: Vector3) -> int:
	var best := 0
	for i in route.size():
		if _spots[route[i]].position.distance_to(from) < _spots[route[best]].position.distance_to(from):
			best = i
	return best


func _go_to(mind: NpcState, target: Vector3) -> void:
	mind.target = target
	mind.path = PackedVector3Array()
	mind.path_index = 0
	mind.needs_path = true
	mind.pose = &"walk"


func _arrive(mind: NpcState) -> void:
	if mind.visit_state == 1:
		_visit_arrived(mind)
		return
	if mind.visit_state == 3:
		mind.visit_state = 0
	var info: Dictionary = Brain.ACTIVITIES[mind.activity]
	mind.pose = info.pose
	if info.get("route", false):
		var stop: Dictionary = _spots[mind.route[mind.route_index]]
		mind.yaw = stop.yaw
		mind.wait_until = clock.total_minutes + (2.0 if mind.activity == &"patrol" else 1.0)
		return
	var spot: Dictionary = _spots.get(mind.spot, {})
	if not spot.is_empty():
		mind.yaw = spot.yaw
		if spot.seat != null and mind.pose in [&"sit", &"sleep"]:
			mind.position = spot.seat
			mind.seated = true
	if mind.pose == &"sleep":
		mind.yaw = 0.0  # lie along the bunk
	if info.get("hidden", false):
		mind.present = false


# --- Ten times a second: movement and bodies ---------------------------------

func _physics_process(delta: float) -> void:
	_move_timer += delta
	if _move_timer < MOVE_STEP:
		return
	var step := _move_timer
	_move_timer = 0.0
	var map_ready := NavigationServer3D.map_get_iteration_id(_nav_map) > 0
	var distance: float = WALK_SPEED * step * clock.debug_speed
	for mind in minds:
		_move(mind, distance, map_ready)
		_update_attention(mind)
	_awareness_timer += step
	if _awareness_timer >= AWARENESS_STEP:
		_awareness_timer = 0.0
		var hub_players := players_root.get_children().filter(func(p: Node3D) -> bool: return p.in_hub())
		if not hub_players.is_empty():
			_awareness.tick(hub_players)
	for body in npcs_root.get_children():
		var mind: NpcState = _by_id.get(StringName(body.name))
		if mind:
			body.show_state(mind)
	_autosave_timer += step
	if _autosave_timer >= AUTOSAVE_SECONDS:
		_autosave_timer = 0.0
		save_world()


func _move(mind: NpcState, distance: float, map_ready: bool) -> void:
	if mind.needs_path:
		if not map_ready:
			return
		var from := NavigationServer3D.map_get_closest_point(_nav_map, mind.position)
		var to := NavigationServer3D.map_get_closest_point(_nav_map, mind.target)
		mind.path = NavigationServer3D.map_get_path(_nav_map, from, to, true)
		mind.path.append(mind.target)  # finish exactly on the spot
		for i in mind.path.size():
			mind.path[i].y = mind.target.y  # one floor for now
		mind.path_index = 0
		mind.needs_path = false
	if mind.path_index >= mind.path.size():
		return
	var budget := distance
	while budget > 0.0 and mind.path_index < mind.path.size():
		var next: Vector3 = mind.path[mind.path_index]
		var to_next := next - mind.position
		var length := to_next.length()
		if length > 0.01:
			mind.yaw = atan2(-to_next.x, -to_next.z)
		if length <= budget:
			mind.position = next
			budget -= length
			mind.path_index += 1
		else:
			mind.position += to_next / length * budget
			budget = 0.0
	if mind.path_index >= mind.path.size():
		_arrive(mind)


## Bodies exist only while players are connected; minds always run.
func _sync_bodies() -> void:
	if not is_inside_tree():
		return
	var want := not Network.players.is_empty()
	var have := npcs_root.get_child_count() > 0
	if want and not have:
		for mind in minds:
			var body := NPC_SCENE.instantiate()
			body.name = String(mind.id)
			body.npc_id = mind.id
			body.show_state(mind)
			npcs_root.add_child(body, true)
	elif have and not want:
		for body in npcs_root.get_children():
			body.queue_free()


# --- Players: noticing, reacting, talking ------------------------------------
# Everything here runs on the server. Clients only see the results: NPCs turning
# (their synced yaw) and speech bubbles (their synced say text).

func mind_by_id(npc_id: StringName) -> NpcState:
	return _by_id.get(npc_id)


## Inside the cell block, or the player wing that opens off it (Milestone 8).
func in_cell_block(pos: Vector3) -> bool:
	return pos.x >= _block_min.x and pos.x <= _block_max.x and pos.z >= _block_min.z and pos.z <= _block_max.z or in_wing(pos)


func in_wing(pos: Vector3) -> bool:
	return pos.x >= _wing_min.x and pos.x <= _wing_max.x and pos.z >= _wing_min.z and pos.z <= _wing_max.z


## The player wing's cell ids, in order (W1, W2, ...).
func player_cell_ids() -> Array:
	var ids := _pcells.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return int(a.substr(1)) < int(b.substr(1)))
	return ids


## A player cell's {"box", "door", "locker"}, or {}.
func player_cell(cell: String) -> Dictionary:
	return _pcells.get(cell, {})


## What an officer would find suspicious about an inmate player right now.
func suspicious_behaviour(player: Node3D) -> Array:
	var pos := player.global_position
	var kinds: Array = []
	for area in ["officer_station", "staff_door"]:
		for sid in _areas.get(area, []):
			if _spots[sid].position.distance_to(pos) < 2.2 and "restricted" not in kinds:
				kinds.append("restricted")
	if _block and _block.kind == ScheduleBlock.Kind.LOCK_IN and not _in_a_cell(pos):
		kinds.append("after_lock_in")
	var v: Vector3 = player.velocity
	if Vector2(v.x, v.z).length() > 4.5 and in_cell_block(pos):
		kinds.append("running")
	return kinds


## Inside this cell (behind its bars).
func in_cell(cell: String, pos: Vector3) -> bool:
	var box: Array = _cells.get(cell, [])
	return not box.is_empty() and pos.x >= box[0].x and pos.x <= box[1].x and pos.z >= box[0].z and pos.z <= box[1].z


## Standing at this cell's door for a count (just outside the bars).
func at_cell_door(cell: String, pos: Vector3) -> bool:
	if _pcells.has(cell):
		var door: Vector3 = _pcells[cell].door
		return Vector2(door.x - pos.x, door.z - pos.z).length() <= 1.6
	for b in 2:
		var spot: Dictionary = _spots.get(StringName("cell_door/%s_%d" % [cell, b]), {})
		if not spot.is_empty() and Vector2(spot.position.x - pos.x, spot.position.z - pos.z).length() <= 1.6:
			return true
	return false


## A short, readable name for where a position is ("cell C3", "the day room", "the yard tables").
func place_name(pos: Vector3) -> String:
	for cell in _cells:
		if in_cell(cell, pos):
			return "cell " + cell
	for sid in _areas.get("officer_station", []):
		if _spots[sid].position.distance_to(pos) < 2.5:
			return "the officer station"
	for sid in _areas.get("staff_door", []):
		if _spots[sid].position.distance_to(pos) < 2.2:
			return "the staff door"
	if in_wing(pos):
		return "the player wing"
	if in_cell_block(pos):
		return "the cell row" if pos.z < -20.0 else "the day room"
	if pos.x > _block_max.x and pos.z < _block_max.z:
		return "the staff corridor"
	var best := ""
	var best_d := 5.0
	for sid in _areas.get("checkpoints", []):
		var d: float = _spots[sid].position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = "the " + str(world.get_node("Spots/" + String(sid)).get_meta("label", "yard")).to_lower()
	return best if best != "" else "the yard"


func _in_a_cell(pos: Vector3) -> bool:
	for cell in _pcells:
		if in_cell(cell, pos):
			return true
	for sid in _areas.get("cell_stand", []):
		if _spots[sid].position.distance_to(pos) < 1.8:
			return true
	return false


## How an NPC feels about a player: their own relationship, plus how their gang
## mates feel about the player, minus how friendly the player is with the rival
## gang, minus lasting distrust (a grudge). Independents only go by their own
## relationship. Cached until a relationship or memory changes.
func player_attitude(mind: NpcState, identity: String) -> float:
	var stamp := relationships.version * 100000 + _memory_version()
	var cached: Array = _attitude_cache.get(identity, [])
	if cached.size() == minds.size() and cached[minds.find(mind)] != null and cached[minds.find(mind)][0] == stamp:
		return cached[minds.find(mind)][1]
	var value := _attitude(mind, identity)
	if cached.size() != minds.size():
		cached.resize(minds.size())
		_attitude_cache[identity] = cached
	cached[minds.find(mind)] = [stamp, value]
	return value


func _memory_version() -> int:
	var total := 0
	for m in minds:
		total += m.version
	return total


func _attitude(mind: NpcState, identity: String) -> float:
	var attitude := float(relationships.affinity(mind.id, identity))
	if not mind.last_memory(&"grudge", identity).is_empty():
		attitude -= GRUDGE_DISTRUST
	if mind.def.gang == &"" or mind.def.is_officer():
		return attitude
	var mates := 0.0
	var mate_count := 0
	var rivals := 0.0
	var rival_count := 0
	var rival_gangs: Array = roster.get_gang(mind.def.gang).rivals
	for other in minds:
		if other == mind or other.def.gang == &"":
			continue
		if other.def.gang == mind.def.gang:
			mates += relationships.affinity(other.id, identity)
			mate_count += 1
		elif other.def.gang in rival_gangs:
			rivals += maxf(0.0, relationships.affinity(other.id, identity))
			rival_count += 1
	if mate_count > 0:
		attitude += 0.35 * mates / mate_count
	if rival_count > 0:
		attitude -= 0.35 * rivals / rival_count
	return attitude


func is_familiar(mind: NpcState, identity: String) -> bool:
	return not mind.last_memory(&"met", identity).is_empty() or absi(relationships.affinity(mind.id, identity)) >= 10


func busy_level(mind: NpcState) -> int:
	if mind.activity == &"sleep" and not mind.is_moving():
		return Dialogue.Busy.ASLEEP
	# (A planned-but-not-started activity doesn't make them busy yet.)
	if mind.is_moving() or mind.activity in [&"meal", &"work_yard", &"work_orderly", &"count", &"wake", &"patrol", &"count_round"]:
		return Dialogue.Busy.BUSY
	return Dialogue.Busy.FREE


func _can_visit(mind: NpcState) -> bool:
	return busy_level(mind) == Dialogue.Busy.FREE and not _block.mandatory and not mind.def.is_officer()


## Called by npc_awareness.gd when an NPC first sees a player (in range, in
## view, not behind a wall). Returns the Dialogue.Reaction it chose, which sets
## the NPC's awareness state (NOD/IGNORE = noticed, WATCH = watching,
## APPROACH/CONFRONT = engaging).
func react_to_player(mind: NpcState, player: Node3D) -> int:
	var minute := int(clock.total_minutes)
	var day: int = clock.day()
	var attitude := player_attitude(mind, player.identity)
	if mind.def.is_officer():
		var reaction := Dialogue.Reaction.NOD
		var lines: Array = Dialogue.OFFICER_TO_OFFICER
		if player.role == "inmate":
			# Known troublemakers get watched; people they like get a nod.
			var offender := incident_count(mind, player.identity) > 0
			reaction = Dialogue.Reaction.WATCH if offender or attitude < Dialogue.FRIENDLY else Dialogue.Reaction.NOD
			lines = Dialogue.OFFICER_REPEAT if offender else (Dialogue.OFFICER_FRIENDLY if reaction == Dialogue.Reaction.NOD else Dialogue.OFFICER_TO_INMATE)
		say(mind, Dialogue.pick(lines, mind.def, day, minute, player.identity, mind.recent_lines), player)
		face(mind, player, GLANCE_SECONDS)
		print("[Aware] %s notices %s (%s, attitude %d): %s" % [mind.id, player.display_name, player.role, int(attitude), Dialogue.Reaction.keys()[reaction]])
		return reaction
	var busy := busy_level(mind)
	var reaction := Dialogue.inmate_reaction(mind.def, attitude, is_familiar(mind, player.identity), busy, player.role, day, minute)
	match reaction:
		Dialogue.Reaction.NOD:
			say(mind, Dialogue.pick(Dialogue.TO_OFFICER if player.role == "officer" else Dialogue.nods(mind.def), mind.def, day, minute, player.identity, mind.recent_lines), player)
			face(mind, player, GLANCE_SECONDS)
		Dialogue.Reaction.WATCH:
			say(mind, Dialogue.pick(Dialogue.WATCHES, mind.def, day, minute, player.identity, mind.recent_lines), player)
			face(mind, player, WATCH_SECONDS)
		Dialogue.Reaction.APPROACH, Dialogue.Reaction.CONFRONT:
			var kind := &"greet" if reaction == Dialogue.Reaction.APPROACH else &"confront"
			if _can_visit(mind):
				_visit(mind, player, kind)
			else:
				say(mind, Dialogue.pick(Dialogue.WARM if kind == &"greet" else Dialogue.HOSTILE_LINES, mind.def, day, minute, player.identity, mind.recent_lines), player)
				face(mind, player, WATCH_SECONDS)
				reaction = Dialogue.Reaction.WATCH
	print("[Aware] %s notices %s (%s, attitude %d): %s" % [mind.id, player.display_name, player.role, int(attitude), Dialogue.Reaction.keys()[reaction]])
	return reaction


## How long an NPC keeps watching a player (real seconds): the sharp and the
## wary watch longer, so do people who dislike them; officers watch longer
## still, and longest after an incident or with a known offender.
func watch_span(mind: NpcState, player: Node3D, incident: bool) -> float:
	var d := mind.def
	if d.is_officer():
		return 8.0 + 12.0 * d.trait01(&"reliability") + (12.0 if incident or incident_count(mind, player.identity) > 0 else 0.0)
	var dislike := clampf(-player_attitude(mind, player.identity) / 40.0, 0.0, 1.0)
	return 5.0 + 8.0 * d.trait01(&"intelligence") + 6.0 * d.trait01(&"fear") + 8.0 * dislike


## The NPC stops paying attention to a player (they left or the NPC is done).
func lose_interest(mind: NpcState, player: Node3D) -> void:
	if mind.focus == player and mind.talking_to == null:
		mind.focus_until = 0.0


## Whether the NPC is walking over to, standing with, or talking to this player.
func is_engaged_with(mind: NpcState, player: Node3D) -> bool:
	return mind.talking_to == player or (mind.visit_player == player and mind.visit_state in [1, 2])


## How many kinds of incident an officer has on record for a player.
func incident_count(mind: NpcState, identity: String) -> int:
	var count := 0
	for m in mind.memories:
		if m.other == identity and String(m.kind).begins_with("incident_"):
			count += int(m.get("count", 1))
	if _discipline:  # staff know about write-ups on file, whoever issued them
		count += _discipline.writeup_count(identity, 7)
	return count


## A player left the game: nobody keeps facing, visiting or talking to them.
func _on_player_departed(_peer: int, info: Dictionary) -> void:
	_awareness.forget_player(info.identity)
	for mind in minds:
		var node_gone := func(n: Node3D) -> bool: return n != null and (not is_instance_valid(n) or n.get("identity") == info.identity)
		if node_gone.call(mind.focus):
			mind.focus = null
			mind.focus_until = 0.0
		if node_gone.call(mind.talking_to):
			mind.talking_to = null
		if node_gone.call(mind.visit_player) and mind.visit_state in [1, 2]:
			_visit_return(mind)


## Called by npc_awareness.gd when an on-duty officer sees suspicious behaviour.
## Officers call it out and turn to look, but never leave their post or route.
func officer_callout(mind: NpcState, player: Node3D, kind: String) -> void:
	var repeat := incident_count(mind, player.identity) >= 2
	var line := Dialogue.officer_callout(mind.def, kind, relationships.affinity(mind.id, player.identity), repeat)
	if line == "":
		say(mind, "*glances at %s*", player)
		return
	say(mind, line, player)
	face(mind, player, WATCH_SECONDS)
	if line.begins_with("*"):
		return  # let it go: nothing recorded
	# Recorded once per kind per prison day, so standing there doesn't pile up incidents.
	if _remember_once(mind, StringName("incident_" + kind), player, 2, 1440):
		relationships.change(mind.id, player.identity, -2, -3)
		if _reports:  # also reported, for officer players to review, and a verbal warning on the inmate's record
			var report: Dictionary = _reports.file_npc_report(mind.def.display_name(), kind, [player.display_name], place_name(player.global_position), [player.identity])
			if _discipline and not report.is_empty():
				_discipline.npc_warning(mind, player, report)
	print("[Aware] %s calls out %s: %s" % [mind.id, player.display_name, kind])


func say(mind: NpcState, text: String, player: Node3D = null) -> void:
	mind.recent_lines.append(text)  # the line as written, before the name is filled in
	if mind.recent_lines.size() > 4:
		mind.recent_lines.pop_front()
	mind.say_text = text.replace("%s", player.display_name if player else "")
	mind.say_seq += 1
	print("[NPC] %s: %s" % [mind.id, mind.say_text])


## Turn towards a player for a while (only when standing still: walkers keep walking).
func face(mind: NpcState, player: Node3D, seconds: float) -> void:
	mind.focus = player
	mind.focus_until = Time.get_ticks_msec() / 1000.0 + seconds


func _update_attention(mind: NpcState) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if mind.visit_state == 2 and (now >= mind.visit_until or not is_instance_valid(mind.visit_player)):
		_visit_return(mind)
	if mind.focus == null:
		return
	if not is_instance_valid(mind.focus) or now >= mind.focus_until:
		mind.focus = null
		if not mind.is_moving() and mind.visit_state == 0:
			mind.yaw = _rest_yaw(mind)
		return
	if not mind.is_moving() and mind.pose != &"sleep":
		var to_player: Vector3 = mind.focus.global_position - mind.position
		if Vector2(to_player.x, to_player.z).length() > 0.1:
			mind.yaw = atan2(-to_player.x, -to_player.z)


func _rest_yaw(mind: NpcState) -> float:
	if mind.pose == &"sleep":
		return 0.0
	if Brain.ACTIVITIES.get(mind.activity, {}).get("route", false) and not mind.route.is_empty():
		return _spots[mind.route[mind.route_index]].yaw
	return _spots[mind.spot].yaw if _spots.has(mind.spot) else mind.yaw


## Walk over to a player (to greet or confront them), then go back. Free time only.
func _visit(mind: NpcState, player: Node3D, kind: StringName) -> void:
	if mind.seated:
		mind.position = _spots[mind.spot].position if _spots.has(mind.spot) else mind.position
		mind.seated = false
	mind.visit_state = 1
	mind.visit_player = player
	mind.visit_kind = kind
	_awareness.set_engaging(mind, player)
	var away: Vector3 = mind.position - player.global_position
	away.y = 0.0
	var stop: Vector3 = player.global_position + (away.normalized() if away.length() > 0.1 else Vector3.FORWARD) * VISIT_DISTANCE
	stop.y = mind.position.y
	_go_to(mind, stop)


func _visit_arrived(mind: NpcState) -> void:
	mind.visit_state = 2
	mind.pose = &"stand"
	mind.visit_until = Time.get_ticks_msec() / 1000.0 + VISIT_SECONDS
	if not is_instance_valid(mind.visit_player):
		_visit_return(mind)
		return
	var lines: Array = Dialogue.WARM if mind.visit_kind == &"greet" else Dialogue.HOSTILE_LINES
	say(mind, Dialogue.pick(lines, mind.def, clock.day(), int(clock.total_minutes), "visit", mind.recent_lines), mind.visit_player)
	face(mind, mind.visit_player, VISIT_SECONDS)


func _visit_return(mind: NpcState) -> void:
	mind.visit_state = 3
	mind.visit_player = null
	if _spots.has(mind.spot):
		_go_to(mind, _spots[mind.spot].position)
	else:
		mind.visit_state = 0


## Remembers an encounter unless the same kind with the same player was
## remembered within `within_minutes` (prison minutes). Returns whether it did.
## Because memories are saved, this limit also holds across a server restart.
func _remember_once(mind: NpcState, kind: StringName, player: Node3D, weight: int, within_minutes: int) -> bool:
	var now := int(clock.total_minutes)
	var last: Dictionary = mind.last_memory(kind, player.identity)
	if not last.is_empty() and now - int(last.get("minute", -100000)) < within_minutes:
		return false
	mind.remember(kind, StringName(player.identity), clock.day(), weight, player.display_name, now)
	return true


# --- Conversations (called by npc_interactions.gd, which checks who may talk) ---

## Starts a conversation. Returns {"line", "options", "end"}.
func open_conversation(mind: NpcState, player: Node3D) -> Dictionary:
	var busy := busy_level(mind)
	if busy == Dialogue.Busy.ASLEEP:
		say(mind, "*snores*")
		return {"line": mind.say_text, "options": [], "end": true}
	var officer_asks: bool = player.role == "officer" and not mind.def.is_officer()
	if officer_asks:
		busy = Dialogue.Busy.FREE  # inmates stop and answer an officer, whatever they're doing
	var attitude := player_attitude(mind, player.identity)
	_awareness.set_engaging(mind, player)
	say(mind, Dialogue.opening(mind.def, attitude, player.role, busy, mind.activity), player)
	if busy == Dialogue.Busy.BUSY:
		# Busy with something they can talk through (eating, working): a short
		# exchange. Walking somewhere, at a count, on rounds: brushed off.
		if Dialogue.short_exchange_ok(mind.activity, attitude) and not mind.is_moving():
			face(mind, player, TALK_SECONDS)
			return {"line": mind.say_text, "options": [["greet", "Greet"], ["leave", "Leave"]], "end": false}
		face(mind, player, GLANCE_SECONDS)
		return {"line": mind.say_text, "options": [], "end": true}
	face(mind, player, TALK_SECONDS)
	var options: Array = Dialogue.options_for(mind.def.is_officer(), player.role)
	if officer_asks:
		options = options.map(func(o: Array) -> Array: return Dialogue.instruction(_block.kind) if o[0] == "instruct" else o)
	return {"line": mind.say_text, "options": options, "end": false}


## Answers a chosen option. Returns {"line", "end"}. Relationship changes happen
## only here, on the server, and only for meaningful choices (with limits).
func answer(mind: NpcState, player: Node3D, option: String) -> Dictionary:
	var attitude := player_attitude(mind, player.identity)
	var line := ""
	var end := false
	match option:
		"greet":
			var first: bool = mind.last_memory(&"met", player.identity).is_empty()
			# Greetings count once per prison day: familiarity grows day by day, not per click.
			if _remember_once(mind, &"met", player, 1, 1440):
				if first:
					relationships.change(mind.id, player.identity, 2, 0)
				elif mind.memory_count(&"met", player.identity) >= FAMILIAR_DAYS and relationships.affinity(mind.id, player.identity) < FAMILIAR_CAP:
					relationships.change(mind.id, player.identity, 1, 0)
			var grudge := not mind.last_memory(&"grudge", player.identity).is_empty()
			line = Dialogue.greeting(mind.def, attitude, first, player.role, mind.memory_count(&"met", player.identity), grudge)
		"whats_up":
			line = Dialogue.whats_up(mind.def, mind.activity, _rival_name(mind))
		"who_runs":
			line = Dialogue.who_runs(mind.def, roster)
		"respect":
			# Once per prison day, and worth less the better they already get on,
			# and only a little while the NPC holds a grudge.
			var counted := _remember_once(mind, &"respected", player, 1, 1440)
			var grudge := not mind.last_memory(&"grudge", player.identity).is_empty()
			if counted:
				var gain := clampi(roundi(4.0 * (1.0 - relationships.affinity(mind.id, player.identity) / 50.0)), 1, 4)
				if grudge:
					gain = maxi(1, gain / 2)
				relationships.change(mind.id, player.identity, gain, 1 if grudge else 3)
			line = Dialogue.respect_reply(mind.def, not counted, grudge)
		"mouth_off":
			if _remember_once(mind, &"disrespected", player, 3, 60):
				relationships.change(mind.id, player.identity, -6, -4)
				# The second insult turns into a grudge: lasting distrust.
				if mind.memory_count(&"disrespected", player.identity) >= 2 and mind.last_memory(&"grudge", player.identity).is_empty():
					mind.remember(&"grudge", StringName(player.identity), clock.day(), NpcState.MAX_WEIGHT, player.display_name, int(clock.total_minutes))
					print("[Memory] %s now holds a grudge against %s." % [mind.id, player.display_name])
			var reply: Array = Dialogue.mouth_off_reply(mind.def, attitude)
			line = reply[0]
			end = true
		"schedule":
			line = _schedule_line()
		"report":
			line = _report_line(mind)
		"all_good":
			line = Dialogue.all_good(mind.def)
		"welfare":
			var grudge := not mind.last_memory(&"grudge", player.identity).is_empty()
			line = Dialogue.welfare_reply(mind.def, attitude, _rival_name(mind), grudge)
			if _duties:
				_duties.welfare_check(player, mind)
		"intel":
			line = Dialogue.intel_reply(mind.def, attitude, _tension_pair(), _loudmouth(mind))
		"instruct":
			var result := _instruct(mind, player, attitude)
			line = result[0]
			end = result[1]
		_:
			line = Dialogue.leaving(mind.def, attitude)
			end = true
	# The same answer twice in a row becomes "I just told you".
	if option in ["whats_up", "who_runs", "schedule", "report", "all_good", "intel"] and line in mind.recent_lines:
		line = Dialogue.already_said(mind.def)
	say(mind, line, player)
	face(mind, player, GLANCE_SECONDS if end else TALK_SECONDS)
	return {"line": mind.say_text, "end": end}


## An officer player gives a verbal instruction. The inmate complies or refuses,
## decided on the server from personality and how they feel about the officer
## (the same roll on every server). Refusing is an observation the officer can report.
## Returns [line, conversation ends].
func _instruct(mind: NpcState, player: Node3D, attitude: float) -> Array:
	var target: StringName
	var kind := "move"
	match _block.kind:
		ScheduleBlock.Kind.COUNT:
			target = &"count"
			kind = "count"
		ScheduleBlock.Kind.LOCK_IN:
			target = &"cell_time"
			kind = "cell"
		_:
			target = _move_along_activity(mind)
	if mind.activity == target or (kind == "cell" and mind.activity == &"sleep"):
		return [Dialogue.already_doing(mind.def), true]
	var grudge := not mind.last_memory(&"grudge", player.identity).is_empty()
	var chance := 0.8 + 0.25 * (mind.def.trait01(&"fear") - 0.5) - 0.5 * maxf(0.0, mind.def.trait01(&"aggression") - 0.5) \
			+ clampf(attitude / 100.0, -0.3, 0.2) - (0.3 if grudge else 0.0) + (0.1 if kind == "count" else 0.0)
	var minute := int(clock.total_minutes)
	var roll := Brain.roll(mind.id, minute / 1440 + 1, minute, "instruct|" + player.identity)
	if roll > clampf(chance, 0.15, 0.97):
		relationships.change(mind.id, player.identity, -1, -2)
		if _reports:
			_reports.observe(player, "defiance", [mind.def.display_name()], place_name(mind.position), ["npc:" + String(mind.id)])
		print("[Duty] %s refused %s's instruction (%s)." % [mind.id, player.display_name, kind])
		return [Dialogue.defy_line(mind.def), true]
	print("[Duty] %s follows %s's instruction: %s." % [mind.id, player.display_name, target])
	mind.pending = &""
	_begin(mind, target)
	_set_member(mind.id, target)
	mind.next_review = minute + REVIEW_MINUTES
	return [Dialogue.comply_line(mind.def, kind), true]


## Somewhere else allowed right now: the block's most encouraged option that
## isn't what they're doing (their job for "job"), else their cell.
func _move_along_activity(mind: NpcState) -> StringName:
	var best: StringName = &"cell_time"
	var best_weight := -INF
	for option in _block.options:
		var activity: StringName = mind.def.job if option == &"job" else option
		if activity == &"" or activity == mind.activity or not Brain.ACTIVITIES.has(activity):
			continue
		if _block.options[option] > best_weight:
			best_weight = _block.options[option]
			best = activity
	return best


## The two inmates closest to blows, by short name (for an officer asking around).
func _tension_pair() -> Array:
	var worst := -45
	var pair: Array = []
	for i in minds.size():
		for j in range(i + 1, minds.size()):
			if minds[i].def.is_officer() or minds[j].def.is_officer():
				continue
			var a := relationships.affinity(minds[i].id, minds[j].id)
			if a < worst:
				worst = a
				pair = [short_name(minds[i].def), short_name(minds[j].def)]
	return pair


## A player who has mouthed off to this NPC recently, if any.
func _loudmouth(mind: NpcState) -> String:
	for i in range(mind.memories.size() - 1, -1, -1):
		var m: Dictionary = mind.memories[i]
		if m.kind == &"disrespected" and m.has("name"):
			return m.name
	return ""


func short_name(def: NpcDefinition) -> String:
	return def.nickname if def.nickname != "" else def.first_name


## The NPC has to go (their next activity is starting): they say so and the
## conversation ends for the player too (npc_interactions.gd listens).
signal conversation_dismissed(npc_id: StringName, line: String)

func _dismiss(mind: NpcState, next_activity: StringName) -> void:
	var player := mind.talking_to
	if not is_instance_valid(player):
		mind.talking_to = null
		return
	say(mind, Dialogue.dismissal(mind.def, next_activity, player_attitude(mind, player.identity)), player)
	conversation_dismissed.emit(mind.id, mind.say_text)
	end_conversation(mind)


func end_conversation(mind: NpcState) -> void:
	mind.focus_until = 0.0
	mind.talking_to = null


func _schedule_line() -> String:
	var minute := int(clock.total_minutes) % 1440
	for block in schedule.blocks:
		if block.start_minute() > minute and block.label != _block.label:
			return "Next up: %s at %s." % [block.label.to_lower(), block.start]
	return "Lock-in till 06:00. Then we start again."


func _report_line(mind: NpcState) -> String:
	var lines := PackedStringArray()
	for i in range(mind.memories.size() - 1, -1, -1):
		var m: Dictionary = mind.memories[i]
		if String(m.kind).begins_with("incident_") and m.has("name"):
			lines.append("%s %s (day %d)" % [m.name, Dialogue.incident_text(String(m.kind).trim_prefix("incident_")), m.day])
			if lines.size() == 2:
				break
	return "Nothing to report. Quiet shift." if lines.is_empty() else "Logged: " + "; ".join(lines) + "."


## The inmate this NPC most dislikes, if anyone (for gossip).
func _rival_name(mind: NpcState) -> String:
	var worst := -20
	var who := ""
	for other in minds:
		if other == mind or other.def.is_officer():
			continue
		var affinity := relationships.affinity(mind.id, other.id)
		if affinity < worst and not relationships.is_hidden(mind.id, other.id):
			worst = affinity
			who = other.def.nickname if other.def.nickname != "" else other.def.first_name
	return who


# --- For tests and debugging ---------------------------------------------------

## One line per NPC: id, activity, position (server view).
func describe() -> PackedStringArray:
	var lines := PackedStringArray()
	for mind in minds:
		var state := "%s%s" % [mind.activity, " -> " + String(mind.pending) if mind.pending != &"" else ""]
		lines.append("%-9s %-22s (%.1f, %.1f)%s" % [mind.id, state, mind.position.x, mind.position.z, "" if mind.present else " [off site]"])
	return lines
