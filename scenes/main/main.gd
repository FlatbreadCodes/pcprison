extends Node
## Main: the root of the game. Shows the menu, starts sessions, and holds the level.
##
## The server puts the world scene into $Level. $LevelSpawner (a MultiplayerSpawner)
## then creates the same world on every client, including clients that join later.

const LootTables := preload("res://scripts/raid/loot_tables.gd")
const WORLD_SCENE := preload("res://scenes/world/test_yard.tscn")
const CrashPoints := preload("res://scripts/persistence/crash_points.gd")
const WorldLock := preload("res://scripts/persistence/world_lock.gd")

## Server world options from the command line (see _apply_command_line).
var _world_options := {"save_name": "default", "fresh_world": false, "debug_speed": 1.0, "start_time": "", "instance_capacity": 0, "max_instances": 0, "raid_reconnect_seconds": 0.0, "loot_seed": -1}

@onready var level: Node3D = $Level
@onready var menu: Control = $UI/MainMenu
@onready var hud: Control = $UI/Hud


func _ready() -> void:
	Network.joined_server.connect(_on_joined_server)
	Network.session_ended.connect(_on_session_ended)
	menu.host_requested.connect(_on_host_requested)
	menu.join_requested.connect(_on_join_requested)
	hud.leave_requested.connect(func() -> void: Network.leave_game("You left the session."))
	_show_menu("")
	_apply_command_line()


func _notification(what: int) -> void:
	# Closing the window: end the session first, so other players are told cleanly.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Network.leave_game("Game closed.")


func _on_host_requested(port: int) -> void:
	_start_server(port, false)


func _on_join_requested(address: String, port: int) -> void:
	var err := Network.join_game(address, port)
	if err != OK:
		menu.show_status("Could not start connecting (%s)." % error_string(err), true)
		return
	menu.show_status("Connecting to %s:%d..." % [address, port], false)
	menu.set_busy(true)


func _start_server(port: int, dedicated: bool) -> void:
	# The raid loot tables must be valid before any raid can be made (Milestone 9).
	var loot_problem := LootTables.problems()
	if loot_problem != "":
		var bad := "Can't start a server: the raid loot tables (%s) are invalid: %s." % [LootTables.PATH, loot_problem]
		push_error("[Loot] " + bad)
		print("[Loot] REFUSED: " + bad)
		if dedicated:
			get_tree().quit.call_deferred(1)
		else:
			menu.show_status(bad, true)
		return
	# Only one server at a time may run a world (world_lock.gd), host or dedicated alike.
	var locked := WorldLock.acquire(_world_options.save_name, "dedicated" if dedicated else "host", port)
	if not locked.ok:
		var why := "Can't start world '%s': %s." % [_world_options.save_name, locked.reason]
		push_error("[World] " + why)
		print("[World] REFUSED: " + why)
		if dedicated:
			get_tree().quit.call_deferred(1)
		else:
			menu.show_status(why, true)
		return
	Network.world_name = _world_options.save_name
	var err := Network.host_game(port, dedicated)
	if err != OK:
		WorldLock.release()
		var msg := "Could not host on port %d (%s). Is another server already using it?" % [port, error_string(err)]
		menu.show_status(msg, true)
		push_error(msg)
		return
	_clear_level()
	Network.world_name = _world_options.save_name
	var world := WORLD_SCENE.instantiate()
	for option in _world_options:
		world.set(option, _world_options[option])
	level.add_child(world)
	if dedicated:
		menu.hide()
		hud.hide()
		Engine.max_fps = 60  # A dedicated server has nothing to draw; don't spin the CPU.
	else:
		_show_game("Hosting on port %d" % port)


func _on_joined_server() -> void:
	_show_game("Connected")


func _on_session_ended(reason: String) -> void:
	_clear_level()   # (the world saves as it's removed)
	WorldLock.release()
	_show_menu(reason)


func _exit_tree() -> void:
	# Quitting (a dedicated server's normal stop): the world has saved by now (its nodes
	# leave the tree before this one).
	WorldLock.release()


func _show_game(role: String) -> void:
	menu.hide()
	hud.role_text = role
	hud.show()


func _show_menu(message: String) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.hide()
	menu.show()
	menu.set_busy(false)
	menu.show_status(message, message != "")


func _clear_level() -> void:
	for child in level.get_children():
		level.remove_child(child)
		child.queue_free()


## Optional launch arguments, handy for testing (see README.md):
##   --server          run a dedicated server (no player). Also used when the game runs headless.
##   --host            host and play straight away
##   --join=ADDRESS    join straight away
##   --port=NUMBER     port to host on or join (default 7777)
##   --name=NAME       your player name
##   --role=ROLE       inmate (default) or officer
##   --player=PROFILE  which local player profile (and so identity) to use; give each window on one PC its own
##   --world=NAME      which saved world a server loads and saves (default "default")
##   --fresh           start that world over from the starting population
##   --timescale=N     testing only: run prison time N times faster than normal
##   --start=HH:MM     testing only: a fresh world starts at this time on Day 1 (default 06:00)
##   --instance-capacity=N  testing only: players per scavenging instance (default 20), to try "full" with few players
##   --max-instances=N      how many scavenging instances may run at once (default 8)
##   --lease-seconds=N      testing only: how long a player's lease lasts without renewal (default 60)
##   --test-crash-at=POINT  testing only: stop the server process dead at a point in an inventory save (crash_points.gd)
func _apply_command_line() -> void:
	var args := {}
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts: PackedStringArray = arg.substr(2).split("=", true, 1)
			args[parts[0]] = parts[1] if parts.size() > 1 else ""
	var port := int(args.get("port", Network.DEFAULT_PORT))
	if args.has("name"):
		Network.player_name = Network.clean_name(args["name"])
		menu.set_player_name(Network.player_name)
	if args.get("player", "") != "":
		Network.player_profile = Network.clean_name(args["player"]).replace(" ", "_")
	if args.get("role", "") in Network.ROLES:
		Network.player_role = args["role"]
		menu.set_role(Network.player_role)
	if args.has("world") and args["world"] != "":
		_world_options.save_name = args["world"]
	_world_options.fresh_world = args.has("fresh")
	_world_options.debug_speed = maxf(1.0, float(args.get("timescale", 1.0)))
	_world_options.start_time = str(args.get("start", ""))
	_world_options.instance_capacity = maxi(0, int(args.get("instance-capacity", 0)))
	_world_options.max_instances = maxi(0, int(args.get("max-instances", 0)))
	_world_options.raid_reconnect_seconds = maxf(0.0, float(args.get("raid-reconnect-seconds", 0)))
	_world_options.loot_seed = int(args.get("loot-seed", -1))
	if float(args.get("lease-seconds", 0)) > 0:
		Profiles.set_lease_seconds(maxf(3.0, float(args["lease-seconds"])))
	if args.get("test-crash-at", "") != "":
		CrashPoints.armed = args["test-crash-at"]
		print("[TEST] Armed: this server will stop dead at %s." % CrashPoints.armed)
	var headless := DisplayServer.get_name() == "headless"
	if args.has("join"):
		var address: String = args["join"] if args["join"] != "" else "127.0.0.1"
		menu.set_address(address, port)
		_on_join_requested(address, port)
	elif args.has("host"):
		_start_server(port, false)
	elif args.has("server") or headless:
		_start_server(port, true)
