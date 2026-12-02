class_name RelationshipSeed
extends Resource
## A starting relationship between two NPCs, on top of the defaults that gangs
## give (see scripts/npc/relationships.gd). Relationships are mutual for now.

@export var a: StringName
@export var b: StringName
## How much they like each other, -100 (hatred) to 100 (close friends).
@export_range(-100, 100) var affinity := 0
## How much they respect each other, -100 to 100.
@export_range(-100, 100) var respect := 0
## Hidden relationships never reach players' games (e.g. a corrupt arrangement).
@export var hidden := false
@export var note := ""
