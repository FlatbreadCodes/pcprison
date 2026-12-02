extends RefCounted
## ItemDB: the item definitions (what an item *is*), read from data/items/items.json.
##
## Definitions are separate from item stacks (what a player *has*). A stack is a
## small dictionary {"uid", "def", "qty"} kept in a container (inventory.gd); it
## refers to its definition by id. Every stack's uid is made by the server
## (new_uid below) and is never chosen or changed by a client.
##
## The same file also sets the backpack and stash sizes and the test-supply bundle,
## so they are data, not numbers spread through the code. It is part of the data
## fingerprint (game_data.gd), so a client with a different file can't join.

const PATH := "res://data/items/items.json"

static var _loaded := false
static var _defs := {}            # id -> definition Dictionary
static var _order: Array = []     # ids in file order
static var _config := {}
static var _raw := ""
static var _uid_counter := 0


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_raw = FileAccess.get_file_as_string(PATH)
	var parsed: Variant = JSON.parse_string(_raw)
	if not (parsed is Dictionary):
		push_error("[Items] %s is missing or not valid JSON." % PATH)
		return
	_config = parsed
	for raw: Variant in _config.get("items", []):
		var def := _clean(raw)
		if def.is_empty():
			continue
		if _defs.has(def.id):
			push_error("[Items] Item id '%s' is defined twice; the second is ignored." % def.id)
			continue
		_defs[def.id] = def
		_order.append(def.id)


## Fills in and checks one definition. Returns {} (with an error) if it's unusable.
static func _clean(raw: Variant) -> Dictionary:
	if not (raw is Dictionary) or typeof(raw.get("id")) != TYPE_STRING or raw.id == "":
		push_error("[Items] An item definition has no id: %s" % str(raw))
		return {}
	var icon: Dictionary = raw.get("icon", {}) if raw.get("icon") is Dictionary else {}
	return {
		"id": raw.id,
		"name": str(raw.get("name", raw.id)),
		"description": str(raw.get("description", "")),
		"category": str(raw.get("category", "material")),
		"icon_glyph": str(icon.get("glyph", str(raw.id).left(2).to_upper())).left(3),
		"icon_color": Color.from_string(str(icon.get("color", "#888888")), Color(0.5, 0.5, 0.5)),
		"icon_path": str(icon.get("path", "")),   # optional texture; the glyph is the placeholder
		"max_stack": maxi(1, int(raw.get("max_stack", 1))),
		"slots": clampi(int(raw.get("slots", 1)), 1, 4),
		"stashable": bool(raw.get("stashable", true)),
		"tradeable": bool(raw.get("tradeable", true)),
	}


## The text the data fingerprint includes (the whole file).
static func raw_text() -> String:
	_ensure()
	return _raw


static func has(id: String) -> bool:
	_ensure()
	return _defs.has(id)


## A definition, or {} for an unknown id.
static func def(id: String) -> Dictionary:
	_ensure()
	return _defs.get(id, {})


static func ids() -> Array:
	_ensure()
	return _order.duplicate()


static func category_name(category: String) -> String:
	_ensure()
	return str(_config.get("categories", {}).get(category, category.capitalize()))


static func backpack_slots() -> int:
	_ensure()
	return clampi(int(_config.get("backpack_slots", 12)), 1, 60)


static func stash_slots() -> int:
	_ensure()
	return clampi(int(_config.get("stash_slots", 24)), 1, 120)


## [[id, qty], ...] handed out by the test supply shelf.
static func test_supplies() -> Array:
	_ensure()
	var out: Array = []
	for entry: Variant in _config.get("test_supplies", []):
		if entry is Array and entry.size() == 2 and has(str(entry[0])):
			out.append([str(entry[0]), maxi(1, int(entry[1]))])
	return out


## Server: a new, unique stack id. Random enough that two servers (or two runs of
## one) never make the same one: milliseconds since 1970, a counter, and 48 random bits.
static func new_uid() -> String:
	_uid_counter += 1
	var ms := int(Time.get_unix_time_from_system() * 1000.0)
	return "it-%x-%x-%s" % [ms, _uid_counter, Crypto.new().generate_random_bytes(6).hex_encode()]


## A uid as the server makes them (clients' strings are checked against this).
static func is_uid(value: Variant) -> bool:
	return typeof(value) == TYPE_STRING and value.begins_with("it-") and value.length() <= 48
