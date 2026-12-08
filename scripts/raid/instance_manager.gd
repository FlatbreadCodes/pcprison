extends Node3D
## InstanceManager: scavenging instances. The server decides everything.
##
## Spaces. Every player is in exactly one *space*: 0 is the prison hub, any other
## number is a scavenging instance. The server keeps it in player.space (which is
## replicated, so each game knows where its own player is).
##
## Isolation (server side, the part that matters):
##   - Every player's StateSync, every NPC's StateSync and every instance's
##     InstanceSync has a visibility filter: a peer only gets a node whose space is
##     its own space. A peer in another space doesn't have the node at all, so it
##     gets no position updates or anything else from it. (A player always has
##     their own character.) refresh_visibility() re-applies the filters whenever
##     someone changes space or joins.
##   - Hub systems (NPC awareness, talking, doors, counts, patrols, observations,
##     discipline) only accept players whose space is 0. Instances have nothing to
##     interact with yet except their exit.
##   - Each instance is a copy of the raid scene in its own slot, SLOT_SPACING apart,
##     at least SLOT_ORIGIN from the prison: separate geometry, nothing shared. It
##     has no navigation mesh and no NPCs, so it costs the server only its
##     collision boxes and its players.
## A host (a player who is also the server) holds every node because it *is* the
## server; on that machine nodes outside the host's space are only hidden (local
## view below). Gameplay isolation still comes from the server checks.
##
## Rules: at most CAPACITY players an instance (20), anyone may join one that has
## room (even long after it started), players leave on their own by extracting, and an
## instance closes as soon as nobody is in it. No timer.
##
## Raids (Milestone 9, raid_sessions.gd, the child node "Raid"): deploying needs a
## saved profile (decision D7) and first writes the in-a-raid marker; leaving is
## extraction (hold E at an extraction point for 3 s); a player who disconnects keeps
## their place for the reconnect window (D2): it counts against the capacity and keeps
## the instance open (D8). Each new instance gets fresh loot from the server.
##
## Testing-only options (main.gd): --instance-capacity=N lowers the capacity so
## "full" can be tried with 2-3 players; --max-instances=N.
##
## Lives at World/Instances, the same path on every peer (RPCs); InstanceSpawner
## copies the instance nodes to (only) their members.

const RAID_SCENE := preload("res://scenes/raid/raid_test.tscn")
const RaidSessions := preload("res://scripts/raid/raid_sessions.gd")
const FreeSpot := preload("res://scripts/util/free_spot.gd")
const CAPACITY := 20
const MAX_INSTANCES := 8
const SLOT_ORIGIN := Vector3(1000, 0, 0)
const SLOT_SPACING := Vector3(200, 0, 0)
## How close (on the ground) a player must be to the deployment point to use it.
const DEPLOY_RANGE := 3.0
const HUB := 0

## Client: the instance list the deployment menu shows [{id, name, players, capacity, full}].
var menu_list: Array = []
## Client: emitted when the list arrives.
signal list_changed

## Server: instance id -> {"node": raid instance, "slot": int, "members": Array of peer ids}
var _instances := {}
var _next_id := 1
var _capacity := CAPACITY
var _max_instances := MAX_INSTANCES
var _last_request := {}
var _view_space := -1          # local view: the space last shown
var _view_timer := 0.0

@onready var world: Node3D = get_parent()
@onready var players_root: Node3D = world.get_node("Players")
## Raid sessions and loot (every peer has it, at the same path, for its RPCs).
var raid: Node


func _ready() -> void:
	add_to_group("instance_manager")
	raid = RaidSessions.new()
	raid.name = "Raid"
	add_child(raid)
	if not multiplayer.is_server():
		return
	var cap: Variant = world.get("instance_capacity")
	if cap is int and cap > 0:
		_capacity = cap
		if cap != CAPACITY:
			print("[Instance] TESTING: instance capacity is %d (normally %d)." % [cap, CAPACITY])
	var most: Variant = world.get("max_instances")
	if most is int and most > 0:
		_max_instances = most
	Network.player_registered.connect(func(_peer: int, _info: Dictionary) -> void: refresh_visibility.call_deferred())
	Network.player_departed.connect(_on_departed)


# --- Questions other systems ask (server) -----------------------------------------

## The space a peer's player is in (0 = the hub, also for a peer with no character yet).
func space_of_peer(peer: int) -> int:
	var player := players_root.get_node_or_null(str(peer))
	return int(player.space) if player else HUB


func instance_count() -> int:
	return _instances.size()


## Server: one line per instance, for logs and tests.
func describe() -> Array:
	var lines: Array = []
	for id in _instances:
		var inst: Dictionary = _instances[id]
		lines.append("#%d slot %d at x=%d: %d/%d %s%s" % [id, inst.slot, int(inst.node.global_position.x), _taken(id), _capacity,
				str(inst.members.map(func(p: int) -> String: return Network.players.get(p, {}).get("name", str(p)))),
				(" + %d held for reconnecting players" % raid.reserved(id)) if raid.reserved(id) > 0 else ""])
	return lines


# --- Requests from players --------------------------------------------------------------

## Any game: ask for the instance list (only works at the deployment point).
func request_list() -> void:
	_request_list.rpc_id(Network.SERVER_ID)


func request_create() -> void:
	_request_create.rpc_id(Network.SERVER_ID)


func request_join(instance_id: int) -> void:
	_request_join.rpc_id(Network.SERVER_ID, instance_id)


## Any game: start extracting (the player must be at an extraction point and stay
## there for 3 s; request_return_cancel() stops it). Milestone 7's instant exit is gone.
func request_return() -> void:
	raid.request_extract(true)


func request_return_cancel() -> void:
	raid.request_extract(false)


@rpc("any_peer", "call_local", "reliable")
func _request_list() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if _at_deploy_point(peer, false):
		_send_list(peer)


@rpc("any_peer", "call_local", "reliable")
func _request_create() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if not _rate_ok(peer) or not _at_deploy_point(peer, true):
		return
	var problem: String = raid.deploy_problem(peer)
	if problem != "":
		_refuse(peer, problem)
		return
	if _instances.size() >= _max_instances:
		_refuse(peer, "All %d scavenging instances are in use. Join one, or try again soon." % _max_instances)
		return
	var id := _create_instance()
	problem = raid.begin(peer, id)
	if problem != "":
		_refuse(peer, problem)
		_close_if_empty(id)
		return
	_transfer(peer, id)


@rpc("any_peer", "call_local", "reliable")
func _request_join(instance_id: Variant) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if not _rate_ok(peer) or not _at_deploy_point(peer, true):
		return
	if typeof(instance_id) != TYPE_INT or not _instances.has(instance_id):
		_refuse(peer, "That instance has closed.")
		_send_list(peer)
		return
	if _taken(instance_id) >= _capacity:
		_refuse(peer, "Instance #%d is full (%d/%d)." % [instance_id, _taken(instance_id), _capacity])
		_send_list(peer)
		return
	var problem: String = raid.begin(peer, instance_id)
	if problem != "":
		_refuse(peer, problem)
		return
	_transfer(peer, instance_id)


# --- Server: moving players between spaces ------------------------------------------------

func _create_instance() -> int:
	var used := {}
	for id in _instances:
		used[_instances[id].slot] = true
	var slot := 0
	while used.has(slot):
		slot += 1
	var id := _next_id
	_next_id += 1
	var node: Node3D = RAID_SCENE.instantiate()
	node.name = "Instance%d" % id
	node.instance_id = id
	node.manager = self
	node.position = SLOT_ORIGIN + SLOT_SPACING * slot
	_instances[id] = {"node": node, "slot": slot, "members": []}
	add_child(node, true)
	raid.instance_created(id, node)
	print("[Instance] #%d created (slot %d, %d instance%s running)." % [id, slot, _instances.size(), "" if _instances.size() == 1 else "s"])
	return id


## Moves a player to a space (an instance id, or HUB) and updates who sees what.
## `at`: where in an instance (a reconnecting player goes back where they were).
func _transfer(peer: int, to_space: int, at := Vector3.INF) -> void:
	var player: Node3D = players_root.get_node_or_null(str(peer))
	if player == null:
		return
	var from_space: int = player.space
	if from_space != HUB and _instances.has(from_space):
		_instances[from_space].members.erase(peer)
	var where: Vector3
	if to_space == HUB:
		where = _hub_arrival(peer)
	else:
		var inst: Dictionary = _instances[to_space]
		inst.members.append(peer)
		var starts: Array = inst.node.start_positions()
		var first: int = (inst.members.size() - 1) % starts.size()
		var wanted: Array = starts.slice(first) + starts.slice(0, first)  # spread out: start with this member's own point
		if at != Vector3.INF:
			wanted = [at] + wanted
		where = FreeSpot.pick(wanted, _positions_in(to_space, peer), get_world_3d().direct_space_state, starts[first])
	player.place_in_space(to_space, where)
	_update_counts()
	var name_: String = player.display_name
	if to_space == HUB:
		print("[Instance] %s returned to the prison from #%d (%d/%d left inside)." % [name_, from_space, _members(from_space), _capacity])
		Network.player_space_changed.emit(peer, HUB)
	else:
		print("[Instance] %s entered #%d (%d/%d)." % [name_, to_space, _members(to_space), _capacity])
		Network.player_space_changed.emit(peer, to_space)
	refresh_visibility()
	_close_if_empty(from_space)
	_send_list(peer)


func _members(id: int) -> int:
	return _instances[id].members.size() if _instances.has(id) else 0


## Places taken in an instance: players inside plus places held for reconnecting ones (D8).
func _taken(id: int) -> int:
	return _members(id) + raid.reserved(id)


func _close_if_empty(id: int) -> void:
	if id == HUB or not _instances.has(id) or not _instances[id].members.is_empty() or raid.reserved(id) > 0:
		return
	var node: Node3D = _instances[id].node
	_instances.erase(id)
	raid.instance_closed(id)
	node.queue_free()
	print("[Instance] #%d closed (empty). %d running." % [id, _instances.size()])


# --- Server: called by raid_sessions.gd ----------------------------------------------------

func instance_node(id: int) -> Node3D:
	return _instances[id].node if _instances.has(id) else null


## An extracted player goes back to the prison.
func send_to_hub(peer: int) -> void:
	_transfer(peer, HUB)


## A reconnecting player goes back into their instance, where they were.
func resume_into(peer: int, id: int, at: Vector3) -> void:
	if _instances.has(id) and players_root.get_node_or_null(str(peer)):
		_transfer(peer, id, at)


## A place held for a disconnected player is given up (their raid was abandoned).
func release_place(id: int) -> void:
	_update_counts()
	_close_if_empty(id)
	refresh_visibility.call_deferred()


## A disconnected player leaves their instance (and it closes if they were the last).
func _on_departed(peer: int, _info: Dictionary) -> void:
	raid.on_departed(peer, _info)   # first: a raid held for them keeps their place
	for id in _instances.keys():
		if peer in _instances[id].members:
			_instances[id].members.erase(peer)
			print("[Instance] %s disconnected inside #%d (%d/%d places taken, %d held for reconnecting players)." % [_info.get("name", "?"), id, _taken(id), _capacity, raid.reserved(id)])
			_update_counts()
			_close_if_empty(id)
	refresh_visibility.call_deferred()


func _update_counts() -> void:
	for id in _instances:
		_instances[id].node.player_count = _instances[id].members.size()


## Re-applies every visibility filter (players, NPCs, instances): who has which node.
## Each peer is checked on its own: Godot's "all peers" update (peer 0) only ever adds
## a publicly visible node, it doesn't evaluate the filters per peer, so it never
## removes one (found in testing). A per-peer update spawns or despawns exactly.
func refresh_visibility() -> void:
	var syncs: Array = []
	for player in players_root.get_children():
		syncs.append(player.get_node("StateSync"))
	for body in world.get_node("Npcs").get_children():
		syncs.append(body.get_node("StateSync"))
	for id in _instances:
		var node: Node3D = _instances[id].node
		if node.is_inside_tree():
			syncs.append(node.get_node("InstanceSync"))
	for peer in multiplayer.get_peers():
		for sync: MultiplayerSynchronizer in syncs:
			sync.update_visibility(peer)


## A free spot next to the deployment point for someone coming back (never on top of
## another player: see free_spot.gd).
func _hub_arrival(peer: int) -> Vector3:
	var point: Node3D = get_tree().get_first_node_in_group("deploy_points")
	var spots: Array = point.arrival_positions()
	return FreeSpot.pick(spots, _positions_in(HUB, peer), get_world_3d().direct_space_state, spots[peer % spots.size()])


## Where the players in a space are now (everyone but `except_peer`).
func _positions_in(space_id: int, except_peer: int) -> Array:
	var out: Array = []
	for other in players_root.get_children():
		if str(other.name) != str(except_peer) and int(other.space) == space_id:
			out.append(other.global_position)
	return out


func _at_deploy_point(peer: int, say: bool) -> bool:
	var player: Node3D = players_root.get_node_or_null(str(peer))
	if player == null or int(player.space) != HUB:
		return false
	var point: Node3D = get_tree().get_first_node_in_group("deploy_points")
	if point == null or not point.near(player.global_position, DEPLOY_RANGE):
		if say:
			_refuse(peer, "Use the service tunnel hatch to deploy.")
		return false
	return true


func _send_list(peer: int) -> void:
	var list: Array = []
	for id in _instances:
		var n := _taken(id)
		list.append({"id": id, "name": "The Old Workshops #%d" % id, "players": n, "capacity": _capacity, "full": n >= _capacity})
	if peer == multiplayer.get_unique_id() or peer in multiplayer.get_peers():
		_list_state.rpc_id(peer, list, _instances.size() < _max_instances)


@rpc("authority", "call_local", "reliable")
func _list_state(list: Array, can_create: bool) -> void:
	menu_list = list
	set_meta("can_create", can_create)
	list_changed.emit()


func _refuse(peer: int, text: String) -> void:
	print("[Instance] Refused %s: %s" % [Network.players.get(peer, {}).get("name", str(peer)), text])
	var duties := world.get_node_or_null("Simulation/OfficerDuties")
	if duties:
		duties.notice(peer, text)


func _rate_ok(peer: int) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_request.get(peer, -INF) < 0.5:
		return false
	_last_request[peer] = now
	return true


func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else multiplayer.get_unique_id()


# --- Local view (every game with a screen) -------------------------------------------------
# Clients only ever have their own space's nodes, but they still have the prison's
# map (it's part of the world scene), so it's hidden while they're in an instance.
# A host has everything, so it also hides other spaces' players and instances.

func _process(delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_view_timer += delta
	if _view_timer < 0.2:
		return
	_view_timer = 0.0
	var me: Node3D = null
	for player in players_root.get_children():
		if player.is_local():
			me = player
	if me == null:
		return
	var space: int = me.space
	if space != _view_space:
		_view_space = space
		for name_ in ["Structure", "OuterGround", "EntranceDoor", "DeployPoint", "Npcs"]:
			var node := world.get_node_or_null(name_)
			if node:
				node.visible = space == HUB
	for inst in get_children():
		if inst is Node3D and "instance_id" in inst:
			inst.visible = inst.instance_id == space
	for player in players_root.get_children():
		player.visible = int(player.space) == space
