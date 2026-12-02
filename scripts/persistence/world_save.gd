extends RefCounted
## WorldSave: reads and writes a server's world state. Server only.
##
## One JSON file per world, in the user data folder:
##   user://saves/<world name>.json
## (On Windows: %APPDATA%\Godot\app_userdata\The Yard\saves\.)
##
## Writing is crash-safe: the new save is written to a temporary file first,
## the old save is kept as .bak until the new one is in place, and loading
## falls back to the .bak if the main file is missing or damaged.

const FORMAT := 1
const FOLDER := "user://saves"


static func path_for(world_name: String) -> String:
	return "%s/%s.json" % [FOLDER, world_name.validate_filename()]


static func exists(world_name: String) -> bool:
	var path := path_for(world_name)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")


static func write(world_name: String, data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var path := path_for(world_name)
	var tmp := path + ".tmp"
	var bak := path + ".bak"
	data["format"] = FORMAT
	data["saved_at_unix"] = int(Time.get_unix_time_from_system())
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		DirAccess.rename_absolute(path, bak)
	var err := DirAccess.rename_absolute(tmp, path)
	if err == OK and FileAccess.file_exists(bak):
		DirAccess.remove_absolute(bak)
	return err


## The saved world, or an empty Dictionary if there is none (or it can't be read).
static func read(world_name: String) -> Dictionary:
	var path := path_for(world_name)
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(candidate))
		if parsed is Dictionary and int(parsed.get("format", 0)) == FORMAT:
			return parsed
		push_warning("World save %s is damaged or from another format; skipping it." % candidate)
	return {}


## Deletes a world's save so the next start is fresh.
static func erase(world_name: String) -> void:
	var path := path_for(world_name)
	for candidate in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(candidate)
