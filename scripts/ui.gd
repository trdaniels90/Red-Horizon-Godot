extends CanvasLayer
## Sidebar (credits, power, Structures and Infantry tabs) and the buttons along the bottom.
## Sized for a phone held sideways; works with a mouse too.

var main: Node
var prod: Node
var tab := "structure"
var credits_lbl: Label
var power_lbl: Label
var grid: GridContainer
var buttons := {}
var msg: Label
var box_btn: Button
var tick := 0.0

func build(m: Node, p: Node) -> void:
	main = m
	prod = p
	var panel := PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -216
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.11, 0.1, 0.92)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	credits_lbl = Label.new()
	credits_lbl.add_theme_font_size_override("font_size", 20)
	credits_lbl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	v.add_child(credits_lbl)
	power_lbl = Label.new()
	v.add_child(power_lbl)
	var tabs := HBoxContainer.new()
	v.add_child(tabs)
	for t in [["structure", "Structures"], ["infantry", "Infantry"]]:
		var b := Button.new()
		b.text = t[1]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(func(): tab = t[0]; _rebuild())
		tabs.add_child(b)
	grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)

	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -56
	bar.offset_left = 8
	bar.offset_bottom = -8
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)
	box_btn = _small(bar, "Box select", func(): main.box_mode = box_btn.button_pressed)
	box_btn.toggle_mode = true
	_small(bar, "All", func(): main.select_all())
	_small(bar, "Clear", func(): main.clear_selection())
	_small(bar, "Animations", func(): get_tree().change_scene_to_file("res://scenes/anim_viewer.tscn"))
	_small(bar, "Restart", func(): get_tree().reload_current_scene())

	msg = Label.new()
	msg.anchor_left = 0.0
	msg.anchor_right = 1.0
	msg.anchor_top = 0.4
	msg.offset_right = -216
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.add_theme_font_size_override("font_size", 40)
	msg.add_theme_color_override("font_outline_color", Color.BLACK)
	msg.add_theme_constant_override("outline_size", 8)
	add_child(msg)
	Game.message.connect(func(t): msg.text = t)
	_rebuild()

func _small(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(96, 48)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _rebuild() -> void:
	for c in grid.get_children():
		c.queue_free()
	buttons.clear()
	var fac := Game.faction(0)
	var list: Array = Data.BUILD_ORDER if tab == "structure" else Data.INFANTRY_ORDER
	for type in list:
		if tab == "infantry" and not Data.INFANTRY[type].factions.has(fac):
			continue
		var b := Button.new()
		b.custom_minimum_size = Vector2(94, 70)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_on_item.bind(type))
		grid.add_child(b)
		buttons[type] = b
	_refresh()

func _on_item(type: String) -> void:
	if tab == "structure":
		if prod.struct_type == type and prod.struct_ready:
			main.begin_placing(type)
		elif prod.struct_type == type:
			prod.cancel_structure()
		elif prod.struct_type == "":
			prod.start_structure(type)
	else:
		prod.queue_infantry(type)

func _process(dt: float) -> void:
	tick -= dt
	if tick <= 0:
		tick = 0.1
		_refresh()

func _refresh() -> void:
	var s: Dictionary = Game.sides[0]
	credits_lbl.text = "$ %d" % int(s.credits)
	power_lbl.text = "Power %d / %d" % [s.power_used, s.power_made]
	power_lbl.add_theme_color_override("font_color", Color(1, 0.4, 0.3) if Game.low_power(0) else Color(0.6, 1, 0.6))
	for type in buttons:
		var b: Button = buttons[type]
		if tab == "structure":
			var d: Dictionary = Data.STRUCTURES[type]
			var ok := Game.reqs_met(0, d.req)
			var state := "$%d" % d.cost
			if prod.struct_type == type:
				state = "READY - tap, then place" if prod.struct_ready else "%d%%  (tap to cancel)" % int(prod.struct_progress * 100)
			elif prod.struct_type != "":
				ok = false
			b.text = "%s\n%s" % [d.name, state]
			b.disabled = not ok
		else:
			var d2: Dictionary = Data.INFANTRY[type]
			var q: int = prod.count_queued(type)
			var line := "$%d" % d2.cost
			if q > 0:
				line += "  x%d" % q
				if prod.inf_queue[0] == type:
					line += "  %d%%" % int(prod.inf_progress * 100)
			b.text = "%s\n%s" % [d2.name, line]
			b.disabled = not Game.has_building(0, "barracks")
