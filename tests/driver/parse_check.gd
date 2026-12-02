extends SceneTree
## Test: every game script in scripts/ and scenes/ (and the tools) loads and compiles.
## Prints one line per script and "PARSE: n ok, m failed"; exits 1 on any failure.
##     godot --headless --path . -s res://tests/driver/parse_check.gd

func _initialize() -> void:
	var files: Array = []
	for folder in ["res://scripts", "res://scenes", "res://tools"]:
		_collect(folder, files)
	var failed := 0
	for path: String in files:
		var script: Script = load(path)
		var ok := script != null and script.can_instantiate()
		if not ok:
			failed += 1
		print("%s  %s" % ["ok  " if ok else "FAIL", path])
	print("PARSE: %d ok, %d failed" % [files.size() - failed, failed])
	quit(1 if failed > 0 else 0)


func _collect(folder: String, out: Array) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(folder.path_join(f))
	for d in dir.get_directories():
		_collect(folder.path_join(d), out)
