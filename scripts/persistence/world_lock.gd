extends RefCounted
## WorldLock: only one server process at a time may run (and so write) a prison world.
## Server only (dedicated servers and hosts alike; main.gd takes it before the world starts).
##
## Without it, two servers started on the same world on one PC both load it and then keep
## overwriting each other's world save (NPCs, duties, reports, discipline, player cells).
## Player data was already protected by per-player leases (leases.gd); this protects the
## world itself.
##
## The lock is a folder, user://saves/<world>.lock/, holding owner.json:
##   {"pid", "machine", "program", "start" (process start time where known),
##    "world", "mode" ("dedicated" or "host"), "port", "started_unix"}
## It's made complete in a temporary folder and then renamed into place. A rename onto a
## folder that already exists fails (Windows, and Linux for a non-empty folder), so exactly
## one server gets it, and the lock is never seen without its owner file.
##
## A lock that's already there is only taken over if its owner is certainly gone: the same
## machine, and its process has stopped (or the pid now belongs to a different program).
## Anything uncertain (an unreadable owner file, another machine, a process check that
## can't tell) refuses the second server. That can leave a lock behind only in a case a
## person must look at; the refusal says which folder to delete once they're sure no
## server is running. A live server never loses its lock, and it isn't checked again
## while running (nothing takes it away).
## The lock is released when the server stops normally (session end, window closed, quit).

const SafeJson := preload("res://scripts/persistence/safe_json.gd")
const ProcessCheck := preload("res://scripts/persistence/process_check.gd")

const FOLDER := "user://saves"

## The world this process holds, or "".
static var held := ""


static func lock_path(world: String) -> String:
	return "%s/%s.lock" % [FOLDER, world.validate_filename()]


## Takes the lock for `world`. Returns {"ok": bool, "reason": String}.
static func acquire(world: String, mode: String, port: int) -> Dictionary:
	if held == world:
		return {"ok": true, "reason": ""}
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var path := lock_path(world)
	for attempt in 3:
		var tmp := "%s.new-%d-%d" % [path, OS.get_process_id(), Time.get_ticks_usec()]
		DirAccess.make_dir_absolute(tmp)
		var owner := ProcessCheck.me()
		owner.merge({"world": world, "mode": mode, "port": port, "started_unix": int(Time.get_unix_time_from_system())})
		var f := FileAccess.open(tmp + "/owner.json", FileAccess.WRITE)
		if f == null:
			DirAccess.remove_absolute(tmp)
			return {"ok": false, "reason": "couldn't write the world lock in %s (%s)" % [FOLDER, error_string(FileAccess.get_open_error())]}
		f.store_string(JSON.stringify(owner, "\t"))
		f.close()
		if not DirAccess.dir_exists_absolute(path) and DirAccess.rename_absolute(tmp, path) == OK:
			held = world
			print("[World] Lock taken for world '%s' (%s)." % [world, ProjectSettings.globalize_path(path)])
			return {"ok": true, "reason": ""}
		_remove(tmp)
		# Someone holds it (or got it a moment before us): is that server still running?
		var judged := FileAccess.get_file_as_string(path + "/owner.json")
		var verdict := _owner_gone(path)
		if not verdict.gone:
			return {"ok": false, "reason": verdict.reason}
		# Certainly stopped: move its lock aside (one rename wins), then try again.
		var aside := "%s.stale-%d-%d" % [path, OS.get_process_id(), Time.get_ticks_usec()]
		if DirAccess.rename_absolute(path, aside) == OK:
			if FileAccess.get_file_as_string(aside + "/owner.json") != judged:
				# In the moment between checking and moving, another server replaced the stale
				# lock with its own live one: put it back and stop.
				if DirAccess.rename_absolute(aside, path) != OK:
					push_error("[World] Couldn't put back the world lock of another server (%s): stop all servers on '%s' and start one again." % [aside, world])
				return {"ok": false, "reason": "another server took world '%s' at the same moment" % world}
			print("[World] World '%s' was locked by a server that is no longer running (%s); taking it over." % [world, verdict.reason])
			_remove(aside)
	return {"ok": false, "reason": "couldn't take the world lock for '%s' (another server keeps taking it)" % world}


## Releases our lock (normal shutdown). Only removes a lock whose owner is this process.
static func release() -> void:
	if held == "":
		return
	var path := lock_path(held)
	var owner: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + "/owner.json"))
	if owner is Dictionary and int(owner.get("pid", 0)) == OS.get_process_id() and str(owner.get("machine", "")) == ProcessCheck.machine():
		_remove(path)
		print("[World] Lock released for world '%s'." % held)
	held = ""


## {"gone": bool, "reason": String}: gone only when certain.
static func _owner_gone(path: String) -> Dictionary:
	var where := ProjectSettings.globalize_path(path)
	var owner: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + "/owner.json"))
	if not (owner is Dictionary):
		return {"gone": false, "reason": "the world is locked, but its lock can't be read. If no server is running this world, delete the folder %s and start again" % where}
	var who := "%s server (pid %d) started %s" % [str(owner.get("mode", "?")), int(owner.get("pid", 0)),
			Time.get_datetime_string_from_unix_time(int(owner.get("started_unix", 0)), true)]
	if str(owner.get("machine", "")) != ProcessCheck.machine():
		return {"gone": false, "reason": "the world is already running on another computer (%s). If it isn't, delete the folder %s" % [who, where]}
	match ProcessCheck.state(int(owner.get("pid", 0)), str(owner.get("program", "")), str(owner.get("start", ""))):
		ProcessCheck.State.GONE:
			return {"gone": true, "reason": "%s, which has stopped" % who}
		ProcessCheck.State.OTHER_PROGRAM:
			return {"gone": true, "reason": "%s; that process id now belongs to another program" % who}
		ProcessCheck.State.RUNNING:
			return {"gone": false, "reason": "the world is already running on this computer (%s, port %s). Stop that server first, or use another --world" % [who, str(owner.get("port", "?"))]}
	return {"gone": false, "reason": "the world is locked by %s and this computer can't tell whether it's still running. If no server is running this world, delete the folder %s" % [who, where]}


static func _remove(dir: String) -> void:
	DirAccess.remove_absolute(dir + "/owner.json")
	DirAccess.remove_absolute(dir)
