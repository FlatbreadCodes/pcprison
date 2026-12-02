class_name Roster
extends Resource
## The complete starting population of a fresh server: gangs, NPCs and their
## starting relationships. Identical on every server; never randomised.

@export var gangs: Array[GangDefinition] = []
@export var npcs: Array[NpcDefinition] = []
@export var relationships: Array[RelationshipSeed] = []


func get_npc(id: StringName) -> NpcDefinition:
	for npc in npcs:
		if npc.id == id:
			return npc
	return null


func get_gang(id: StringName) -> GangDefinition:
	for gang in gangs:
		if gang.id == id:
			return gang
	return null
