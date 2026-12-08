extends RefCounted
## ProfileStore: where player profiles are kept. Server only.
##
## A *player profile* is what belongs to a player everywhere, not to one prison:
## who they are, when they first and last played, the names they used, and later
## (not yet) their money, stash, unlocks and career progress. It is separate from
## the world save (world_save.gd), which holds what belongs to one prison (its NPCs
## and what they remember, duties, reports, discipline records).
##
## This is the local backend: one JSON file per identity, crash-safe, in
##   user://player_profiles/<identity>.json
## on the machine running the server (every world that server hosts shares them).
## To keep profiles independent of any one server later, replace this class with
## one that talks to a shared service; profiles.gd only calls load_profile(),
## save_profile() and the schema helpers below.
##
## Profiles have their own version (PROFILE_VERSION), separate from world saves,
## with the same rules: older ones are copied, then migrated; newer or damaged
## ones are never overwritten (the player gets a session-only profile instead).

const SafeJson := preload("res://scripts/persistence/safe_json.gd")
const Inventory := preload("res://scripts/items/inventory.gd")
const ItemDB := preload("res://scripts/items/item_db.gd")

## 1 = Milestone 6. 2 = Milestone 8: the backpack ("inventory") and "lease_epoch".
## 3 = Milestone 9: "raid" (the in-a-raid marker), "raid_log" and "realm".
const PROFILE_VERSION := 3
## Milestone 9 (decision D4): the realm a profile's items belong to. Every world on this
## machine is realm "local" for now; a profile from another realm isn't used here.
const REALM := "local"
## How many finished raids (extracted or abandoned) a profile remembers.
const RAID_LOG_SIZE := 20
const FOLDER := "user://player_profiles"
const BACKUPS := "user://player_profiles/backups"
const MAX_NAMES := 5

enum Load { NEW, OK, MIGRATED, UNUSABLE }


static func path_for(identity: String) -> String:
	return "%s/%s.json" % [FOLDER, identity.validate_filename()]


## A brand-new profile.
static func fresh(identity: String) -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	return {
		"profile_version": PROFILE_VERSION,
		"identity": identity,
		"created_unix": now,
		"last_seen_unix": now,
		"names": [],             # names this player used, most recent first
		"last_role": "",
		"sessions": 0,           # times they joined a server
		"play_seconds": 0,
		"worlds": {},            # world name -> last unix time they were there
		"lease": {},             # a copy, for reading, of who had them online (the real lease: leases.gd)
		"lease_epoch": 0,        # the lease epoch of the server that last wrote this file
		"inventory": {"rev": 0, "backpack": Inventory.make(ItemDB.backpack_slots())},
		# Milestone 9. raid: {} when not in a raid, else {"raid_id", "server", "epoch", "world",
		# "instance", "started_unix"}. While it's set the backpack above is the one the player
		# took into the raid; only extraction (or abandoning the raid) changes that.
		"raid": {},
		"raid_log": [],          # [{"raid_id", "outcome": "extracted"/"abandoned", "unix"}], newest last
		"realm": REALM,
	}


## Loads a profile. Returns {"result": Load, "data": Dictionary, "message": String}.
## NEW: no profile yet (data is a fresh one). UNUSABLE: the file is damaged or from
## a newer game; data is empty and the file must not be written.
static func load_profile(identity: String) -> Dictionary:
	var file := SafeJson.read(path_for(identity))
	match file.status:
		SafeJson.Status.MISSING:
			return {"result": Load.NEW, "data": fresh(identity), "message": ""}
		SafeJson.Status.DAMAGED:
			return {"result": Load.UNUSABLE, "data": {}, "message": "profile file can't be read (%s)" % file.error}
	var data: Dictionary = file.data
	if str(data.get("identity", "")) != identity:
		return {"result": Load.UNUSABLE, "data": {}, "message": "profile file belongs to %s" % str(data.get("identity", "?"))}
	var version := int(data.get("profile_version", 0))
	if version > PROFILE_VERSION:
		return {"result": Load.UNUSABLE, "data": {}, "message": "profile is version %d, newer than this game's %d" % [version, PROFILE_VERSION]}
	if version < PROFILE_VERSION:
		var backup := "%s/%s-v%d-%s.json" % [BACKUPS, identity.validate_filename(), version, SafeJson.stamp()]
		if SafeJson.copy(file.path, backup) != OK:
			return {"result": Load.UNUSABLE, "data": {}, "message": "couldn't back up the old profile before updating it"}
		for v in range(version, PROFILE_VERSION):
			var problem := _migrate(v, data, identity)
			if problem != "":
				return {"result": Load.UNUSABLE, "data": {}, "message": "updating the profile from version %d failed: %s (a copy is in %s)" % [v, problem, backup]}
			data["profile_version"] = v + 1
		print("[Profile] %s: updated from profile version %d to %d (the original is kept in %s)." % [identity, version, PROFILE_VERSION, backup])
	# Fill in anything a newer build of this version added, without touching what's there.
	var defaults := fresh(identity)
	for key in defaults:
		if not data.has(key):
			data[key] = defaults[key]
	# The backpack: checked, never thrown away. A backpack that isn't valid makes the
	# whole profile unusable for this session (left untouched for someone to look at).
	if str(data.get("realm", REALM)) != REALM:
		return {"result": Load.UNUSABLE, "data": {}, "message": "profile belongs to realm '%s', this server is realm '%s'" % [str(data.realm), REALM]}
	if not (data.get("raid") is Dictionary) or not (data.get("raid_log") is Array):
		return {"result": Load.UNUSABLE, "data": {}, "message": "its raid section isn't valid"}
	var inv: Variant = data.get("inventory")
	if not (inv is Dictionary):
		return {"result": Load.UNUSABLE, "data": {}, "message": "its inventory section isn't a JSON object"}
	var problem := Inventory.check(inv.get("backpack"), false)
	if problem != "":
		return {"result": Load.UNUSABLE, "data": {}, "message": "its backpack is invalid (%s)" % problem}
	inv.rev = int(inv.get("rev", 0))
	data.lease_epoch = int(data.get("lease_epoch", 0))
	Inventory.normalise(inv.backpack)
	Inventory.ensure_size(inv.backpack, ItemDB.backpack_slots())
	return {"result": Load.OK if version == PROFILE_VERSION else Load.MIGRATED, "data": data, "message": ""}


## Profile version N -> N + 1, in memory. Returns "" or what went wrong.
static func _migrate(from_version: int, data: Dictionary, identity: String) -> String:
	match from_version:
		1:
			# Milestone 6 -> 8: an empty backpack. Everything else is unchanged.
			if data.has("inventory"):
				return "it already has an inventory section"
			data["inventory"] = {"rev": 0, "backpack": Inventory.make(ItemDB.backpack_slots())}
			data["lease_epoch"] = 0
			return ""
		2:
			# Milestone 8 -> 9: not in a raid, no raids yet, realm "local". The backpack is unchanged.
			if data.has("raid"):
				return "it already has a raid section"
			data["raid"] = {}
			data["raid_log"] = []
			data["realm"] = REALM
			return ""
	return "there is no update from profile version %d" % from_version


static func save_profile(identity: String, data: Dictionary) -> Error:
	data["profile_version"] = PROFILE_VERSION
	return SafeJson.write(path_for(identity), data)
