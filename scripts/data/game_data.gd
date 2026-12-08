extends RefCounted
## The fixed starting data every server and client share, plus a fingerprint of
## it. The fingerprint is checked when a player joins, so a client with
## different starting data (an older or edited build) can't join.

const ROSTER: Roster = preload("res://data/roster/starting_roster.tres")
const SCHEDULE: Schedule = preload("res://data/schedule/standard_day.tres")
const ItemDB := preload("res://scripts/items/item_db.gd")
const LootTables := preload("res://scripts/raid/loot_tables.gd")

static var _fingerprint := ""


static func fingerprint() -> String:
	if _fingerprint == "":
		var parts := PackedStringArray()
		for resource: Resource in [ROSTER, SCHEDULE]:
			parts.append(_describe(resource))
		parts.append(ItemDB.raw_text())   # the item definitions (Milestone 8)
		parts.append(LootTables.raw_text())   # raid loot tables (Milestone 9)
		_fingerprint = "\n".join(parts).sha256_text().left(16)
	return _fingerprint


## Every stored property of a resource (and the resources inside it), in a fixed order.
static func _describe(value: Variant) -> String:
	if value is Resource:
		var fields := PackedStringArray()
		for prop in value.get_property_list():
			if prop.usage & PROPERTY_USAGE_STORAGE and prop.name not in ["script", "resource_path", "resource_name", "resource_local_to_scene", "resource_scene_unique_id"]:
				fields.append("%s=%s" % [prop.name, _describe(value.get(prop.name))])
		return "{" + ",".join(fields) + "}"
	if value is Array:
		var items := PackedStringArray()
		for item in value:
			items.append(_describe(item))
		return "[" + ",".join(items) + "]"
	return var_to_str(value)
