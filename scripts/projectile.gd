extends Node2D
## Rockets (fast, straight, smoke trail, follow their target) and grenades (lobbed in an arc).

var w: Dictionary
var side := 0
var from := Vector2.ZERO
var to := Vector2.ZERO
var target
var t := 0.0
var dur := 0.5
var trail_t := 0.0
var pos := Vector2.ZERO
var height := 0.0

func setup(weapon: Dictionary, s: int, muzzle: Vector2, tgt: Node2D) -> void:
	w = weapon
	side = s
	from = muzzle
	target = tgt
	to = Game.aim_point(tgt)
	var d := from.distance_to(to)
	dur = d / 260.0 if w.proj == "rocket" else 0.45 + d / 400.0
	pos = from
	z_index = 6

func _process(dt: float) -> void:
	t += dt
	if w.proj == "rocket" and Game.is_alive(target):
		to = Game.aim_point(target)
	var u: float = clamp(t / dur, 0.0, 1.0)
	pos = from.lerp(to, u)
	height = sin(u * PI) * from.distance_to(to) * 0.35 if w.proj == "grenade" else 0.0
	if w.proj == "rocket":
		trail_t -= dt
		if trail_t <= 0:
			trail_t = 0.025
			var f = load("res://scripts/fx.gd").make("trail", pos)
			get_parent().add_child(f)
	if u >= 1.0:
		Game.explode(to, w, side, target if is_instance_valid(target) else null)
		queue_free()
	queue_redraw()

func _draw() -> void:
	var p := pos + Vector2(0, -height)
	if w.proj == "rocket":
		var d := (to - from).normalized()
		draw_line(p - d * 4, p, Color(0.3, 0.3, 0.25), 1.6, true)
		draw_circle(p - d * 4.5, 1.3, Color(1.0, 0.8, 0.3))
	else:
		draw_circle(pos, 1.5, Color(0, 0, 0, 0.3))   # shadow on the ground
		draw_circle(p, 1.4, Color(0.22, 0.26, 0.18))
