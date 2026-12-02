extends RefCounted
## StashStore: where cell stashes are kept. Server only.
##
## A cell stash belongs to one player *in one prison* (world), so it is part of that
## world's saved data, not the player's profile: one small crash-safe JSON file per
## player, next to the world's save:
##   user://saves/<world>.stashes/<identity>.json
## (Kept apart from <world>.json so a stash change is saved at once, in its own small
## file, instead of rewriting the whole world save.) Another world has its own folder,
## so stashes never leak between prisons; only the owner's identity names the file.
##
## Only a server holding that player's lease (leases.gd) writes it. Like profiles and
## world saves: a damaged file or one from a newer game is never overwritten.
##
## Layout (stash_version 1):
##   {"stash_version": 1, "identity": "...", "world": "...", "rev": 7, "lease_epoch": 3,
##    "saved_at_unix": 0, "stash": <container, see inventory.gd>}
## "rev" goes up by one with every write; the transfer journal uses it to tell whether
## a write already happened (inventory_journal.gd).

const SafeJson := preload("res://scripts/persistence/safe_json.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const ItemDB := preload("res://scripts/items/item_db.gd")

const STASH_VERSION := 1

enum Load { NEW, OK, UNUSABLE }


static func folder_for(world: String) -> String:
	return "user://saves/%s.stashes" % world.validate_filename()


static func path_for(world: String, identity: String) -> String:
	return "%s/%s.json" % [folder_for(world), identity.validate_filename()]


static func fresh(world: String, identity: String) -> Dictionary:
	return {"stash_version": STASH_VERSION, "identity": identity, "world": world, "rev": 0, "lease_epoch": 0,
			"stash": Inventory.make(ItemDB.stash_slots())}


## Returns {"result": Load, "data": Dictionary, "message": String}.
static func load_stash(world: String, identity: String) -> Dictionary:
	var file := SafeJson.read(path_for(world, identity))
	match file.status:
		SafeJson.Status.MISSING:
			return {"result": Load.NEW, "data": fresh(world, identity), "message": ""}
		SafeJson.Status.DAMAGED:
			return {"result": Load.UNUSABLE, "data": {}, "message": "stash file can't be read (%s)" % file.error}
	var data: Dictionary = file.data
	if str(data.get("identity", "")) != identity or str(data.get("world", "")) != world:
		return {"result": Load.UNUSABLE, "data": {}, "message": "stash file belongs to %s in %s" % [str(data.get("identity", "?")), str(data.get("world", "?"))]}
	if int(data.get("stash_version", 0)) > STASH_VERSION:
		return {"result": Load.UNUSABLE, "data": {}, "message": "stash is version %s, newer than this game's %d" % [str(data.get("stash_version")), STASH_VERSION]}
	var problem := Inventory.check(data.get("stash"), false)
	if problem != "":
		return {"result": Load.UNUSABLE, "data": {}, "message": "stash contents are invalid (%s)" % problem}
	data.rev = int(data.get("rev", 0))
	Inventory.normalise(data.stash)
	Inventory.ensure_size(data.stash, ItemDB.stash_slots())
	return {"result": Load.OK, "data": data, "message": ""}


static func save_stash(world: String, identity: String, data: Dictionary) -> Error:
	data["stash_version"] = STASH_VERSION
	data["saved_at_unix"] = int(Time.get_unix_time_from_system())
	return SafeJson.write(path_for(world, identity), data)
