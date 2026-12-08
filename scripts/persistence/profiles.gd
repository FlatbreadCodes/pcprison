extends Node
## Profiles (autoload): keeps the profile of every connected player. Server only;
## clients never see or send profile data.
##
## Only *persistent* identities ("player-…", see network.gd) have a profile. A
## session-only identity (a player key already in use) gets none, so two games
## can never write to the same profile, and it has no saved inventory.
##
## Lease (Milestone 8, leases.gd): before a player is let in, admit() takes their
## lease. If another server still holds it, they are refused ("in play on another
## server"). Every save of their profile runs inside Leases.guard(), so a server
## that lost the lease can't overwrite newer data. The lease is renewed every
## Leases.RENEW_SECONDS and released when they leave or the server stops. If it's
## lost (another server took it over after it expired) the player is disconnected.
##
## On joining, any unfinished backpack/stash transfer is finished first
## (inventory_journal.gd), then the profile (with its backpack) is used.
##
## Raids (Milestone 9, raid_sessions.gd): begin_raid() writes the in-a-raid marker;
## end_raid() is the extraction (or abandoning): ONE crash-safe write that sets the
## new backpack, clears the marker and logs the raid, so a crash leaves either the
## old file (not extracted: the backpack taken in) or the new one (extracted), never
## both. A profile still marked as in a raid when it's loaded is abandoned, unless
## this server is holding that very raid for the player (they're reconnecting within
## the 3-minute window): then the raid resumes. While a raid is held for a
## disconnected player their entry stays here ("away") and keeps the lease, so no
## other server can use their backpack meanwhile.
##
## When it saves: when a player joins (load or create), when they leave, every
## 60 s for connected players (play time), when the server stops, and at once
## whenever their backpack changes (commit_backpack / inventory_service.gd).

const ProfileStore := preload("res://scripts/persistence/profile_store.gd")
const Leases := preload("res://scripts/persistence/leases.gd")
const InventoryJournal := preload("res://scripts/persistence/inventory_journal.gd")
const CrashPoints := preload("res://scripts/persistence/crash_points.gd")

const SAVE_EVERY := 60.0

## Server: a player's backpack could be used (true) or changed (rev) here: inventory_service.gd listens.
signal inventory_ready(identity: String)

## Server: identity -> {"data": Dictionary, "joined_msec": int, "usable": bool, "epoch": int,
##   "inventory": bool (backpack may be used), "why": String (why not)}.
## What a player is told when their last run ended without extraction (decisions D2/D3).
const ABANDONED_NOTICE := "Your last scavenging run ended before you extracted. You kept what you took in; anything you found there is lost."

var online := {}
## Server: leases taken by admit() for players not registered yet: identity -> epoch.
var _admitted := {}
var _timer := 0.0
var _renew_timer := 0.0


func _ready() -> void:
	Network.player_registered.connect(_on_registered)
	Network.player_departed.connect(_on_departed)
	Network.session_ended.connect(func(_reason: String) -> void: save_all(true))


func _exit_tree() -> void:
	save_all(true)


## Testing only (--lease-seconds=N).
func set_lease_seconds(seconds: float) -> void:
	Leases.lease_seconds = seconds
	print("[Lease] TESTING: leases last %d s (normally %d)." % [int(seconds), int(Leases.DEFAULT_LEASE_SECONDS)])


## Server: a connected player's profile data (read-only use), or {}.
func profile_of(identity: String) -> Dictionary:
	var entry: Dictionary = online.get(identity, {})
	return entry.get("data", {}) if entry.get("usable", false) else {}


## Server, called by network.gd before letting a player in. Takes their lease.
## Returns "" (in) or the reason they're refused.
func admit(identity: String) -> String:
	if not identity.begins_with("player-"):
		return ""
	var got := Leases.acquire(identity, Network.server_run_id(), Network.current_world_name())
	if not got.ok:
		print("[Lease] Refused %s: %s." % [identity, got.reason])
		return "Can't join: %s." % got.reason
	_admitted[identity] = int(got.epoch)
	print("[Lease] %s: lease taken by this server (epoch %d)." % [identity, int(got.epoch)])
	if online.has(identity) and online[identity].get("away", false):
		# They're back while a raid is held for them: the new epoch replaces the away entry
		# (whose epoch is no longer the lease's: renewing it would fail).
		online.erase(identity)
	return ""


## Server: may this player's backpack be used and changed? ("" = yes, else why not.)
func inventory_problem(identity: String) -> String:
	if not identity.begins_with("player-"):
		return "This game's player key is already in use here, so this session has no saved inventory."
	var entry: Dictionary = online.get(identity, {})
	if entry.is_empty():
		return "Your inventory isn't loaded."
	if not entry.get("inventory", false):
		return str(entry.get("why", "Your inventory isn't available."))
	return ""


## Server: the player's backpack container (the live copy; don't change it directly).
func backpack(identity: String) -> Dictionary:
	return online[identity].data.inventory.backpack


func backpack_rev(identity: String) -> int:
	return int(online[identity].data.inventory.rev)


func lease_epoch(identity: String) -> int:
	return int(online.get(identity, {}).get("epoch", 0))


## Server: runs `work` (returns Error) while holding the player's lease. On losing
## the lease the player is disconnected. Returns {"ok", "reason", "error"}.
func guarded(identity: String, work: Callable) -> Dictionary:
	var entry: Dictionary = online.get(identity, {})
	if not entry.get("usable", false):
		return {"ok": false, "reason": "no profile", "error": ERR_UNAVAILABLE}
	var result := Leases.guard(identity, Network.server_run_id(), int(entry.epoch), work)
	if result.error == ERR_UNAUTHORIZED:
		_lost(identity, result.reason)
	return result


## Server: saves a new backpack (a change inside the backpack only). One crash-safe
## write of the profile, lease-checked. On success the new backpack is live.
## Returns "" or why it wasn't saved (then nothing changed).
func commit_backpack(identity: String, new_backpack: Dictionary) -> String:
	var entry: Dictionary = online[identity]
	var data: Dictionary = entry.data.duplicate(true)
	data.inventory.backpack = new_backpack
	data.inventory.rev = int(data.inventory.rev) + 1
	data.lease_epoch = int(entry.epoch)
	var result := guarded(identity, func() -> Error: return ProfileStore.save_profile(identity, data))
	if not result.ok:
		return "Not saved (%s); nothing changed." % result.reason
	entry.data.inventory = data.inventory
	entry.data.lease_epoch = data.lease_epoch
	return ""


## Server: the profile data with a new backpack, ready to write (used by transfers).
func profile_with(identity: String, new_backpack: Dictionary) -> Dictionary:
	var entry: Dictionary = online[identity]
	var data: Dictionary = entry.data.duplicate(true)
	data.inventory.backpack = new_backpack
	data.inventory.rev = int(data.inventory.rev) + 1
	data.lease_epoch = int(entry.epoch)
	return data


## Server: after a transfer's files are written, make its new profile the live one.
func adopt(identity: String, data: Dictionary) -> void:
	online[identity].data.inventory = data.inventory
	online[identity].data.lease_epoch = data.lease_epoch


## Server: stop using this player's inventory for the rest of the session (a save
## failed in a way that needs a fresh load); their data is left as it is on disk.
func suspend_inventory(identity: String, why: String) -> void:
	if online.has(identity):
		online[identity].inventory = false
		online[identity].why = why
		push_error("[Inventory] %s: inventory paused for this session: %s" % [identity, why])


func _on_registered(_peer: int, info: Dictionary) -> void:
	if not multiplayer.is_server() or not info.get("persistent", false):
		return
	var identity: String = info.identity
	var epoch := int(_admitted.get(identity, 0))
	_admitted.erase(identity)
	if epoch == 0:
		# Not admitted (shouldn't happen: network.gd admits every persistent identity).
		online[identity] = {"data": {}, "joined_msec": Time.get_ticks_msec(), "usable": false, "epoch": 0, "inventory": false, "why": "No lease."}
		return
	var out := {}   # (a lambda can't assign the function's variables: it fills this instead)
	# Load (and finish any interrupted transfer) while holding the lease.
	var result := Leases.guard(identity, Network.server_run_id(), epoch, func() -> Error:
		out.loaded = ProfileStore.load_profile(identity)
		if out.loaded.result != ProfileStore.Load.UNUSABLE:
			out.recovered = InventoryJournal.recover(identity, out.loaded.data, epoch)
		return OK)
	var loaded: Dictionary = out.get("loaded", {})
	var recovered: Dictionary = out.get("recovered", {})
	if not result.ok:
		push_warning("[Profile] %s: %s. Playing without a profile." % [identity, result.reason])
		online[identity] = {"data": {}, "joined_msec": Time.get_ticks_msec(), "usable": false, "epoch": epoch, "inventory": false, "why": "Your save couldn't be loaded."}
		return
	if loaded.result == ProfileStore.Load.UNUSABLE:
		# Never overwrite a profile we can't read: this session simply has none.
		push_warning("[Profile] %s (%s): %s. Playing without a profile; the file is left untouched." % [info.name, identity, loaded.message])
		online[identity] = {"data": {}, "joined_msec": Time.get_ticks_msec(), "usable": false, "epoch": epoch, "inventory": false,
				"why": "Your saved profile can't be read, so your inventory is unavailable this session (the file is kept)."}
		return
	var data: Dictionary = loaded.data
	var inv_ok := true
	var why := ""
	if recovered.get("recovered", false):
		print("[Inventory] %s: %s." % [identity, recovered.message])
	elif not recovered.get("ok", true):
		inv_ok = false
		why = "An unfinished item transfer couldn't be completed, so your inventory is paused this session (nothing was changed)."
		push_error("[Inventory] %s: %s" % [identity, recovered.message])
	if int(data.get("lease_epoch", 0)) > epoch:
		inv_ok = false
		why = "Your save was written by a newer lease; your inventory is paused this session."
		push_error("[Lease] %s: profile written under epoch %d, ours is %d." % [identity, int(data.lease_epoch), epoch])
	var notice := ""
	var marker: Dictionary = data.get("raid", {})
	if not marker.is_empty():
		var sessions := get_tree().get_first_node_in_group("raid_sessions")
		if sessions and sessions.can_resume(identity, str(marker.get("raid_id", ""))):
			print("[Raid] %s: still in raid %s on this server; resuming it." % [identity, str(marker.raid_id)])
		else:
			# Decisions D2/D3: a raid that can't be resumed is over. The backpack on disk is
			# the one taken in (raid loot is only ever written by extraction): keep it.
			_log_raid(data, str(marker.get("raid_id", "?")), "abandoned")
			print("[Raid] %s: raid %s ended without extraction (%s); they keep the backpack they took in." % [identity, str(marker.get("raid_id", "?")),
					"the server that ran it stopped" if str(marker.get("server", "")) != Network.server_run_id() else "it's no longer held for them"])
			notice = ABANDONED_NOTICE
	elif not data.get("raid_log", []).is_empty() and data.raid_log[-1] is Dictionary and data.raid_log[-1].get("untold", false):
		data.raid_log[-1].erase("untold")   # saved below
		notice = ABANDONED_NOTICE
	var names: Array = data.names
	names.erase(info.name)
	names.push_front(info.name)
	data.names = names.slice(0, ProfileStore.MAX_NAMES)
	data.last_role = info.role
	data.sessions = int(data.sessions) + 1
	online[identity] = {"data": data, "joined_msec": Time.get_ticks_msec(), "usable": true, "epoch": epoch, "inventory": inv_ok, "why": why, "notice": notice}
	_save(identity, true)
	print("[Profile] %s %s profile for %s: session %d, first seen %s." % ["Created" if loaded.result == ProfileStore.Load.NEW else "Loaded",
			identity, info.name, int(data.sessions), Time.get_datetime_string_from_unix_time(int(data.created_unix), true)])
	inventory_ready.emit(identity)


func _on_departed(_peer: int, info: Dictionary) -> void:
	var identity: String = info.get("identity", "")
	if not multiplayer.is_server():
		return
	if _admitted.has(identity):   # let in but gone before registering
		Leases.release(identity, Network.server_run_id(), int(_admitted[identity]))
		_admitted.erase(identity)
	if not online.has(identity):
		return
	var sessions := get_tree().get_first_node_in_group("raid_sessions")
	if sessions and sessions.holds(identity) and not online[identity].get("lost", false):
		# A raid is held for them (decision D2): keep the profile and the lease until they
		# come back or the raid is abandoned (release_away).
		online[identity].away = true
		_save(identity, true)
		print("[Lease] %s: kept while their raid is held for them." % identity)
		return
	_save(identity, false)
	var entry: Dictionary = online[identity]
	online.erase(identity)
	if int(entry.get("epoch", 0)) > 0 and not entry.get("lost", false):
		Leases.release(identity, Network.server_run_id(), int(entry.epoch))
		print("[Lease] %s: lease released." % identity)


func _process(delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_timer += delta
	_renew_timer += delta
	if _renew_timer >= minf(Leases.RENEW_SECONDS, Leases.lease_seconds / 3.0):
		_renew_timer = 0.0
		for identity in online.keys():
			var entry: Dictionary = online[identity]
			if int(entry.get("epoch", 0)) > 0 and not entry.get("lost", false):
				var problem := Leases.renew(identity, Network.server_run_id(), int(entry.epoch))
				if problem != "":
					_lost(identity, problem)
	if _timer >= SAVE_EVERY:
		_timer = 0.0
		save_all(false)


## Saves every connected player's profile; `releasing` also gives up their leases (the server is stopping).
func save_all(releasing: bool) -> void:
	for identity in online.keys():
		_save(identity, not releasing)
		if releasing:
			var entry: Dictionary = online[identity]
			if int(entry.get("epoch", 0)) > 0 and not entry.get("lost", false):
				Leases.release(identity, Network.server_run_id(), int(entry.epoch))
	for identity in _admitted:
		if releasing:
			Leases.release(identity, Network.server_run_id(), int(_admitted[identity]))
	if releasing:
		online.clear()
		_admitted.clear()


## Adds the play time since the last save, stamps the lease copy, and writes (lease-checked).
func _save(identity: String, keep_lease: bool) -> void:
	var entry: Dictionary = online.get(identity, {})
	if not entry.get("usable", false) or entry.get("lost", false):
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
	data.lease = {"server": Network.server_run_id(), "epoch": int(entry.epoch), "heartbeat_unix": now} if keep_lease else {}
	data.lease_epoch = int(entry.epoch)
	var result := guarded(identity, func() -> Error: return ProfileStore.save_profile(identity, data))
	if not result.ok and result.error != ERR_UNAUTHORIZED:
		push_error("[Profile] Could not save %s: %s" % [identity, result.reason])


## The lease is no longer ours: never write for this player again; disconnect them.
func _lost(identity: String, reason: String) -> void:
	var entry: Dictionary = online.get(identity, {})
	if entry.is_empty() or entry.get("lost", false):
		return
	entry.lost = true
	entry.inventory = false
	entry.why = "This server no longer holds your save."
	push_error("[Lease] %s: lease lost (%s). Nothing more is saved for them here; disconnecting." % [identity, reason])
	var peer := Network.peer_for_identity(identity)
	if peer != 0:
		Network.kick(peer, "Your character's save is now held by another server (this server lost it: %s)." % reason)


# --- Raids (Milestone 9) ------------------------------------------------------------------

## Server: the player's raid marker ({} = not in a raid).
func raid_marker(identity: String) -> Dictionary:
	return online.get(identity, {}).get("data", {}).get("raid", {})


## Server: a message for the player from loading their profile (e.g. a raid that ended), once.
func take_notice(identity: String) -> String:
	var entry: Dictionary = online.get(identity, {})
	var text := str(entry.get("notice", ""))
	entry.erase("notice")
	return text


## Server: marks the player as in a raid (one guarded write; the backpack is untouched).
## Returns "" or why not (then nothing changed).
func begin_raid(identity: String, marker: Dictionary) -> String:
	var entry: Dictionary = online.get(identity, {})
	if not entry.get("usable", false) or entry.get("lost", false):
		return "Your profile isn't available."
	if not raid_marker(identity).is_empty():
		return "You're already in a scavenging run."
	var data: Dictionary = entry.data.duplicate(true)
	data.raid = marker.duplicate()
	data.lease_epoch = int(entry.epoch)
	var result := guarded(identity, func() -> Error: return ProfileStore.save_profile(identity, data))
	if not result.ok:
		return "Couldn't save that you're deploying (%s); you stay here." % result.reason
	entry.data.raid = data.raid
	return ""


## Server: ends the raid `raid_id`. With a backpack (extraction) it becomes the saved
## backpack; with null (abandoned) the backpack taken in stays. ONE crash-safe, lease-
## guarded write: the backpack, the cleared marker and the log entry land together or
## not at all. Returns "" or why not (then nothing changed, and the raid goes on).
func end_raid(identity: String, raid_id: String, new_backpack: Variant, outcome: String) -> String:
	var entry: Dictionary = online.get(identity, {})
	if not entry.get("usable", false) or entry.get("lost", false):
		return "your profile isn't available"
	if str(raid_marker(identity).get("raid_id", "")) != raid_id:
		return "that run isn't the one on your profile"
	var data: Dictionary = entry.data.duplicate(true)
	if new_backpack is Dictionary:
		data.inventory.backpack = new_backpack
		data.inventory.rev = int(data.inventory.rev) + 1
	# Ended while they're away (the reconnect window ran out): tell them next time they join.
	_log_raid(data, raid_id, outcome, entry.get("away", false) and outcome != "extracted")
	data.lease_epoch = int(entry.epoch)
	CrashPoints.at("extract_before_write" if outcome == "extracted" else "abandon_before_write")
	var result := guarded(identity, func() -> Error: return ProfileStore.save_profile(identity, data))
	if not result.ok:
		return "not saved (%s)" % result.reason
	CrashPoints.at("extract_after_write" if outcome == "extracted" else "abandon_after_write")
	entry.data.inventory = data.inventory
	entry.data.raid = data.raid
	entry.data.raid_log = data.raid_log
	entry.data.lease_epoch = data.lease_epoch
	return ""


## Server: the raid held for a disconnected player is over: save and release their lease.
func release_away(identity: String) -> void:
	var entry: Dictionary = online.get(identity, {})
	if entry.is_empty() or not entry.get("away", false):
		return
	_save(identity, false)
	online.erase(identity)
	if int(entry.get("epoch", 0)) > 0 and not entry.get("lost", false):
		Leases.release(identity, Network.server_run_id(), int(entry.epoch))
		print("[Lease] %s: lease released." % identity)


## Clears the marker and remembers the raid (in a profile dictionary, not saved here).
func _log_raid(data: Dictionary, raid_id: String, outcome: String, untold := false) -> void:
	data.raid = {}
	var log: Array = data.get("raid_log", [])
	var e := {"raid_id": raid_id, "outcome": outcome, "unix": int(Time.get_unix_time_from_system())}
	if untold:
		e.untold = true   # (cleared once the player has been told, when they next join)
	log.append(e)
	data.raid_log = log.slice(maxi(0, log.size() - ProfileStore.RAID_LOG_SIZE))
