extends SceneTree
## Test driver (not part of the game): loads the real main scene (which hosts,
## joins or serves from its own command line) and logs prison time plus NPCs.
## Server: the director's view of every mind. Client: the NPC bodies it can see.
## Extra args: --every=SECONDS  --quitat=SECONDS  --tag=X  --npcs=1 (print full list)

var t := 0.0
var next_log := 0.5
var every := 5.0
var quit_at := 30.0
var tag := "?"
var full := true

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--every="): every = float(a.substr(8))
		elif a.begins_with("--quitat="): quit_at = float(a.substr(9))
		elif a.begins_with("--tag="): tag = a.substr(6)
		elif a.begins_with("--npcs="): full = a.substr(7) == "1"
	change_scene_to_file("res://scenes/main/main.tscn")

func _process(delta: float) -> bool:
	t += delta
	if t >= next_log:
		next_log += every
		_log()
	if t >= quit_at:
		root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
		return true
	return false

func _log() -> void:
	var clock := get_first_node_in_group("game_clock")
	if clock == null:
		print("[%s t=%5.1f] (no world)" % [tag, t])
		return
	var block: ScheduleBlock = preload("res://scripts/data/game_data.gd").SCHEDULE.block_at(clock.minute_of_day())
	var bodies := get_nodes_in_group("npcs")
	print("[%s t=%5.1f] Day %d %s %-18s bodies=%d players=%d" % [tag, t, clock.day(), clock.time_text(), block.label, bodies.size(), get_nodes_in_group("players").size()])
	if not full:
		var director = _director()
		if director and get_multiplayer().is_server():
			var parts := []
			for m in director.minds:
				parts.append("%s:%s%s" % [m.id, m.activity, "" if m.present else "(off)"])
			print("    ", " ".join(parts))
		return
	var director = _director()
	if director and get_multiplayer().is_server():
		for line in director.describe():
			print("    S ", line)
	else:
		var lines := []
		for b in bodies:
			lines.append("    C %-9s %-14s %-6s (%.1f, %.1f)%s" % [b.npc_id, b.activity, b.pose, b.global_position.x, b.global_position.z, "" if b.present else " [hidden]"])
		lines.sort()
		for l in lines:
			print(l)

func _director():
	var level := root.get_node_or_null("Main/Level")
	if level == null or level.get_child_count() == 0:
		return null
	return level.get_child(0).get_node_or_null("Simulation/NpcDirector")
