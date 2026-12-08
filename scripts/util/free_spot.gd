extends RefCounted
## FreeSpot: where to put a player so that nobody is already standing there. Server only.
##
## Two players placed on the same spot overlap. Their capsules push each other upward, and
## the pair can shoot hundreds of metres into the air (found with 21 players joining at
## once: the prison has 8 spawn points, a run 8 start points, and the old code reused a
## taken one when all were in use).
##
## pick() returns the first wanted spot with nobody near it. If all are taken, it tries
## rings of spots around them (0.8 to 4 m out) and only accepts one that has a floor
## under it, no wall or object in the way, and a clear line back to the wanted spot (so
## nobody is put on the other side of a wall). If nothing is free, it returns `fallback`
## (what the old code did), so it is never worse than before.

const CLEARANCE := 0.8      # metres between player centres (players are 0.6 m wide)
const RINGS := [0.8, 1.6, 2.4, 3.2, 4.0]
const WORLD_MASK := 1       # collision layer 1: the world (walls, floors, furniture)

static var _capsule: CapsuleShape3D


## wanted: Array of Vector3 (in order of preference). others: Array of Vector3 where
## players already are. space: the physics space used to check walls and floors (null:
## only the wanted spots are considered, no rings).
static func pick(wanted: Array, others: Array, space: PhysicsDirectSpaceState3D, fallback: Vector3) -> Vector3:
	for spot: Vector3 in wanted:
		if _nobody_near(spot, others):
			return spot
	if space == null:
		return fallback
	for radius: float in RINGS:
		var count := int(ceil(TAU * radius / CLEARANCE))
		for base: Vector3 in wanted:
			for i in count:
				var angle := TAU * i / count
				var spot := base + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
				if _nobody_near(spot, others) and _open_ground(base, spot, space):
					return spot
	return fallback


static func _nobody_near(spot: Vector3, others: Array) -> bool:
	for p: Vector3 in others:
		if Vector2(p.x - spot.x, p.z - spot.z).length() < CLEARANCE and absf(p.y - spot.y) < 2.0:
			return false
	return true


## A floor under the spot, nothing in the way of a standing player, and a clear line
## from the wanted spot (at chest height) so the spot is in the same room.
static func _open_ground(base: Vector3, spot: Vector3, space: PhysicsDirectSpaceState3D) -> bool:
	var chest := Vector3.UP * 1.2
	var line := PhysicsRayQueryParameters3D.create(base + chest, spot + chest, WORLD_MASK)
	if not space.intersect_ray(line).is_empty():
		return false
	var down := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 0.5, spot + Vector3.DOWN * 0.5, WORLD_MASK)
	if space.intersect_ray(down).is_empty():
		return false
	if _capsule == null:
		_capsule = CapsuleShape3D.new()
		_capsule.radius = 0.3
		_capsule.height = 1.8
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = _capsule
	body.collision_mask = WORLD_MASK
	body.transform = Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.95)   # just above the floor
	return space.intersect_shape(body, 1).is_empty()
