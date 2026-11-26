extends Node2D
## A structure. The node sits at the bottom middle of its footprint so it sorts with the soldiers.
## Drawn in the same 3/4 view: a front wall and a roof, with details and small animations per type:
## the Construction Yard's crane swings, the Power Plant's stacks smoke and its window glows,
## the Refinery's silos fill and its belt runs, the Barracks' flag flies. Placed structures rise over BUILD_UP seconds.

const C := Data.CELL
const Fx := preload("res://scripts/fx.gd")

var type := "cy"
var side := 0
var def: Dictionary
var cell := Vector2i.ZERO
var hp := 100.0
var built := 0.0
var dead := false
var selected := false
var t := 0.0
var smoke_t := 0.0
var hw := 0.0          # half width px
var depth := 0.0       # footprint depth px
var wall := 0.0        # wall height px (front face)
var team: Color

func setup(ty: String, s: int, c: Vector2i) -> void:
	type = ty
	side = s
	cell = c
	def = Data.STRUCTURES[ty]
	hp = def.hp
	hw = def.w * C * 0.5
	depth = def.h * C
	wall = {"cy": 22.0, "power": 18.0, "refinery": 20.0, "barracks": 14.0}.get(ty, 18.0)
	position = Vector2((c.x + def.w * 0.5) * C, (c.y + def.h) * C)
	team = Data.FACTION_COLORS[Game.faction(s)].team
	t = randf() * 10.0

func rect() -> Rect2i:
	return Rect2i(cell, Vector2i(def.w, def.h))

func center() -> Vector2:
	return position + Vector2(0, -depth * 0.5)

func health_frac() -> float:
	return hp / def.hp

func armor_class() -> String:
	return "bld"

func distance_from(p: Vector2) -> float:
	var r := Rect2(Vector2(cell) * C, Vector2(def.w, def.h) * C)
	var cx: float = clamp(p.x, r.position.x, r.end.x)
	var cy: float = clamp(p.y, r.position.y, r.end.y)
	return p.distance_to(Vector2(cx, cy))

## Where trained infantry step out: the cell below the middle.
func exit_point() -> Vector2:
	return Vector2(position.x, position.y + C * 0.5)

func take_damage(amount: float, _wh: String) -> void:
	if dead:
		return
	hp -= amount
	Game.recompute_power(side)
	if hp <= 0:
		dead = true
		for i in 5:
			var p := center() + Vector2(randf_range(-hw, hw) * 0.7, randf_range(-depth, 0) * 0.4)
			get_parent().add_child(Fx.make("explosion", p, Vector2.ZERO, randf_range(0.9, 1.6)))
		Game.remove_building(self)
		queue_free()

func _process(dt: float) -> void:
	t += dt
	if built < 1.0:
		built = min(1.0, built + dt / Data.BUILD_UP)
		if built >= 1.0:
			Game.recompute_power(side)
	smoke_t -= dt
	if smoke_t <= 0 and built >= 1.0:
		var lowp := Game.low_power(side)
		if type == "power" and not lowp:
			smoke_t = 0.35
			for sx in [-0.45, 0.45]:
				_puff(Vector2(sx * hw, -depth + 6 - wall - 14), 0.7)
		else:
			smoke_t = 0.5
		if health_frac() < 0.5:
			_puff(Vector2(randf_range(-hw, hw) * 0.6, -depth * 0.6 - wall), 1.0)
	queue_redraw()

func _puff(off: Vector2, s: float) -> void:
	get_parent().add_child(Fx.make("smoke", position + off, Vector2.ZERO, s))

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	var rise := _ease(built)
	var wh := wall * rise
	var roof_top := -depth          # back edge of the roof
	var roof_bot := -wh             # front edge of the roof (top of the front wall)
	# weathered concrete; Soviet structures a little warmer, the Barracks in olive paint
	var base := Color(0.50, 0.49, 0.45) if type != "barracks" else Color(0.38, 0.40, 0.30)
	if Game.faction(side) == "soviets":
		base = base.lerp(Color(0.52, 0.44, 0.38), 0.35)
	var shade := 1.0 if hp > def.hp * 0.5 else 0.82
	base = base * shade
	base.a = 1.0
	var sd := Data.SHADOW_DIR
	# cast shadow toward the lower right, as tall as the walls
	var o := sd * (wh + 6.0)
	if rise > 0.05:
		draw_colored_polygon(PackedVector2Array([Vector2(hw - 2, -depth + 4), Vector2(hw - 2, -depth + 4) + o, Vector2(hw - 2, 0) + o,
		Vector2(-hw + 2, 0) + o, Vector2(-hw + 2, 0)]), Color(0.02, 0.03, 0.0, 0.34 * rise))
	# concrete pad, dirt creeping onto its edges
	draw_rect(Rect2(-hw - 3, -depth - 3, hw * 2 + 6, depth + 6), Color(0.40, 0.38, 0.34))
	_grime(Rect2(-hw - 3, -depth - 3, hw * 2 + 6, depth + 6), 40, Color(0.30, 0.26, 0.19, 0.5), 2.2)
	if built < 1.0:
		_scaffold(rise)
	# front wall: in half shade, panel joints, dirt splashed up from the ground
	var front := base.darkened(0.32)
	draw_rect(Rect2(-hw + 2, roof_bot, hw * 2 - 4, wh), front)
	for x in range(int(-hw) + 10, int(hw) - 4, 12):
		draw_line(Vector2(x, roof_bot), Vector2(x, 0), front.darkened(0.15), 0.8)
	for k in 4:
		draw_rect(Rect2(-hw + 2, -wh * (0.08 + k * 0.06), hw * 2 - 4, wh * (0.08 + k * 0.06)), Color(0.20, 0.16, 0.10, 0.12))
	draw_rect(Rect2(-hw + 2, roof_bot, hw * 2 - 4, 1.5), base.lightened(0.1))
	draw_rect(Rect2(-hw + 2, roof_bot + wh * 0.35, 3, 2), team.darkened(0.25))   # small unit marking
	# roof: lit from the upper left, darker toward the lower right, stained
	var rr := Rect2(-hw + 2, roof_top + 4 - wh * 0.15, hw * 2 - 4, depth - 4 - wh * 0.85)
	draw_rect(rr, base)
	for k in 5:
		var f := (k + 1) / 6.0
		draw_rect(Rect2(rr.position + rr.size * f, rr.size * (1.0 - f)), Color(0, 0, 0, 0.035))
	_grime(rr, int(rr.size.x * rr.size.y / 40.0), Color(0.25, 0.22, 0.17, 0.25), 1.6)
	draw_line(rr.position, Vector2(rr.end.x, rr.position.y), base.lightened(0.22), 1.2)
	draw_line(rr.position, Vector2(rr.position.x, rr.end.y), base.lightened(0.15), 1.2)
	draw_line(Vector2(rr.end.x, rr.position.y), rr.end, base.darkened(0.4), 1.2)
	if built >= 0.6:
		match type:
			"cy": _draw_cy(rr, wh)
			"power": _draw_power(rr, wh)
			"refinery": _draw_refinery(rr, wh)
			"barracks": _draw_barracks(rr, wh)
	if hp < def.hp * 0.5:
		_grime(rr, 14, Color(0.06, 0.05, 0.04, 0.6), 3.5)   # scorch and holes
	if selected or hp < def.hp:
		var y := -depth - 8
		draw_rect(Rect2(-hw, y, hw * 2, 3), Color(0, 0, 0, 0.7))
		var f := health_frac()
		var c := Color(0.45, 0.75, 0.35) if f > 0.5 else (Color(0.9, 0.72, 0.25) if f > 0.25 else Color(0.85, 0.28, 0.2))
		draw_rect(Rect2(-hw + 0.5, y + 0.5, (hw * 2 - 1) * f, 2), c)
	if selected:
		draw_rect(Rect2(-hw - 3, -depth - 3, hw * 2 + 6, depth + 6), Color(0.85, 0.85, 0.7, 0.8), false, 1.0)

## Stains and speckles, the same every frame for this structure.
func _grime(r: Rect2, n: int, col: Color, size: float) -> void:
	var g := RandomNumberGenerator.new()
	g.seed = hash(cell) + n
	for i in n:
		var p := r.position + Vector2(g.randf(), g.randf()) * r.size
		draw_circle(p, g.randf_range(0.4, 1.0) * size, col)

func _ease(u: float) -> float:
	return 1.0 - pow(1.0 - clamp(u, 0.0, 1.0), 2.0)

func _scaffold(r: float) -> void:
	var c := Color(0.75, 0.6, 0.3, 0.9)
	var h := wall + 10.0
	for x in range(int(-hw) + 4, int(hw) - 2, 10):
		draw_line(Vector2(x, 0), Vector2(x, -h), c, 1.0)
	for y in range(0, int(h), 6):
		if y < h * (1.0 - r) + 4:
			draw_line(Vector2(-hw + 4, -y), Vector2(hw - 4, -y), c, 0.8)

func _draw_cy(rr: Rect2, wh: float) -> void:
	var c := rr.get_center()
	# garage doors on the front wall, with warning stripes
	for i in 2:
		var dx := -hw * 0.5 + i * hw
		draw_rect(Rect2(dx - 10, -wh + 4, 20, wh - 7), Color(0.3, 0.3, 0.3))
		for k in 4:
			draw_line(Vector2(dx - 10 + k * 6, -wh + 4), Vector2(dx - 6 + k * 6, -wh + 8), Color(0.72, 0.6, 0.2), 1.5)
	# control cab and crane
	draw_rect(Rect2(c.x - 14, c.y - 10, 28, 20), Color(0.42, 0.42, 0.4))
	draw_rect(Rect2(c.x - 10, c.y - 6, 20, 6), Color(0.32, 0.4, 0.42, 0.9))
	var ang := sin(t * 0.35) * 1.3 - 0.4
	var tip := c + Vector2(cos(ang), sin(ang) * 0.6) * 40 + Vector2(0, -18)
	var mast := c + Vector2(0, -18)
	draw_line(c, mast, Color(0.55, 0.47, 0.22), 3.0)
	draw_line(mast, tip, Color(0.6, 0.5, 0.24), 2.5)
	draw_line(mast - (tip - mast) * 0.25, mast, Color(0.6, 0.5, 0.24), 2.5)
	draw_rect(Rect2(mast - (tip - mast) * 0.25 - Vector2(3, 3), Vector2(6, 6)), Color(0.3, 0.3, 0.3))
	var hook := tip + Vector2(0, 14 + sin(t * 1.3) * 5)
	draw_line(tip, hook, Color(0.15, 0.15, 0.15), 0.8)
	draw_rect(Rect2(hook - Vector2(2, 0), Vector2(4, 3)), Color(0.2, 0.2, 0.2))
	if fmod(t, 1.2) < 0.15:
		draw_circle(tip, 1.5, Color(1, 0.2, 0.1))   # warning light

func _draw_power(rr: Rect2, wh: float) -> void:
	# two cooling stacks
	for sx in [-0.45, 0.45]:
		var p := Vector2(sx * hw, rr.position.y + 10)
		draw_rect(Rect2(p.x - 9, p.y - 14, 18, 18), Color(0.6, 0.6, 0.58))
		draw_circle(p + Vector2(0, -14), 9, Color(0.5, 0.5, 0.48))
		draw_circle(p + Vector2(0, -14), 6, Color(0.15, 0.15, 0.15))
	# glowing window: pulses while powered, dark when the side is short
	var on := not Game.low_power(side)
	var g := 0.6 + 0.4 * sin(t * 3.0) if on else 0.15
	draw_rect(Rect2(-12, -wh + 4, 24, wh - 8), Color(1.0, 0.7, 0.2, g))
	# lightning sign on the roof
	var c := rr.get_center() + Vector2(0, 8)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-2, -7), c + Vector2(4, -7), c + Vector2(0, -1), c + Vector2(4, -1), c + Vector2(-4, 8), c + Vector2(-1, 1), c + Vector2(-5, 1)]), Color(0.75, 0.62, 0.2))

func _draw_refinery(rr: Rect2, wh: float) -> void:
	# processing hall on the left, two silos on the right
	var hall := Rect2(rr.position.x + 4, rr.position.y + 4, rr.size.x * 0.55, rr.size.y - 8)
	draw_rect(hall, Color(0.48, 0.48, 0.46))
	for i in 4:
		draw_line(Vector2(hall.position.x, hall.position.y + 4 + i * 6), Vector2(hall.end.x, hall.position.y + 4 + i * 6), Color(0.38, 0.38, 0.36), 1.0)
	var fill := 0.5 + 0.45 * sin(t * 0.5)
	for i in 2:
		var p := Vector2(rr.end.x - 14, rr.position.y + 12 + i * 18)
		draw_circle(p, 9, Color(0.62, 0.62, 0.6))
		draw_arc(p, 6, -PI * 0.5, -PI * 0.5 + TAU * fill, 20, Color(0.9, 0.75, 0.2), 2.0)
	# ore belt moving into the hall
	var by := -wh + wh * 0.5
	draw_rect(Rect2(-hw + 6, by - 2, hw, 4), Color(0.2, 0.2, 0.2))
	for k in 6:
		var x := -hw + 6 + fmod(t * 14.0 + k * 8.0, hw)
		draw_circle(Vector2(x, by), 1.3, Color(0.85, 0.7, 0.2))
	# dock pad in front
	draw_rect(Rect2(-12, 0, 24, C * 0.5), Color(0.4, 0.4, 0.38, 0.8))

func _draw_barracks(rr: Rect2, wh: float) -> void:
	# a curved hut roof with ribs
	var steps := 8
	for i in steps:
		var u := float(i) / (steps - 1)
		var y := rr.position.y + u * rr.size.y
		var lightv := 0.75 + 0.25 * cos((u - 0.3) * PI)
		draw_line(Vector2(rr.position.x + 2, y), Vector2(rr.end.x - 2, y), Color(0.42, 0.46, 0.34) * lightv, rr.size.y / steps + 1)
	for x in range(int(rr.position.x) + 6, int(rr.end.x), 8):
		draw_line(Vector2(x, rr.position.y), Vector2(x, rr.end.y), Color(0.3, 0.33, 0.25), 0.8)
	# door
	draw_rect(Rect2(-6, -wh + 2, 12, wh - 2), Color(0.18, 0.16, 0.12))
	# flag pole and flag
	var pole := Vector2(hw - 6, -depth + 2)
	draw_line(pole, pole + Vector2(0, -26), Color(0.7, 0.7, 0.7), 1.2)
	var pts := PackedVector2Array()
	var top := pole + Vector2(0, -26)
	for i in 7:
		var u := i / 6.0
		pts.append(top + Vector2(u * 14, sin(t * 6.0 - u * 4.0) * 1.6 * u))
	for i in range(6, -1, -1):
		var u := i / 6.0
		pts.append(top + Vector2(u * 14, 8 + sin(t * 6.0 - u * 4.0) * 1.6 * u))
	draw_colored_polygon(pts, team)
	# sandbags at the corners
	for sx in [-1, 1]:
		for k in 3:
			draw_circle(Vector2(sx * (hw - 4) - sx * k * 4, 2), 2.2, Color(0.55, 0.49, 0.36))
