class_name GangDefinition
extends Resource
## An established gang that exists when a fresh server starts.

@export var id: StringName
@export var display_name := ""
@export var color := Color.WHITE
@export var leader: StringName
@export var rivals: Array[StringName] = []
@export_multiline var description := ""
