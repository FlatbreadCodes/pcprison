extends StaticBody3D
## A sliding steel door (the cell block's entrance). Solid when shut: it blocks
## players and NPCs' line of sight (collision layer 1, "world").
##
## The server decides whether it's open (the NPC director opens it at wake-up
## and shuts it for lock-in; officer players can open or shut it with E). Every
## game slides its own copy to match. A game that joins later asks for the
## current state.

## Where the door slides to when open (into the wall beside the doorway).
@export var slide := Vector3(3.1, 0, 0)
@export var display_name := "Cell block door"

const SLIDE_SPEED := 2.5   # metres per second
const USE_RANGE := 3.0     # how close an officer must be to work it

var open := true
var _closed_position := Vector3.ZERO


func _ready() -> void:
	add_to_group("doors")
	_closed_position = position
	position = _target()
	if not multiplayer.is_server():
		_request_state.rpc_id(1)


func _process(delta: float) -> void:
	position = position.move_toward(_target(), SLIDE_SPEED * delta)


## The middle of the doorway (where the door sits when shut), in world space.
func doorway() -> Vector3:
	return global_position - (slide if open else Vector3.ZERO) + Vector3.UP * 1.0


func _target() -> Vector3:
	return _closed_position + (slide if open else Vector3.ZERO)


## Server: open or shut it, and tell everyone.
func set_open(value: bool) -> void:
	if not multiplayer.is_server() or value == open:
		return
	print("[Door] %s %s." % [display_name, "opens" if value else "shuts"])
	_apply.rpc(value)


## Any game: ask the server to open or shut it (only officers may).
func request_toggle() -> void:
	_request_toggle.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _request_toggle() -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = multiplayer.get_unique_id()
	var info: Dictionary = Network.players.get(peer, {})
	var player: Node3D = owner.get_node_or_null("Players/%d" % peer) if owner else null
	if info.get("role", "") != "officer" or player == null or not player.in_hub():
		return
	if player.global_position.distance_to(doorway()) > USE_RANGE:
		return
	set_open(not open)


@rpc("any_peer", "call_remote", "reliable")
func _request_state() -> void:
	if multiplayer.is_server():
		_apply.rpc_id(multiplayer.get_remote_sender_id(), open)


@rpc("authority", "call_local", "reliable")
func _apply(value: bool) -> void:
	open = value
