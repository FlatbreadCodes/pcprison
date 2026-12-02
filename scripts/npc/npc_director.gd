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
## them along their navigation paths and updates their bodies.

const NPC_SCENE := preload("res://scenes/npc/npc.tscn")
const GameData := preload("res://scripts/data/game_data.gd")
const Brain := preload("res://scripts/npc/npc_brain.gd")
const NpcState := preload("res://scripts/npc/npc_state.gd")
const Relationships := preload("res://scripts/npc/relationships.gd")
const WorldSave := preload("res://scripts/persistence/world_save.gd")

const MOVE_STEP := 0.1          # real seconds between movement updates
const WALK_SPEED := 1.3         # metres per real second
const AUTOSAVE_SECONDS := 120.0 # real seconds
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

@onready var clock: Node = $"../Clock"
@onready var world: Node3D = owner
@onready var npcs_root: Node3D = owner.get_node("Npcs")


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
	_collect_spots()
	for def in roster.npcs:
		var mind := NpcState.new(def)
		minds.append(mind)
		_by_id[def.id] = mind

	if world.get("fresh_world"):
		WorldSave.erase(_save_name)
	var saved := WorldSave.read(_save_name)
	if saved.is_empty():
		_place_fresh()
		print("[World] New world '%s': Day 1, %s." % [_save_name, clock.time_text()])
	else:
		_apply_save(saved)
		print("[World] Restored world '%s': Day %d, %s." % [_save_name, clock.day(), clock.time_text()])

	var now := int(clock.total_minutes)
	_block = schedule.block_at(now % 1440)
	_rebuild_members()
	for mind in minds:
		_plan(mind, now)
	clock.minute_passed.connect(_on_minute)
	Network.player_registered.connect(func(_id: int, _info: Dictionary) -> void: _sync_bodies.call_deferred())
	Network.player_left.connect(func(_id: int) -> void: _sync_bodies.call_deferred())
	_sync_bodies.call_deferred()


func _exit_tree() -> void:
	if _active:
		save_world()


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

	for mind in minds:
		if mind.pending != &"" and minute >= mind.start_at:
			var next: StringName = mind.pending
			mind.pending = &""
			_begin(mind, next)
		elif Brain.ACTIVITIES.get(mind.activity, {}).get("route", false) and not mind.is_moving() and minute >= mind.wait_until:
			mind.route_index = (mind.route_index + 1) % mind.route.size()
			_go_to(mind, _spots[mind.route[mind.route_index]].position)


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


# --- For tests and debugging ---------------------------------------------------

## One line per NPC: id, activity, position (server view).
func describe() -> PackedStringArray:
	var lines := PackedStringArray()
	for mind in minds:
		var state := "%s%s" % [mind.activity, " -> " + String(mind.pending) if mind.pending != &"" else ""]
		lines.append("%-9s %-22s (%.1f, %.1f)%s" % [mind.id, state, mind.position.x, mind.position.z, "" if mind.present else " [off site]"])
	return lines
