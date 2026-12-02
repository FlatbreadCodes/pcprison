extends SceneTree
## Test only: sight checks on the real map with real raycasts.
## Hosts a world, freezes one NPC (Kevin) at a test spot, and asks the awareness
## module whether he can see a player at various places.

var t := 0.0
var step := 0
var director
var aw
var kevin
var door
var results := []

func _initialize() -> void:
	change_scene_to_file("res://scenes/main/main.tscn")

func _probe(label: String, pos: Vector3, sprint: bool, expect: bool) -> void:
	var space: PhysicsDirectSpaceState3D = director.world.get_world_3d().direct_space_state
	var seen: bool = aw._sees(kevin, pos, sprint, space)
	results.append([label, seen, expect])
	print("%-58s seen=%-5s expected=%-5s %s" % [label, seen, expect, "PASS" if seen == expect else "FAIL"])

func _process(delta: float) -> bool:
	t += delta
	if director == null:
		var level := root.get_node_or_null("Main/Level")
		if level and level.get_child_count() and t > 2.0:
			director = level.get_child(0).get_node("Simulation/NpcDirector")
			aw = director._awareness
			door = director.entrance_door
			kevin = director.mind_by_id(&"kevin")
			# Freeze the director so Kevin stays where the test puts him.
			director.clock.minute_passed.disconnect(director._on_minute)
			director.set_physics_process(false)
			kevin.position = Vector3(0, 0, -17.5)   # in the day room, near the entrance
			kevin.yaw = PI                          # facing south, towards the doorway
			kevin.seated = false
			kevin.activity = &"dayroom"
			kevin.path = PackedVector3Array()
			kevin.needs_path = false
		return false
	match step:
		0:
			print("Kevin at (0, -17.5), facing the entrance doorway. Door open: ", door.open)
			_probe("1. player in the yard, straight through the open doorway", Vector3(0, 0, -11.5), false, true)
			_probe("3. player in the yard behind the solid wall", Vector3(-4.5, 0, -12.6), false, false)
			_probe("4a. player walking up behind Kevin (4 m)", Vector3(0, 0, -21.5), false, false)
			_probe("4b. player sprinting behind Kevin (4 m): heard", Vector3(0, 0, -21.5), true, true)
			_probe("4c. player right behind Kevin (1.3 m)", Vector3(0, 0, -18.8), false, true)
			_probe("5. player in view but out of range (7.6 m)", Vector3(0, 0, -9.9), false, false)
			door.set_open(false)
			step = 1
			t = 0.0
		1:
			if t > 2.0:  # let the door slide shut and physics catch up
				print("Door open: ", door.open)
				_probe("2. same spot in the yard, behind the shut door", Vector3(0, 0, -11.5), false, false)
				_probe("2b. sprinting there behind the shut door", Vector3(0, 0, -11.5), true, false)
				door.set_open(true)
				step = 2
				t = 0.0
		2:
			if t > 2.0:
				_probe("2c. door open again: visible again", Vector3(0, 0, -11.5), false, true)
				# Information only: through cell bars (one ray; thin bars can block it).
				kevin.position = Vector3(-9.0, 0, -24.0)
				kevin.yaw = PI
				var space: PhysicsDirectSpaceState3D = director.world.get_world_3d().direct_space_state
				var hits := 0
				for i in 9:
					if aw._sees(kevin, Vector3(-10.4 + i * 0.35, 0, -20.0), false, space):
						hits += 1
				print("6. from inside cell C1 through the bars: player seen from %d of 9 corridor spots" % hits)
				var fails := results.filter(func(r): return r[1] != r[2]).size()
				print("SIGHT TESTS: %d of %d passed" % [results.size() - fails, results.size()])
				return true
	return false
