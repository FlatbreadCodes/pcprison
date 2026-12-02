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

const PROFILE_VERSION := 1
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
		"lease": {},             # which server has them online (see profiles.gd)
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
		# (No older profile versions exist yet. Migrations go here, like world_save.gd's.)
		return {"result": Load.UNUSABLE, "data": {}, "message": "no update from profile version %d" % version}
	# Fill in anything a newer build of this version added, without touching what's there.
	var defaults := fresh(identity)
	for key in defaults:
		if not data.has(key):
			data[key] = defaults[key]
	return {"result": Load.OK, "data": data, "message": ""}


static func save_profile(identity: String, data: Dictionary) -> Error:
	data["profile_version"] = PROFILE_VERSION
	return SafeJson.write(path_for(identity), data)
