extends RefCounted
## Relationships between NPCs. Server only.
##
## A pair's value = gang default + the roster's starting seed + what changed in play.
## Only the changes are saved, so starting data stays in the roster and a
## pair nobody has interacted with costs nothing. Pairs are mutual for now.

const SAME_GANG_AFFINITY := 30
const SAME_GANG_RESPECT := 20
const RIVAL_GANG_AFFINITY := -40
const LIMIT := 100

var _gang_of := {}       # npc id -> gang id
var _rivals := {}        # gang id -> Array of rival gang ids
var _reputation := {}    # npc id -> starting reputation (drives default respect)
var _seed := {}          # pair key -> Vector2i(affinity, respect)
var _hidden := {}        # pair key -> true
var _delta := {}         # pair key -> Vector2i(affinity, respect), changes during play
## Goes up on every change (lets the director skip recalculating attitudes).
var version := 0


func _init(roster: Roster) -> void:
	for gang in roster.gangs:
		_rivals[gang.id] = gang.rivals
	for npc in roster.npcs:
		_gang_of[npc.id] = npc.gang
		_reputation[npc.id] = npc.reputation
	for s in roster.relationships:
		var k := key(s.a, s.b)
		_seed[k] = Vector2i(s.affinity, s.respect)
		if s.hidden:
			_hidden[k] = true


static func key(a: StringName, b: StringName) -> String:
	return "%s|%s" % [a, b] if String(a) < String(b) else "%s|%s" % [b, a]


## How much a and b like each other, -100 to 100.
func affinity(a: StringName, b: StringName) -> int:
	var k := key(a, b)
	var value: int = _seed.get(k, Vector2i.ZERO).x + _delta.get(k, Vector2i.ZERO).x
	var ga: StringName = _gang_of.get(a, &"")
	var gb: StringName = _gang_of.get(b, &"")
	if ga != &"" and gb != &"":
		if ga == gb:
			value += SAME_GANG_AFFINITY
		elif gb in _rivals.get(ga, []):
			value += RIVAL_GANG_AFFINITY
	return clampi(value, -LIMIT, LIMIT)


## How much a respects b (and b respects a), -100 to 100. Well-known NPCs are respected by default.
func respect(a: StringName, b: StringName) -> int:
	var k := key(a, b)
	var value: int = _seed.get(k, Vector2i.ZERO).y + _delta.get(k, Vector2i.ZERO).y
	value += (int(_reputation.get(b, 30)) - 50) / 5
	if _gang_of.get(a, &"") != &"" and _gang_of.get(a) == _gang_of.get(b, &""):
		value += SAME_GANG_RESPECT
	return clampi(value, -LIMIT, LIMIT)


func is_hidden(a: StringName, b: StringName) -> bool:
	return _hidden.has(key(a, b))


func change(a: StringName, b: StringName, affinity_change: int, respect_change: int) -> void:
	var k := key(a, b)
	version += 1
	var d: Vector2i = _delta.get(k, Vector2i.ZERO) + Vector2i(affinity_change, respect_change)
	d = d.clamp(Vector2i(-LIMIT * 2, -LIMIT * 2), Vector2i(LIMIT * 2, LIMIT * 2))
	if d == Vector2i.ZERO:
		_delta.erase(k)
	else:
		_delta[k] = d


## Only what changed in play: {"a|b": [affinity, respect]}.
func to_save() -> Dictionary:
	var out := {}
	for k in _delta:
		out[k] = [_delta[k].x, _delta[k].y]
	return out


func load_save(data: Dictionary) -> void:
	_delta.clear()
	for k in data:
		var v: Array = data[k]
		_delta[String(k)] = Vector2i(int(v[0]), int(v[1]))
