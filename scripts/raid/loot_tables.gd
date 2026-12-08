extends RefCounted
## LootTables: what raid containers and floor spots can hold (Milestone 9), read from
## data/raids/loot_tables.json. Server rolls; clients only use the container names.
##
## A table:   {"rolls": [min, max], "empty": 0..1, "entries": [[item id, weight, [min qty, max qty]], ...]}
##   roll() first decides (with chance "empty") whether the spot holds nothing, then
##   picks "rolls" entries by weight, each with a quantity in its range.
## A container kind: {"name", "slots", "search_seconds"}.
##
## Rolls use a RandomNumberGenerator the caller seeds, so the same seed always gives
## the same loot (tests use --loot-seed). The file is checked when it's first read
## (problems() lists what's wrong); a server refuses to start with a bad file, as with
## a damaged world save. It's part of the data fingerprint (game_data.gd).

const ItemDB := preload("res://scripts/items/item_db.gd")

const PATH := "res://data/raids/loot_tables.json"

static var _loaded := false
static var _raw := ""
static var _tables := {}
static var _containers := {}
static var _problems := PackedStringArray()


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_raw = FileAccess.get_file_as_string(PATH)
	var parsed: Variant = JSON.parse_string(_raw)
	if not (parsed is Dictionary):
		_problems.append("%s is missing or not valid JSON" % PATH)
		return
	var containers: Variant = parsed.get("containers")
	if containers is Dictionary:
		for kind: String in containers:
			var c: Variant = containers[kind]
			if not (c is Dictionary) or int(c.get("slots", 0)) < 2 or float(c.get("search_seconds", -1)) < 0.0:
				_problems.append("container '%s' needs slots (2 or more) and search_seconds" % kind)
				continue
			_containers[kind] = {"name": str(c.get("name", kind.capitalize())), "slots": clampi(int(c.slots), 2, 24),
					"search_seconds": clampf(float(c.search_seconds), 0.0, 10.0)}
	else:
		_problems.append("no 'containers' section")
	var tables: Variant = parsed.get("tables")
	if not (tables is Dictionary):
		_problems.append("no 'tables' section")
		return
	for name: String in tables:
		var problem := _check_table(tables[name])
		if problem != "":
			_problems.append("table '%s': %s" % [name, problem])
		else:
			_tables[name] = tables[name]


static func _check_table(t: Variant) -> String:
	if not (t is Dictionary):
		return "not an object"
	var rolls: Variant = t.get("rolls")
	if not (rolls is Array) or rolls.size() != 2 or int(rolls[0]) < 1 or int(rolls[1]) < int(rolls[0]):
		return "'rolls' must be [min, max] with 1 <= min <= max"
	var empty := float(t.get("empty", 0.0))
	if empty < 0.0 or empty > 1.0:
		return "'empty' must be between 0 and 1"
	var entries: Variant = t.get("entries")
	if not (entries is Array) or entries.is_empty():
		return "no entries"
	for e: Variant in entries:
		if not (e is Array) or e.size() != 3 or typeof(e[0]) != TYPE_STRING or not (e[2] is Array) or e[2].size() != 2:
			return "an entry isn't [item id, weight, [min, max]]: %s" % str(e)
		if not ItemDB.has(e[0]):
			return "unknown item '%s' (not in items.json)" % e[0]
		if float(e[1]) <= 0.0:
			return "item '%s' has weight %s (must be above 0)" % [e[0], str(e[1])]
		var lo := int(e[2][0])
		var hi := int(e[2][1])
		if lo < 1 or hi < lo or hi > int(ItemDB.def(e[0]).max_stack):
			return "item '%s' quantity [%d, %d] must be within 1..%d (its stack limit)" % [e[0], lo, hi, int(ItemDB.def(e[0]).max_stack)]
	return ""


## What's wrong with the file ("" = nothing). A server must not start if this isn't "".
static func problems() -> String:
	_ensure()
	return "; ".join(_problems)


## The whole file, for the data fingerprint.
static func raw_text() -> String:
	_ensure()
	return _raw


static func has_table(name: String) -> bool:
	_ensure()
	return _tables.has(name)


static func has_container(kind: String) -> bool:
	_ensure()
	return _containers.has(kind)


## {"name", "slots", "search_seconds"} for a container kind, or {}.
static func container(kind: String) -> Dictionary:
	_ensure()
	return _containers.get(kind, {})


## Server: what one spot holds: [[item id, qty], ...] (empty if it rolled nothing).
static func roll(table: String, rng: RandomNumberGenerator) -> Array:
	_ensure()
	var t: Dictionary = _tables.get(table, {})
	if t.is_empty():
		return []
	if rng.randf() < float(t.get("empty", 0.0)):
		return []
	var entries: Array = t.entries
	var total := 0.0
	for e: Array in entries:
		total += float(e[1])
	var out: Array = []
	for i in rng.randi_range(int(t.rolls[0]), int(t.rolls[1])):
		var pick := rng.randf() * total
		var chosen: Array = entries[entries.size() - 1]   # (rounding can leave a tiny remainder)
		for e: Array in entries:
			pick -= float(e[1])
			if pick <= 0.0:
				chosen = e
				break
		out.append([chosen[0], rng.randi_range(int(chosen[2][0]), int(chosen[2][1]))])
	return out
