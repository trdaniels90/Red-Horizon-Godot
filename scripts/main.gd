extends Node2D
## The skirmish scene: builds the map, both bases, the camera and the controls.
## Mouse: left click selects / orders, left drag box-selects, right click cancels or deselects,
## middle drag or arrow keys/WASD pan, wheel zooms.
## Touch: tap selects / orders, one-finger drag pans (or box-selects with "Box select" on), pinch zooms.

const C := Data.CELL

var map: Node2D
var entities: Node2D
var effects: Node2D
var overlay: Node2D
var view: Node3D          # the 3D view (view3d.gd); the flat 2D drawing is kept but hidden
var cam: Camera2D
var ui: CanvasLayer
var prod: Node
var ai: Node

var selection: Array = []
var sel_building: Node2D = null
var box_mode := false
var placing := ""
var ghost_cell := Vector2i(-1, -1)

var _press_pos := Vector2.ZERO
var _pressing := false
var _dragging := false
var _box_from := Vector2.ZERO
var _box_to := Vector2.ZERO
var _touches := {}
var _pinch_d := 0.0
var _panning_mid := false
var _click_screen := Vector2.ZERO

func _ready() -> void:
	map = preload("res://scripts/map.gd").new()
	map.z_index = -10
	add_child(map)
	entities = Node2D.new()
	entities.y_sort_enabled = true
	add_child(entities)
	effects = Node2D.new()
	add_child(effects)
	var ol := CanvasLayer.new()
	ol.layer = 2
	add_child(ol)
	overlay = Node2D.new()
	overlay.draw.connect(_draw_overlay)
	ol.add_child(overlay)
	Game.new_game(entities, effects)

	var home := Vector2i(5, 38)
	var foe := Vector2i(38, 5)
	map.generate(7, [home + Vector2i(2, 2), foe + Vector2i(2, 2), Vector2i(14, 36), Vector2i(34, 11)])
	Game.place_building(0, "cy", home, true)
	Game.place_building(1, "cy", foe, true)
	Game.place_building(1, "power", foe + Vector2i(4, 0), true)
	Game.place_building(1, "barracks", foe + Vector2i(0, 4), true)
	Game.place_building(1, "refinery", foe + Vector2i(3, 4), true)
	var start := Game.cell_center(home + Vector2i(1, 4))
	for i in 4:
		var t := "rocket" if i == 3 else "rifle"
		Game.spawn_infantry(0, t, start + Vector2(i * 14 - 20, 6))

	view = preload("res://scripts/view3d.gd").new()
	add_child(view)
	view.setup(self, map)
	map.visible = false
	entities.visible = false
	effects.visible = false

	cam = Camera2D.new()      # holds the focus point (map px) and zoom that the 3D camera follows
	cam.zoom = Vector2(1.6, 1.6)
	cam.position = Game.cell_center(home + Vector2i(4, -2))
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = Game.map_w * C + 216
	cam.limit_bottom = Game.map_h * C
	add_child(cam)
	cam.make_current()

	if "demo" in OS.get_cmdline_user_args():
		_demo(start)
	if "overview" in OS.get_cmdline_user_args():   # a slow pass over the enemy base, for previews
		cam.zoom = Vector2(2.0, 2.0)
		cam.position = Game.cell_center(foe + Vector2i(5, 5))
		set_meta("drift", true)

	prod = preload("res://scripts/production.gd").new()
	add_child(prod)
	ai = preload("res://scripts/ai.gd").new()
	add_child(ai)
	# the camera look: colour grade, haze, soft edges (shaders/grade.gdshader), under the sidebar
	var grade := CanvasLayer.new()
	grade.layer = 1
	var gr := ColorRect.new()
	gr.set_anchors_preset(Control.PRESET_FULL_RECT)
	gr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gr.material = ShaderMaterial.new()
	gr.material.shader = preload("res://shaders/grade.gdshader")
	grade.add_child(gr)
	add_child(grade)
	ui = preload("res://scripts/ui.gd").new()
	ui.layer = 3
	add_child(ui)
	ui.build(self, prod)

func _process(dt: float) -> void:
	var pan := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A): pan.x -= 1
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D): pan.x += 1
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W): pan.y -= 1
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S): pan.y += 1
	if has_meta("drift"):
		pan.x -= 0.12
	if pan != Vector2.ZERO:
		cam.position += pan * 600.0 * dt / sqrt(cam.zoom.x)
		_pan(Vector2.ZERO)
	selection = selection.filter(func(u): return Game.is_alive(u))
	if sel_building != null and not is_instance_valid(sel_building):
		sel_building = null
	overlay.queue_redraw()

# ------------------------------------------------------------------ camera

func _pan(screen_delta: Vector2) -> void:
	cam.position -= screen_delta * view.px_per_screen()
	cam.position.x = clamp(cam.position.x, C * 2, (Game.map_w - 2) * C)
	cam.position.y = clamp(cam.position.y, C * 2, (Game.map_h - 1) * C)

func _zoom(f: float) -> void:
	var z: float = clamp(cam.zoom.x * f, 0.6, 3.5)
	cam.zoom = Vector2(z, z)
	_pan(Vector2.ZERO)

func to_world(screen: Vector2) -> Vector2:
	return view.screen_to_map(screen)

# ------------------------------------------------------------------ input

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_down(e.position)
			else:
				_up(e.position, e.shift_pressed)
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			if placing != "":
				placing = ""
			else:
				clear_selection()
		elif e.button_index == MOUSE_BUTTON_MIDDLE:
			_panning_mid = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom(1.1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom(1.0 / 1.1)
	elif e is InputEventMouseMotion:
		if _panning_mid:
			_pan(e.relative)
		elif _pressing:
			_move(e.position, e.relative, true)
		if placing != "":
			ghost_cell = _ghost_for(to_world(e.position))
	elif e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_down(e.position)
			else:
				_pressing = false
				_dragging = false
				_pinch_d = _pinch_dist()
		else:
			var was_single := _touches.size() == 1
			_touches.erase(e.index)
			if was_single:
				_up(e.position, false)
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() >= 2:
			var d := _pinch_dist()
			if _pinch_d > 0 and d > 0:
				_zoom(d / _pinch_d)
			_pinch_d = d
			_pan(e.relative * 0.5)
		elif _pressing:
			_move(e.position, e.relative, box_mode)

func _pinch_dist() -> float:
	var p := _touches.values()
	if p.size() < 2:
		return 0.0
	return (p[0] as Vector2).distance_to(p[1])

func _down(pos: Vector2) -> void:
	_pressing = true
	_dragging = false
	_press_pos = pos
	_box_from = pos           # screen space
	_box_to = pos

func _move(pos: Vector2, rel: Vector2, boxing: bool) -> void:
	if not _dragging and pos.distance_to(_press_pos) > 10:
		_dragging = true
	if not _dragging:
		return
	if boxing and placing == "":
		_box_to = pos
	else:
		_box_from = Vector2.INF
		_pan(rel)

func _up(pos: Vector2, add: bool) -> void:
	if not _pressing:
		return
	_pressing = false
	if _dragging:
		_dragging = false
		if _box_from != Vector2.INF and _box_from != _box_to:
			_box_select(Rect2(_box_from, Vector2.ZERO).expand(_box_to), add)
		_box_from = Vector2.ZERO
		_box_to = Vector2.ZERO
		return
	_click_screen = pos
	_click(to_world(pos), add)

func _click(w: Vector2, add: bool) -> void:
	if Game.over:
		return
	if placing != "":
		ghost_cell = _ghost_for(w)
		if Game.can_place(0, placing, ghost_cell):
			Game.place_building(0, placing, ghost_cell)
			prod.placed()
			placing = ""
		return
	var u := _unit_at(w)
	if u != null and u.side == 0:
		if not add:
			clear_selection()
		if selection.has(u) and add:
			selection.erase(u)
			u.selected = false
		else:
			selection.append(u)
			u.selected = true
		return
	var b := _building_at(w)
	if not selection.is_empty():
		var enemy: Node2D = u if u != null and u.side != 0 else (b if b != null and b.side != 0 else null)
		if enemy != null:
			for s in selection:
				s.order_attack(enemy)
		else:
			_move_group(w)
		return
	if b != null:
		_select_building(b)
	else:
		clear_selection()

func _move_group(w: Vector2) -> void:
	# spread the group over a small square so they do not all aim for one spot
	var n := selection.size()
	var cols := int(ceil(sqrt(n)))
	for i in n:
		var off := Vector2(i % cols - (cols - 1) * 0.5, i / cols - (cols - 1) * 0.5) * 12.0
		selection[i].order_move(w + off)
	overlay.set_meta("flash", [w, 0.4])

## Picking is done on screen, so tapping a soldier's body or a building's roof works from the slanted camera.
func _unit_at(_w: Vector2) -> Node2D:
	var best: Node2D = null
	var bd := 26.0
	for u in Game.units:
		var d: float = view.unproject(view.to3(u.position, 8.0)).distance_to(_click_screen)
		if d < bd:
			bd = d
			best = u
	return best

func _building_at(w: Vector2) -> Node2D:
	for b in Game.buildings:
		var r := Rect2()
		var first := true
		var ctr: Vector2 = b.position - Vector2(0, b.depth * 0.5)
		for cx in [-0.5, 0.5]:
			for cz in [-0.5, 0.5]:
				for hy in [0.0, 1.1]:
					var v3: Vector3 = view.to3(ctr + Vector2(cx * b.def.w, cz * b.def.h) * C) + Vector3(0, hy, 0)
					var sp: Vector2 = view.unproject(v3)
					r = Rect2(sp, Vector2.ZERO) if first else r.expand(sp)
					first = false
		if r.has_point(_click_screen) or b.distance_from(w) == 0.0:
			return b
	return null

func _select_building(b: Node2D) -> void:
	clear_selection()
	sel_building = b
	b.selected = true

func _box_select(r: Rect2, add: bool) -> void:
	if not add:
		clear_selection()
	for u in Game.units:
		if u.side == 0 and r.grow(6).has_point(view.unproject(view.to3(u.position, 6.0))) and not selection.has(u):
			selection.append(u)
			u.selected = true

func select_all() -> void:
	clear_selection()
	for u in Game.units:
		if u.side == 0:
			selection.append(u)
			u.selected = true

func clear_selection() -> void:
	for u in selection:
		if is_instance_valid(u):
			u.selected = false
	selection.clear()
	if sel_building != null and is_instance_valid(sel_building):
		sel_building.selected = false
	sel_building = null

func begin_placing(type: String) -> void:
	placing = type
	clear_selection()
	var center := cam.position
	ghost_cell = _ghost_for(center)

func _ghost_for(w: Vector2) -> Vector2i:
	var d: Dictionary = Data.STRUCTURES[placing]
	return Game.cell_of(w) - Vector2i(d.w / 2, d.h / 2)

# ------------------------------------------------------------------ overlay

func _draw_overlay() -> void:
	# health bars and selection rings over the 3D view
	for u in Game.units:
		if not (u.selected or u.hp < u.def.hp):
			continue
		var g: Vector3 = view.to3(u.position)
		if not view.on_screen(g):
			continue
		if u.selected:
			_ring3(g, 0.32, Color(0.88, 0.9, 0.72, 0.9))
		var top: Vector2 = view.unproject(g + Vector3(0, 0.8, 0))
		_bar(top, 26.0, u.hp / u.def.hp)
	for b in Game.buildings:
		if not (b.selected or b.hp < b.def.hp):
			continue
		var ctr: Vector2 = b.position - Vector2(0, b.depth * 0.5)
		var g2: Vector3 = view.to3(ctr)
		if b.selected:
			var pts := PackedVector2Array()
			for k in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(-0.5, -0.5)]:
				pts.append(view.unproject(view.to3(ctr + k * Vector2(b.def.w + 0.2, b.def.h + 0.2) * C) + Vector3(0, 0.05, 0)))
			overlay.draw_polyline(pts, Color(0.88, 0.9, 0.72, 0.85), 1.5, true)
		_bar(view.unproject(g2 + Vector3(0, 2.0, 0)), 60.0, b.health_frac())
	if _dragging and _box_from != Vector2.INF and _box_from != _box_to:
		var r := Rect2(_box_from, Vector2.ZERO).expand(_box_to)
		overlay.draw_rect(r, Color(0.88, 0.9, 0.72, 0.1))
		overlay.draw_rect(r, Color(0.88, 0.9, 0.72, 0.9), false, 1.0)
	if placing != "":
		var d: Dictionary = Data.STRUCTURES[placing]
		var ok := Game.can_place(0, placing, ghost_cell)
		for y in d.h:
			for x in d.w:
				var c := ghost_cell + Vector2i(x, y)
				var free := Game.is_free(c)
				var col := Color(0.3, 1, 0.3, 0.35) if ok else (Color(1, 0.3, 0.2, 0.4) if not free else Color(1, 0.8, 0.2, 0.35))
				var quad := PackedVector2Array()
				for k in [Vector2(0.05, 0.05), Vector2(0.95, 0.05), Vector2(0.95, 0.95), Vector2(0.05, 0.95)]:
					quad.append(view.unproject(view.to3((Vector2(c) + k) * C) + Vector3(0, 0.03, 0)))
				overlay.draw_colored_polygon(quad, col)
	if overlay.has_meta("flash"):
		var f: Array = overlay.get_meta("flash")
		f[1] -= get_process_delta_time()
		if f[1] <= 0:
			overlay.remove_meta("flash")
		else:
			_ring3(view.to3(f[0]), 0.15 + 0.35 * (1.0 - f[1] / 0.4), Color(0.88, 0.9, 0.72, f[1] / 0.4))

func _ring3(g: Vector3, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var a := TAU * i / 24.0
		var p := g + Vector3(cos(a) * r, 0.0, sin(a) * r)
		p.y = view.height_at(p.x, p.z) + 0.03
		pts.append(view.unproject(p))
	overlay.draw_polyline(pts, col, 1.5, true)

func _bar(at: Vector2, w: float, f: float) -> void:
	var c := Color(0.45, 0.75, 0.35) if f > 0.5 else (Color(0.9, 0.72, 0.25) if f > 0.25 else Color(0.85, 0.28, 0.2))
	overlay.draw_rect(Rect2(at.x - w * 0.5 - 1, at.y - 1, w + 2, 5), Color(0, 0, 0, 0.75))
	overlay.draw_rect(Rect2(at.x - w * 0.5, at.y, w * f, 3), c)

## For recorded previews (godot ... -- demo): a Soviet squad walks into your riflemen.
func _demo(start: Vector2) -> void:
	cam.zoom = Vector2(2.4, 2.4)
	cam.position = start + Vector2(110, 20)
	for i in 6:
		var t: String = ["rifle", "grenadier", "rifle", "rocket", "rifle", "rifle"][i]
		var u := Game.spawn_infantry(1, t, start + Vector2(250 + (i % 3) * 16, 50 + (i / 3) * 20))
		u.order_amove(start + Vector2(0, 30))
	for i in 3:
		Game.spawn_infantry(0, ["rifle", "rifle", "engineer"][i], start + Vector2(i * 14 - 6, 26))
