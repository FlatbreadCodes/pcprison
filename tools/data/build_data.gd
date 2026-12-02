extends SceneTree
## Data builder: writes data/roster/starting_roster.tres (the 13 NPCs, two gangs,
## starting relationships) and data/schedule/standard_day.tres (the daily schedule
## and officer shifts) from the values below.
##     godot --headless --path . -s res://tools/data/build_data.gd
## The .tres files can also be edited in the Godot inspector. Running this again
## overwrites such edits, so make the change here too (or instead). Every server
## and client must have the same data: changing it changes GameData.fingerprint(),
## and players with different data can't join each other.

func _initialize() -> void:
	_build_roster()
	_build_schedule()
	quit()


func npc(id, first, last, nick, gang, rank, traits: Array, rep, cell, bunk, job, skin: Color, build: float, bio: String) -> NpcDefinition:
	var d := NpcDefinition.new()
	d.id = id; d.first_name = first; d.last_name = last; d.nickname = nick
	d.role = NpcDefinition.Role.INMATE
	d.gang = gang; d.gang_rank = rank
	for i in 8:
		d.set(["loyalty", "ambition", "fear", "respect", "intelligence", "aggression", "greed", "reliability"][i], traits[i])
	d.reputation = rep; d.cell = cell; d.bunk = bunk; d.job = job
	d.skin_tone = skin; d.build = build; d.bio = bio
	d.start_spot = StringName("cell_bunk/%s_%d" % [cell, bunk])
	return d


func officer(id, title, first, last, traits: Array, rep, shift, attitude, start, skin: Color, build: float, bio: String) -> NpcDefinition:
	var d := NpcDefinition.new()
	d.id = id; d.title = title; d.first_name = first; d.last_name = last
	d.role = NpcDefinition.Role.OFFICER
	for i in 8:
		d.set(["loyalty", "ambition", "fear", "respect", "intelligence", "aggression", "greed", "reliability"][i], traits[i])
	d.reputation = rep; d.shift = shift; d.rule_attitude = attitude; d.start_spot = start
	d.skin_tone = skin; d.build = build; d.bio = bio
	return d


func rel(a, b, aff, res, note, hidden := false) -> RelationshipSeed:
	var r := RelationshipSeed.new()
	r.a = a; r.b = b; r.affinity = aff; r.respect = res; r.note = note; r.hidden = hidden
	return r


func _build_roster() -> void:
	var M := NpcDefinition.GangRank.MEMBER
	var L := NpcDefinition.GangRank.LEADER
	var N := NpcDefinition.GangRank.NONE
	var r := Roster.new()

	var ironwood := GangDefinition.new()
	ironwood.id = &"ironwood"; ironwood.display_name = "Ironwood Crew"; ironwood.color = Color(0.16, 0.42, 0.22)
	ironwood.leader = &"deacon"; ironwood.rivals = [&"harbor"]
	ironwood.description = "Old crew from the Ironwood district. Organised, patient, runs most of the block's trade."
	var harbor := GangDefinition.new()
	harbor.id = &"harbor"; harbor.display_name = "Harbor Line"; harbor.color = Color(0.52, 0.12, 0.16)
	harbor.leader = &"gauge"; harbor.rivals = [&"ironwood"]
	harbor.description = "Dock-side crew. Smaller and louder, wants Ironwood's place."
	r.gangs = [ironwood, harbor]

	# Traits: loyalty, ambition, fear, respect, intelligence, aggression, greed, reliability
	r.npcs = [
		npc(&"deacon", "Marcus", "Hale", "Deacon", &"ironwood", L, [70, 85, 15, 60, 80, 55, 60, 70], 80, &"C1", 0, &"",
			Color(0.36, 0.24, 0.17), 1.04, "Shot-caller of the Ironwood Crew. Calculating; prefers leverage to fists."),
		npc(&"moss", "Tyrell", "Moss", "", &"ironwood", M, [90, 40, 20, 55, 45, 80, 30, 75], 55, &"C1", 1, &"work_yard",
			Color(0.3, 0.2, 0.14), 1.08, "Deacon's enforcer. Loyal to a fault."),
		npc(&"spoke", "Danny", "Kowalski", "Spoke", &"ironwood", M, [50, 60, 35, 40, 60, 30, 90, 40], 35, &"C2", 0, &"work_orderly",
			Color(0.86, 0.7, 0.58), 0.95, "Ironwood's hustler. Always has something to sell."),
		npc(&"ortega", "Luis", "Ortega", "", &"ironwood", M, [65, 85, 40, 60, 55, 45, 50, 60], 20, &"C2", 1, &"work_yard",
			Color(0.66, 0.47, 0.33), 1.0, "Newer to the crew and hungry to rise. Quietly friendly with Callahan of the Harbor Line."),
		npc(&"gauge", "Victor", "Reyes", "Gauge", &"harbor", L, [60, 80, 10, 35, 55, 90, 65, 50], 75, &"C3", 0, &"",
			Color(0.62, 0.44, 0.3), 1.06, "Leader of the Harbor Line. Aggressive and impatient."),
		npc(&"callahan", "Sean", "Callahan", "", &"harbor", M, [75, 40, 30, 70, 60, 35, 30, 85], 40, &"C3", 1, &"work_orderly",
			Color(0.9, 0.74, 0.62), 1.0, "Reliable Harbor Line member. Friendly with Ortega, which Gauge doesn't know about."),
		npc(&"fifty", "Andre", "Price", "Fifty", &"harbor", M, [70, 25, 80, 55, 35, 30, 40, 55], 15, &"C4", 0, &"work_yard",
			Color(0.33, 0.22, 0.15), 0.97, "Follows orders, mostly out of fear of Gauge."),
		npc(&"pops", "Walter", "Greene", "Pops", &"", N, [60, 20, 20, 85, 75, 20, 25, 90], 85, &"C5", 0, &"work_orderly",
			Color(0.42, 0.29, 0.2), 0.96, "Old-timer who has seen it all. Respected by everyone; belongs to no one."),
		npc(&"kevin", "Kevin", "Liu", "", &"", N, [40, 45, 90, 60, 65, 15, 30, 60], 5, &"C5", 1, &"work_yard",
			Color(0.88, 0.74, 0.58), 0.94, "New arrival. Scared and trying to stay out of everyone's way. Pops looks out for him."),
		npc(&"static", "Ray", "Dunn", "Static", &"", N, [15, 30, 25, 25, 50, 85, 40, 35], 30, &"C6", 0, &"",
			Color(0.82, 0.66, 0.52), 1.03, "Loner with a short temper. Avoids everyone, and everyone avoids him."),
		officer(&"morrow", "Sgt.", "Linda", "Morrow", [80, 50, 15, 85, 70, 40, 10, 95], 75, NpcDefinition.Shift.DAY, NpcDefinition.RuleAttitude.BY_THE_BOOK,
			&"officer_station/Desk", Color(0.75, 0.58, 0.45), 1.0, "Day-shift sergeant. By the book, and the inmates know it."),
		officer(&"banks", "CO", "Derek", "Banks", [60, 30, 40, 70, 55, 20, 20, 60], 50, NpcDefinition.Shift.EVENING, NpcDefinition.RuleAttitude.LENIENT,
			&"staff_door/Exit", Color(0.4, 0.27, 0.19), 1.05, "Evening-shift officer. Easygoing; lets small things slide."),
		officer(&"whitaker", "CO", "Paul", "Whitaker", [30, 60, 30, 30, 60, 50, 85, 45], 45, NpcDefinition.Shift.NIGHT, NpcDefinition.RuleAttitude.CORRUPTIBLE,
			&"staff_door/Exit", Color(0.86, 0.69, 0.56), 1.02, "Night-shift officer. Can be bought, and Gauge knows it."),
	]

	r.relationships = [
		rel(&"deacon", &"gauge", -40, 30, "Rival leaders. They hate each other but take each other seriously."),
		rel(&"deacon", &"moss", 30, 30, "Moss would do anything for Deacon."),
		rel(&"gauge", &"fifty", -15, 20, "Fifty follows Gauge out of fear."),
		rel(&"ortega", &"callahan", 65, 20, "Friendly across gang lines. Neither crew knows."),
		rel(&"pops", &"kevin", 50, 30, "Pops took the new kid under his wing."),
		rel(&"static", &"moss", -35, 0, "Bad blood from an old shoving match."),
		rel(&"whitaker", &"gauge", 40, 10, "A quiet, paid arrangement.", true),
		rel(&"morrow", &"static", -30, -10, "She has written him up more than anyone."),
		rel(&"banks", &"pops", 30, 20, "They talk baseball on quiet evenings."),
	]
	var err := ResourceSaver.save(r, "res://data/roster/starting_roster.tres")
	print("roster saved: ", error_string(err))


func block(label, start, kind, mandatory, options: Dictionary) -> ScheduleBlock:
	var b := ScheduleBlock.new()
	b.label = label; b.start = start; b.kind = kind; b.mandatory = mandatory
	var typed: Dictionary[StringName, float] = {}
	for k in options:
		typed[StringName(k)] = float(options[k])
	b.options = typed
	return b


func _build_schedule() -> void:
	var K := ScheduleBlock.Kind
	var s := Schedule.new()
	var rec := {"yard_hoops": 1.0, "yard_tables": 1.0, "yard_workout": 1.0, "yard_wall": 0.7, "dayroom": 1.0, "cell_time": 0.6}
	s.blocks = [
		block("Lock-in", "00:00", K.LOCK_IN, true, {"sleep": 1.0}),
		block("Wake-up", "06:00", K.WAKE_UP, true, {"wake": 1.0}),
		block("Morning count", "06:15", K.COUNT, true, {"count": 1.0}),
		block("Breakfast", "06:30", K.MEAL, true, {"meal": 1.0}),
		block("Work and programs", "07:30", K.WORK, false, {"job": 3.0, "cell_time": 1.0, "dayroom": 1.0}),
		block("Midday count", "11:30", K.COUNT, true, {"count": 1.0}),
		block("Lunch", "12:00", K.MEAL, true, {"meal": 1.0}),
		block("Work and yard", "13:00", K.WORK, false, {"job": 3.0, "yard_hoops": 0.8, "yard_tables": 0.8, "yard_workout": 0.8, "dayroom": 0.6}),
		block("Standing count", "16:00", K.COUNT, true, {"count": 1.0}),
		block("Dinner", "16:30", K.MEAL, true, {"meal": 1.0}),
		block("Recreation", "17:30", K.RECREATION, false, rec),
		block("Evening count", "21:30", K.COUNT, true, {"count": 1.0}),
		block("Lock-in", "22:00", K.LOCK_IN, true, {"sleep": 1.0}),
	]
	var err := ResourceSaver.save(s, "res://data/schedule/standard_day.tres")
	print("schedule saved: ", error_string(err))
