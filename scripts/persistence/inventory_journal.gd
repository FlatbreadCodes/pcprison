extends RefCounted
## InventoryJournal: makes a move between the backpack and a cell stash all-or-nothing.
## Server only.
##
## The backpack is saved in the player's profile file and the stash in the world's
## stash file: two files, which can't be written in one step. A crash between the
## two writes could leave an item in both places (duplicated) or in neither (lost).
## So a transfer is written three times, in this order (inventory_service.gd):
##
##   1. the journal: user://player_profiles/journal/<identity>.json, holding the
##      *complete new contents* of both the backpack and the stash, and the "rev"
##      (save counter) each file will have once written. Its crash-safe rename is the
##      moment the transfer happens: before it, nothing changed; after it, the
##      transfer is certain to complete.
##   2. the profile (new backpack, rev + 1), 3. the stash file (new stash, rev + 1),
##   4. the journal is deleted.
##
## If the server stops anywhere in 2-4, the journal is still there. The next time
## that player's data is loaded (by any server, after taking their lease), recover()
## writes each part whose file has a lower rev than the journal's, then deletes the
## journal. Writing the same complete contents twice is harmless, so recovery can
## itself be interrupted and simply run again. A file with the journal's rev or
## higher already has the change and is left alone. The server never starts a new
## change for a player while their journal exists, so a journal can't be stale.

const SafeJson := preload("res://scripts/persistence/safe_json.gd")
const ProfileStore := preload("res://scripts/persistence/profile_store.gd")
const StashStore := preload("res://scripts/persistence/stash_store.gd")
const Inventory := preload("res://scripts/items/inventory.gd")

const FOLDER := "user://player_profiles/journal"


static func path_for(identity: String) -> String:
	return "%s/%s.json" % [FOLDER, identity.validate_filename()]


static func exists(identity: String) -> bool:
	var p := path_for(identity)
	return FileAccess.file_exists(p) or FileAccess.file_exists(p + ".bak")


static func write(identity: String, entry: Dictionary) -> Error:
	return SafeJson.write(path_for(identity), entry)


static func remove(identity: String) -> Error:
	var p := path_for(identity)
	var err := OK
	for candidate in [p, p + ".bak", p + ".tmp"]:
		if FileAccess.file_exists(candidate):
			var e := DirAccess.remove_absolute(candidate)
			if e != OK:
				err = e
	return err


## Finishes an interrupted transfer, if there is one. Call with the player's lease
## held (inside Leases.guard) and before their profile is used. `profile` is their
## loaded profile data; it is updated in place (and written) if needed.
## Returns {"ok": bool, "message": String, "recovered": bool}.
static func recover(identity: String, profile: Dictionary, epoch: int) -> Dictionary:
	var p := path_for(identity)
	if not exists(identity):
		# A journal that never finished being written (only its .tmp) is not a transfer.
		if FileAccess.file_exists(p + ".tmp"):
			DirAccess.remove_absolute(p + ".tmp")
		return {"ok": true, "message": "", "recovered": false}
	var file := SafeJson.read(p)
	if file.status == SafeJson.Status.DAMAGED:
		return {"ok": false, "message": "an unfinished transfer's journal can't be read (%s); left untouched" % file.error, "recovered": false}
	var entry: Dictionary = file.data
	var notes := PackedStringArray()
	if str(entry.get("identity", "")) != identity:
		return {"ok": false, "message": "journal belongs to someone else", "recovered": false}
	# The backpack (profile).
	var part: Dictionary = entry.get("profile", {})
	if not part.is_empty():
		if Inventory.check(part.get("backpack"), false) != "":
			return {"ok": false, "message": "journal's backpack is invalid", "recovered": false}
		var inv: Dictionary = profile.inventory
		if int(inv.rev) < int(part.rev):
			inv.backpack = part.backpack.duplicate(true)
			Inventory.normalise(inv.backpack)
			inv.rev = int(part.rev)
			profile.lease_epoch = epoch
			var err := ProfileStore.save_profile(identity, profile)
			if err != OK:
				return {"ok": false, "message": "couldn't write the profile while recovering (%s)" % error_string(err), "recovered": false}
			notes.append("backpack restored to save %d" % int(part.rev))
		else:
			notes.append("backpack already saved (save %d)" % int(inv.rev))
	# The stash (in whichever world the transfer happened).
	var spart: Dictionary = entry.get("stash", {})
	if not spart.is_empty():
		var world := str(spart.get("world", ""))
		var loaded := StashStore.load_stash(world, identity)
		if loaded.result == StashStore.Load.UNUSABLE:
			return {"ok": false, "message": "the stash in '%s' can't be read (%s); left untouched" % [world, loaded.message], "recovered": false}
		var stash: Dictionary = loaded.data
		if int(stash.rev) < int(spart.rev):
			stash.stash = spart.container.duplicate(true)
			Inventory.normalise(stash.stash)
			stash.rev = int(spart.rev)
			stash.lease_epoch = epoch
			var err2 := StashStore.save_stash(world, identity, stash)
			if err2 != OK:
				return {"ok": false, "message": "couldn't write the stash while recovering (%s)" % error_string(err2), "recovered": false}
			notes.append("stash in '%s' restored to save %d" % [world, int(spart.rev)])
		else:
			notes.append("stash in '%s' already saved (save %d)" % [world, int(stash.rev)])
	remove(identity)
	return {"ok": true, "message": "finished transfer %s: %s" % [str(entry.get("txn", "?")), ", ".join(notes)], "recovered": true}
