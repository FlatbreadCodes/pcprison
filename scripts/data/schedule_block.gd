class_name ScheduleBlock
extends Resource
## One part of the prison's official day, e.g. "Breakfast" from 06:30.
## A block lasts until the next block starts.

enum Kind { LOCK_IN, WAKE_UP, COUNT, MEAL, WORK, RECREATION }

@export var label := ""
## Start time as "HH:MM" (24-hour, prison time).
@export var start := "00:00"
@export var kind: Kind = Kind.RECREATION
## Inmates must take part (counts, lock-in, wake-up). They can be a little late,
## but they can't choose something else.
@export var mandatory := false
## What inmates may do in this block, with how strongly the schedule pushes
## each one (higher = more likely). &"job" means "their work assignment".
@export var options: Dictionary[StringName, float] = {}


func start_minute() -> int:
	var parts := start.split(":")
	return int(parts[0]) * 60 + int(parts[1])
