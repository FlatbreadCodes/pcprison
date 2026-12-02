extends RefCounted
## WorldSave: reads and writes a server's world state. Server only.
##
## One JSON file per world, in the user data folder:
##   user://saves/<world name>.json
## (On Windows: %APPDATA%\Godot\app_userdata\The Yard\saves\.)
## A world save holds what belongs to *this prison*: the clock, the NPCs, their
## relationships and memories, duties, reports and discipline. What belongs to a
## *player* everywhere lives in their profile (profile_store.gd), never here.
##
## Writing is crash-safe (safe_json.gd): a new save never replaces a good one
## until it's complete, and loading falls back to the .bak copy.
##
## Versions. Every save records `save_version` (the layout of the data, below)
## and `format` (the file envelope, still 1). Saves written before Milestone 6
## have no save_version and are version 1. Loading:
##   - same version: loaded as it is;
##   - older: a copy of the file is kept as saves/backups/<name>-v<old>-<time>.json,
##     then the migrations run in order, in memory. The world saves in the new
##     version at its next save.
##   - newer (made by a newer game), damaged, or a migration that fails: the world
##     is NOT loaded and the file is left exactly as it is. The server refuses to
##     start that world and says why (npc_director.gd), so nothing can overwrite it.
##
## To change the layout: bump SAVE_VERSION, add a `_migrate_N_to_N+1` function and
## a case for it in _migrate(), add a fixture save to tests/fixtures/saves, and run the
## migration test (tests/scenarios/m6_saves.sh).

const SafeJson := preload("res://scripts/persistence/safe_json.gd")

## The file envelope (JSON object with these top-level keys). Unchanged since M2.
const FORMAT := 1
## The data layout. 1 = Milestones 2-5. 2 = Milestone 6 (versioned, sections always present).
## 3 = Milestone 8 (the "player_cells" section: which player has which cell in the player wing).
const SAVE_VERSION := 3
const FOLDER := "user://saves"
const BACKUPS := "user://saves/backups"

## Results of load_world().
enum Load { NONE, OK, MIGRATED, TOO_NEW, DAMAGED, MIGRATION_FAILED }


static func path_for(world_name: String) -> String:
	return "%s/%s.json" % [FOLDER, world_name.validate_filename()]


static func exists(world_name: String) -> bool:
	var path := path_for(world_name)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")


## Writes the world (always in the current version).
static func write(world_name: String, data: Dictionary) -> Error:
	data["format"] = FORMAT
	data["save_version"] = SAVE_VERSION
	data["saved_at_unix"] = int(Time.get_unix_time_from_system())
	return SafeJson.write(path_for(world_name), data)


## Loads a world, migrating an older save. Returns
## {"result": Load, "data": Dictionary (empty unless OK/MIGRATED), "message": String}.
static func load_world(world_name: String) -> Dictionary:
	var path := path_for(world_name)
	var file := SafeJson.read(path)
	match file.status:
		SafeJson.Status.MISSING:
			return {"result": Load.NONE, "data": {}, "message": ""}
		SafeJson.Status.DAMAGED:
			return {"result": Load.DAMAGED, "data": {}, "message": "The save %s can't be read (%s). It has been left untouched." % [path, file.error]}
	var data: Dictionary = file.data
	var note := " (from its backup copy %s)" % file.path.get_file() if file.status == SafeJson.Status.OK_FROM_BACKUP else ""
	if int(data.get("format", 0)) != FORMAT:
		return {"result": Load.DAMAGED, "data": {}, "message": "The save %s has file format %s; this game reads format %d. It has been left untouched." % [file.path, str(data.get("format")), FORMAT]}
	var version := int(data.get("save_version", 1))
	if version > SAVE_VERSION:
		return {"result": Load.TOO_NEW, "data": {}, "message": "The save %s is version %d, made by a newer game (%s); this game reads up to version %d. Update the game. The save has been left untouched." % [file.path, version, str(data.get("game_version", "?")), SAVE_VERSION]}
	if version == SAVE_VERSION:
		return {"result": Load.OK, "data": data, "message": "Loaded%s." % note}
	# Older: keep a copy first, then migrate in memory.
	var backup := "%s/%s-v%d-%s.json" % [BACKUPS, world_name.validate_filename(), version, SafeJson.stamp()]
	var copied := SafeJson.copy(file.path, backup)
	if copied != OK:
		return {"result": Load.MIGRATION_FAILED, "data": {}, "message": "Couldn't keep a copy of %s before updating it (%s). It has been left untouched." % [file.path, error_string(copied)]}
	var migrated := data.duplicate(true)
	for v in range(version, SAVE_VERSION):
		var problem := _migrate(v, migrated)
		if problem != "":
			return {"result": Load.MIGRATION_FAILED, "data": {}, "message": "Updating %s from version %d failed: %s. It has been left untouched (a copy is in %s)." % [file.path, v, problem, backup]}
		migrated["save_version"] = v + 1
	var history: Array = migrated.get("migrations", [])
	history.append({"from": version, "to": SAVE_VERSION, "by_game": ProjectSettings.get_setting("application/config/version", "?"), "at_unix": int(Time.get_unix_time_from_system()), "backup": backup})
	migrated["migrations"] = history
	return {"result": Load.MIGRATED, "data": migrated, "message": "Updated from save version %d to %d%s. The original is kept in %s." % [version, SAVE_VERSION, note, backup]}


## Old name kept for anything that only wants the data: the loaded world, or {}.
## (Prefer load_world(): it says *why* there's no data.)
static func read(world_name: String) -> Dictionary:
	var loaded := load_world(world_name)
	return loaded.data


## Starting a world over (--fresh): the old save is moved into saves/backups, not
## deleted. Returns where it went, or "" if there was nothing to move.
static func archive(world_name: String) -> String:
	var path := path_for(world_name)
	var kept := ""
	# The world's cell stashes (Milestone 8) belong to it: they're archived with it.
	var stashes := "%s/%s.stashes" % [FOLDER, world_name.validate_filename()]
	if DirAccess.dir_exists_absolute(stashes):
		DirAccess.make_dir_recursive_absolute(BACKUPS)
		DirAccess.rename_absolute(stashes, "%s/%s-replaced-%s.stashes" % [BACKUPS, world_name.validate_filename(), SafeJson.stamp()])
	for candidate in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(candidate):
			var to := "%s/%s-replaced-%s.json%s" % [BACKUPS, world_name.validate_filename(), SafeJson.stamp(), candidate.trim_prefix(path)]
			DirAccess.make_dir_recursive_absolute(BACKUPS)
			if DirAccess.rename_absolute(candidate, to) == OK and kept == "":
				kept = to
	return kept


## Deletes a world's save files for good. Not used by the game itself any more
## (--fresh archives instead); kept for tools and tests.
static func erase(world_name: String) -> void:
	var path := path_for(world_name)
	for candidate in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)


# --- Migrations: version N -> N + 1, on the data in memory. Return "" or what went wrong.

static func _migrate(from_version: int, data: Dictionary) -> String:
	match from_version:
		1:
			return _migrate_1_to_2(data)
		2:
			return _migrate_2_to_3(data)
	return "there is no migration from version %d" % from_version


## Version 1 (Milestones 2-5) -> 2 (Milestone 6). Nothing was renamed: version 2
## only guarantees the sections every system reads, so later migrations can rely
## on them, and checks the parts a world can't load without.
static func _migrate_1_to_2(data: Dictionary) -> String:
	if not (data.get("npcs") is Dictionary):
		return "it has no NPC section"
	if not data.has("clock_minutes") or not (typeof(data.clock_minutes) in [TYPE_FLOAT, TYPE_INT]):
		return "it has no prison clock"
	for section in ["relationships", "officer", "reports", "discipline"]:
		if not data.has(section):
			data[section] = {}
		elif not (data[section] is Dictionary):
			return "its %s section isn't a JSON object" % section
	return ""


## Version 2 (Milestone 6) -> 3 (Milestone 8): a "player_cells" section. Players had
## no saved cells before (they got a spare bunk for one session), so it starts empty:
## each inmate player gets a cell in the new player wing the next time they join.
static func _migrate_2_to_3(data: Dictionary) -> String:
	if not data.has("player_cells"):
		data["player_cells"] = {}
	elif not (data.player_cells is Dictionary):
		return "its player_cells section isn't a JSON object"
	return ""
