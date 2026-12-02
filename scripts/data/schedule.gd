class_name Schedule
extends Resource
## The official daily schedule, the same for every server.

@export var blocks: Array[ScheduleBlock] = []
## Officer shift start times ("HH:MM"), in NpcDefinition.Shift order: day, evening, night.
@export var shift_starts: PackedStringArray = ["06:00", "14:00", "22:00"]


## The block in effect at a minute of the day (0-1439).
func block_at(minute_of_day: int) -> ScheduleBlock:
	var current: ScheduleBlock = blocks[blocks.size() - 1]  # before the first block = the last one, from yesterday
	for block in blocks:
		if block.start_minute() <= minute_of_day:
			current = block
	return current


func shift_start_minute(shift: int) -> int:
	var parts := shift_starts[shift].split(":")
	return int(parts[0]) * 60 + int(parts[1])


## Whether an officer on this shift is working at a minute of the day.
func on_duty(shift: int, minute_of_day: int) -> bool:
	var start := shift_start_minute(shift)
	var end := shift_start_minute((shift + 1) % shift_starts.size())
	if start < end:
		return minute_of_day >= start and minute_of_day < end
	return minute_of_day >= start or minute_of_day < end  # crosses midnight
