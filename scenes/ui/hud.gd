extends Control
## In-game overlay: session status, player count, ping, controls and a Leave button.

signal leave_requested

## Set by main.gd, e.g. "Hosting on port 7777" or "Connected".
var role_text := ""

@onready var status_label: Label = %StatusLabel
@onready var leave_button: Button = %LeaveButton


func _ready() -> void:
	leave_button.pressed.connect(func() -> void: leave_requested.emit())


func _process(_delta: float) -> void:
	var count := get_tree().get_nodes_in_group("players").size()
	var text := "%s  ·  %d in the yard" % [role_text, count]
	var ping := Network.ping_ms()
	if ping >= 0:
		text += "  ·  ping %d ms" % ping
	status_label.text = text
	# The Leave button only shows while the mouse is free (press Esc).
	leave_button.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
