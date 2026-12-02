extends MultiplayerSynchronizer
## PlayerInput: what the owning player wants to do this frame.
##
## Its multiplayer authority is the player who owns the character (set in
## player.gd), so only that player's game fills these values in. This node is a
## MultiplayerSynchronizer that sends them to the server, and only to the server
## (public_visibility is off). The server reads them to move the character;
## the client never moves its own character directly.

## Movement keys as a 2D vector: x = right, y = back (so forward is -y).
var move := Vector2.ZERO
var sprint := false
## The camera's yaw in radians, so "forward" means "away from the camera".
var cam_yaw := 0.0

## Server only: a jump was requested and not used yet.
var _jump_requested := false

@onready var player: CharacterBody3D = get_parent()


func _ready() -> void:
	# Inputs only need to reach the server, not the other players.
	set_visibility_for(Network.SERVER_ID, true)
	set_process(get_multiplayer_authority() == multiplayer.get_unique_id())


func _process(_delta: float) -> void:
	move = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	sprint = Input.is_action_pressed("sprint")
	cam_yaw = player.get_camera_yaw()
	if Input.is_action_just_pressed("jump"):
		# A jump is a one-off event, so it's sent as a reliable message instead of
		# a synced value that could be missed between updates.
		request_jump.rpc_id(Network.SERVER_ID)


## Owner -> server. "authority" means only this node's owner may call it.
@rpc("authority", "call_local", "reliable")
func request_jump() -> void:
	if multiplayer.is_server():
		_jump_requested = true


## Server: returns true once per jump request.
func consume_jump() -> bool:
	var wanted := _jump_requested
	_jump_requested = false
	return wanted
