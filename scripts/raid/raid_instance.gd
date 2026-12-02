extends Node3D
## One scavenging instance (a copy of a raid map, e.g. scenes/raid/raid_test.tscn).
##
## The server's instance manager (instance_manager.gd) creates it, places it far
## from the prison (each instance in its own slot), and frees it when its last
## player has left. Its InstanceSync node replicates it, with a visibility filter:
## a client only ever has this instance while its own player is inside it, so
## nobody else receives anything about it.
##
## Map scenes need: StartPoints/ (Marker3D children), Extraction (a Node3D where
## players stand to leave), InstanceSync (MultiplayerSynchronizer, root "..",
## replicating instance_id, player_count and position: without the position a
## client's copy would sit at the origin instead of in its slot), and their geometry as plain
## static bodies (collision must exist the moment the instance is created).

## How close (metres, on the ground) a player must be to the exit to use it.
const EXIT_RANGE := 3.0

## Replicated (InstanceSync): which instance this is, and how many are inside.
var instance_id := 0
var player_count := 0

## Set by the manager before the instance enters the tree.
var manager: Node = null


func _enter_tree() -> void:
	add_to_group("raid_instances")
	if multiplayer.is_server() and manager:
		# Only peers whose player is inside this instance get it at all.
		$InstanceSync.add_visibility_filter(func(peer: int) -> bool: return manager.space_of_peer(peer) == instance_id)


## World positions of the start points.
func start_positions() -> Array:
	var points: Array = []
	for marker: Node3D in $StartPoints.get_children():
		points.append(marker.global_position)
	return points


func exit_position() -> Vector3:
	return $Extraction.global_position


func near_exit(pos: Vector3) -> bool:
	var exit := exit_position()
	return Vector2(pos.x - exit.x, pos.z - exit.z).length() <= EXIT_RANGE
