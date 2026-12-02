extends SceneTree
## Milestone 8 unit tests (SIMULATED: no network, no clients). Runs the item rules
## (inventory.gd), the lease (leases.gd), the transfer journal's recovery
## (inventory_journal.gd) and the crash-safe writer's fallback directly, in one process.
##   godot --headless --path . -s res://tests/driver/m8_unit.gd
## Prints PASS/FAIL per check and "M8 UNIT: PASS" or "M8 UNIT: FAIL (n)"; exits 1 on failure.

const ItemDB := preload("res://scripts/items/item_db.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const Leases := preload("res://scripts/persistence/leases.gd")
const SafeJson := preload("res://scripts/persistence/safe_json.gd")
const ProfileStore := preload("res://scripts/persistence/profile_store.gd")
const StashStore := preload("res://scripts/persistence/stash_store.gd")
const InventoryJournal := preload("res://scripts/persistence/inventory_journal.gd")

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_items()
	_containers()
	_leases()
	_journal()
	_safe_json()
	print("M8 UNIT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _items() -> void:
	check(ItemDB.ids() == ["bandage", "metal_scrap", "electronics", "fabric", "food_supplies", "basic_tool"], "the six test items are defined: %s" % str(ItemDB.ids()))
	var d := ItemDB.def("basic_tool")
	check(d.max_stack == 1 and d.slots == 2 and d.stashable and d.tradeable and d.name == "Basic tool", "a definition has name, stack size, slots, stashable, tradeable")
	check(ItemDB.def("metal_scrap").max_stack == 20 and ItemDB.def("bandage").max_stack == 5, "stack sizes come from the data file")
	check(ItemDB.backpack_slots() == 12 and ItemDB.stash_slots() == 24, "backpack (12) and stash (24) sizes come from the data file")
	var seen := {}
	for i in 2000:
		seen[ItemDB.new_uid()] = true
	check(seen.size() == 2000, "2000 new stack ids are all different")
	check(ItemDB.is_uid(ItemDB.new_uid()) and not ItemDB.is_uid("abc") and not ItemDB.is_uid(5), "stack ids look like server ids; other values are rejected")


func _containers() -> void:
	# 1. A new inventory.
	var bp := Inventory.make(ItemDB.backpack_slots())
	check(bp.size == 12 and Inventory.used_slots(bp) == 0 and Inventory.check(bp) == "", "1. a new backpack: 12 empty slots, valid")
	# 2. Adding items; 4. stack limits.
	var r := Inventory.add(bp, "metal_scrap", 25)
	check(r.ok and r.added == 25, "2. add 25 metal scraps")
	bp = r.c
	check(Inventory.stack(bp, 0).qty == 20 and Inventory.stack(bp, 1).qty == 5, "4. they stack to 20, then a second stack of 5")
	check(Inventory.stack(bp, 0).uid != Inventory.stack(bp, 1).uid, "each stack has its own uid")
	r = Inventory.add(bp, "metal_scrap", 3)
	bp = r.c
	check(Inventory.stack(bp, 1).qty == 8 and Inventory.used_slots(bp) == 2, "adding more tops up the existing stack first")
	# 5. Combining.
	r = Inventory.add(bp, "bandage", 4)
	bp = r.c
	r = Inventory.move(bp, 1, bp, 0, 8, Inventory.stack(bp, 1).uid)
	check(r.ok and r.moved == 0 or (r.ok == false and r.error.contains("full")), "5. combining onto a full stack (20/20) is refused: %s" % str(r.get("error", "")))
	var tmp: Variant = Inventory.add(Inventory.make(4), "fabric", 6).c
	tmp = Inventory.add(tmp, "fabric", 0).get("c", tmp)
	var split := Inventory.move(tmp, 0, tmp, 1, 2, Inventory.stack(tmp, 0).uid)
	tmp = split.src
	check(split.ok and split.note == "split" and Inventory.stack(tmp, 0).qty == 4 and Inventory.stack(tmp, 1).qty == 2, "6. split 2 off a stack of 6 into an empty slot")
	check(Inventory.stack(tmp, 0).uid != Inventory.stack(tmp, 1).uid and ItemDB.is_uid(Inventory.stack(tmp, 1).uid), "6. the split-off stack gets a new server uid")
	var comb := Inventory.move(tmp, 1, tmp, 0, 2, Inventory.stack(tmp, 1).uid)
	check(comb.ok and Inventory.stack(comb.src, 0).qty == 6 and Inventory.stack(comb.src, 1).is_empty(), "5. combine the two back into one stack of 6")
	# 7. Partial transfers.
	var a: Variant = Inventory.add(Inventory.make(4), "metal_scrap", 18).c
	var b: Variant = Inventory.add(Inventory.make(4), "metal_scrap", 15).c
	r = Inventory.move(a, 0, b, 0, 18, Inventory.stack(a, 0).uid)
	check(r.ok and r.moved == 5 and Inventory.stack(r.src, 0).qty == 13 and Inventory.stack(r.dst, 0).qty == 20, "7. moving 18 onto a stack of 15: 5 go (it's full at 20), 13 stay")
	var c4 := Inventory.make(3)
	c4 = Inventory.add(c4, "bandage", 5).c
	c4 = Inventory.add(c4, "fabric", 10).c
	c4 = Inventory.add(c4, "bandage", 3).c
	var big: Variant = Inventory.add(Inventory.make(2), "bandage", 7).c
	r = Inventory.quick_move(big, 0, c4, Inventory.stack(big, 0).uid)
	check(r.ok and r.note == "partial" and r.moved == 2 and Inventory.stack(r.src, 0).qty == 3, "7. a quick transfer into a nearly full stash: 2 fit, 3 stay behind")
	# 8. Full inventory.
	var full := Inventory.make(3)
	full = Inventory.add(full, "fabric", 30).c
	r = Inventory.add(full, "fabric", 1)
	check(not r.ok and r.error == "no room", "8. adding to a full backpack is refused")
	r = Inventory.add(full, "bandage", 1)
	check(not r.ok, "8. a different item doesn't fit either")
	var partial := Inventory.add(Inventory.make(2), "electronics", 25)
	check(partial.ok and partial.added == 20, "8. only what fits is added (20 of 25)")
	# 3. Filling slots; the 2-slot tool.
	var t := Inventory.make(4)
	t = Inventory.add(t, "basic_tool", 1).c
	check(Inventory.used_slots(t) == 2 and Inventory.occupancy(t) == [0, 0, -1, -1], "3. the basic tool fills two slots")
	t = Inventory.add(t, "basic_tool", 1).c
	check(Inventory.used_slots(t) == 4, "3. a second tool fills the other two: the backpack is full")
	r = Inventory.add(t, "bandage", 1)
	check(not r.ok, "3. nothing else fits")
	var t2 := Inventory.make(4)
	t2 = Inventory.add(t2, "fabric", 1).c
	t2 = Inventory.add(t2, "basic_tool", 1).c   # goes to 1-2
	r = Inventory.move(t2, 1, t2, 3, 1, Inventory.stack(t2, 1).uid)
	check(not r.ok, "a 2-slot item can't be put in the last slot (it would run past the end)")
	r = Inventory.move(t2, 0, t2, 2, 1, Inventory.stack(t2, 0).uid)
	check(not r.ok, "nothing can be put on a 2-slot item's second slot")
	r = Inventory.move(t2, 1, t2, 2, 1, Inventory.stack(t2, 1).uid)
	check(r.ok and Inventory.occupancy(r.src) == [0, -1, 2, 2], "a 2-slot item can shift one slot along (onto its own second slot)")
	# Swap, refusals, conservation.
	var s := Inventory.make(4)
	s = Inventory.add(s, "fabric", 3).c
	s = Inventory.add(s, "bandage", 2).c
	r = Inventory.move(s, 0, s, 1, 3, Inventory.stack(s, 0).uid)
	check(r.ok and r.note == "swapped" and Inventory.stack(r.src, 0).def == "bandage" and Inventory.stack(r.src, 1).def == "fabric", "a whole stack onto a different item swaps them")
	r = Inventory.move(s, 0, s, 1, 1, Inventory.stack(s, 0).uid)
	check(not r.ok, "part of a stack can't go onto a different item")
	r = Inventory.move(s, 0, s, 2, 1, "it-made-up-1-abc")
	check(not r.ok and r.error.contains("isn't in that slot"), "a uid that isn't in the slot is refused")
	for bad in [0, -1, 4]:
		r = Inventory.move(s, 0, s, 2, bad, Inventory.stack(s, 0).uid)
		check(not r.ok, "quantity %d (stack has 3) is refused" % bad)
	r = Inventory.move(s, 0, s, 9, 1, Inventory.stack(s, 0).uid)
	check(not r.ok, "a slot that doesn't exist is refused")
	var before := Inventory.totals([s])
	r = Inventory.move(s, 0, s, 3, 2, Inventory.stack(s, 0).uid)
	check(Inventory.totals([r.src]) == before and Inventory.audit([r.src]) == "", "moves never change the item totals; uids stay unique")
	# Replays: the same move twice.
	var once := Inventory.move(s, 0, s, 3, 3, Inventory.stack(s, 0).uid)
	var again := Inventory.move(once.src, 0, once.src, 3, 3, Inventory.stack(s, 0).uid)
	check(once.ok and not again.ok, "17. the same move sent twice: the second finds the stack gone and does nothing")
	# Audit catches duplicates and bad data.
	var dup := Inventory.make(3)
	dup = Inventory.add(dup, "fabric", 2).c
	var copy := dup.duplicate(true)
	copy.slots[1] = copy.slots[0].duplicate()
	check(Inventory.audit([copy]).contains("twice"), "a container with the same uid twice fails the audit")
	check(Inventory.audit([dup, dup.duplicate(true)]).contains("twice"), "the same uid in backpack and stash fails the audit")
	check(Inventory.check({"size": 2, "slots": [{"uid": "it-a-1-b", "def": "fabric", "qty": 99}, null]}) != "", "more than the stack limit fails the strict check")
	check(Inventory.check({"size": 2, "slots": [{"uid": "it-a-1-b", "def": "fabric", "qty": -1}, null]}, false) != "", "a negative quantity is invalid")
	check(Inventory.check({"size": 3, "slots": [null]}) != "", "a size that doesn't match its slots is invalid")
	check(Inventory.check("junk") != "", "something that isn't a container is invalid")
	check(Inventory.check({"size": 2, "slots": [{"uid": "it-a-1-b", "def": "no_such_item", "qty": 1}, null]}, false) == "", "an unknown item in old data is kept as it is (never deleted)")


func _leases() -> void:
	var id := "player-unittest-lease"
	DirAccess.remove_absolute(Leases.lease_path(id))
	Leases.lease_seconds = 4.0
	var a: Variant = Leases.acquire(id, "serverA", "w1")
	check(a.ok and a.epoch >= 1, "server A takes the lease (epoch %d)" % a.epoch)
	var b: Variant = Leases.acquire(id, "serverB", "w2")
	check(not b.ok and b.reason.contains("another server"), "14. server B is refused while A's lease is valid: %s" % b.reason)
	check(Leases.renew(id, "serverA", a.epoch) == "", "A renews its lease")
	var wrote := [false]
	var g := Leases.guard(id, "serverB", 1, func() -> Error: wrote[0] = true; return OK)
	check(not g.ok and not wrote[0], "B can't write under A's lease (guard refuses before writing)")
	g = Leases.guard(id, "serverA", a.epoch, func() -> Error: wrote[0] = true; return OK)
	check(g.ok and wrote[0], "A can write under its own lease")
	# Expiry and takeover.
	OS.delay_msec(4300)
	b = Leases.acquire(id, "serverB", "w2")
	check(b.ok and b.epoch == a.epoch + 1, "15. after A's lease expires (A 'crashed'), B takes it over with epoch %d" % b.epoch)
	wrote[0] = false
	g = Leases.guard(id, "serverA", a.epoch, func() -> Error: wrote[0] = true; return OK)
	check(not g.ok and not wrote[0] and g.error == ERR_UNAUTHORIZED, "15. stale server A can no longer write: %s" % g.reason)
	check(Leases.renew(id, "serverA", a.epoch) != "", "stale A can't renew either")
	Leases.release(id, "serverA", a.epoch)
	check(not Leases.acquire(id, "serverC", "w3").ok, "A's late 'release' doesn't free B's lease")
	Leases.release(id, "serverB", b.epoch)
	var c := Leases.acquire(id, "serverC", "w3")
	check(c.ok and c.epoch == b.epoch + 1, "after B releases, C gets it at once (epoch %d)" % c.epoch)
	Leases.release(id, "serverC", c.epoch)
	# A stale .lock folder left by a crash is cleared.
	DirAccess.make_dir_recursive_absolute(Leases.FOLDER + "/" + id + ".lock")
	var t0 := Time.get_ticks_msec()
	var blocked := Leases.acquire(id, "serverD", "w4")
	check(not blocked.ok and blocked.reason.contains("busy"), "while another server holds the lock folder, acquire waits, then says busy")
	print("  (waiting for the lock folder to go stale...)")
	OS.delay_msec(int(Leases.LOCK_STALE_SECONDS * 1000) + 500)
	var d := Leases.acquire(id, "serverD", "w4")
	check(d.ok, "15. a lock folder left by a crashed server is cleared after %d s" % int(Leases.LOCK_STALE_SECONDS))
	Leases.release(id, "serverD", d.epoch)
	# A lock folder whose owner process (on this machine) has stopped is cleared at once.
	DirAccess.make_dir_recursive_absolute(Leases.FOLDER + "/" + id + ".lock")
	var of := FileAccess.open(Leases.FOLDER + "/" + id + ".lock/owner", FileAccess.WRITE)
	of.store_string("999999 " + Leases.machine())
	of.close()
	var t1 := Time.get_ticks_msec()
	var d2 := Leases.acquire(id, "serverD", "w4")
	check(d2.ok and Time.get_ticks_msec() - t1 < 1000, "a lock folder left by a crashed server process (on this machine) is cleared at once")
	Leases.release(id, "serverD", d2.epoch)
	# Telling whether another process is running (Godot's own check only knows its child processes).
	check(Leases.process_state(OS.get_process_id()) == 1 and Leases.process_state(1) == 1 and Leases.process_state(999999) == 0,
			"process check: this process and pid 1 (not our children) are running; pid 999999 is not")
	# A lease held by a server process on this machine that is no longer running is taken over at once.
	var e := Leases.acquire(id, "serverE", "w5")
	var held: Dictionary = SafeJson.read(Leases.lease_path(id)).data
	check(e.ok and int(held.pid) == OS.get_process_id() and str(held.machine) == Leases.machine(), "a lease records its server's process id and machine")
	held.pid = 999999   # no such process
	held.expires_unix = Time.get_unix_time_from_system() + 60.0
	SafeJson.write(Leases.lease_path(id), held)
	var f := Leases.acquire(id, "serverF", "w6")
	check(f.ok and f.epoch == e.epoch + 1, "15. a live lease whose server process has stopped (on this machine) is taken over at once (no 60 s wait)")
	held = SafeJson.read(Leases.lease_path(id)).data
	held.server = "serverG"
	held.machine = "some-other-machine"
	held.pid = 999999
	held.expires_unix = Time.get_unix_time_from_system() + 60.0
	SafeJson.write(Leases.lease_path(id), held)
	check(not Leases.acquire(id, "serverH", "w7").ok, "a lease from another machine is never taken over early (its pid means nothing here): it must expire")
	held.machine = Leases.machine()
	held.pid = OS.get_process_id()
	SafeJson.write(Leases.lease_path(id), held)
	check(not Leases.acquire(id, "serverH", "w7").ok, "a lease whose server process is still running must expire first (a frozen server)")
	held.server = ""
	SafeJson.write(Leases.lease_path(id), held)
	Leases.lease_seconds = Leases.DEFAULT_LEASE_SECONDS


## A transfer interrupted at each point, then recovered.
func _journal() -> void:
	var id := "player-unittest-journal"
	var world := "m8unit"
	var bp0: Variant = Inventory.add(Inventory.make(12), "fabric", 7).c
	var st0 := Inventory.make(24)
	var r := Inventory.quick_move(bp0, 0, st0, Inventory.stack(bp0, 0).uid, true)
	var bp1: Dictionary = r.src
	var st1: Dictionary = r.dst
	for stage in ["before_journal", "journal", "profile", "stash", "removed"]:
		# Set the files to "before", then write the transfer up to `stage`.
		var prof: Variant = ProfileStore.fresh(id)
		prof.inventory = {"rev": 5, "backpack": bp0.duplicate(true)}
		ProfileStore.save_profile(id, prof)
		var sd := StashStore.fresh(world, id)
		sd.rev = 2
		sd.stash = st0.duplicate(true)
		StashStore.save_stash(world, id, sd)
		InventoryJournal.remove(id)
		var entry := {"txn": "tx-unit", "identity": id, "profile": {"rev": 6, "backpack": bp1}, "stash": {"world": world, "rev": 3, "container": st1}}
		if stage != "before_journal":
			InventoryJournal.write(id, entry)
		if stage in ["profile", "stash", "removed"]:
			var p2: Variant = prof.duplicate(true)
			p2.inventory = {"rev": 6, "backpack": bp1}
			ProfileStore.save_profile(id, p2)
		if stage in ["stash", "removed"]:
			var s2: Variant = sd.duplicate(true)
			s2.rev = 3
			s2.stash = st1
			StashStore.save_stash(world, id, s2)
		if stage == "removed":
			InventoryJournal.remove(id)
		# "Restart": load the profile and recover, like a server does on join.
		var loaded := ProfileStore.load_profile(id)
		var rec := InventoryJournal.recover(id, loaded.data, 1)
		var after_p: Variant = ProfileStore.load_profile(id).data.inventory.backpack
		var after_s: Variant = StashStore.load_stash(world, id).data.stash
		var total := Inventory.totals([after_p, after_s])
		var ids := Inventory.uids([after_p, after_s])
		var moved: Variant = Inventory.stack(after_s, 0).get("qty", 0) == 7 and Inventory.stack(after_p, 0).is_empty()
		var expect_moved: Variant = stage != "before_journal"
		check(rec.ok and total == {"fabric": 7} and ids.size() == 1 and moved == expect_moved and not InventoryJournal.exists(id),
				"16. interrupted %s: after recovery the 7 fabric are in exactly one place (%s), once, journal gone. %s" % [
				{"before_journal": "before the journal was written", "journal": "right after the journal", "profile": "after the backpack was saved",
				 "stash": "after the stash was saved (journal not removed)", "removed": "after it finished"}[stage],
				"the stash" if moved else "the backpack", rec.message])
	# Recovery is safe to run twice (it can itself be interrupted).
	var prof: Variant = ProfileStore.load_profile(id).data
	InventoryJournal.write(id, {"txn": "tx-unit2", "identity": id, "profile": {"rev": 6, "backpack": bp1}, "stash": {"world": world, "rev": 3, "container": st1}})
	var r1 := InventoryJournal.recover(id, prof, 1)
	InventoryJournal.write(id, {"txn": "tx-unit2", "identity": id, "profile": {"rev": 6, "backpack": bp1}, "stash": {"world": world, "rev": 3, "container": st1}})
	var r2 := InventoryJournal.recover(id, ProfileStore.load_profile(id).data, 1)
	var t2 := Inventory.totals([ProfileStore.load_profile(id).data.inventory.backpack, StashStore.load_stash(world, id).data.stash])
	check(r1.ok and r2.ok and t2 == {"fabric": 7} and r2.message.contains("already saved"), "recovering the same transfer twice changes nothing the second time")
	# A damaged journal is left alone and reported.
	var f := FileAccess.open(InventoryJournal.path_for(id), FileAccess.WRITE)
	f.store_string("{ not json")
	f.close()
	var bad := InventoryJournal.recover(id, ProfileStore.load_profile(id).data, 1)
	check(not bad.ok and InventoryJournal.exists(id), "a damaged journal is reported and left untouched (inventory paused, nothing guessed)")
	InventoryJournal.remove(id)
	# Stash isolation: another world has its own file.
	check(StashStore.load_stash("some_other_world", id).result == StashStore.Load.NEW, "another prison world has no stash for this player (stashes don't leak between worlds)")
	check(StashStore.path_for(world, id) != StashStore.path_for(world, "player-someone-else"), "each player's stash is its own file")


func _safe_json() -> void:
	var path := "user://m8unit/test.json"
	SafeJson.write(path, {"v": 1})
	SafeJson.write(path, {"v": 2})
	# Simulate a crash between "old -> .bak" and ".tmp -> file": the file is gone.
	DirAccess.rename_absolute(path, path + ".bak")
	var r := SafeJson.read(path)
	check(r.status == SafeJson.Status.OK_FROM_BACKUP and int(r.data.v) == 2, "a crash in the middle of a save falls back to the last good copy (.bak)")
	SafeJson.write(path, {"v": 3})
	check(int(SafeJson.read(path).data.v) == 3 and not FileAccess.file_exists(path + ".bak"), "the next save puts things right")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("garbage")
	f.close()
	check(SafeJson.read(path).status == SafeJson.Status.DAMAGED, "a damaged file with no backup is reported as damaged, not as empty")
