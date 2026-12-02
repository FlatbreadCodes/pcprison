extends Node
## Profiles (autoload): keeps the profile of every connected player. Server only;
## clients never see or send profile data.
##
## Only *persistent* identities ("player-…", see network.gd) have a profile. A
## session-only identity (a player key already in use) gets none, so two games
## can never write to the same profile.
##
## When it saves: when a player joins (load or create), when they leave, every
## 60 s for connected players (play time), and when the server stops. Each save
## writes the whole profile with a crash-safe write (safe_json.gd).
##
## Lease: the profile records which server run has the player online and when it
## last saved them ("lease"). Nothing depends on it yet; once profiles hold items
## or money, a server must refuse a player whose fresh lease belongs to another
## server, so the same profile can't be changed in two places at once.

const ProfileStore := preload("res://scripts/persistence/profile_store.gd")

const SAVE_EVERY := 60.0

## Server: identity -> {"data": Dictionary, "joined_msec": int, "usable": bool}.
var online := {}
var _timer := 0.0


func _ready() -> void:
	Network.player_registered.connect(_on_registered)
	Network.player_departed.connect(_on_departed)
	Network.session_ended.connect(func(_reason: String) -> void: save_all(true))


func _exit_tree() -> void:
	save_all(true)


## Server: a connected player's profile data (read-only use), or {}.
func profile_of(identity: String) -> Dictionary:
	var entry: Dictionary = online.get(identity, {})
	return entry.get("data", {}) if entry.get("usable", false) else {}


func _on_registered(_peer: int, info: Dictionary) -> void:
	if not multiplayer.is_server() or not info.get("persistent", false):
		return
	var identity: String = info.identity
	var loaded := ProfileStore.load_profile(identity)
	if loaded.result == ProfileStore.Load.UNUSABLE:
		# Never overwrite a profile we can't read: this session simply has none.
		push_warning("[Profile] %s (%s): %s. Playing without a profile; the file is left untouched." % [info.name, identity, loaded.message])
		online[identity] = {"data": {}, "joined_msec": Time.get_ticks_msec(), "usable": false}
		return
	var data: Dictionary = loaded.data
	var lease: Dictionary = data.get("lease", {})
	if not lease.is_empty() and lease.get("server", "") != Network.server_run_id() \
			and int(Time.get_unix_time_from_system()) - int(lease.get("heartbeat_unix", 0)) < SAVE_EVERY * 2:
		print("[Profile] Note: %s was online on another server run within the last %d s." % [info.name, int(SAVE_EVERY * 2)])
	var names: Array = data.names
	names.erase(info.name)
	names.push_front(info.name)
	data.names = names.slice(0, ProfileStore.MAX_NAMES)
	data.last_role = info.role
	data.sessions = int(data.sessions) + 1
	online[identity] = {"data": data, "joined_msec": Time.get_ticks_msec(), "usable": true}
	_save(identity, true)
	print("[Profile] %s %s profile for %s: session %d, first seen %s." % ["Created" if loaded.result == ProfileStore.Load.NEW else "Loaded",
			identity, info.name, int(data.sessions), Time.get_datetime_string_from_unix_time(int(data.created_unix), true)])


func _on_departed(_peer: int, info: Dictionary) -> void:
	if not multiplayer.is_server() or not online.has(info.get("identity", "")):
		return
	_save(info.identity, false)
	online.erase(info.identity)


func _process(delta: float) -> void:
	_timer += delta
	if _timer >= SAVE_EVERY:
		_timer = 0.0
		save_all(false)


## Saves every connected player's profile; `releasing` clears their lease (the server is stopping).
func save_all(releasing: bool) -> void:
	for identity in online.keys():
		_save(identity, not releasing)
	if releasing:
		online.clear()


## Adds the play time since the last save, stamps the lease (or clears it), and writes.
func _save(identity: String, keep_lease: bool) -> void:
	var entry: Dictionary = online.get(identity, {})
	if not entry.get("usable", false):
		return
	var data: Dictionary = entry.data
	var now_msec := Time.get_ticks_msec()
	var now := int(Time.get_unix_time_from_system())
	data.play_seconds = int(data.play_seconds) + int((now_msec - int(entry.joined_msec)) / 1000)
	entry.joined_msec = now_msec - (now_msec - int(entry.joined_msec)) % 1000  # carry the part-second
	data.last_seen_unix = now
	var world := Network.current_world()
	if world != "":
		data.worlds[world] = now
	data.lease = {"server": Network.server_run_id(), "heartbeat_unix": now} if keep_lease else {}
	var err := ProfileStore.save_profile(identity, data)
	if err != OK:
		push_error("[Profile] Could not save %s: %s" % [identity, error_string(err)])
