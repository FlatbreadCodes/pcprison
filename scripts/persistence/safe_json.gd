extends RefCounted
## SafeJson: crash-safe reading and writing of one JSON file. Server only.
## Used by world saves (world_save.gd) and player profiles (profile_store.gd).
##
## Writing never leaves a half-written file in place of a good one:
##   1. the new data is written to <file>.tmp,
##   2. the current file (if any) is renamed to <file>.bak,
##   3. <file>.tmp is renamed to <file>, then the .bak is removed.
## If the game stops between 2 and 3, <file> is missing but <file>.bak holds the
## last good data, and read() falls back to it.

enum Status { OK, OK_FROM_BACKUP, MISSING, DAMAGED }

const CrashPoints := preload("res://scripts/persistence/crash_points.gd")


## Writes `data` as JSON. Returns OK or the error.
static func write(path: String, data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var tmp := path + ".tmp"
	var bak := path + ".bak"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	file.close()
	CrashPoints.at("write_after_tmp:" + path.get_base_dir().get_file())
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		DirAccess.rename_absolute(path, bak)
		CrashPoints.at("write_after_bak:" + path.get_base_dir().get_file())
	var err := DirAccess.rename_absolute(tmp, path)
	if err == OK and FileAccess.file_exists(bak):
		DirAccess.remove_absolute(bak)
	return err


## Reads the file (or its .bak if the file is missing or unreadable).
## Returns {"status": Status, "data": Dictionary, "path": the file actually read, "error": String}.
## DAMAGED means a file exists but neither it nor its backup is a JSON object:
## the caller must not treat that as "no data" (and must never overwrite it).
static func read(path: String) -> Dictionary:
	var problems := PackedStringArray()
	var any_file := false
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		any_file = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(candidate))
		if parsed is Dictionary:
			var status := Status.OK if candidate == path else Status.OK_FROM_BACKUP
			return {"status": status, "data": parsed, "path": candidate, "error": ""}
		problems.append("%s is not valid JSON" % candidate.get_file())
	if not any_file:
		return {"status": Status.MISSING, "data": {}, "path": path, "error": ""}
	return {"status": Status.DAMAGED, "data": {}, "path": path, "error": ", ".join(problems)}


## Copies a file to `to` (making the folder). Returns OK or the error.
static func copy(from: String, to: String) -> Error:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	return DirAccess.copy_absolute(from, to)


## A sortable timestamp for backup names, e.g. "20261202-131500".
static func stamp() -> String:
	var t := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d-%02d%02d%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
