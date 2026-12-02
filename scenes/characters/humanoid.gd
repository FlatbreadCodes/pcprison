extends Node3D
## The temporary humanoid model shared by players and NPCs: head, torso, two
## arms and two legs made of basic meshes, with simple poses.
##
## Nothing here is sent over the network. Each game works out the pose from how
## the character is actually moving (its synced position), or from the `pose`
## an NPC's synced state asks for, so every player sees the same thing.
## The model faces -Z, the way player.gd and the NPC director turn characters.

## Stride angle (radians) at walking speed; sprinting swings further.
const WALK_SWING := 0.55
const SPRINT_SWING := 0.85
## Any speed from this up gets a full walking stride (NPCs walk slower than players).
const FULL_STRIDE_SPEED := 1.2
const WALK_SPEED := 3.5
const SPRINT_SPEED := 6.0
## Leg cycles per metre travelled (keeps feet roughly in step with the ground).
const STEPS_PER_METRE := 0.75
## Vertical speed (m/s) above which the character counts as jumping or falling.
const AIRBORNE_SPEED := 1.0
const TORSO_HEIGHT := 0.92

## &"" = from movement (stand, walk, sprint, jump). NPCs also use:
## &"sit" (on a seat), &"sleep" (lying on a bunk), &"work" (sweeping or mopping),
## &"active" (shooting hoops, working out).
var pose: StringName = &""

static var _materials := {}  # Color -> shared StandardMaterial3D

@onready var body: Node3D = get_parent()
@onready var torso: Node3D = $Torso
@onready var hip_left: Node3D = $HipLeft
@onready var hip_right: Node3D = $HipRight
@onready var knee_left: Node3D = $HipLeft/Knee
@onready var knee_right: Node3D = $HipRight/Knee
@onready var shoulder_left: Node3D = $Torso/ShoulderLeft
@onready var shoulder_right: Node3D = $Torso/ShoulderRight

var _last_position := Vector3.ZERO
var _speed := 0.0      # smoothed ground speed, m/s
var _vertical := 0.0   # smoothed vertical speed, m/s
var _phase := 0.0      # where in the stride we are, radians
var _time := 0.0
var _scale := 1.0


func _ready() -> void:
	_last_position = body.global_position
	_time = float(absi(str(body.name).hash()) % 1000) / 100.0  # NPCs don't all move in step


## Colours and build. Players keep the scene's defaults (orange jumpsuit).
## `band` is a gang colour (or null for none); `cap` shows an officer's cap.
func set_look(clothes: Color, skin: Color, hair: Color, band: Variant = null, cap := false, build := 1.0) -> void:
	for part in ["HipLeft/Thigh", "HipRight/Thigh", "HipLeft/Knee/Shin", "HipRight/Knee/Shin", "Torso/Pelvis", "Torso/Chest", "Torso/ShoulderLeft/Arm", "Torso/ShoulderRight/Arm"]:
		get_node(part).material_override = _material(clothes)
	for part in ["Torso/Head", "Torso/ShoulderLeft/Hand", "Torso/ShoulderRight/Hand"]:
		get_node(part).material_override = _material(skin)
	$Torso/Hair.material_override = _material(hair)
	$Torso/Band.visible = band != null
	if band != null:
		$Torso/Band.material_override = _material(band)
	$Torso/Cap.visible = cap
	_scale = build
	scale = Vector3.ONE * build


static func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.85
		_materials[color] = material
	return _materials[color]


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	var position_now := body.global_position
	var velocity := (position_now - _last_position) / delta
	_last_position = position_now
	# A teleport (respawn, snap, sitting down) shouldn't look like a sprint.
	if velocity.length() > 20.0:
		velocity = Vector3.ZERO
	var smooth := 1.0 - exp(-10.0 * delta)
	_speed = lerpf(_speed, Vector2(velocity.x, velocity.z).length(), smooth)
	_vertical = lerpf(_vertical, velocity.y, smooth)

	# What each joint should be doing: legs and arms (x = left, y = right,
	# positive = forward), knees (negative = bent), how far the arms spread out,
	# the upper body's lean (negative = forward), a little bob, and the whole
	# model's offset and tilt.
	var legs := Vector2.ZERO
	var knees := Vector2.ZERO
	var arms := Vector2.ZERO
	var spread := 0.08
	var lean := 0.0
	var bob := 0.0
	var offset := Vector3.ZERO
	var tilt := 0.0

	match pose:
		&"sit":
			legs = Vector2(1.5, 1.5)      # thighs level
			knees = Vector2(-1.5, -1.5)   # shins down to the floor
			arms = Vector2(0.7, 0.7)
			offset = Vector3(0, -0.86, 0)
		&"sleep":
			spread = 0.05
			offset = Vector3(0, 0.12, -0.85)
			tilt = PI / 2  # lying on their back along the bunk
		&"work":
			var sweep := sin(_time * 2.5) * 0.35
			arms = Vector2(0.65 + sweep, 0.65 + sweep)
			legs = Vector2(0.25, -0.1)
			knees = Vector2(-0.3, -0.15)
			lean = -0.35
		&"active":
			var reach := 1.8 + sin(_time * 3.5) * 0.8
			arms = Vector2(reach, reach)
			spread = 0.15
			bob = absf(sin(_time * 3.5)) * 0.08
			knees = Vector2.ONE * -0.5 * (1.0 - absf(sin(_time * 3.5)))  # dip, then spring up
		_:
			var moving := clampf(_speed / FULL_STRIDE_SPEED, 0.0, 1.0)
			var sprinting := clampf((_speed - WALK_SPEED) / (SPRINT_SPEED - WALK_SPEED), 0.0, 1.0)
			_phase = fmod(_phase + _speed * delta * STEPS_PER_METRE * TAU / _scale, TAU)
			var swing := sin(_phase) * lerpf(WALK_SWING, SPRINT_SWING, sprinting) * moving
			legs = Vector2(swing, -swing)
			# Each knee bends as its leg swings through, lifting the foot.
			var bend := lerpf(0.6, 1.0, sprinting) * moving
			knees = Vector2(-maxf(0.0, cos(_phase)) * bend, -maxf(0.0, -cos(_phase)) * bend)
			arms = Vector2(-swing * 0.9, swing * 0.9)  # arms swing against the legs
			lean = -0.15 * sprinting                    # lean into a sprint
			bob = absf(sin(_phase)) * 0.03 * moving
			if absf(_vertical) > AIRBORNE_SPEED:
				# In the air: legs forward, arms out for balance.
				legs = Vector2(0.6, 0.3)
				knees = Vector2(-0.9, -0.6)
				arms = Vector2(-0.5, -0.5)
				spread = 0.35
				lean = 0.0
				bob = 0.0

	var w := 1.0 - exp(-14.0 * delta)
	hip_left.rotation.x = lerpf(hip_left.rotation.x, legs.x, w)
	hip_right.rotation.x = lerpf(hip_right.rotation.x, legs.y, w)
	knee_left.rotation.x = lerpf(knee_left.rotation.x, knees.x, w)
	knee_right.rotation.x = lerpf(knee_right.rotation.x, knees.y, w)
	shoulder_left.rotation.x = lerpf(shoulder_left.rotation.x, arms.x, w)
	shoulder_right.rotation.x = lerpf(shoulder_right.rotation.x, arms.y, w)
	shoulder_left.rotation.z = lerpf(shoulder_left.rotation.z, -spread, w)
	shoulder_right.rotation.z = lerpf(shoulder_right.rotation.z, spread, w)
	torso.rotation.x = lerpf(torso.rotation.x, lean, w)
	torso.position.y = TORSO_HEIGHT + bob
	position = position.lerp(offset, w)
	rotation.x = lerpf(rotation.x, tilt, w)
