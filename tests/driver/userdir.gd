extends SceneTree
## Prints Godot's user-data folder for this project (where saves and profiles live).
##     godot --headless --path . -s res://tests/driver/userdir.gd
func _initialize() -> void:
	print("USERDIR=", OS.get_user_data_dir())
	quit()
