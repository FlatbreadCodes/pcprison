class_name NpcDefinition
extends Resource
## Who an NPC is when a fresh server starts. Every server loads the same
## definitions (data/roster/starting_roster.tres); what changes during play
## lives in NpcState on the server, never in this file.

enum Role { INMATE, OFFICER }
enum GangRank { NONE, MEMBER, LEADER }
enum Shift { DAY, EVENING, NIGHT }
enum RuleAttitude { BY_THE_BOOK, LENIENT, CORRUPTIBLE }

@export var id: StringName
@export var first_name := ""
@export var last_name := ""
@export var nickname := ""
@export var role: Role = Role.INMATE
## Officers only, e.g. "Sgt." or "CO".
@export var title := ""

@export_group("Look")
@export var skin_tone := Color(0.72, 0.53, 0.4)
@export_range(0.9, 1.1, 0.01) var build := 1.0

@export_group("Personality (0-100)")
@export_range(0, 100) var loyalty := 50
@export_range(0, 100) var ambition := 50
@export_range(0, 100) var fear := 50
@export_range(0, 100) var respect := 50
@export_range(0, 100) var intelligence := 50
@export_range(0, 100) var aggression := 50
@export_range(0, 100) var greed := 50
@export_range(0, 100) var reliability := 50

@export_group("Standing")
## Starting reputation, 0-100.
@export_range(0, 100) var reputation := 30
## Gang id from the roster's gangs, or empty for an independent.
@export var gang: StringName
@export var gang_rank: GangRank = GangRank.NONE

@export_group("Housing and work (inmates)")
## Cell id, e.g. &"C1", and which bunk (0 = lower, 1 = upper).
@export var cell: StringName
@export_range(0, 1) var bunk := 0
## Work activity id (see npc_brain.gd), or empty for no job.
@export var job: StringName

@export_group("Duty (officers)")
@export var shift: Shift = Shift.DAY
@export var rule_attitude: RuleAttitude = RuleAttitude.BY_THE_BOOK

@export_group("Start")
## Spot where this NPC stands when a fresh server starts, e.g. &"cell_bunk/C1_0".
@export var start_spot: StringName
@export_multiline var bio := ""


func is_officer() -> bool:
	return role == Role.OFFICER


## How the NPC is named on screen, e.g. 'Marcus "Deacon" Hale' or 'Sgt. Linda Morrow'.
func display_name() -> String:
	if is_officer():
		return "%s %s" % [title, last_name] if title != "" else last_name
	if nickname != "":
		return '%s "%s" %s' % [first_name, nickname, last_name]
	return "%s %s" % [first_name, last_name]


## A personality trait as 0.0-1.0.
func trait01(trait_name: StringName) -> float:
	return float(get(trait_name)) / 100.0
