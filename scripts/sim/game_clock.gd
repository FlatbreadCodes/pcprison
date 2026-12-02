extends Node
## GameClock: the prison's shared time. The server owns it; clients receive it
## when they join and every 10 seconds after, and count forward on their own
## in between.
##
## Prison time runs at 3x: 1 real second = 3 prison seconds, so
## 1 prison minute = 20 real seconds and a full day = 8 real hours.
## Time is stored as prison minutes since Day 1, 00:00.

## Server only: a whole prison minute has passed (used by the NPC director).
signal minute_passed(total_minute: int)

const SPEED := 3.0  # prison seconds per real second
const MINUTES_PER_REAL_SECOND := SPEED / 60.0
## A fresh server starts on Day 1 at 06:00, wake-up.
const START_MINUTE := 6 * 60
const SYNC_INTERVAL := 10.0

## Prison minutes since Day 1, 00:00.
var total_minutes: float = START_MINUTE
## Testing only (--timescale): multiplies the speed. 1.0 in normal play.
var debug_speed := 1.0

var _last_whole_minute := -1
var _sync_timer := 0.0


func _ready() -> void:
	add_to_group("game_clock")
	if multiplayer.is_server():
		var requested: Variant = owner.get("debug_speed") if owner else null
		debug_speed = maxf(1.0, float(requested)) if requested != null else 1.0
	else:
		_request_sync.rpc_id(1)


## Server: set the time, e.g. when loading a save.
func set_time(minutes: float) -> void:
	total_minutes = minutes
	_last_whole_minute = int(minutes)


func _process(delta: float) -> void:
	total_minutes += delta * MINUTES_PER_REAL_SECOND * debug_speed
	if not multiplayer.is_server():
		return
	if _last_whole_minute < 0:
		_last_whole_minute = int(total_minutes) - 1
	while _last_whole_minute < int(total_minutes):
		_last_whole_minute += 1
		minute_passed.emit(_last_whole_minute)
	_sync_timer += delta
	if _sync_timer >= SYNC_INTERVAL:
		_sync_timer = 0.0
		_apply_sync.rpc(total_minutes, debug_speed)


@rpc("any_peer", "call_remote", "reliable")
func _request_sync() -> void:
	if multiplayer.is_server():
		_apply_sync.rpc_id(multiplayer.get_remote_sender_id(), total_minutes, debug_speed)


@rpc("authority", "call_remote", "reliable")
func _apply_sync(minutes: float, speed: float) -> void:
	total_minutes = minutes
	debug_speed = speed


func day() -> int:
	return int(total_minutes / 1440.0) + 1


func minute_of_day() -> int:
	return int(total_minutes) % 1440


## "06:15"
func time_text() -> String:
	var m := minute_of_day()
	return "%02d:%02d" % [m / 60, m % 60]
