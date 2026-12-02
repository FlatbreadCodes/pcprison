extends RefCounted
## NpcState: everything about one NPC that changes during play. Server only.
## Who the NPC *is* stays in its NpcDefinition; this is what they're doing
## and what has happened to them. Saved by world_save.gd.

const MAX_MEMORIES := 8

var def: NpcDefinition
var id: StringName

# --- Where they are and what they're doing ---
var position := Vector3.ZERO
var yaw := 0.0
var activity: StringName = &""
## Pose shown on bodies: stand, walk, sit, sleep, work, active.
var pose: StringName = &"stand"
## The spot they are using (e.g. &"dayroom_seats/T1_2"), reserved so nobody else takes it.
var spot: StringName = &""
## True while sitting or lying on the spot's seat.
var seated := false
## False while off site (officers off duty). Hidden from players.
var present := true

# --- Moving ---
var target := Vector3.ZERO
var path := PackedVector3Array()
var path_index := 0
var needs_path := false
## Route activities (patrol, count) walk a list of spots in order.
var route: Array[StringName] = []
var route_index := 0
## Prison minute until which they wait at the current route stop.
var wait_until := 0.0

# --- Decisions ---
## The activity they have decided on but not started yet (they react a little late).
var pending: StringName = &""
var start_at := 0.0
## Prison minute when they next reconsider what to do in a free block.
var next_review := 0.0
var on_duty := false

# --- Persistent standing ---
var reputation := 0
## Important things that happened to them, newest last. Each is a Dictionary:
## {kind, other, day, weight}.
var memories: Array[Dictionary] = []


func _init(definition: NpcDefinition) -> void:
	def = definition
	id = definition.id
	reputation = definition.reputation


func is_moving() -> bool:
	return path_index < path.size() or needs_path


func remember(kind: StringName, other: StringName, day: int, weight: int) -> void:
	memories.append({"kind": String(kind), "other": String(other), "day": day, "weight": weight})
	while memories.size() > MAX_MEMORIES:
		memories.pop_front()


func to_save() -> Dictionary:
	return {
		"position": [position.x, position.y, position.z],
		"yaw": yaw,
		"activity": String(activity),
		"seated": seated,
		"present": present,
		"reputation": reputation,
		"memories": memories,
	}


func load_save(data: Dictionary) -> void:
	var p: Array = data.get("position", [position.x, position.y, position.z])
	position = Vector3(p[0], p[1], p[2])
	yaw = float(data.get("yaw", yaw))
	activity = StringName(data.get("activity", ""))
	seated = bool(data.get("seated", false))
	present = bool(data.get("present", true))
	reputation = int(data.get("reputation", reputation))
	memories.clear()
	for m: Dictionary in data.get("memories", []):
		memories.append(m)
