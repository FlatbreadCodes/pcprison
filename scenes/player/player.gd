extends CharacterBody3D
## A player character.
##
## Who controls what:
##   - The server (peer 1) owns this node. Only the server runs the movement
##     physics, so position is decided in one place and can't be faked.
##   - The owning player owns the PlayerInput child and sends it inputs.
##   - Every peer receives sync_position / sync_yaw from the StateSync node and
##     smoothly moves its copy of the character toward them.
## The node's name is the owner's peer id (set by the world when it spawns us).

const WALK_SPEED := 3.5
const SPRINT_SPEED := 6.0
const JUMP_VELOCITY := 4.5
const GROUND_ACCEL := 14.0
const AIR_ACCEL := 3.0
const TURN_SPEED := 12.0
const FALL_LIMIT := -30.0

const MOUSE_SENSITIVITY := 0.0025
const PITCH_MIN := deg_to_rad(-60.0)
const PITCH_MAX := deg_to_rad(35.0)
const CAMERA_HEIGHT := 1.55
## How quickly copies catch up with the server's position (higher = snappier).
const SMOOTHING := 18.0
## Further than this from the server's position, a copy jumps there instead.
const SNAP_DISTANCE := 3.0

const OFFICER_UNIFORM := Color(0.12, 0.17, 0.3)
const SKIN := Color(0.72, 0.53, 0.4)
const HAIR := Color(0.16, 0.11, 0.08)

## Replicated from the server to everyone (see the StateSync node).
var sync_position := Vector3.ZERO
var sync_yaw := 0.0
var display_name := ""
## "inmate" or "officer". Replicated at spawn so every game shows the right uniform.
var role := "inmate"
## Where this player is: 0 = the prison hub, otherwise a scavenging instance's id.
## Set only by the server's instance manager (place_in_space); replicated so each
## game knows where its own player is.
var space := 0

## Server only: who NPCs remember this player as (a temporary session identity
## until accounts exist; see network.gd). Never sent to clients.
var identity := ""

## Server only: where to put the player back if they fall out of the world.
var spawn_position := Vector3.ZERO

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var input: MultiplayerSynchronizer = $PlayerInput
@onready var camera_rig: Node3D = $CameraRig
@onready var spring_arm: SpringArm3D = $CameraRig/SpringArm3D
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D
@onready var name_label: Label3D = $NameLabel


func _enter_tree() -> void:
	# Runs on every peer before anything replicates, so they all agree who owns the input.
	$PlayerInput.set_multiplayer_authority(owner_id())
	if multiplayer.is_server():
		# A peer only gets this character (and its updates) while in the same space;
		# the owner always has it. See scripts/raid/instance_manager.gd.
		$StateSync.visibility_update_mode = MultiplayerSynchronizer.VISIBILITY_PROCESS_NONE
		$StateSync.add_visibility_filter(_visible_to)


func _visible_to(peer: int) -> bool:
	if peer == owner_id():
		return true
	var manager := get_tree().get_first_node_in_group("instance_manager")
	return manager == null or manager.space_of_peer(peer) == space


## True while in the prison hub (not in a scavenging instance).
func in_hub() -> bool:
	return space == 0


## Server: move this player into a space (hub or instance) at a position.
func place_in_space(new_space: int, where: Vector3) -> void:
	space = new_space
	global_position = where
	velocity = Vector3.ZERO
	spawn_position = where
	sync_position = where


func owner_id() -> int:
	return str(name).to_int()


func is_local() -> bool:
	return owner_id() == multiplayer.get_unique_id()


func _ready() -> void:
	add_to_group("players")
	if multiplayer.is_server():
		spawn_position = global_position
		sync_position = global_position
		sync_yaw = rotation.y
	else:
		global_position = sync_position
		rotation.y = sync_yaw
	name_label.text = display_name
	if role == "officer":
		$Model.set_look(OFFICER_UNIFORM, SKIN, HAIR, null, true)
		name_label.modulate = Color(0.75, 0.85, 1.0)

	if is_local():
		camera.current = true
		name_label.visible = false
		camera_rig.rotation.y = rotation.y
		camera_rig.global_position = global_position + Vector3.UP * CAMERA_HEIGHT
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		# Other players' cameras are never used.
		camera_rig.queue_free()
		camera_rig = null
		set_process_unhandled_input(false)


func _exit_tree() -> void:
	if is_local():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func get_camera_yaw() -> float:
	return camera_rig.rotation.y if camera_rig else rotation.y


# --- Local camera ------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_rig.rotation.y -= event.relative.x * MOUSE_SENSITIVITY
		spring_arm.rotation.x = clampf(spring_arm.rotation.x - event.relative.y * MOUSE_SENSITIVITY, PITCH_MIN, PITCH_MAX)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and not get_tree().root.get_meta("inventory_open", false):  # (the inventory screen keeps the mouse)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if not multiplayer.is_server():
		_follow_server(delta)
	if camera_rig:
		var target := global_position + Vector3.UP * CAMERA_HEIGHT
		camera_rig.global_position = camera_rig.global_position.lerp(target, 1.0 - exp(-25.0 * delta))


# --- Server movement ---------------------------------------------------------

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_move(delta)


func _server_move(delta: float) -> void:
	# Never trust values from a client: clamp them before use.
	var move: Vector2 = input.move.limit_length(1.0) if input.move.is_finite() else Vector2.ZERO
	var yaw: float = input.cam_yaw if is_finite(input.cam_yaw) else 0.0
	var direction := Vector3(move.x, 0.0, move.y).rotated(Vector3.UP, yaw)
	var speed := SPRINT_SPEED if input.sprint else WALK_SPEED

	var wants_jump: bool = input.consume_jump()
	if is_on_floor():
		if wants_jump:
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= _gravity * delta

	var accel := GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	var weight := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, direction.x * speed, weight)
	velocity.z = lerpf(velocity.z, direction.z * speed, weight)
	move_and_slide()

	# Turn to face the way we're moving.
	if direction.length_squared() > 0.01:
		var facing := atan2(-direction.x, -direction.z)
		rotation.y = lerp_angle(rotation.y, facing, 1.0 - exp(-TURN_SPEED * delta))

	if global_position.y < FALL_LIMIT:
		global_position = spawn_position
		velocity = Vector3.ZERO

	sync_position = global_position
	sync_yaw = rotation.y


# --- Clients: follow the server ----------------------------------------------

func _follow_server(delta: float) -> void:
	if global_position.distance_to(sync_position) > SNAP_DISTANCE:
		global_position = sync_position
	else:
		global_position = global_position.lerp(sync_position, 1.0 - exp(-SMOOTHING * delta))
	rotation.y = lerp_angle(rotation.y, sync_yaw, 1.0 - exp(-SMOOTHING * delta))
	if name_label.text != display_name:
		name_label.text = display_name
