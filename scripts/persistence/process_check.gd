extends RefCounted
## ProcessCheck: is another process on this machine still running, and is it still the
## same program? Used by the world lock (world_lock.gd). Server only.
##
## Godot's own OS.is_process_running() only knows processes this game started, so it
## can't be used for other servers. Instead:
##   - Linux and BSD: /proc/<pid>. The process's start time (field 22 of /proc/<pid>/stat)
##     is recorded with its pid, so a pid that the system has since given to another
##     process is recognised as "not ours" (pid reuse).
##   - Windows: `tasklist`, comparing the program name (Windows has no cheap start time
##     here, so a reused pid running the same program counts as running: the safe answer).
##   - Anything else, or if the check itself fails: UNKNOWN.
## Callers must treat UNKNOWN (and RUNNING) as "still alive": a live server must never be
## mistaken for a stopped one.

enum State { UNKNOWN = -1, GONE = 0, RUNNING = 1, OTHER_PROGRAM = 2 }


## This machine, as recorded in locks (so a pid is only ever compared on its own machine).
static func machine() -> String:
	var id := OS.get_unique_id()
	return id if id != "" else OS.get_environment("COMPUTERNAME") + OS.get_environment("HOSTNAME")


## What identifies this process: pid, machine, program file name and (where available)
## its start time.
static func me() -> Dictionary:
	var pid := OS.get_process_id()
	return {"pid": pid, "machine": machine(), "program": OS.get_executable_path().get_file(), "start": start_time(pid)}


## The process's start time as recorded by the system ("" where unavailable).
static func start_time(pid: int) -> String:
	if not _has_proc():
		return ""
	var stat := _read_proc("/proc/%d/stat" % pid)
	if stat == "":
		return ""
	# The program name (field 2) is in brackets and may contain spaces: count after the last ')'.
	var fields := stat.substr(stat.rfind(")") + 2).split(" ", false)
	return fields[19] if fields.size() > 19 else ""   # field 22 overall


## Is the process `pid` (recorded with `program` and `start`) still running?
static func state(pid: int, program: String, start: String) -> State:
	if pid <= 0:
		return State.UNKNOWN
	if pid == OS.get_process_id():
		return State.RUNNING
	match OS.get_name():
		"Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD":
			if not _has_proc():
				return State.UNKNOWN
			if not DirAccess.dir_exists_absolute("/proc/%d" % pid):
				return State.GONE
			var now := start_time(pid)
			if start != "" and now != "" and now != start:
				return State.OTHER_PROGRAM   # the pid was reused by a newer process
			if start == "" or now == "":
				# No start time to compare: fall back to the program name (the kernel keeps 15 characters).
				var comm := _read_proc("/proc/%d/comm" % pid).strip_edges()
				if comm == "":
					return State.UNKNOWN
				return State.RUNNING if program.left(15) == comm.left(15) else State.OTHER_PROGRAM
			return State.RUNNING
		"Windows":
			var output: Array = []
			var code := OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], output, true)
			if code != 0 or output.is_empty():
				return State.UNKNOWN
			var text := str(output[0])
			if not text.contains("\"%d\"" % pid):
				return State.GONE
			# CSV: "Image Name","PID",... : compare the program name.
			var image := text.strip_edges().get_slice(",", 0).trim_prefix("\"").trim_suffix("\"")
			if image == "" or program == "":
				return State.RUNNING
			return State.RUNNING if image.to_lower() == program.to_lower() else State.OTHER_PROGRAM
	return State.UNKNOWN


## /proc files report a size of 0, so FileAccess.get_file_as_string() reads nothing:
## read the first line instead.
static func _read_proc(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var line := f.get_line()
	f.close()
	return line


static func _has_proc() -> bool:
	return DirAccess.dir_exists_absolute("/proc/self")
