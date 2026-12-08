extends SceneTree
## Test driver (not part of the game). Loads the real main scene, lets its
## command-line handling host/join, then holds movement keys on a schedule and
## logs every player this peer can see.
## Extra user args: --walk=<action>,<from_s>,<to_s>  --jumpat=<s>  --quitat=<s>  --tag=X

const FreeSpot := preload("res://scripts/util/free_spot.gd")

var t := 0.0
var next_log := 0.0
var walks := []  # [action, from, to]
var jump_at := -1.0
var quit_at := 12.0
var tag := "?"
var jumped := false
var shots := []
var log_every := 1.0
var cam_yaw := -999.0
var teleport := Vector3.INF
var rejoin_at := -1.0
var actions := []  # [time, kind, arg]
var watch_npcs := []
var rejoined := false
var rejoin_port := 7850
var seen_peers := {}  # name -> peer id of players this game has seen (for forged requests)
var frames := 0
var ptotal := 0.0
var pmax := 0.0
var on_file := []  # [[path, cmd], ...]: run "--inv" cmd once that file exists (--onfile=PATH,cmd)
var keep_at := []  # server: [[name, where], ...] players kept at a place (--keepat=Name:shelf)
var keep_timer := 0.0
var test_spots := {}  # server: "where:name" -> grid spot index, kept for the whole run (see _test_spot)
var test_moved := {}  # server: "where:name" -> the player's spawn_position when we last placed them

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--walk="):
			var p := a.substr(7).split(",")
			walks.append([p[0], float(p[1]), float(p[2])])
		elif a.begins_with("--jumpat="): jump_at = float(a.substr(9))
		elif a.begins_with("--quitat="): quit_at = float(a.substr(9))
		elif a.begins_with("--tag="): tag = a.substr(6)
		elif a.begins_with("--logevery="): log_every = float(a.substr(11))
		elif a.begins_with("--camyaw="): cam_yaw = float(a.substr(9))
		elif a.begins_with("--rejoinat="): rejoin_at = float(a.substr(11))
		elif a.begins_with("--port="): rejoin_port = int(a.substr(7))
		elif a.begins_with("--goto=") or a.begins_with("--talk=") or a.begins_with("--choose=") or a.begins_with("--setrel=") or a.begins_with("--abuse=") or a.begins_with("--abuse2=") or a.begins_with("--addmin=") or a.begins_with("--teleportat=") or a.begins_with("--dump=") or a.begins_with("--door=") or a.begins_with("--profile=") or a.begins_with("--tp=") or a.begins_with("--tpnpc=") or a.begins_with("--do=") or a.begins_with("--yaw=") or a.begins_with("--file=") or a.begins_with("--hud=") or a.begins_with("--disc=") or a.begins_with("--act=") or a.begins_with("--actref=") or a.begins_with("--tpobs=") or a.begins_with("--discobs=") or a.begins_with("--forge=") or a.begins_with("--hudsel=") or a.begins_with("--inst=") or a.begins_with("--tpdeploy=") or a.begins_with("--tpexit=") or a.begins_with("--tpinst=") or a.begins_with("--inv=") or a.begins_with("--tpinv=") or a.begins_with("--sinv=") or a.begins_with("--raid=") or a.begins_with("--sraid=") or a.begins_with("--tpspot=") or a.begins_with("--tpext="):
			var q := a.substr(2).split("=")
			var r := q[1].split(",")
			actions.append([float(r[0]), q[0], r[1]])
		elif a.begins_with("--watch="): watch_npcs = Array(a.substr(8).split(","))
		elif a.begins_with("--keepat="): keep_at.append(a.substr(9).split(":"))
		elif a.begins_with("--onfile="): on_file.append(Array(a.substr(9).split(",", true, 1)))
		elif a.begins_with("--teleport="):
			var q := a.substr(11).split(",")
			teleport = Vector3(float(q[0]), 0.05, float(q[1]))
		elif a.begins_with("--shot="):
			var q := a.substr(7).split(",")
			shots.append([float(q[0]), q[1]])
	actions.sort_custom(func(a, b): return a[0] < b[0])
	change_scene_to_file("res://scenes/main/main.tscn")

func _process(delta: float) -> bool:
	t += delta
	if t > 5.0:
		var pt := Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		frames += 1
		ptotal += pt
		pmax = maxf(pmax, pt)
	if cam_yaw > -999.0:
		for p in get_nodes_in_group("players"):
			if p.is_local() and p.camera_rig:
				p.camera_rig.rotation.y = cam_yaw
				if teleport != Vector3.INF and t > 1.0 and get_multiplayer().is_server():
					p.global_position = teleport
					teleport = Vector3.INF
	keep_timer += delta
	if keep_at.size() and keep_timer > 0.5 and get_multiplayer().has_multiplayer_peer() and get_multiplayer().is_server():
		keep_timer = 0.0
		var shelf = get_first_node_in_group("supply_shelves")
		for k in keep_at:
			for p in get_nodes_in_group("players"):
				if p.display_name == k[0] and k[1] == "shelf" and shelf and not shelf.near(p.global_position, 1.2):
					p.global_position = shelf.use_position() + Vector3(0, 0.05, 0)
					print("[%s] TEST keep %s at the shelf" % [tag, k[0]])
				elif p.display_name == k[0] and k[1] == "deploy" and p.space == 0:
					var dp = get_first_node_in_group("deploy_points")
					if dp and p.global_position.distance_to(dp.use_position()) > 1.5:
						p.global_position = dp.use_position() + Vector3(0.6, 0.05, 0)
						print("[%s] TEST keep %s at the hatch" % [tag, k[0]])
				elif p.display_name == k[0] and k[1] == "locker":
					var cell: String = get_first_node_in_group("officer_duties").cell_of(p.identity)
					var pc = _director().player_cell(cell) if cell != "" else {}
					if not pc.is_empty():
						var lk: Vector3 = pc.locker
						var mid_z: float = (pc.box[0].z + pc.box[1].z) / 2.0
						var spot := Vector3(lk.x + 0.5, 0.05, lk.z + (0.6 if lk.z < mid_z else -0.6))
						if Vector2(spot.x - p.global_position.x, spot.z - p.global_position.z).length() > 0.5:
							p.global_position = spot
							print("[%s] TEST keep %s at the footlocker of cell %s" % [tag, k[0], cell])
	for f in on_file.duplicate():
		if FileAccess.file_exists(f[0]):
			on_file.erase(f)
			print("[%s] trigger %s -> inv %s" % [tag, f[0].get_file(), f[1]])
			actions.push_front([t, "inv", f[1]])
	while actions.size() and t >= actions[0][0]:
		var act = actions.pop_front()
		var talk = get_first_node_in_group("npc_interactions")
		var duties = get_first_node_in_group("officer_duties")
		var reports = get_first_node_in_group("incident_reports")
		match act[1]:
			"tp":  # server only: put a named player somewhere ("Name:x:z")
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						p.global_position = Vector3(float(q[1]), 0.05, float(q[2]))
						print("[%s] TEST put %s at (%s, %s): %s" % [tag, q[0], q[1], q[2], _director().place_name(p.global_position)])
			"tpnpc":  # server only: put a named player 1.4 m from an NPC ("Name:npc")
				var q = act[2].split(":")
				var npc = _director().mind_by_id(StringName(q[1]))
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						p.global_position = npc.position + Vector3(0.3, 0, 1.3)
						p.global_position.y = 0.05
				print("[%s] TEST put %s beside %s (%s, at %s)" % [tag, q[0], q[1], npc.activity, _director().place_name(npc.position)])
			"hud":  # what pressing R / L shows ("file", "log" or "" to close)
				var hud = root.find_child("Hud", true, false)
				hud._report_mode = "" if act[2] == "none" else act[2]
				if act[2] == "log": reports.request_list()
				if act[2] == "deploy": get_first_node_in_group("instance_manager").request_list()
			"tpobs":  # server: put an officer beside the NPC in their first unfiled observation ("Name")
				for p in get_nodes_in_group("players"):
					if p.display_name == act[2]:
						var obs: Array = reports._observations.get(p.identity, []).duplicate()
						obs.reverse()  # newest first
						for o in obs:
							if not o.get("filed", false) and o.keys.size() and String(o.keys[0]).begins_with("npc:"):
								var m = _director().mind_by_id(StringName(String(o.keys[0]).trim_prefix("npc:")))
								p.global_position = m.position + Vector3(0.3, 0, 1.3)
								p.global_position.y = 0.05
								print("[%s] TEST put %s beside %s (%s)" % [tag, p.display_name, m.id, o.label])
								break
			"discobs":  # officer: V on the NPC named in my first observation
				var disc = get_first_node_in_group("discipline")
				var done := false
				for i in range(reports.my_observations.size() - 1, -1, -1):  # newest first
					var label: String = reports.my_observations[i].label
					for b in get_nodes_in_group("npcs"):
						if not done and b.def and label.ends_with(b.def.display_name()):
							disc.panel = {}
							disc.open_panel({"npc": String(b.npc_id)})
							print("[%s] V on %s (from observation \"%s\")" % [tag, b.npc_id, label])
							done = true
			"disc":  # officer: V on someone ("npc:id" or "player:Name")
				var disc = get_first_node_in_group("discipline")
				var q = act[2].split(":")
				disc.panel = {}
				if q[0] == "npc":
					disc.open_panel({"npc": q[1]})
				else:
					for p in get_nodes_in_group("players"):
						if p.display_name == q[1]:
							disc.open_panel({"player": int(str(p.name))})
				print("[%s] V on %s" % [tag, act[2]])
			"act":  # officer: pick incident N, then an action ("N:warning" or "N:writeup:category")
				var disc = get_first_node_in_group("discipline")
				var q = act[2].split(":")
				var incidents: Array = disc.panel.get("incidents", [])
				print("[%s] PANEL %s" % [tag, JSON.stringify(disc.panel)])
				var n: int = incidents.size() if q[0] == "last" else int(q[0])
				if n >= 1 and n <= incidents.size():
					var inc = incidents[n - 1]
					print("[%s] act on %s (%s): %s %s" % [tag, inc.ref, inc.label, q[1], q[2] if q.size() > 2 else ""])
					disc.act(inc.ref, q[1], q[2] if q.size() > 2 else "")
				else:
					print("[%s] act: no incident %s in the panel" % [tag, q[0]])
			"actref":  # TEST ONLY, forged: act on a raw reference ("ref:action:category")
				var disc = get_first_node_in_group("discipline")
				var q = act[2].split(":")
				print("[%s] FORGED act %s %s %s on %s" % [tag, q[0], q[1], q[2] if q.size() > 2 else "", JSON.stringify(disc.panel.get("target", {}))])
				disc._request_act.rpc_id(1, disc.panel.get("target", {}), q[0], q[1], q[2] if q.size() > 2 else "")
			"forge":  # TEST ONLY: requests a cheating inmate might send
				var disc = get_first_node_in_group("discipline")
				match act[2]:
					"act":
						print("[%s] FORGED inmate discipline request on kevin" % tag); disc._request_act.rpc_id(1, {"npc": "kevin"}, "r1", "warning", "")
					"panel":
						print("[%s] FORGED inmate panel request on kevin" % tag); disc._request_panel.rpc_id(1, {"npc": "kevin"})
					"badtarget":
						print("[%s] FORGED panel on a made-up player" % tag); disc._request_panel.rpc_id(1, {"player": 424242})
					"ack":
						print("[%s] A -> acknowledge" % tag); disc.acknowledge()
					"talkkevin":  # from inside an instance: try to talk to a hub NPC
						print("[%s] FORGED talk to kevin" % tag); get_first_node_in_group("npc_interactions")._request_talk.rpc_id(1, &"kevin")
					"door":
						print("[%s] FORGED door toggle" % tag); get_first_node_in_group("doors")._request_toggle.rpc_id(1)
					"count":
						print("[%s] FORGED count" % tag); get_first_node_in_group("officer_duties")._request_count.rpc_id(1)
					_:
						if act[2].begins_with("disc:"):  # discipline panel on a player seen earlier (maybe now in another space)
							var who: String = act[2].substr(5)
							print("[%s] FORGED discipline panel on %s (peer %s)" % [tag, who, str(seen_peers.get(who, 0))])
							disc._request_panel.rpc_id(1, {"player": int(seen_peers.get(who, 0))})
						elif act[2].begins_with("joinrun:"):  # join a run from anywhere (not at the hatch)
							print("[%s] FORGED join run #%s away from the hatch" % [tag, act[2].substr(8)])
							get_first_node_in_group("instance_manager")._request_join.rpc_id(1, int(act[2].substr(8)))
						elif act[2] == "return":  # leave without being at the exit
							print("[%s] FORGED return away from the exit" % tag)
							get_first_node_in_group("raid_sessions")._req_extract.rpc_id(1, true)
			"inst":  # scavenging instances: list | create | join:N | return | state
				var im = get_first_node_in_group("instance_manager")
				var q = act[2].split(":")
				match q[0]:
					"list": print("[%s] E at the hatch -> run list" % tag); im.request_list()
					"create": print("[%s] N -> start a new run" % tag); im.request_create()
					"join": print("[%s] join run #%s" % [tag, q[1]]); im.request_join(int(q[1]))
					"return": print("[%s] E at the exit -> back to the prison" % tag); im.request_return()
					"state": print("[%s] SPACE %s" % [tag, JSON.stringify(_space_state())])
			"tpdeploy":  # server only: put a named player (or * for everyone in the hub) at the hatch
				var dp = get_first_node_in_group("deploy_points")
				var worst := 0.0
				for p in get_nodes_in_group("players"):
					if (act[2] == "*" and p.space == 0) or p.display_name == act[2]:
						worst = maxf(worst, _test_place(p, "deploy", dp.use_position(), 0.0))
				print("[%s] TEST put %s at the deployment hatch (furthest anyone already placed had moved from their spot: %.2f m)" % [tag, act[2], worst])
			"tpexit":  # server only: put a named player (or * for everyone in instances) at their instance's exit
				var worst := 0.0
				for p in get_nodes_in_group("players"):
					if (act[2] == "*" and p.space != 0) or p.display_name == act[2]:
						for inst in get_nodes_in_group("raid_instances"):
							if inst.instance_id == p.space:
								worst = maxf(worst, _test_place(p, "exit", inst.exit_position(), -0.3))
				print("[%s] TEST put %s at their instance's exit (furthest anyone already placed had moved from their spot: %.2f m)" % [tag, act[2], worst])
			"tpinst":  # server only: put a player somewhere in their instance, relative to its origin ("Name:x:z")
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						for inst in get_nodes_in_group("raid_instances"):
							if inst.instance_id == p.space:
								p.global_position = inst.global_position + Vector3(float(q[1]), 0.05, float(q[2]))
				print("[%s] TEST put %s at %s in their instance" % [tag, q[0], act[2]])
			"inv":  # Milestone 8, this game's inventory: view | state | supplies | move:fc:fs:tc:ts:qty | quick:fc:fs | discard:slot | open | close | forge:...
				var svc = get_first_node_in_group("inventory_service")
				var q = act[2].split(":")
				match q[0]:
					"view": svc.request_view()
					"state": print("[%s] INV %s" % [tag, JSON.stringify(_inv_state())])
					"supplies": print("[%s] E at the shelf -> take a bundle" % tag); svc.take_supplies()
					"move": print("[%s] move %s" % [tag, act[2]]); svc.move(q[1], int(q[2]), q[3], int(q[4]), int(q[5]))
					"quick": print("[%s] shift+click %s" % [tag, act[2]]); svc.quick(q[1], int(q[2]))
					"discard": print("[%s] X hand back slot %s" % [tag, q[1]]); svc.discard(int(q[1]))
					"open": root.find_child("Hud", true, false).inventory_panel.set_open(true)
					"close": root.find_child("Hud", true, false).inventory_panel.set_open(false)
					"pick": root.find_child("Hud", true, false).inventory_panel.held = {"c": q[1], "slot": int(q[2]), "qty": int(q[3])}; root.find_child("Hud", true, false).inventory_panel._refresh()
					"forge":  # TEST ONLY: requests a cheating client might send
						match q[1]:
							"replay":  # one whole-stack move sent twice with the same number, then again with a new number
								var st = svc.view.get("bp", {})
								var s0 = st.slots[int(q[2])] if st.has("slots") else null
								var n: int = svc.next_seq()
								var args := [n, "bp", int(q[2]), str(s0.uid) if s0 else "it-x", "bp", int(q[3]), int(s0.qty) if s0 else 1]
								print("[%s] FORGED the same move twice (#%d), then replayed with a new number" % [tag, n])
								svc.raw_request("move", args)
								svc.raw_request("move", args)
								args[0] = svc.next_seq()
								svc.raw_request("move", args)
							"resend":  # an old request again, with a new number (a replay attack)
								var st = svc.view.get("bp", {})
								print("[%s] FORGED resend of a move of %s" % [tag, q[4]])
								svc.raw_request("move", [svc.next_seq(), "bp", int(q[2]), q[4], "bp", int(q[3]), 1])
							"qty":  # more than the stack has / negative / zero
								var s0 = svc.view.bp.slots[int(q[2])]
								for bad in [999, -3, 0]:
									print("[%s] FORGED move of %d" % [tag, bad])
									svc.raw_request("move", [svc.next_seq(), "bp", int(q[2]), str(s0.uid), "bp", int(q[3]), bad])
							"slot":
								var s0 = svc.view.bp.slots[int(q[2])]
								for bad in [-1, 99]:
									print("[%s] FORGED move to slot %d" % [tag, bad])
									svc.raw_request("move", [svc.next_seq(), "bp", int(q[2]), str(s0.uid), "bp", bad, 1])
							"uid":  # a made-up item id
								print("[%s] FORGED move of a made-up item" % tag)
								svc.raw_request("move", [svc.next_seq(), "bp", int(q[2]), "it-forged-1-abc", "bp", int(q[3]), 1])
							"stash":  # into the stash from wherever we are
								var s0 = svc.view.bp.slots[int(q[2])]
								print("[%s] FORGED move into the stash (not at my footlocker)" % tag)
								svc.raw_request("move", [svc.next_seq(), "bp", int(q[2]), str(s0.uid), "st", 0, int(s0.qty)])
								svc.raw_request("quick", [svc.next_seq(), "bp", int(q[2]), str(s0.uid)])
							"types":  # wrong argument types
								print("[%s] FORGED move with wrong types" % tag)
								svc.raw_request("move", [svc.next_seq(), "bp", "0", "x", "bp", 1.5, "3"])
								svc.raw_request("move", [svc.next_seq(), "elsewhere", 0, "it-1", "st", 0, 1])
							"discard":  # hand back away from the shelf
								var s0 = svc.view.bp.slots[int(q[2])]
								print("[%s] FORGED hand-back away from the shelf" % tag)
								svc.raw_request("discard", [svc.next_seq(), "bp", int(q[2]), str(s0.uid)])
							"oldseq":
								var s0 = svc.view.bp.slots[int(q[2])]
								print("[%s] FORGED a request with an old number (1)" % tag)
								svc.raw_request("move", [1, "bp", int(q[2]), str(s0.uid), "bp", int(q[3]), 1])
			"tpspot":  # server only: put a player next to a loot spot in their instance ("Name:Spot"; "Name:Spot:far" 5 m off)
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						for inst in get_nodes_in_group("raid_instances"):
							if inst.instance_id == p.space:
								var at: Vector3 = _beside(inst.spot_position(q[1]), 5.0 if q.size() > 2 and q[2] == "far" else 1.0, p)
								p.global_position = at
								print("[%s] TEST put %s by %s (%.1f m away)" % [tag, q[0], q[1], Vector2(at.x - inst.spot_position(q[1]).x, at.z - inst.spot_position(q[1]).z).length()])
			"tpext":  # server only: put a player in a given extraction point ("Name:DrainHatch")
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						for inst in get_nodes_in_group("raid_instances"):
							if inst.instance_id == p.space:
								for e in inst.extractions():
									if e.name == q[1]:
										p.global_position = e.pos + Vector3(0, 0.05, 0)
										print("[%s] TEST put %s in extraction %s" % [tag, q[0], q[1]])
			"raid":  # Milestone 9, client: search:Spot | close | take:slot | takeall | pickup:Spot | extract | release | state | forge:...
				var raid = get_first_node_in_group("raid_sessions")
				var q = act[2].split(":")
				match q[0]:
					"search": print("[%s] E -> search %s" % [tag, q[1]]); raid.request_search(q[1])
					"close": print("[%s] close the container" % tag); raid.request_close()
					"take": print("[%s] take slot %s" % [tag, q[1]]); raid.request_take(int(q[1]))
					"takeall": print("[%s] take all" % tag); raid.request_take_all()
					"pickup": print("[%s] E -> pick up %s" % [tag, q[1]]); raid.request_pickup(q[1])
					"extract": print("[%s] hold E to extract" % tag); get_first_node_in_group("instance_manager").request_return()
					"release": print("[%s] release E" % tag); get_first_node_in_group("instance_manager").request_return_cancel()
					"state": print("[%s] RAID %s" % [tag, JSON.stringify(_raid_state())])
					"forge":  # TEST ONLY: requests a cheating client might send
						match q[1]:
							"take":  # take from a container that isn't open for us ("forge:take:Spot:slot:uid")
								print("[%s] FORGED take from %s slot %s" % [tag, q[2], q[3]])
								raid.raw_request("take", [raid._next_seq(), q[2], int(q[3]), q[4] if q.size() > 4 else "it-forged-1-abc"])
							"takeuid":  # take from the open container with a made-up item id
								print("[%s] FORGED take with a made-up item id" % tag)
								raid.raw_request("take", [raid._next_seq(), str(raid.loot_view.get("spot", "")), 0, "it-forged-1-abc"])
							"slot":  # take from a slot that doesn't exist
								var st = Inventory_stack(raid.loot_view, 0)
								for bad in [-1, 99]:
									print("[%s] FORGED take from slot %d" % [tag, bad])
									raid.raw_request("take", [raid._next_seq(), str(raid.loot_view.get("spot", "")), bad, st])
							"pickup":  # pick up from where we are ("forge:pickup:Spot")
								print("[%s] FORGED pick up of %s from here" % [tag, q[2]])
								raid.raw_request("pickup", [raid._next_seq(), q[2]])
							"search":  # search from where we are ("forge:search:Spot")
								print("[%s] FORGED search of %s from here" % [tag, q[2]])
								raid.raw_request("search", [raid._next_seq(), q[2]])
							"types":
								print("[%s] FORGED raid requests with wrong types" % tag)
								raid.raw_request("take", [raid._next_seq(), 5, "0", 7])
								raid.raw_request("pickup", [raid._next_seq(), 12])
								raid.raw_request("search", [raid._next_seq(), ["WsBench1"]])
								raid.raw_request("search", ["9", "WsBench1"])
							"replay":  # the same take twice with the same number
								var st = Inventory_stack(raid.loot_view, int(q[2]))
								var n: int = raid._next_seq()
								print("[%s] FORGED the same take twice (#%d)" % [tag, n])
								raid.raw_request("take", [n, str(raid.loot_view.get("spot", "")), int(q[2]), st])
								raid.raw_request("take", [n, str(raid.loot_view.get("spot", "")), int(q[2]), st])
							"flood":  # 40 requests at once
								print("[%s] FORGED 40 searches at once" % tag)
								for i in 40:
									raid.raw_request("search", [raid._next_seq(), q[2]])
			"sraid":  # server: state | container:Instance:Spot
				var raid = get_first_node_in_group("raid_sessions")
				var q = act[2].split(":")
				match q[0]:
					"state": print("[%s] SRAID %s" % [tag, JSON.stringify(raid.describe())])
					"container": print("[%s] SCONT %s %s" % [tag, q[2], JSON.stringify(raid.container_of(int(q[1]), q[2]))])
			"tpinv":  # server only: "Name:locker" (at their footlocker), "Name:shelf", "Name:yard", "Name:locker_of:Other"
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.display_name == q[0]:
						match q[1]:
							"shelf":
								p.global_position = get_first_node_in_group("supply_shelves").use_position() + Vector3(0, 0.05, 0)
							"yard":
								p.global_position = Vector3(0, 0.05, -4)
							"locker", "locker_of":
								var who = p
								if q[1] == "locker_of":
									for o in get_nodes_in_group("players"):
										if o.display_name == q[2]:
											who = o
								var cell: String = duties.cell_of(who.identity)
								var pc = _director().player_cell(cell)
								var lk: Vector3 = pc.locker
								var box: Array = pc.box
								# stand in the cell, between the footlocker and the doorway side
								var mid_z: float = (box[0].z + box[1].z) / 2.0
								p.global_position = Vector3(lk.x + 0.5, 0.05, lk.z + (0.6 if lk.z < mid_z else -0.6))
								print("[%s] TEST put %s by the footlocker of cell %s" % [tag, q[0], cell])
				print("[%s] TEST put %s" % [tag, act[2]])
			"sinv":  # server only: print what the server has for a named player
				var svc = get_first_node_in_group("inventory_service")
				for p in get_nodes_in_group("players"):
					if p.display_name == act[2]:
						print("[%s] SERVER_INV %s %s" % [tag, act[2], JSON.stringify(svc.describe(p.identity))])
			"hudsel":  # the discipline panel: pick incident N (as pressing its number key)
				root.find_child("Hud", true, false)._disc_sel = int(act[2]) - 1
			"yaw":
				cam_yaw = float(act[2])
			"file":  # press R, then a number key
				print("[%s] R, %s -> file observation (have %d)" % [tag, act[2], reports.my_observations.size()])
				if int(act[2]) <= reports.my_observations.size():
					reports.request_file(int(reports.my_observations[int(act[2]) - 1].id))
			"do":
				match act[2]:
					"count":
						print("[%s] C -> run a count" % tag); duties.request_count()
					"list":
						print("[%s] L -> report log" % tag); reports.request_list()
					"fakefile":  # TEST ONLY: forged requests a cheating client might send
						print("[%s] FORGED file request for observation 1" % tag); reports._request_file.rpc_id(1, 1)
					"fakefile2":
						print("[%s] FORGED file request with a bad id type" % tag); reports._request_file.rpc_id(1, "x")
					"fakelist":
						print("[%s] FORGED report-list request" % tag); reports._request_list.rpc_id(1)
					"state":
						print("[%s] HUD STATE %s" % [tag, JSON.stringify(duties.my_state)])
						print("[%s] HUD OBSERVATIONS %s" % [tag, JSON.stringify(reports.my_observations)])
						print("[%s] HUD REPORT LOG %s" % [tag, JSON.stringify(reports.report_list)])
						var shown := []
						for n in duties.notices: shown.append(n[0])
						print("[%s] HUD NOTICES %s" % [tag, JSON.stringify(shown)])
					"board":  # server
						print("[%s] SERVER BOARD %s" % [tag, JSON.stringify(duties._board)])
						print("[%s] SERVER COUNTS %d, CELLS %s" % [tag, duties._counts.size(), JSON.stringify(duties._cells)])
						print("[%s] SERVER REPORTS %s" % [tag, JSON.stringify(reports._reports)])
					"bench":  # server: time the new officer systems' periodic checks
						var t0 := Time.get_ticks_usec()
						for i in 1000:
							reports._timer = 99.0
							reports._process(0.0)
						var t1 := Time.get_ticks_usec()
						for i in 1000:
							duties._timer = 99.0
							duties._process(0.0)
						var t2 := Time.get_ticks_usec()
						print("[%s] BENCH observation check %.3f ms, patrol check %.3f ms (per run, %d players)" % [tag, (t1 - t0) / 1000.0 / 1000.0, (t2 - t1) / 1000.0 / 1000.0, get_nodes_in_group("players").size()])
						print("[%s] BENCH frames %d, average process %.3f ms, worst %.3f ms" % [tag, frames, ptotal / max(1, frames) * 1000.0, pmax * 1000.0])
					"record":
						var disc = get_first_node_in_group("discipline")
						print("[%s] MY RECORD %s" % [tag, JSON.stringify(disc.my_record)])
					"panel":
						var disc = get_first_node_in_group("discipline")
						print("[%s] PANEL %s" % [tag, JSON.stringify(disc.panel)])
					"disc":  # server
						var disc = get_first_node_in_group("discipline")
						print("[%s] SERVER DISCIPLINE %s" % [tag, JSON.stringify(disc._records)])
						var d = _director()
						for m in d.minds:
							if m.def.is_officer(): continue
							for p in get_nodes_in_group("players"):
								var mem := []
								for x in m.memories:
									if x.other == p.identity and x.kind in ["disciplined", "grudge"]: mem.append("%s x%d" % [x.kind, int(x.get("count", 1))])
								if mem.size():
									print("[%s] NPC %s -> %s: affinity %d respect %d attitude %.0f %s" % [tag, m.id, p.display_name, d.relationships.affinity(m.id, p.identity), d.relationships.respect(m.id, p.identity), d.player_attitude(m, p.identity), str(mem)])
					"insts":  # server: every instance and every player's space
						var im = get_first_node_in_group("instance_manager")
						print("[%s] SERVER INSTANCES %d running: %s" % [tag, im.instance_count(), JSON.stringify(im.describe())])
						var sp := []
						for p in get_nodes_in_group("players"): sp.append("%s=%d" % [p.display_name, p.space])
						sp.sort()
						print("[%s] SERVER SPACES %s" % [tag, " ".join(sp)])
					"npcs":
						for line in _director().describe(): print("[%s]   %s" % [tag, line])
			"setrel":  # host only, TEST ONLY: preset a relationship as if built over time ("npc:amount")
				var bits = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.is_local():
						_director().relationships.change(StringName(bits[0]), p.identity, int(bits[1]), 0)
						print("[%s] TEST preset %s -> %s affinity %s" % [tag, bits[0], p.display_name, bits[1]])
			"goto":  # host only: stand near an NPC ("npc" = 1.6 m, or "npc:metres"), facing them
				var bits = act[2].split(":")
				var npc = _director().mind_by_id(StringName(bits[0]))
				var dist: float = float(bits[1]) if bits.size() > 1 else 1.6
				for p in get_nodes_in_group("players"):
					if p.is_local():
						var off := Vector3(0.93, 0, 0.37) * dist
						p.global_position = npc.position + off
						p.camera_rig.rotation.y = atan2(off.x, off.z) + (float(bits[2]) if bits.size() > 2 else 0.0)
						cam_yaw = p.camera_rig.rotation.y
				print("[%s] goto %s at (%.1f, %.1f) doing %s" % [tag, act[2], npc.position.x, npc.position.z, npc.activity])
			"talk":
				talk.talk(StringName(act[2])); print("[%s] E -> talk to %s" % [tag, act[2]])
			"dump":  # host only: an NPC's relationship and memories about this player
				var d = _director()
				var m = d.mind_by_id(StringName(act[2]))
				var talk_state = get_first_node_in_group("npc_interactions")
				print("[%s] DUMP %s: talking_to=%s attention=\"%s\" focus=%s open_conversations=%d" % [tag, act[2], str(m.talking_to), m.attention_text, str(m.focus), talk_state._conversations.size()])
				for p in get_nodes_in_group("players"):
					if true:
						var mem := []
						for x in m.memories:
							if x.other == p.identity: mem.append("%s x%d (w%d)" % [x.kind, int(x.get("count", 1)), int(x.weight)])
						print("[%s] DUMP %s -> %s: affinity %d respect %d attitude %.0f memories %s" % [tag, act[2], p.display_name, d.relationships.affinity(m.id, p.identity), d.relationships.respect(m.id, p.identity), d.player_attitude(m, p.identity), str(mem)])
			"door":  # any player: press E at the door (the server decides if they may)
				var door = get_first_node_in_group("doors")
				print("[%s] E at the door (open=%s)" % [tag, door.open])
				door.request_toggle()
			"profile":
				var aw = _director()._awareness
				print("[%s] PROFILE awareness: %d checks, average %.3f ms, worst %.3f ms, %.1f sight rays per check" % [tag, aw.ticks, aw.total_usec / 1000.0 / max(1, aw.ticks), aw.max_tick_usec / 1000.0, float(aw.total_rays) / max(1, aw.ticks)])
			"addmin":  # host only, TEST ONLY: jump the prison clock forward N minutes
				var clock = get_first_node_in_group("game_clock")
				clock.set_time(clock.total_minutes + float(act[2]))
				print("[%s] TEST clock jumps %s min to %s" % [tag, act[2], clock.time_text()])
			"teleportat":  # host only, TEST ONLY: "x:z:yaw"
				var q = act[2].split(":")
				for p in get_nodes_in_group("players"):
					if p.is_local():
						p.global_position = Vector3(float(q[0]), 0.05, float(q[1]))
						if q.size() > 2:
							cam_yaw = float(q[2])
				print("[%s] teleport to (%s, %s)" % [tag, q[0], q[1]])
			"abuse", "abuse2":  # TEST ONLY: send requests a cheating client might send
				var me = null
				for p in get_nodes_in_group("players"):
					if p.is_local(): me = p
				var rel = _director().relationships
				var npc := StringName(act[2])
				var conv_id = int(talk.active.get("id", 0))
				print("[%s] %s %s: affinity/respect now %d/%d" % [tag, act[1].to_upper(), act[2], rel.affinity(npc, me.identity), rel.respect(npc, me.identity)])
				if act[1] == "abuse":
					talk._choose.rpc_id(1, conv_id, "respect")
					talk._choose.rpc_id(1, conv_id, "respect")      # same frame: duplicate
					talk._choose.rpc_id(1, conv_id + 99, "respect") # forged conversation id
					talk._choose.rpc_id(1, conv_id, "report")       # option never offered
				else:
					talk._choose.rpc_id(1, conv_id, "respect")      # again later, same day
			"choose":
				print("[%s] choose %s (offered: %s)" % [tag, act[2], str(talk.active.get("options", []).map(func(o): return o[0]))])
				talk.choose(act[2])
	if rejoin_at > 0 and t >= rejoin_at and not rejoined:
		rejoined = true
		var net = root.get_node("Network")
		net.leave_game("test rejoin")
		root.get_node("Main")._on_join_requested("127.0.0.1", rejoin_port)
	var active := {}
	for w in walks:
		active[w[0]] = active.get(w[0], false) or (t >= w[1] and t < w[2])
	for action in active:
		if active[action]: Input.action_press(action)
		else: Input.action_release(action)
	if jump_at >= 0 and t >= jump_at and not jumped:
		jumped = true
		Input.action_press("jump")
	elif jumped:
		Input.action_release("jump")
	if shots.size() and t >= shots[0][0]:
		var img := root.get_texture().get_image()
		img.save_png(shots[0][1]); print("shot ", shots[0][1])
		shots.pop_front()
	if t >= next_log:
		next_log += log_every
		var parts := []
		for p in get_nodes_in_group("players"):
			seen_peers[p.display_name] = int(str(p.name))
			var hip: Node3D = p.get_node_or_null("Model/HipLeft")
			parts.append("%s(%s,%s)=(%.2f,%.2f,%.2f) yaw=%.2f leg=%.2f" % [p.name, p.display_name, p.role, p.global_position.x, p.global_position.y, p.global_position.z, p.rotation.y, hip.rotation.x if hip else 0.0])
		parts.sort()
		print("[%s t=%4.1f id=%d] %s" % [tag, t, get_multiplayer().get_unique_id(), " ".join(parts)])
		for b in get_nodes_in_group("npcs"):
			if String(b.npc_id) in watch_npcs:
				var state := ""
				var d = _director()
				if d and get_multiplayer().is_server():
					var ids := []
					for p in get_nodes_in_group("players"):
						ids.append("%s=%s" % [p.display_name, d._awareness.state_name(b.npc_id, p.identity)])
					state = " states[" + ",".join(ids) + "]"
				print("    [%s] %s yaw=%.2f pose=%s act=%s attention=\"%s\" say#%d \"%s\"%s" % [tag, b.npc_id, b.sync_yaw, b.pose, b.activity, b.attention, b.say_seq, b.say_text, state])
		var talk = get_first_node_in_group("npc_interactions")
		if talk and not talk.active.is_empty():
			print("    [%s] TALKING to %s: \"%s\" options=%s" % [tag, talk.active.name, talk.active.line, str(talk.active.options.map(func(o): return o[0]))])
		elif talk and talk.closing_line != "":
			print("    [%s] closed: \"%s\"" % [tag, talk.closing_line])
	if t >= quit_at:
		root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	return t >= quit_at

## This game's inventory view and what its screen shows (Milestone 8).
func _inv_state() -> Dictionary:
	var svc = get_first_node_in_group("inventory_service")
	var hud = root.find_child("Hud", true, false)
	var v: Dictionary = svc.view.duplicate(true) if svc else {}
	return {"view": v, "result": svc.last_result if svc else {}, "prompt": hud.prompt_label.text if hud and hud.prompt_label.visible else "",
			"panel_open": hud.inventory_panel.is_open if hud else false}


func _director():
	var level := root.get_node_or_null("Main/Level")
	if level == null or level.get_child_count() == 0:
		return null
	return level.get_child(0).get_node_or_null("Simulation/NpcDirector")


## What this game currently has: its space, the players and NPC bodies it holds, the
## instance nodes it holds, the HUD prompt and banner, and the last run list.
func _space_state() -> Dictionary:
	var me = null
	var names := []
	for p in get_nodes_in_group("players"):
		names.append(p.display_name)
		if p.is_local():
			me = p
	names.sort()
	var insts := []
	var inst_x := []
	for i in get_nodes_in_group("raid_instances"):
		insts.append(i.instance_id)
		inst_x.append(snappedf(i.global_position.x, 0.1))
	var hud = root.find_child("Hud", true, false)
	var im = get_first_node_in_group("instance_manager")
	var door = get_first_node_in_group("doors")
	return {"space": me.space if me else -1, "door_open": door.open if door else null, "inst_x": inst_x, "players": names, "npcs": get_nodes_in_group("npcs").size(), "instances": insts,
			"prompt": hud.prompt_label.text if hud and hud.prompt_label.visible else "", "banner": hud.raid_label.text if hud and hud.raid_label.visible else "",
			"list": im.menu_list if im else [], "pos": [snappedf(me.global_position.x, 0.1), snappedf(me.global_position.z, 0.1)] if me else []}



## Server, test helper: a player's own grid spot near the hatch or an exit, as an offset
## from it. Each player keeps the same spot for the whole run, so placing everyone again
## never drops a player onto a spot someone else is still standing on (the grid used to
## be re-packed every time, which stacked players and the physics flung them). 7 rows of
## 3, 0.7 m apart (players are 0.6 m wide): the furthest of 21 spots is 2.7 m away,
## inside the 3 m reach with room to spare.
func _test_spot(where: String, who: String, x0: float) -> Vector3:
	var key := where + ":" + who
	if not test_spots.has(key):
		test_spots[key] = test_spots.keys().filter(func(k: String) -> bool: return k.begins_with(where + ":")).size()
	var k: int = test_spots[key]
	return Vector3(x0 - (k / 7) * 0.7, 0.05, (k % 7) * 0.7 - 2.1)


## Server, test helper: puts a player on their own spot near `origin` (the hatch or an
## exit), standing still. Returns how far they had moved since they were last put there
## (0 the first time, or if the game moved them since), and names anyone who moved
## more than 1 m: something pushed them.
func _test_place(p: Node, where: String, origin: Vector3, x0: float) -> float:
	var key: String = where + ":" + p.display_name
	# Only count drift if we placed them here before and the game hasn't moved them since
	# (entering or leaving a run sets a new spawn_position).
	var placed_before: bool = test_moved.has(key) and test_moved[key] == p.spawn_position
	var spot := origin + _test_spot(where, p.display_name, x0)
	var drift: float = p.global_position.distance_to(spot) if placed_before else 0.0
	if drift > 1.0:
		print("[%s] TEST %s drifted %.2f m from their %s spot: at %s, spot %s, space %d" % [tag, p.display_name, drift, where, p.global_position, spot, p.space])
	p.global_position = spot
	p.velocity = Vector3.ZERO
	test_moved[key] = p.spawn_position
	return drift


## A free spot `dist` metres from `pos` with open ground (server; for placing test players).
func _beside(pos: Vector3, dist: float, who: Node) -> Vector3:
	var others := []
	for o in get_nodes_in_group("players"):
		if o != who:
			others.append(o.global_position)
	var space = who.get_world_3d().direct_space_state
	for r in [dist, dist + 0.3, dist + 0.6, dist - 0.3]:
		for i in 16:
			var a := TAU * i / 16.0
			var spot: Vector3 = pos + Vector3(cos(a) * r, 0.05, sin(a) * r)
			if FreeSpot._nobody_near(spot, others) and FreeSpot._open_ground(pos, spot, space):
				return spot
	return pos + Vector3(dist, 0.05, 0)


## A stack's uid in a container view ("" if none).
func Inventory_stack(view: Dictionary, slot: int) -> String:
	if not view.has("c") or slot < 0 or slot >= view.c.slots.size() or not (view.c.slots[slot] is Dictionary):
		return "it-none"
	return str(view.c.slots[slot].uid)


## This game's raid state (client).
func _raid_state() -> Dictionary:
	var raid = get_first_node_in_group("raid_sessions")
	var svc = get_first_node_in_group("inventory_service")
	if raid == null:
		return {}
	var view := {}
	if not raid.loot_view.is_empty():
		var stacks := []
		for st in raid.loot_view.c.slots:
			if st is Dictionary:
				stacks.append("%s x%d" % [st.def, int(st.qty)])
		view = {"spot": raid.loot_view.spot, "label": raid.loot_view.label, "stacks": stacks}
	var counts := {}
	for k in raid.spot_states:
		counts[raid.spot_states[k]] = int(counts.get(raid.spot_states[k], 0)) + 1
	var floor := []
	for k in raid.floor_items:
		if raid.floor_items[k] != null:
			floor.append(k)
	floor.sort()
	var carry := []
	var bp = svc.view.get("bp", {}) if svc else {}
	if bp is Dictionary and bp.has("slots"):
		for st in bp.slots:
			if st is Dictionary:
				carry.append("%s x%d" % [st.def, int(st.qty)])
	return {"searching": raid.searching.get("spot", ""), "extracting": raid.extracting.get("label", ""), "view": view,
			"spots": counts, "floor": floor, "carry": carry, "in_raid": svc.view.get("raid", false) if svc else false,
			"result": svc.last_result if svc else {}}
