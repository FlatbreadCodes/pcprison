extends RefCounted
## NpcBrain: how NPCs decide what to do. Pure rules, server only.
##
## Every choice is a small scoring sum, not an AI model:
##   score = how much the schedule pushes this option
##         + what their personality likes about it
##         + who they like (or fear) who is already there
##         + a little day-to-day variation
## The variation comes from a hash of (NPC, day, time), not a random number
## generator, so the same situation always leads to the same choice. That keeps
## behaviour predictable, testable, and identical on every fresh server.

## Everything an NPC can be doing.
##   area:  spot group in the world (Spots/<area>). "cell_*" areas use the NPC's own cell.
##   pose:  how the body looks once there.
##   route: walk the area's spots in order (patrols, counts) instead of picking one.
##   hidden: the NPC leaves the prison floor (off duty).
##   cap:   how many NPCs can share the activity (social areas fill up).
const ACTIVITIES := {
	&"sleep": {"label": "Asleep", "area": "cell_bunk", "pose": &"sleep"},
	&"wake": {"label": "Getting up", "area": "cell_stand", "pose": &"stand"},
	&"count": {"label": "Standing count", "area": "cell_door", "pose": &"stand"},
	&"meal": {"label": "Eating", "area": "dayroom_seats", "pose": &"sit"},
	&"work_yard": {"label": "Yard crew", "area": "yard_work", "pose": &"work"},
	&"work_orderly": {"label": "Unit orderly", "area": "dayroom_work", "pose": &"work"},
	&"cell_time": {"label": "In his cell", "area": "cell_bunk", "pose": &"sit"},
	&"yard_hoops": {"label": "Shooting hoops", "area": "yard_court", "pose": &"active", "cap": 6},
	&"yard_tables": {"label": "At the yard tables", "area": "yard_tables", "pose": &"sit", "cap": 12},
	&"yard_workout": {"label": "Working out", "area": "yard_workout", "pose": &"active", "cap": 4},
	&"yard_wall": {"label": "Leaning on the wall", "area": "yard_wall", "pose": &"stand", "cap": 7},
	&"dayroom": {"label": "In the day room", "area": "dayroom_hang", "pose": &"stand", "cap": 6},
	&"post": {"label": "At the desk", "area": "officer_station", "pose": &"stand"},
	&"patrol": {"label": "On patrol", "area": "patrol", "pose": &"stand", "route": true},
	&"count_round": {"label": "Running the count", "area": "cell_door", "pose": &"stand", "route": true},
	&"off_duty": {"label": "Off duty", "area": "staff_door", "pose": &"stand", "hidden": true},
}

## What each personality trait adds to an activity's appeal.
## Values are added as (trait - 50) / 50 * weight, so an average trait adds nothing.
const TRAIT_LIKES := {
	&"yard_workout": {&"aggression": 6.0, &"ambition": 3.0},
	&"yard_hoops": {&"ambition": 3.0, &"fear": -4.0},
	&"yard_tables": {&"loyalty": 4.0, &"greed": 2.0},
	&"yard_wall": {&"intelligence": 2.0, &"aggression": 2.0},
	&"dayroom": {&"greed": 5.0, &"intelligence": 2.0},
	&"cell_time": {&"fear": 6.0, &"intelligence": 3.0, &"aggression": -3.0},
}

## How much the schedule's weights count against personality and company.
const SCHEDULE_WEIGHT := 10.0
## Size of the day-to-day variation.
const VARIATION := 6.0


static func label(activity: StringName) -> String:
	return ACTIVITIES.get(activity, {}).get("label", String(activity))


## A number from 0.0 to 1.0 that is always the same for the same inputs.
static func roll(npc_id: StringName, day: int, minute: int, salt: String) -> float:
	return float(("%s|%d|%d|%s" % [npc_id, day, minute, salt]).hash() & 0xFFFF) / 65535.0


static func trait_bonus(def: NpcDefinition, activity: StringName) -> float:
	var bonus := 0.0
	var likes: Dictionary = TRAIT_LIKES.get(activity, {})
	for trait_name in likes:
		bonus += (def.trait01(trait_name) - 0.5) * 2.0 * likes[trait_name]
	return bonus


## Picks an inmate's activity for a schedule block.
## `company` is a Callable(npc_id, activity) -> float giving the social pull of an activity.
static func choose_inmate_activity(def: NpcDefinition, block: ScheduleBlock, day: int, minute: int, company: Callable) -> StringName:
	if block.options.size() == 1:
		return block.options.keys()[0]
	var best: StringName = &""
	var best_score := -INF
	for option: StringName in block.options:
		var activity := option
		if option == &"job":
			if def.job == &"":
				continue  # no work assignment: pick something else
			activity = def.job
		var score: float = block.options[option] * SCHEDULE_WEIGHT
		score += trait_bonus(def, activity)
		score += company.call(def.id, activity)
		score += roll(def.id, day, minute, activity) * VARIATION
		if score > best_score:
			best_score = score
			best = activity
	return best


## Picks an officer's activity. Officers follow their shift and their post.
static func choose_officer_activity(def: NpcDefinition, block: ScheduleBlock, on_duty: bool, day: int, minute_of_day: int) -> StringName:
	if not on_duty:
		return &"off_duty"
	match block.kind:
		ScheduleBlock.Kind.COUNT:
			return &"count_round"
		ScheduleBlock.Kind.MEAL:
			return &"post"
		ScheduleBlock.Kind.LOCK_IN, ScheduleBlock.Kind.WAKE_UP:
			# Night rounds every other hour; the rest of the time at the desk.
			return &"patrol" if (minute_of_day / 60) % 2 == 0 else &"post"
	# Reliable officers patrol more; the rest stay at the desk more.
	var patrol_chance := 0.3 + def.trait01(&"reliability") * 0.5
	return &"patrol" if roll(def.id, day, minute_of_day / 60, "patrol") < patrol_chance else &"post"


## How many prison minutes an NPC takes to react to a new block.
## Reliable, rule-respecting NPCs are prompt; others drag their feet.
## Mandatory blocks (counts, lock-in) cap the delay: they can be late, never absent.
static func reaction_delay(def: NpcDefinition, block: ScheduleBlock, day: int) -> float:
	var sloppiness := 1.0 - (def.trait01(&"reliability") * 0.6 + def.trait01(&"respect") * 0.4)
	var limit := 8.0 if block.mandatory else 15.0
	return roll(def.id, day, block.start_minute(), "delay") * sloppiness * limit
