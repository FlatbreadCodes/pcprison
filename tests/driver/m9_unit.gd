extends SceneTree
## Milestone 9 unit tests (SIMULATED: no network, no clients). Runs the loot tables'
## validation, the loot generator, the take rules on raid loot and the profile's
## version 2 -> 3 update directly, in one process.
##   godot --headless --path . -s res://tests/driver/m9_unit.gd
## Prints PASS/FAIL per check and "M9 UNIT: PASS" or "M9 UNIT: FAIL (n)"; exits 1 on failure.

const ItemDB := preload("res://scripts/items/item_db.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const LootTables := preload("res://scripts/raid/loot_tables.gd")
const RaidLoot := preload("res://scripts/raid/raid_loot.gd")
const ProfileStore := preload("res://scripts/persistence/profile_store.gd")
const SafeJson := preload("res://scripts/persistence/safe_json.gd")

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_tables()
	_generation()
	_taking()
	_profiles()
	print("M9 UNIT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _tables() -> void:
	check(LootTables.problems() == "", "the shipped loot tables are valid: '%s'" % LootTables.problems())
	for kind in ["locker", "toolbox", "cabinet", "crate", "drawer", "washer", "shelf", "fridge", "bench"]:
		var c := LootTables.container(kind)
		check(not c.is_empty() and int(c.slots) >= 2 and float(c.search_seconds) > 0.0, "container kind '%s': %s" % [kind, str(c)])
	# Bad tables are refused (the server won't start with any of these).
	var bad := {
		"unknown item": {"rolls": [1, 1], "entries": [["gold_bar", 1, [1, 1]]]},
		"weight 0": {"rolls": [1, 1], "entries": [["bandage", 0, [1, 1]]]},
		"negative weight": {"rolls": [1, 1], "entries": [["bandage", -2, [1, 1]]]},
		"over the stack limit": {"rolls": [1, 1], "entries": [["bandage", 1, [1, 9]]]},
		"zero quantity": {"rolls": [1, 1], "entries": [["bandage", 1, [0, 2]]]},
		"min above max": {"rolls": [1, 1], "entries": [["bandage", 1, [3, 2]]]},
		"bad rolls": {"rolls": [2, 1], "entries": [["bandage", 1, [1, 1]]]},
		"no entries": {"rolls": [1, 1], "entries": []},
		"empty chance above 1": {"rolls": [1, 1], "empty": 1.5, "entries": [["bandage", 1, [1, 1]]]},
		"malformed entry": {"rolls": [1, 1], "entries": [["bandage", 1]]},
	}
	for why in bad:
		check(LootTables._check_table(bad[why]) != "", "a table with %s is refused: %s" % [why, LootTables._check_table(bad[why])])
	check(LootTables._check_table({"rolls": [1, 2], "empty": 0.2, "entries": [["bandage", 2, [1, 5]], ["basic_tool", 1, [1, 1]]]}) == "", "a good table passes")


## The raid map's loot spots, as raid_instance.loot_spots() gives them (the map at the origin).
func _spots() -> Array:
	var scene: PackedScene = load("res://scenes/raid/raid_test.tscn")
	var inst := scene.instantiate()
	var spots: Array = []
	for marker: Node3D in inst.get_node("LootSpots").get_children():
		spots.append({"name": String(marker.name), "kind": str(marker.get_meta("kind", "")), "table": str(marker.get_meta("table", "")),
				"container": str(marker.get_meta("container", "")), "pos": marker.position})
	inst.free()
	return spots


func _generation() -> void:
	var spots := _spots()
	check(spots.size() == 49, "the raid map has 49 loot spots (%d)" % spots.size())
	var containers := spots.filter(func(s: Dictionary) -> bool: return s.kind == "container")
	check(containers.size() == 35, "35 of them are containers")
	for s: Dictionary in spots:
		if not LootTables.has_table(s.table) or (s.kind == "container" and not LootTables.has_container(s.container)):
			check(false, "spot %s uses table %s / container %s that exist" % [s.name, s.table, s.container])
	var a := RaidLoot.generate(spots, 4242)
	var b := RaidLoot.generate(spots, 4242)
	var c := RaidLoot.generate(spots, 4243)
	var all_a := RaidLoot.all_containers(a)
	var all_b := RaidLoot.all_containers(b)
	check(Inventory.totals(all_a) == Inventory.totals(all_b) and a.floor_all == b.floor_all, "the same seed gives the same loot")
	check(Inventory.totals(all_a) != Inventory.totals(RaidLoot.all_containers(c)), "another seed gives different loot")
	var uids_a := Inventory.uids(all_a)
	var seen := {}
	for u in uids_a + Inventory.uids(all_b):
		seen[u] = true
	check(seen.size() == uids_a.size() + Inventory.uids(all_b).size(), "every stack has its own id, even across instances with the same seed")
	check(Inventory.audit(all_a) == "", "the generated loot passes the item audit (stack limits, slots, ids)")
	var only_known := true
	for item in Inventory.totals(all_a):
		only_known = only_known and ItemDB.has(item)
	check(only_known, "only the six existing items appear: %s" % str(Inventory.totals(all_a).keys()))
	var fits := true
	for spot in a.containers:
		var box: Dictionary = a.containers[spot]
		fits = fits and int(box.c.size) == int(LootTables.container(box.kind).slots) and Inventory.check(box.c) == ""
	check(fits, "every container is the size of its kind and valid")
	var one_each := true
	for spot in a.floor:
		var stacks := 0
		for st in a.floor[spot].c.slots:
			if st is Dictionary:
				stacks += 1
		one_each = one_each and stacks == 1
	check(one_each and a.floor.size() > 0, "each floor spot holds one stack (%d floor items)" % a.floor.size())
	# Over many seeds: everything appears, empty containers happen, nothing breaks.
	var totals := {}
	var empties := 0
	var t0 := Time.get_ticks_usec()
	for seed in 200:
		var l := RaidLoot.generate(spots, seed)
		for k in Inventory.totals(RaidLoot.all_containers(l)):
			totals[k] = true
		for spot in l.containers:
			if RaidLoot.is_empty(l.containers[spot].c):
				empties += 1
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 200.0
	check(totals.size() == 6, "over 200 runs all six items turn up: %s" % str(totals.keys()))
	check(empties > 0, "some containers roll empty (%d of %d)" % [empties, 200 * 35])
	check(ms < 20.0, "one instance's loot takes %.2f ms to make" % ms)


func _taking() -> void:
	var loot := RaidLoot.generate(_spots(), 99)
	var spot := ""
	for s in loot.containers:
		if Inventory.used_slots(loot.containers[s].c) >= 2:
			spot = s
			break
	var box: Dictionary = loot.containers[spot].c
	var carry := Inventory.make(ItemDB.backpack_slots())
	var before := Inventory.totals([box, carry])
	var first := Inventory.stack(box, Inventory.occupancy(box).filter(func(x: int) -> bool: return x != -1)[0])
	var slot := int(Inventory.occupancy(box).find(Inventory.occupancy(box).filter(func(x: int) -> bool: return x != -1)[0]))
	var r := Inventory.quick_move(box, slot, carry, str(first.uid))
	check(r.ok and Inventory.totals([r.src, r.dst]) == before, "a take moves a stack into the carry; the totals don't change")
	check(Inventory.uids([r.dst]).has(str(first.uid)), "the stack keeps its id")
	var again := Inventory.quick_move(r.src, slot, r.dst, str(first.uid))
	check(not again.ok, "taking the same stack again fails (first wins): %s" % str(again.get("error", "")))
	var forged := Inventory.quick_move(r.src, slot, r.dst, "it-forged-1-abc")
	check(not forged.ok, "a made-up id is refused")
	# A full carry: nothing moves.
	var full := Inventory.make(ItemDB.backpack_slots())
	for i in 12:
		full = Inventory.add(full, "basic_tool", 1).c if Inventory.add(full, "basic_tool", 1).ok else full
	var other := -1
	for i in int(r.src.size):
		if Inventory.occupancy(r.src)[i] == i:
			other = i
			break
	if other != -1:
		var st := Inventory.stack(r.src, other)
		var f := Inventory.quick_move(r.src, other, full, str(st.uid))
		check(not f.ok and f.error == "no room", "a full carry refuses a take ('%s'); nothing is lost" % str(f.get("error", "")))


func _profiles() -> void:
	var id := "player-m9unit"
	var path := ProfileStore.path_for(id)
	DirAccess.make_dir_recursive_absolute(ProfileStore.FOLDER)
	# A version 2 (Milestone 8) profile with a backpack.
	var v2 := ProfileStore.fresh(id)
	v2.erase("raid")
	v2.erase("raid_log")
	v2.erase("realm")
	v2.profile_version = 2
	v2.inventory.backpack = Inventory.add(v2.inventory.backpack, "metal_scrap", 7).c
	check(SafeJson.write(path, v2) == OK, "wrote a version 2 profile")
	var loaded := ProfileStore.load_profile(id)
	check(loaded.result == ProfileStore.Load.MIGRATED and int(loaded.data.profile_version) == 3, "a version 2 profile updates to version 3")
	check(loaded.data.raid == {} and loaded.data.raid_log == [] and loaded.data.realm == "local", "  ...not in a raid, no raid log, realm 'local'")
	check(Inventory.totals([loaded.data.inventory.backpack]) == {"metal_scrap": 7}, "  ...the backpack is unchanged")
	# Another realm: refused, the file untouched.
	var other: Dictionary = loaded.data.duplicate(true)
	other.realm = "elsewhere"
	SafeJson.write(path, other)
	var text := FileAccess.get_file_as_string(path)
	check(ProfileStore.load_profile(id).result == ProfileStore.Load.UNUSABLE, "a profile from another realm is refused")
	check(FileAccess.get_file_as_string(path) == text, "  ...and its file is left as it was")
	# A broken raid section: refused.
	var broken: Dictionary = loaded.data.duplicate(true)
	broken.raid = "yes"
	SafeJson.write(path, broken)
	check(ProfileStore.load_profile(id).result == ProfileStore.Load.UNUSABLE, "a profile whose raid section isn't valid is refused")
	DirAccess.remove_absolute(path)
	for f in DirAccess.get_files_at(ProfileStore.FOLDER):
		if f.begins_with(id):
			DirAccess.remove_absolute(ProfileStore.FOLDER + "/" + f)
	for f in DirAccess.get_files_at(ProfileStore.BACKUPS):
		if f.begins_with(id):
			DirAccess.remove_absolute(ProfileStore.BACKUPS + "/" + f)
