extends Node3D
## The test environment: a corner of the prison (the yard and one cell block).
##
## Every server loads this same scene, so every server starts with the same map
## and the same spawn points. On the server this script also creates and removes
## player characters; $PlayerSpawner copies them to every client.
## $Simulation holds the prison clock and the NPC director (server logic);
## $NpcSpawner copies NPC bodies to every client.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const FreeSpot := preload("res://scripts/util/free_spot.gd")

## Server settings, set by main.gd before the world is added (see --world, --fresh, --timescale).
## The NPC director and clock under $Simulation read them.
var save_name := "default"
var fresh_world := false
var debug_speed := 1.0
var start_time := ""
## Testing only (--instance-capacity, --max-instances): read by the instance manager. 0 = the normal value.
var instance_capacity := 0
var max_instances := 0
## Testing only (--raid-reconnect-seconds, --loot-seed): read by raid_sessions.gd. 0 / -1 = normal.
var raid_reconnect_seconds := 0.0
var loot_seed := -1

@onready var players_root: Node3D = $Players
@onready var spawn_points: Array[Node] = $SpawnPoints.get_children()


func _ready() -> void:
	if not multiplayer.is_server():
		return
	Network.player_registered.connect(_spawn_player)
	Network.player_left.connect(_despawn_player)
	# Players who registered before the world existed (the host).
	for id in Network.players:
		_spawn_player(id, Network.players[id])


func _spawn_player(peer_id: int, info: Dictionary) -> void:
	if players_root.has_node(str(peer_id)):
		return
	var player := PLAYER_SCENE.instantiate()
	player.name = str(peer_id)  # The name tells every peer who owns this character.
	player.display_name = info.name
	player.role = info.role
	player.identity = info.identity
	player.position = _free_spawn_point()
	players_root.add_child(player, true)


func _despawn_player(peer_id: int) -> void:
	var player := players_root.get_node_or_null(str(peer_id))
	if player:
		player.queue_free()


## The first spawn point (in a fixed order) with nobody standing on it; if all are
## taken, a free spot near one (never on top of another player: see free_spot.gd).
func _free_spawn_point() -> Vector3:
	var wanted: Array = spawn_points.map(func(point: Node3D) -> Vector3: return point.global_position)
	var others: Array = players_root.get_children().map(func(player: Node3D) -> Vector3: return player.global_position)
	var fallback: Vector3 = wanted[players_root.get_child_count() % wanted.size()]
	return FreeSpot.pick(wanted, others, get_world_3d().direct_space_state, fallback)
