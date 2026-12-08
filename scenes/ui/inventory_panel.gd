extends Control
## The inventory screen (Milestone 8): the backpack, and the cell stash when you
## stand at your own footlocker. Built in code; added to the HUD by hud.gd.
##
## Controls (shown on screen):
##   Tab or I         open / close (the mouse is freed while it's open)
##   Click a stack    pick it up; click a slot to put it there (an empty slot: move;
##                    the same item: combine up to the stack limit; another item: swap)
##   Right-click      pick up half a stack (to split it); mouse wheel or +/- changes how many
##   Shift+click      send the whole stack to the other side (backpack <-> stash)
##   X                hand the picked-up backpack stack back (at the test supply shelf)
##   Esc              put it down / close
## In a scavenging run (Milestone 9) the backpack is the carry (saved only when you
## extract), and a searched container shows below it:
##   Click a stack in it   take it into the carry (Shift+click too)
##   T                     take everything that fits
## Nothing changes here until the server agrees: every click is a request, and the
## screen shows whatever the server then says you have (inventory_service.gd).

const ItemDB := preload("res://scripts/items/item_db.gd")
const Inventory := preload("res://scripts/items/inventory.gd")

const CELL := 78
const BP_COLUMNS := 6
const ST_COLUMNS := 8

var is_open := false
## What's picked up: {"c": "bp"/"st", "slot": int, "qty": int}, or {}.
var held := {}

var _panel: PanelContainer
var _bp_title: Label
var _bp_grid: GridContainer
var _st_title: Label
var _st_grid: GridContainer
var _details: Label
var _result: Label
var _toast: Label
var _toast_until := 0.0
var _shown_result := -1
var _cells := {"bp": [], "st": [], "lt": []}
var _lt_title: Label
var _lt_grid: GridContainer
var _lt_box: HBoxContainer
var _drawn_loot := {}
var _drawn_view := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_panel.visible = false


func _service() -> Node:
	return get_tree().get_first_node_in_group("inventory_service")


func toggle() -> void:
	set_open(not is_open)


func _raid() -> Node:
	return get_tree().get_first_node_in_group("raid_sessions")


func set_open(open: bool) -> void:
	if not open and is_open and _raid() and not _raid().loot_view.is_empty():
		_raid().request_close()   # closing the screen closes the container too
	is_open = open
	held = {}
	_panel.visible = open
	get_tree().root.set_meta("inventory_open", open)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if open and _service():
		_service().request_view()
	_refresh()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey and event.pressed and not event.echo):
		return
	if not is_open:
		return
	if event.keycode == KEY_ESCAPE:
		if not held.is_empty():
			held = {}
			_refresh()
		else:
			set_open(false)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		set_open(false)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_T and _raid() and not _raid().loot_view.is_empty():
		_raid().request_take_all()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_X and not held.is_empty() and held.c == "bp":
		_service().discard(int(held.slot))
		held = {}
		_refresh()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_EQUAL, KEY_KP_ADD, KEY_PLUS] and not held.is_empty():
		_change_held(1)
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_MINUS, KEY_KP_SUBTRACT] and not held.is_empty():
		_change_held(-1)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var svc := _service()
	if svc == null:
		return
	if svc.last_result.has("seq") and int(svc.last_result.at) != _shown_result:
		_shown_result = int(svc.last_result.at)
		_result.text = svc.last_result.text
		_result.modulate = Color(0.6, 1.0, 0.6) if svc.last_result.ok else Color(1.0, 0.6, 0.5)
		_toast.text = svc.last_result.text
		_toast.modulate = _result.modulate
		_toast_until = Time.get_ticks_msec() / 1000.0 + 3.5
		_refresh()
	_toast.visible = not is_open and Time.get_ticks_msec() / 1000.0 < _toast_until
	# Below the run banner while in a scavenging run.
	_toast.offset_top = 140 if _view().get("raid", false) else 64
	_toast.offset_bottom = _toast.offset_top + 30
	var loot: Dictionary = _raid().loot_view if _raid() else {}
	if is_open and (not is_same(svc.view, _drawn_view) or not is_same(loot, _drawn_loot)):
		_drawn_view = svc.view
		_drawn_loot = loot
		_refresh()


# --- Clicks ---------------------------------------------------------------------------------

func _on_cell_input(event: InputEvent, c: String, slot: int) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	var svc := _service()
	var mb := event as InputEventMouseButton
	if c == "lt":
		# A searched container: a click takes that stack (the server checks everything).
		var lt: Dictionary = _raid().loot_view if _raid() else {}
		if mb.button_index == MOUSE_BUTTON_LEFT and lt.has("c"):
			var a: int = Inventory.occupancy(lt.c)[slot] if slot < int(lt.c.size) else -1
			if a != -1:
				_raid().request_take(a)
		accept_event()
		return
	if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_change_held(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
		accept_event()
		return
	var anchor := _anchor(c, slot)
	var s := _stack(c, anchor) if anchor != -1 else {}
	if mb.button_index == MOUSE_BUTTON_LEFT and mb.shift_pressed and not s.is_empty():
		if _view().has("st"):
			svc.quick(c, anchor)
		held = {}
	elif held.is_empty():
		if not s.is_empty():
			var qty: int = int(s.qty)
			if mb.button_index == MOUSE_BUTTON_RIGHT and qty > 1:
				qty = int(ceil(qty / 2.0))
			held = {"c": c, "slot": anchor, "qty": qty}
	elif mb.button_index == MOUSE_BUTTON_LEFT:
		if held.c == c and int(held.slot) == anchor:
			held = {}
		else:
			var target := anchor if anchor != -1 else slot
			svc.move(held.c, int(held.slot), c, target, int(held.qty))
			held = {}
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		held = {}
	_refresh()
	accept_event()


func _on_take_all() -> void:
	if _raid():
		_raid().request_take_all()


func _change_held(by: int) -> void:
	if held.is_empty():
		return
	var s := _stack(held.c, int(held.slot))
	if s.is_empty():
		held = {}
	else:
		held.qty = clampi(int(held.qty) + by, 1, int(s.qty))
	_refresh()


# --- Drawing --------------------------------------------------------------------------------

func _view() -> Dictionary:
	var svc := _service()
	return svc.view if svc else {}


func _stack(c: String, slot: int) -> Dictionary:
	var cont: Variant = _view().get(c)
	return Inventory.stack(cont, slot) if cont is Dictionary else {}


## The anchor slot of the stack covering this slot (a 2-slot item covers two), or -1.
func _anchor(c: String, slot: int) -> int:
	var cont: Variant = _view().get(c)
	if not (cont is Dictionary):
		return -1
	return Inventory.occupancy(cont)[slot] if slot < int(cont.size) else -1


func _refresh() -> void:
	if not is_open:
		return
	var v := _view()
	if v.is_empty():
		_bp_title.text = "BACKPACK  (loading...)"
		return
	if str(v.get("why", "")) != "":
		_bp_title.text = "BACKPACK  ·  unavailable"
		_details.text = str(v.why)
		_fill("bp", {}, int(v.get("bp_slots", 12)))
		_st_grid.visible = false
		_st_title.text = ""
		return
	var bp: Dictionary = v.get("bp", {})
	if v.get("raid", false):
		_bp_title.text = "BACKPACK (your carry)  ·  %d / %d slots used  ·  kept only if you extract" % [Inventory.used_slots(bp), int(bp.size)]
	else:
		_bp_title.text = "BACKPACK  ·  %d / %d slots used%s" % [Inventory.used_slots(bp), int(bp.size),
				"   ·   at the test supply shelf: [E] take a bundle, X hand back what you're holding" if v.get("shelf", false) else ""]
	var lt: Dictionary = _raid().loot_view if _raid() and v.get("raid", false) else {}
	_lt_box.visible = not lt.is_empty()
	if not lt.is_empty():
		_lt_title.text = "%s  ·  %s" % [str(lt.label).to_upper(), "empty" if Inventory.used_slots(lt.c) == 0 else "click a stack to take it  ·  T take all"]
		_fill("lt", lt.c, int(lt.c.size))
	_fill("bp", bp, int(bp.size))
	if v.get("raid", false):
		_st_grid.visible = false
		_st_title.text = ""
	elif v.has("st"):
		var st: Dictionary = v.st
		_st_title.text = "CELL STASH  ·  your footlocker in cell %s  ·  %d / %d slots used   (Shift+click sends a stack across)" % [str(v.cell), Inventory.used_slots(st), int(st.size)]
		_st_grid.visible = true
		_fill("st", st, int(st.size))
	else:
		_st_grid.visible = false
		_st_title.text = "CELL STASH  ·  %s" % str(v.get("st_why", ""))
	_details.text = _details_text()


func _details_text() -> String:
	if held.is_empty():
		return "Click a stack to pick it up. Right-click picks up half."
	var s := _stack(held.c, int(held.slot))
	if s.is_empty():
		held = {}
		return ""
	var d := ItemDB.def(s.def)
	return "HOLDING %d of %d  %s  (%s)  ·  %s\nClick a slot to put it there  ·  wheel or +/- for how many  ·  Esc to put it back%s" % [
			int(held.qty), int(s.qty), d.get("name", s.def), ItemDB.category_name(d.get("category", "")), d.get("description", ""),
			"  ·  X hand back" if held.c == "bp" and _view().get("shelf", false) else ""]


func _fill(c: String, cont: Dictionary, size: int) -> void:
	var grid: GridContainer = _bp_grid if c == "bp" else (_st_grid if c == "st" else _lt_grid)
	var cells: Array = _cells[c]
	while cells.size() < size:
		var cell := _make_cell(c, cells.size())
		grid.add_child(cell)
		cells.append(cell)
	while cells.size() > size:
		cells.pop_back().queue_free()
	var occ: Array = Inventory.occupancy(cont) if not cont.is_empty() else []
	for i in size:
		var cell: Panel = cells[i]
		var anchor: int = occ[i] if i < occ.size() else -1
		var s := Inventory.stack(cont, anchor) if anchor != -1 else {}
		var icon: ColorRect = cell.get_node("Icon")
		var glyph: Label = cell.get_node("Icon/Glyph")
		var name_label: Label = cell.get_node("Name")
		var qty: Label = cell.get_node("Qty")
		var picked: bool = not held.is_empty() and held.c == c and anchor == int(held.slot)
		var style := cell.get_theme_stylebox("panel") as StyleBoxFlat
		style.border_color = Color(1.0, 0.85, 0.3) if picked else Color(0.35, 0.37, 0.4)
		style.set_border_width_all(3 if picked else 1)
		if s.is_empty():
			icon.visible = false
			name_label.text = ""
			qty.text = ""
			continue
		var d := ItemDB.def(s.def)
		icon.visible = true
		icon.color = d.get("icon_color", Color(0.5, 0.5, 0.5))
		var cont_slot := anchor != i
		icon.modulate.a = 0.4 if cont_slot else 1.0
		glyph.text = str(d.get("icon_glyph", "??")) if not cont_slot else ""
		name_label.text = ("(%s)" % d.get("name", s.def)) if cont_slot else str(d.get("name", s.def))
		qty.text = "" if cont_slot or int(d.get("max_stack", 1)) == 1 else "x%d" % int(s.qty)


func _make_cell(c: String, slot: int) -> Panel:
	var cell := Panel.new()
	cell.custom_minimum_size = Vector2(CELL, CELL)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.13, 0.15, 0.92)
	style.set_border_width_all(1)
	style.border_color = Color(0.35, 0.37, 0.4)
	cell.add_theme_stylebox_override("panel", style)
	cell.gui_input.connect(_on_cell_input.bind(c, slot))
	var icon := ColorRect.new()
	icon.name = "Icon"
	icon.position = Vector2(CELL / 2 - 20, 8)
	icon.size = Vector2(40, 34)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(icon)
	var glyph := _label(18, Color(0.05, 0.05, 0.05))
	glyph.name = "Glyph"
	glyph.remove_theme_constant_override("outline_size")
	glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_child(glyph)
	var name_label := _label(11, Color(0.9, 0.9, 0.88))
	name_label.name = "Name"
	name_label.position = Vector2(2, 44)
	name_label.size = Vector2(CELL - 4, 30)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cell.add_child(name_label)
	var qty := _label(14, Color(1, 0.93, 0.6))
	qty.name = "Qty"
	qty.position = Vector2(CELL - 34, 2)
	qty.size = Vector2(32, 18)
	qty.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cell.add_child(qty)
	var number := _label(10, Color(0.55, 0.57, 0.6))
	number.text = str(slot + 1)
	number.position = Vector2(4, 2)
	cell.add_child(number)
	return cell


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build() -> void:
	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.07, 0.88)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(14)
	_panel.add_theme_stylebox_override("panel", style)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)
	_bp_title = _label(16, Color(1, 0.93, 0.6))
	box.add_child(_bp_title)
	_bp_grid = GridContainer.new()
	_bp_grid.columns = BP_COLUMNS
	box.add_child(_bp_grid)
	_lt_box = HBoxContainer.new()
	_lt_box.visible = false
	box.add_child(_lt_box)
	var lt_col := VBoxContainer.new()
	_lt_box.add_child(lt_col)
	_lt_title = _label(16, Color(1.0, 0.75, 0.4))
	lt_col.add_child(_lt_title)
	_lt_grid = GridContainer.new()
	_lt_grid.columns = ST_COLUMNS
	lt_col.add_child(_lt_grid)
	var take_all := Button.new()
	take_all.text = "Take all (T)"
	take_all.pressed.connect(_on_take_all)
	_lt_box.add_child(take_all)
	_st_title = _label(16, Color(0.7, 0.95, 0.75))
	box.add_child(_st_title)
	_st_grid = GridContainer.new()
	_st_grid.columns = ST_COLUMNS
	box.add_child(_st_grid)
	_details = _label(14, Color(0.9, 0.9, 0.88))
	_details.custom_minimum_size = Vector2(640, 0)
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_details)
	_result = _label(15, Color(0.6, 1.0, 0.6))
	box.add_child(_result)
	var help := _label(12, Color(0.65, 0.67, 0.7))
	help.text = "Click: pick up / put down  ·  Right-click: pick up half  ·  Shift+click: send to the other side  ·  Tab, I or Esc: close"
	box.add_child(help)
	_toast = _label(18, Color(0.6, 1.0, 0.6))
	_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_toast.offset_top = 64
	_toast.offset_bottom = 94
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.visible = false
	add_child(_toast)
