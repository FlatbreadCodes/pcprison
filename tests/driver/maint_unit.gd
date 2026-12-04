extends SceneTree
## Maintenance fixes P1/P3, unit tests (SIMULATED: one process, no network). The world
## lock's decisions on hand-made lock files that are hard to produce with real servers
## (a reused process id, another machine, an unreadable or uncheckable owner), and the
## process check underneath it.
##   godot --headless --path . -s res://tests/driver/maint_unit.gd

const ProcessCheck := preload("res://scripts/persistence/process_check.gd")
const WorldLock := preload("res://scripts/persistence/world_lock.gd")

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_process_check()
	_world_lock()
	print("MAINT UNIT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)


func _process_check() -> void:
	var me := ProcessCheck.me()
	check(me.pid == OS.get_process_id() and me.machine != "" and me.program != "", "this process: pid %d, program %s, start %s" % [me.pid, me.program, me.start])
	check(ProcessCheck.state(me.pid, me.program, me.start) == ProcessCheck.State.RUNNING, "this process is RUNNING")
	check(ProcessCheck.state(999999, me.program, "") == ProcessCheck.State.GONE, "a pid that doesn't exist is GONE")
	check(ProcessCheck.state(0, me.program, "") == ProcessCheck.State.UNKNOWN, "an invalid pid is UNKNOWN (never guessed)")
	if OS.get_name() == "Linux":
		var start1 := ProcessCheck.start_time(1)
		check(start1 != "", "Linux: a process's start time can be read (pid 1: %s)" % start1)
		check(ProcessCheck.state(1, "whatever", start1) == ProcessCheck.State.RUNNING, "pid 1 with its real start time is RUNNING")
		check(ProcessCheck.state(1, me.program, "12345") == ProcessCheck.State.OTHER_PROGRAM, "pid 1 recorded with another start time: the pid was reused (OTHER_PROGRAM)")
		check(ProcessCheck.state(1, me.program, "") == ProcessCheck.State.OTHER_PROGRAM, "no start time recorded: pid 1 runs a different program than ours (OTHER_PROGRAM)")


## Writes a lock folder for `world` as another server would have left it.
func _fake_lock(world: String, owner: Variant) -> void:
	var path := WorldLock.lock_path(world)
	DirAccess.make_dir_recursive_absolute(path)
	var f := FileAccess.open(path + "/owner.json", FileAccess.WRITE)
	f.store_string(owner if owner is String else JSON.stringify(owner))
	f.close()


func _gone(world: String) -> bool:
	return not DirAccess.dir_exists_absolute(WorldLock.lock_path(world))


func _world_lock() -> void:
	var w := "maintunit"
	WorldLock._remove(WorldLock.lock_path(w))
	var r := WorldLock.acquire(w, "dedicated", 1)
	check(r.ok and WorldLock.held == w, "a free world: the lock is taken")
	var owner: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WorldLock.lock_path(w) + "/owner.json"))
	check(int(owner.pid) == OS.get_process_id() and owner.machine == ProcessCheck.machine() and owner.world == w, "the lock records this process, machine and world")
	check(not DirAccess.dir_exists_absolute(WorldLock.lock_path(w) + ".new-%d" % OS.get_process_id()), "no half-made lock folder is left behind")
	WorldLock.release()
	check(_gone(w) and WorldLock.held == "", "released: the lock folder is gone")
	var me := ProcessCheck.me()
	var base := {"machine": ProcessCheck.machine(), "world": w, "mode": "dedicated", "port": 7777, "started_unix": 1}
	# A live server (pid 1 stands in for one: it's running, with its real start time).
	var live := base.duplicate()
	live.merge({"pid": 1, "program": "init", "start": ProcessCheck.start_time(1)}, true)
	_fake_lock(w, live)
	r = WorldLock.acquire(w, "dedicated", 2)
	check(not r.ok and r.reason.contains("already running on this computer") and not _gone(w), "a lock held by a running process is respected: refused (%s)" % r.reason.left(60))
	WorldLock._remove(WorldLock.lock_path(w))
	# A crashed server: its pid is gone.
	var dead := base.duplicate()
	dead.merge({"pid": 999999, "program": me.program, "start": "1"})
	_fake_lock(w, dead)
	r = WorldLock.acquire(w, "dedicated", 3)
	check(r.ok and int(JSON.parse_string(FileAccess.get_file_as_string(WorldLock.lock_path(w) + "/owner.json")).pid) == OS.get_process_id(), "a lock left by a process that has stopped is taken over")
	WorldLock.release()
	# Pid reuse: the recorded pid is running, but it's another process now.
	var reused := base.duplicate()
	reused.merge({"pid": 1, "program": me.program, "start": "12345"})
	_fake_lock(w, reused)
	r = WorldLock.acquire(w, "dedicated", 4)
	check(r.ok, "the recorded pid now belongs to another program (pid reuse): taken over")
	WorldLock.release()
	# Another machine (a shared folder): never taken over.
	var other := base.duplicate()
	other.merge({"pid": 999999, "program": me.program, "start": "1", "machine": "some-other-computer"}, true)
	_fake_lock(w, other)
	r = WorldLock.acquire(w, "dedicated", 5)
	check(not r.ok and r.reason.contains("another computer") and r.reason.contains("delete the folder"), "a lock from another computer is never taken over; the message says what to do")
	WorldLock._remove(WorldLock.lock_path(w))
	# An owner that can't be checked: refused.
	var unknown := base.duplicate()
	unknown.merge({"pid": 0, "program": me.program, "start": ""})
	_fake_lock(w, unknown)
	r = WorldLock.acquire(w, "dedicated", 6)
	check(not r.ok and r.reason.contains("can't tell"), "an owner whose process can't be checked: refused (fail safe)")
	WorldLock._remove(WorldLock.lock_path(w))
	# An unreadable lock: refused.
	_fake_lock(w, "{ not json")
	r = WorldLock.acquire(w, "dedicated", 7)
	check(not r.ok and r.reason.contains("can't be read"), "an unreadable lock: refused, with the folder to delete")
	WorldLock._remove(WorldLock.lock_path(w))
	# Two different worlds at once in one process aren't needed, but two worlds' locks are independent:
	r = WorldLock.acquire(w, "dedicated", 8)
	_fake_lock("maintunit2", live)
	var r2 := WorldLock.acquire("maintunit2", "dedicated", 9)
	check(r.ok and not r2.ok and not _gone(w), "each world has its own lock (holding one doesn't affect another)")
	WorldLock._remove(WorldLock.lock_path("maintunit2"))
	WorldLock.release()
