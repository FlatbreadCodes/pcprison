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
const WARM := ["%s! Good to see you.", "There you are, %s.", "Hey, %s. You good?"]
const WATCHES := ["*watches %s*", "*keeps an eye on %s*", "*sizes up %s*"]
const HOSTILE_LINES := ["What are you looking at, %s?", "Keep walking, %s.", "You got a problem, %s?"]
const TO_OFFICER := ["Officer.", "*looks away*", "Evening, boss.", "*nods*"]
const OFFICER_TO_OFFICER := ["Officer %s.", "*nods to %s*", "All quiet, %s."]
const OFFICER_TO_INMATE := ["*keeps an eye on %s*", "Move along, %s.", "*watches %s*"]
const OFFICER_FRIENDLY := ["Evening, %s.", "*nods at %s*"]


static func pick(lines: Array, def: NpcDefinition, day: int, minute: int, salt: String) -> String:
	return lines[int(Brain.roll(def.id, day, minute, salt) * lines.size()) % lines.size()]


# --- Officers ------------------------------------------------------------------

## What an officer says about suspicious behaviour, or "" if they let it go.
## Kinds: "restricted" (staff areas), "after_lock_in", "running".
static func officer_callout(def: NpcDefinition, kind: String, affinity: int) -> String:
	match def.rule_attitude:
		NpcDefinition.RuleAttitude.LENIENT:
			if kind == "running":
				return ""
		NpcDefinition.RuleAttitude.CORRUPTIBLE:
			if affinity >= 20:
				return "*looks the other way*"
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
		return [["greet", "Greet"], ["all_good", "Everything alright here?"], ["leave", "Leave"]]
	return [["greet", "Greet"], ["whats_up", "What's going on?"], ["who_runs", "Who runs things here?"], ["respect", "Show respect"], ["mouth_off", "Mouth off"], ["leave", "Leave"]]


## The NPC's opening line when a player starts talking.
static func opening(def: NpcDefinition, attitude: float, player_role: String, busy: Busy) -> String:
	if busy == Busy.BUSY:
		if def.is_officer():
			return "On my rounds. Catch me at the desk."
		return "Not now, I'm busy." if def.trait01(&"aggression") > 0.5 else "Can it wait? I'm in the middle of something."
	if def.is_officer():
		return "Officer." if player_role == "officer" else ("What do you need, %s?" if attitude >= 0 else "Make it quick, %s.")
	if player_role == "officer":
		return "Yes, officer?" if def.trait01(&"fear") > 0.5 else "What, boss?"
	if attitude >= FRIENDLY:
		return "Hey, %s. What's up?"
	if attitude <= HOSTILE:
		return "What do you want, %s?"
	return "Yeah?" if def.trait01(&"aggression") > 0.6 else "Can I help you?"


static func greeting(def: NpcDefinition, attitude: float, first_time: bool, player_role := "inmate") -> String:
	if first_time:
		if def.is_officer():
			if player_role == "officer":
				return "%s. I'm %s. Good to have another pair of eyes on the block." % ["%s", def.display_name()]
			return "%s. I'm %s. Don't give me a reason to learn more about you." % ["%s", def.display_name()]
		if attitude <= HOSTILE:
			return "I know who you're friends with. We'll see."
		return "%s, huh? %s. Everybody calls me %s." % ["%s", def.first_name, def.nickname if def.nickname != "" else def.first_name]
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


static func respect_reply(def: NpcDefinition, already_today: bool) -> String:
	if already_today:
		return "Yeah, you said that already."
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
