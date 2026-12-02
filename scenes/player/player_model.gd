extends Node3D
## The player's temporary humanoid model: walk, sprint and jump poses.
##
## Nothing here is sent over the network. Each game works out the pose from
## how the character is actually moving (its synced position), so every
## player sees the same animation for the same movement, on the host and on
## every client. The model faces -Z, the same way player.gd turns the character.

## Stride angle (radians) at walking speed; sprinting swings further.
const WALK_SWING := 0.55
const SPRINT_SWING := 0.85
const WALK_SPEED := 3.5
const SPRINT_SPEED := 6.0
## Leg cycles per metre travelled (keeps feet roughly in step with the ground).
const STEPS_PER_METRE := 0.75
## Vertical speed (m/s) above which the character counts as jumping or falling.
const AIRBORNE_SPEED := 1.0

@onready var body: Node3D = get_parent()
@onready var torso: Node3D = $Torso
@onready var hip_left: Node3D = $HipLeft
@onready var hip_right: Node3D = $HipRight
@onready var shoulder_left: Node3D = $Torso/ShoulderLeft
@onready var shoulder_right: Node3D = $Torso/ShoulderRight

var _last_position := Vector3.ZERO
var _speed := 0.0      # smoothed ground speed, m/s
var _vertical := 0.0   # smoothed vertical speed, m/s
var _phase := 0.0      # where in the stride we are, radians


func _ready() -> void:
	_last_position = body.global_position


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var position_now := body.global_position
	var velocity := (position_now - _last_position) / delta
	_last_position = position_now
	# A teleport (respawn, snap) shouldn't look like a sprint.
	if velocity.length() > 20.0:
		velocity = Vector3.ZERO
	var smooth := 1.0 - exp(-10.0 * delta)
	_speed = lerpf(_speed, Vector2(velocity.x, velocity.z).length(), smooth)
	_vertical = lerpf(_vertical, velocity.y, smooth)

	var moving := clampf(_speed / WALK_SPEED, 0.0, 1.0)  # 0 standing, 1 walking or faster
	var sprinting := clampf((_speed - WALK_SPEED) / (SPRINT_SPEED - WALK_SPEED), 0.0, 1.0)
	_phase = fmod(_phase + _speed * delta * STEPS_PER_METRE * TAU, TAU)
	var swing := sin(_phase) * lerpf(WALK_SWING, SPRINT_SWING, sprinting) * moving

	var legs := Vector2(swing, -swing)                 # left, right (positive = forward)
	var arms := Vector2(-swing * 0.9, swing * 0.9)     # arms swing against the legs
	var arm_spread := 0.08
	var lean := -0.15 * sprinting                      # lean into a sprint

	if absf(_vertical) > AIRBORNE_SPEED:
		# In the air: knees up, arms out for balance.
		legs = Vector2(0.45, 0.2)
		arms = Vector2(-0.5, -0.5)
		arm_spread = 0.35
		lean = 0.0

	var pose := 1.0 - exp(-14.0 * delta)
	hip_left.rotation.x = lerpf(hip_left.rotation.x, legs.x, pose)
	hip_right.rotation.x = lerpf(hip_right.rotation.x, legs.y, pose)
	shoulder_left.rotation.x = lerpf(shoulder_left.rotation.x, arms.x, pose)
	shoulder_right.rotation.x = lerpf(shoulder_right.rotation.x, arms.y, pose)
	shoulder_left.rotation.z = lerpf(shoulder_left.rotation.z, -arm_spread, pose)
	shoulder_right.rotation.z = lerpf(shoulder_right.rotation.z, arm_spread, pose)
	torso.rotation.x = lerpf(torso.rotation.x, lean, pose)
	# A small bob with each step.
	torso.position.y = TORSO_HEIGHT + absf(sin(_phase)) * 0.03 * moving


const TORSO_HEIGHT := 0.92
