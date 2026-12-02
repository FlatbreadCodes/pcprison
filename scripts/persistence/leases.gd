extends RefCounted
## Leases: makes sure only one server at a time changes a player's saved data
## (their profile and backpack, and their cell stashes). Server only.
##
## Why: two servers on one machine share the profile folder. Without a lease, a
## player could be on two servers at once (or join a second server while a
## crashed first one is still "holding" them) and both would write their items:
## that's how items get duplicated or lost.
##
## Files, next to the profiles (user://player_profiles/leases/):
##   <identity>.json   the lease: {"server", "epoch", "heartbeat_unix", "expires_unix", "world"}
##   <identity>.lock/  a folder that exists only for a few milliseconds while one
##                     server reads or changes that player's lease or saves their data.
## Making a folder is atomic on Windows and Linux (it either makes it or says it's
## already there), so two servers can never both hold the .lock: that's the
## "mutex". Everything that decides or depends on who owns the lease happens
## while holding it.
##
## The lease:
##   - acquire(): taken when the player joins. Refused if another server's lease
##     hasn't expired. A free or expired lease is taken with epoch + 1.
##   - renew():   every RENEW_SECONDS while the player is online; pushes the expiry
##     out by LEASE_SECONDS (60 s).
##   - guard():   every save of the player's data runs inside guard(): lock, check
##     the lease is still ours (same server run, same epoch, not expired), write,
##     unlock. A server that lost its lease (it froze, the lease expired, another
##     server took it) can no longer write anything for that player.
##   - release(): when the player leaves or the server stops cleanly.
## After a crash nothing releases the lease. If the server that held it ran on this
## machine and its process is no longer running (its pid, recorded in the lease), the
## lease is taken over at once. Otherwise (another machine, or a server that is still
## running but stopped responding) it simply expires: the player can join again
## after at most LEASE_SECONDS.
##
## A .lock folder left by a server that crashed in those few milliseconds is cleared
## at once if its owner (the "owner" file inside: pid and machine) is a process on this
## machine that is no longer running, else after LOCK_STALE_SECONDS.
##
## Scope: this coordinates servers that share this machine's profile folder (the
## local profile store). Servers on other machines keep their own profiles anyway;
## a shared profile service later would do the same job with a database lock.

const SafeJson := preload("res://scripts/persistence/safe_json.gd")

const FOLDER := "user://player_profiles/leases"
## How long a lease lasts without being renewed (a crashed server's players wait at most this).
const DEFAULT_LEASE_SECONDS := 60.0
const RENEW_SECONDS := 15.0
## A .lock older than this was left by a crashed server.
const LOCK_STALE_SECONDS := 10.0
const LOCK_WAIT_MSEC := 1500

## Testing only (--lease-seconds=N): a shorter lease, to test expiry without waiting a minute.
static var lease_seconds := DEFAULT_LEASE_SECONDS


static func lease_path(identity: String) -> String:
	return "%s/%s.json" % [FOLDER, identity.validate_filename()]


static func _lock_path(identity: String) -> String:
	return "%s/%s.lock" % [FOLDER, identity.validate_filename()]


static func _now() -> float:
	return Time.get_unix_time_from_system()


## Takes the mutex for this player. Returns true, or false if it couldn't (busy).
static func _lock(identity: String) -> bool:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var path := _lock_path(identity)
	var start := Time.get_ticks_msec()
	while true:
		var err := DirAccess.make_dir_absolute(path)
		if err == OK:
			var owner := FileAccess.open(path + "/owner", FileAccess.WRITE)
			if owner:
				owner.store_string("%d %s" % [OS.get_process_id(), machine()])
				owner.close()
			return true
		if err != ERR_ALREADY_EXISTS:
			push_error("[Lease] Can't make %s: %s" % [path, error_string(err)])
			return false
		var age := _now() - float(FileAccess.get_modified_time(path))
		var owner_gone := false
		if FileAccess.file_exists(path + "/owner"):
			var parts := FileAccess.get_file_as_string(path + "/owner").split(" ", true, 1)
			var pid := int(parts[0])
			owner_gone = parts.size() == 2 and _gone(pid, parts[1])
		if owner_gone or age > LOCK_STALE_SECONDS:
			# Left by a server that stopped while holding it: move it out of the way
			# (one rename succeeds; anyone racing us gets an error and retries).
			var gone := "%s.stale-%d-%d" % [path, Time.get_ticks_usec(), randi()]
			if DirAccess.rename_absolute(path, gone) == OK:
				DirAccess.remove_absolute(gone + "/owner")
				DirAccess.remove_absolute(gone)
				print("[Lease] Cleared a lock on %s left by a %s." % [identity, "server process that is no longer running" if owner_gone else "stopped server (%d s old)" % int(age)])
			continue
		if Time.get_ticks_msec() - start > LOCK_WAIT_MSEC:
			return false
		OS.delay_msec(2)
	return false


static func _unlock(identity: String) -> void:
	DirAccess.remove_absolute(_lock_path(identity) + "/owner")
	DirAccess.remove_absolute(_lock_path(identity))


static func _read(identity: String) -> Dictionary:
	var file := SafeJson.read(lease_path(identity))
	if file.status == SafeJson.Status.DAMAGED:
		return {"damaged": true}
	return file.data


## This machine, as recorded in leases (so a pid is only compared on the machine it belongs to).
static func machine() -> String:
	var id := OS.get_unique_id()
	return id if id != "" else OS.get_environment("COMPUTERNAME") + OS.get_environment("HOSTNAME")


## Is this lease held (by anyone) right now? A lease whose server process, on this
## machine, has stopped is not held, even before it expires.
static func _live(lease: Dictionary) -> bool:
	if str(lease.get("server", "")) == "" or float(lease.get("expires_unix", 0)) <= _now():
		return false
	return not _holder_gone(lease)


## The lease's server ran on this machine and its process is no longer running.
static func _holder_gone(lease: Dictionary) -> bool:
	return _gone(int(lease.get("pid", 0)), str(lease.get("machine", "")))


## A process of this machine that has certainly stopped? (Unsure means no: then the
## lease or lock is left to expire, which is always safe.)
static func _gone(pid: int, on_machine: String) -> bool:
	if pid <= 0 or on_machine != machine() or pid == OS.get_process_id():
		return false
	return process_state(pid) == 0


## 1 = running, 0 = not running, -1 = can't tell. (Godot's OS.is_process_running() only
## knows processes this game started, so it can't be used for other servers.)
static func process_state(pid: int) -> int:
	match OS.get_name():
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			if not DirAccess.dir_exists_absolute("/proc/self"):
				return -1
			return 1 if DirAccess.dir_exists_absolute("/proc/%d" % pid) else 0
		"Windows":
			var output: Array = []
			var code := OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], output, true)
			if code != 0 or output.is_empty():
				return -1
			return 1 if str(output[0]).contains("\"%d\"" % pid) else 0
	return -1


## Takes the player's lease for this server run. Returns
## {"ok": bool, "epoch": int, "reason": String, "wait": int (seconds until it expires, if refused)}.
static func acquire(identity: String, server: String, world: String) -> Dictionary:
	if not _lock(identity):
		return {"ok": false, "epoch": 0, "reason": "the player's save is busy; try again in a moment", "wait": 2}
	var result := {}
	var lease := _read(identity)
	if lease.get("damaged", false):
		result = {"ok": false, "epoch": 0, "reason": "the player's lease file is damaged (%s); it has been left untouched" % lease_path(identity), "wait": 0}
	elif _live(lease) and str(lease.server) != server:
		var wait := int(ceilf(float(lease.expires_unix) - _now()))
		result = {"ok": false, "epoch": int(lease.get("epoch", 0)), "wait": wait,
				"reason": "this character is in play on another server (world '%s'). If that server stopped, you can join in %d s" % [str(lease.get("world", "?")), wait]}
	else:
		var epoch := int(lease.get("epoch", 0)) + 1
		var took_over := _live(lease) == false and str(lease.get("server", "")) != ""
		var gone := took_over and float(lease.get("expires_unix", 0)) > _now()
		var now := _now()
		var fresh := {"identity": identity, "server": server, "epoch": epoch, "world": world,
				"pid": OS.get_process_id(), "machine": machine(),
				"acquired_unix": now, "heartbeat_unix": now, "expires_unix": now + lease_seconds}
		var err := SafeJson.write(lease_path(identity), fresh)
		if err != OK:
			result = {"ok": false, "epoch": 0, "reason": "couldn't write the lease (%s)" % error_string(err), "wait": 0}
		else:
			result = {"ok": true, "epoch": epoch, "reason": "", "wait": 0}
			if gone:
				print("[Lease] %s: server %s held the lease but its process (pid %d) is no longer running; taken over at once as epoch %d." % [identity, str(lease.server), int(lease.pid), epoch])
			elif took_over:
				print("[Lease] %s: the lease of server %s had expired (it stopped without releasing it); taken over as epoch %d." % [identity, str(lease.server), epoch])
	_unlock(identity)
	return result


## Is the lease still ours? (Call with the mutex held.) Returns "" or why not.
static func _check(identity: String, server: String, epoch: int) -> String:
	var lease := _read(identity)
	if lease.get("damaged", false):
		return "lease file damaged"
	if str(lease.get("server", "")) != server or int(lease.get("epoch", -1)) != epoch:
		return "the lease now belongs to server %s (epoch %d)" % [str(lease.get("server", "")) if str(lease.get("server", "")) != "" else "none", int(lease.get("epoch", 0))]
	if float(lease.get("expires_unix", 0)) <= _now():
		return "the lease expired %d s ago" % int(_now() - float(lease.get("expires_unix", 0)))
	return ""


## Extends our lease. Returns "" or why it's no longer ours.
static func renew(identity: String, server: String, epoch: int) -> String:
	if not _lock(identity):
		return ""   # busy: not a reason to give up; the next renewal tries again
	var problem := _check(identity, server, epoch)
	if problem == "":
		var lease := _read(identity)
		lease.heartbeat_unix = _now()
		lease.expires_unix = _now() + lease_seconds
		if SafeJson.write(lease_path(identity), lease) != OK:
			problem = "couldn't write the lease"
	_unlock(identity)
	return problem


## Runs `work` (a Callable returning an Error) only if the lease is still ours,
## holding the mutex the whole time. Returns {"ok": bool, "reason": String, "error": Error}.
static func guard(identity: String, server: String, epoch: int, work: Callable) -> Dictionary:
	if not _lock(identity):
		return {"ok": false, "reason": "the player's save is busy", "error": ERR_BUSY}
	var problem := _check(identity, server, epoch)
	var result := {"ok": false, "reason": problem, "error": ERR_UNAUTHORIZED}
	if problem == "":
		var err: Error = work.call()
		result = {"ok": err == OK, "reason": "" if err == OK else "write failed: %s" % error_string(err), "error": err}
	_unlock(identity)
	return result


## Gives the lease up (the player left, or the server is stopping). Only if it's ours.
static func release(identity: String, server: String, epoch: int) -> void:
	if not _lock(identity):
		return   # it will expire by itself
	if _check(identity, server, epoch) == "":
		var lease := _read(identity)
		lease.server = ""
		lease.released_unix = _now()
		lease.expires_unix = 0
		SafeJson.write(lease_path(identity), lease)
	_unlock(identity)
