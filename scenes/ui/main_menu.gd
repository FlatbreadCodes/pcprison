extends Control
## The multiplayer menu: pick a name, then Host or Join.
## It only collects choices and reports them; scenes/main/main.gd does the work.

signal host_requested(port: int)
signal join_requested(address: String, port: int)

@onready var name_edit: LineEdit = %NameEdit
@onready var address_edit: LineEdit = %AddressEdit
@onready var port_spin: SpinBox = %PortSpin
@onready var role_option: OptionButton = %RoleOption
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var quit_button: Button = %QuitButton
@onready var status_label: Label = %StatusLabel


func _ready() -> void:
	name_edit.text = Network.player_name
	port_spin.value = Network.DEFAULT_PORT
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	quit_button.pressed.connect(func() -> void: get_tree().quit())
	address_edit.text_submitted.connect(func(_t: String) -> void: _on_join_pressed())


func set_player_name(value: String) -> void:
	name_edit.text = value


func set_role(role: String) -> void:
	role_option.select(Network.ROLES.find(role))


func set_address(address: String, port: int) -> void:
	address_edit.text = address
	port_spin.value = port


func show_status(text: String, is_error: bool) -> void:
	status_label.text = text
	status_label.modulate = Color(1, 0.55, 0.5) if is_error else Color(0.85, 0.85, 0.8)


## Disables the buttons while a connection attempt is running.
func set_busy(busy: bool) -> void:
	host_button.disabled = busy
	join_button.disabled = busy


func _on_host_pressed() -> void:
	_apply_choices()
	host_requested.emit(int(port_spin.value))


func _on_join_pressed() -> void:
	var address := address_edit.text.strip_edges()
	if address == "":
		show_status("Enter the host's address (127.0.0.1 for this computer).", true)
		return
	_apply_choices()
	join_requested.emit(address, int(port_spin.value))


func _apply_choices() -> void:
	Network.player_name = Network.clean_name(name_edit.text)
	Network.player_role = Network.ROLES[maxi(0, role_option.selected)]
