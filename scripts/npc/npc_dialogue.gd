extends RefCounted
## NpcDialogue: what NPCs say and how they react to players. Pure rules and
## text, server only (the server picks every line; clients only display it).
##
## Lines are chosen with NpcBrain.roll(), so the same NPC in the same situation
## says the same thing on every server, and nothing depends on a random number
## generator. "%s" in a line is replaced with the player's name.

const Brain := preload("res://scripts/npc/npc_brain.gd")

enum Reaction { IGNORE, NOD, WATCH, APPROACH, CONFRONT }

## How busy an NPC is: asleep (never reacts), busy (eating, working, at a
## count, walking somewhere), or free (recreation, hanging around).
enum Busy { FREE, BUSY, ASLEEP }

## Attitude above this is friendly, below the negative of it is hostile.
const FRIENDLY := 20.0
const HOSTILE := -20.0


## How an inmate NPC reacts when a player comes near.
static func inmate_reaction(def: NpcDefinition, attitude: float, familiar: bool, busy: Busy, player_role: String, day: int, minute: int) -> Reaction:
	if busy == Busy.ASLEEP:
		return Reaction.IGNORE
	var r := Brain.roll(def.id, day, minute, "react")
	if player_role == "officer":
		# An officer they resent (discipline they thought unfair, a grudge) gets watched.
		if attitude <= HOSTILE and def.trait01(&"fear") < 0.7:
			return Reaction.WATCH
		# Inmates mostly keep their heads down around officers.
		if def.trait01(&"aggression") > 0.75 and r < 0.5:
			return Reaction.WATCH
		return Reaction.NOD if r < 0.4 else Reaction.IGNORE
	if busy == Busy.BUSY:
		# Busy people at most nod at someone they like.
		return Reaction.NOD if attitude >= FRIENDLY and r < 0.6 else Reaction.IGNORE
	if attitude <= HOSTILE * 1.5 and def.trait01(&"aggression") >= 0.6:
		return Reaction.CONFRONT
	if attitude <= HOSTILE:
		return Reaction.WATCH
	if attitude >= FRIENDLY and familiar:
		# Outgoing (not fearful) people walk over; others just nod.
		return Reaction.APPROACH if def.trait01(&"fear") < 0.6 and r < 0.7 else Reaction.NOD
	if not familiar:
		# Strangers: the wary and the sharp watch; the rest may nod or ignore.
		var wariness := def.trait01(&"fear") * 0.5 + def.trait01(&"intelligence") * 0.3 + (0.2 if def.gang != &"" else 0.0)
		if r < wariness * 0.8:
			return Reaction.WATCH
		return Reaction.NOD if r > 0.75 else Reaction.IGNORE
	return Reaction.NOD if r < 0.5 else Reaction.IGNORE


const NODS := ["*nods at %s*", "Hey.", "%s.", "*raises a hand*", "Alright."]
## Nods by temperament (see temperament()).
const NODS_TOUGH := ["*jerks his chin at %s*", "Yeah.", "*grunts*", "*stares, then nods*"]
const NODS_NERVOUS := ["*glances away*", "H-hey.", "*nods quickly*", "*steps aside for %s*"]
const NODS_WARM := ["Hey, %s.", "*nods at %s*", "Alright, %s?", "*waves at %s*"]
const WARM := ["%s! Good to see you.", "There you are, %s.", "Hey, %s. You good?"]
const WATCHES := ["*watches %s*", "*keeps an eye on %s*", "*sizes up %s*"]
const HOSTILE_LINES := ["What are you looking at, %s?", "Keep walking, %s.", "You got a problem, %s?"]
const TO_OFFICER := ["Officer.", "*looks away*", "Evening, boss.", "*nods*"]
const OFFICER_TO_OFFICER := ["Officer %s.", "*nods to %s*", "All quiet, %s."]
const OFFICER_TO_INMATE := ["*keeps an eye on %s*", "Move along, %s.", "*watches %s*"]
const OFFICER_FRIENDLY := ["Evening, %s.", "*nods at %s*"]
## An officer seeing an inmate they've had trouble with before.
const OFFICER_REPEAT := ["You again, %s.", "*eyes %s* I remember you.", "Keep it clean today, %s."]


## Picks a line (the same choice for the same NPC, day, time and salt), skipping
## any the NPC said recently so they don't repeat themselves straight away.
## A rough temperament from personality, used to vary small talk.
static func temperament(def: NpcDefinition) -> String:
	if def.trait01(&"aggression") >= 0.7:
		return "tough"
	if def.trait01(&"fear") >= 0.7:
		return "nervous"
	if def.trait01(&"loyalty") >= 0.6 and def.trait01(&"aggression") < 0.5:
		return "warm"
	return "calm"


static func nods(def: NpcDefinition) -> Array:
	match temperament(def):
		"tough":
			return NODS_TOUGH
		"nervous":
			return NODS_NERVOUS
		"warm":
			return NODS_WARM
	return NODS


static func pick(lines: Array, def: NpcDefinition, day: int, minute: int, salt: String, recent: Array = []) -> String:
	var start := int(Brain.roll(def.id, day, minute, salt) * lines.size()) % lines.size()
	for step in lines.size():
		var line: String = lines[(start + step) % lines.size()]
		if line not in recent:
			return line
	return lines[start]


# --- Officers ------------------------------------------------------------------

## What an officer says about suspicious behaviour, or "" if they let it go.
## Kinds: "restricted" (staff areas), "after_lock_in", "running".
## A repeat offender (two or more incidents on record) loses the benefit of the doubt.
static func officer_callout(def: NpcDefinition, kind: String, affinity: int, repeat_offender := false) -> String:
	match def.rule_attitude:
		NpcDefinition.RuleAttitude.LENIENT:
			if kind == "running" and not repeat_offender:
				return ""
		NpcDefinition.RuleAttitude.CORRUPTIBLE:
			if affinity >= 20 and not repeat_offender:
				return "*looks the other way*"
	if repeat_offender:
		match kind:
			"restricted":
				return "%s. Staff area, again. I'm writing it up."
			"after_lock_in":
				return "%s! Lock-in. Again. You're on my list."
			"running":
				return "I told you before, %s. Walk."
	match kind:
		"restricted":
			return "Hey! %s, staff area. Back off."
		"after_lock_in":
			return "%s! It's lock-in. Where do you think you're going?"
		"running":
			return "Walk, %s. Don't run on my block."
	return ""


static func incident_text(kind: String) -> String:
	return {"restricted": "in the staff area", "after_lock_in": "out after lock-in", "running": "running on the block"}.get(kind, kind)


# --- Conversations ---------------------------------------------------------------

## The options a player gets, as [id, label] pairs.
static func options_for(npc_is_officer: bool, player_role: String) -> Array:
	if npc_is_officer:
		if player_role == "officer":
			return [["greet", "Greet"], ["report", "Anything to report?"], ["schedule", "What's next on the schedule?"], ["leave", "Leave"]]
		return [["greet", "Greet"], ["schedule", "What's next on the schedule?"], ["mouth_off", "Mouth off"], ["leave", "Leave"]]
	if player_role == "officer":
		return [["greet", "Greet"], ["welfare", "How are you doing?"], ["intel", "Anything I should know?"], ["instruct", "Move along."], ["leave", "Leave"]]
	return [["greet", "Greet"], ["whats_up", "What's going on?"], ["who_runs", "Who runs things here?"], ["respect", "Show respect"], ["mouth_off", "Mouth off"], ["leave", "Leave"]]


## The NPC's opening line when a player starts talking. `doing` is their
## activity, so busy NPCs say what they're busy with.
static func opening(def: NpcDefinition, attitude: float, player_role: String, busy: Busy, doing: StringName = &"") -> String:
	if busy == Busy.BUSY:
		if def.is_officer():
			return "On my rounds. Catch me at the desk."
		if doing == &"meal":
			return "I'm eating, %s. Make it quick." if attitude >= 0 else "I'm eating."
		if doing in [&"work_yard", &"work_orderly"]:
			return "Working here. What is it?" if attitude >= 0 else "Can't you see I'm working?"
		return "Not now, I'm busy." if def.trait01(&"aggression") > 0.5 else "Can it wait? I'm in the middle of something."
	if def.is_officer():
		return "Officer." if player_role == "officer" else ("What do you need, %s?" if attitude >= 0 else "Make it quick, %s.")
	if player_role == "officer":
		return "Yes, officer?" if def.trait01(&"fear") > 0.5 else "What, boss?"
	if attitude >= FRIENDLY:
		return "Hey, %s. What's up?" if temperament(def) != "tough" else "%s. What do you need?"
	if attitude <= HOSTILE:
		return "What do you want, %s?"
	match temperament(def):
		"tough":
			return "Yeah?"
		"nervous":
			return "Um... yeah?"
		"warm":
			return "Hey. What's up?"
	return "Can I help you?"


## Whether busy NPCs give a short exchange (greet and go) instead of brushing you off.
static func short_exchange_ok(doing: StringName, attitude: float) -> bool:
	return attitude >= 0 and doing in [&"meal", &"work_yard", &"work_orderly"]


## Leaving a conversation because they have somewhere to be.
static func dismissal(def: NpcDefinition, next_activity: StringName, attitude: float) -> String:
	var where := Brain.label(next_activity).to_lower()
	if def.is_officer():
		return "Duty calls. Carry on, %s."
	if next_activity == &"count":
		return "Count's on. Gotta go."
	if next_activity in [&"meal", &"sleep"]:
		return "That's %s. Later, %%s." % ("chow" if next_activity == &"meal" else "lock-in") if attitude >= 0 else "I'm out."
	return ("Gotta go, %%s. %s." % where.capitalize()) if attitude >= 0 else "We're done here."


static func greeting(def: NpcDefinition, attitude: float, first_time: bool, player_role := "inmate", times_met := 1, grudge := false) -> String:
	if grudge:
		return "You've got some nerve, %s." if def.trait01(&"aggression") >= 0.5 else "...Hello."
	if first_time:
		if def.is_officer():
			if player_role == "officer":
				return "%s. I'm %s. Good to have another pair of eyes on the block." % ["%s", def.display_name()]
			return "%s. I'm %s. Don't give me a reason to learn more about you." % ["%s", def.display_name()]
		if attitude <= HOSTILE:
			return "I know who you're friends with. We'll see."
		return "%s, huh? %s. Everybody calls me %s." % ["%s", def.first_name, def.nickname if def.nickname != "" else def.first_name]
	if times_met >= 3 and attitude >= 0:
		return "Back again, %s. Starting to feel like a regular." if temperament(def) != "tough" else "You again, %s. Alright."
	if attitude >= FRIENDLY:
		return "Good to see you again, %s."
	return "Yeah, hello again."


## Answer to "Who runs things here?": loyal members back their crew,
## independents stay out of it, the disloyal hint at more.
static func who_runs(def: NpcDefinition, roster: Roster) -> String:
	if def.gang == &"":
		if def.trait01(&"intelligence") > 0.6:
			return "Ironwood Crew holds the block. Harbor Line wants it. I don't take sides, and neither should you."
		return "The crews do. I stay out of it."
	var gang := roster.get_gang(def.gang)
	var leader := roster.get_npc(gang.leader)
	if def.gang_rank == NpcDefinition.GangRank.LEADER:
		return "You're looking at him."
	if def.trait01(&"loyalty") >= 0.7:
		return "%s runs things. Remember that." % [leader.display_name()]
	return "%s, for now. Things change." % [leader.display_name()]


## Answer to "What's going on?": what they're doing, plus a warning about someone
## they dislike (chosen from their relationships, not scripted).
static func whats_up(def: NpcDefinition, activity: StringName, rival_name: String) -> String:
	var doing := "Just %s." % Brain.label(activity).to_lower()
	if rival_name != "":
		return "%s Watch yourself around %s." % [doing, rival_name]
	return "%s Quiet day." % doing


static func respect_reply(def: NpcDefinition, already_today: bool, grudge := false) -> String:
	if already_today:
		return "Yeah, you said that already."
	if grudge:
		return "Words are cheap, %s. I haven't forgotten."
	if def.gang_rank == NpcDefinition.GangRank.LEADER:
		return "Respect is earned. But I'll remember it."
	return "Appreciate that, %s." if def.trait01(&"aggression") < 0.6 else "...Alright. Respect."


## How an NPC answers being mouthed off to, and whether they turn on the player.
static func mouth_off_reply(def: NpcDefinition, attitude: float) -> Array:
	if def.is_officer():
		match def.rule_attitude:
			NpcDefinition.RuleAttitude.BY_THE_BOOK:
				return ["Watch your mouth, %s. That's going in my report.", false]
			NpcDefinition.RuleAttitude.LENIENT:
				return ["Long day, huh? Move along, %s.", false]
		return ["Careful, %s. I remember faces.", false]
	if def.trait01(&"aggression") >= 0.6 or attitude <= -30.0:
		return ["Say that again, %s. I dare you.", true]
	if def.trait01(&"fear") >= 0.7:
		return ["...Whatever you say.", false]
	return ["You'll regret that, %s.", false]


## Asked the same thing again straight away.
static func already_said(def: NpcDefinition) -> String:
	match temperament(def):
		"tough":
			return "You deaf? I just told you."
		"nervous":
			return "I... I already said."
		"warm":
			return "Like I said, %s."
	return "I just told you."


static func all_good(def: NpcDefinition) -> String:
	if def.trait01(&"aggression") > 0.75:
		return "Nothing to see here, boss."
	if def.trait01(&"fear") > 0.7:
		return "Y-yes, officer. All good."
	return "All good, officer."


static func leaving(def: NpcDefinition, attitude: float) -> String:
	if def.is_officer():
		return "Carry on."
	return "Later, %s." if attitude >= 0 else "*turns away*"


# --- An officer player with an inmate NPC (Milestone 4) ------------------------

## The instruction an officer can give right now, by the schedule block.
static func instruction(block_kind: int) -> Array:
	match block_kind:
		ScheduleBlock.Kind.COUNT:
			return ["instruct", "Line up for count."]
		ScheduleBlock.Kind.LOCK_IN:
			return ["instruct", "Back to your cell."]
	return ["instruct", "Move along."]


## "How are you doing?" Honest if they trust the officer or are scared enough to talk.
static func welfare_reply(def: NpcDefinition, attitude: float, rival_name: String, grudge: bool) -> String:
	if grudge or attitude <= HOSTILE:
		return "Like you care."
	if rival_name != "" and def.trait01(&"fear") > 0.55:
		return "Fine... just keep %s away from me, alright?" % rival_name
	if rival_name != "" and def.trait01(&"aggression") > 0.6:
		return "I'm good. Can't say the same for %s if he keeps it up." % rival_name
	match temperament(def):
		"warm":
			return "Doing alright, boss. Thanks for asking."
		"nervous":
			return "I'm... okay. Can't sleep much."
		"tough":
			return "Doing my time."
	return "Getting by, officer."


## "Anything I should know?" Gang members loyal to their gang say nothing;
## others might name trouble, if they don't dislike the officer.
static func intel_reply(def: NpcDefinition, attitude: float, tension: Array, loudmouth: String) -> String:
	if attitude <= HOSTILE or (def.gang != &"" and def.trait01(&"loyalty") > 0.6):
		return "I don't know nothing, boss." if def.trait01(&"aggression") < 0.7 else "I ain't a snitch."
	if not tension.is_empty() and (attitude >= 0 or def.trait01(&"fear") > 0.6):
		return "Between us? %s and %s are going to go at it. Soon." % [tension[0], tension[1]]
	if loudmouth != "":
		return "That %s has a mouth on him. Somebody's going to shut it." % loudmouth
	return "Quiet as it gets in here."


static func comply_line(def: NpcDefinition, kind: String) -> String:
	if def.trait01(&"fear") > 0.6:
		return "Okay, okay. Going."
	match kind:
		"count":
			return "Yeah, yeah. Lining up."
		"cell":
			return "Fine. Night, boss."
	return "Alright, I'm moving."


static func defy_line(def: NpcDefinition) -> String:
	return "Make me." if def.trait01(&"aggression") > 0.7 else "I'm not doing nothing wrong, boss."


static func already_doing(def: NpcDefinition) -> String:
	return "I'm going, I'm going." if def.trait01(&"fear") > 0.5 else "What's it look like I'm doing?"


# --- Discipline (Milestone 5) ---------------------------------------------------

## What an inmate says when an officer warns or writes them up. `response` is
## "accepted" (they think it's fair), "disputed" or "hostile".
static func discipline_reply(def: NpcDefinition, kind: String, response: String) -> String:
	var writeup := kind == "writeup"
	match response:
		"accepted":
			if def.trait01(&"fear") > 0.6:
				return "Okay, okay. It won't happen again." if not writeup else "Yes, officer. I understand."
			match temperament(def):
				"warm":
					return "Fair enough, boss. My bad." if not writeup else "Yeah... I had that coming."
				"tough":
					return "*shrugs* Heard you." if not writeup else "Write it up then. Whatever."
			return "Alright, alright." if not writeup else "Fine. I get it."
		"hostile":
			return "You'll regret this, %s." if writeup else "Watch yourself, %s."
	# disputed
	if def.trait01(&"intelligence") > 0.6:
		return "That's not how it went and you know it." if writeup else "I wasn't doing anything wrong."
	return "This is garbage, boss!" if writeup else "Come on, I didn't do nothing!"
