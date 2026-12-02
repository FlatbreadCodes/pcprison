extends RefCounted
## NpcState: everything about one NPC that changes during play. Server only.
## Who the NPC *is* stays in its NpcDefinition; this is what they're doing
## and what has happened to them. Saved by world_save.gd.

const MAX_MEMORIES := 12
## How strong a memory can get from being repeated.
const MAX_WEIGHT := 5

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

# --- Attention (runtime only, never saved) ---
## Who they're turned towards, until when (real seconds).
var focus: Node3D = null
var focus_until := 0.0
## Walking over to a player: 0 = no, 1 = going, 2 = talking, 3 = walking back.
var visit_state := 0
var visit_player: Node3D = null
var visit_kind: StringName = &""
var visit_until := 0.0
## What they last said (shown as a speech bubble); the counter re-shows repeated lines.
var say_text := ""
var say_seq := 0
## The last few lines they said, so they don't repeat themselves straight away.
var recent_lines: Array[String] = []
## The player they're in a conversation with (set by npc_interactions.gd).
var talking_to: Node3D = null
## What they're paying attention to, e.g. "Watching Jon" (set by npc_awareness.gd).
var attention_text := ""

# --- Persistent standing ---
var reputation := 0
## Important things that happened to them, newest last. Each is a Dictionary:
## {kind, other, day, weight} plus, for encounters with players, the player's
## name at the time and the prison minute: {name, minute}. `other` is an NPC id
## or a player identity (temporary "session-..." identities for now).
var memories: Array[Dictionary] = []
## Goes up whenever a memory changes (lets the director skip recalculating attitudes).
var version := 0


func _init(definition: NpcDefinition) -> void:
	def = definition
	id = definition.id
	reputation = definition.reputation


## The newest memory of this kind about `other`, or an empty Dictionary.
func last_memory(kind: StringName, other: String) -> Dictionary:
	for i in range(memories.size() - 1, -1, -1):
		if memories[i].kind == String(kind) and memories[i].other == other:
			return memories[i]
	return {}


func is_moving() -> bool:
	return path_index < path.size() or needs_path


## Remembers something. The same kind of thing with the same person again
## strengthens the existing memory (count + 1, a little more weight, moved to
## newest) instead of adding another entry, so repetition builds familiarity or
## distrust without filling the memory up.
func remember(kind: StringName, other: StringName, day: int, weight: int, other_name := "", minute := -1) -> void:
	var memory := last_memory(kind, String(other))
	if memory.is_empty():
		memory = {"kind": String(kind), "other": String(other), "day": day, "weight": weight, "count": 1}
	else:
		memories.erase(memory)
		memory.count = int(memory.get("count", 1)) + 1
		memory.weight = mini(int(memory.weight) + 1, MAX_WEIGHT)
		memory.day = day
	if other_name != "":
		memory["name"] = other_name
	if minute >= 0:
		memory["minute"] = minute
	memories.append(memory)
	version += 1
	while memories.size() > MAX_MEMORIES:
		_forget_least_important()


## When memory is full, the weakest memory goes (the oldest of the weakest).
func _forget_least_important() -> void:
	var weakest := 0
	for i in memories.size():
		if int(memories[i].weight) < int(memories[weakest].weight):
			weakest = i
	memories.remove_at(weakest)


## How many times this kind of thing happened with this person (0 if never).
func memory_count(kind: StringName, other: String) -> int:
	var memory := last_memory(kind, other)
	return 0 if memory.is_empty() else int(memory.get("count", 1))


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
