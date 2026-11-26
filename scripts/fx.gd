extends Node2D
## Short-lived effects: tracers, dust puffs, explosions, smoke. Each draws itself and frees itself.

var kind := "puff"
var a := Vector2.ZERO
var b := Vector2.ZERO
var size := 1.0
var t := 0.0
var life := 0.3
var bits := []        # explosion debris: [pos, vel]

static func make(k: String, p: Vector2, p2 := Vector2.ZERO, s := 1.0) -> Node2D:
	var f = load("res://scripts/fx.gd").new()
	f.kind = k
	f.a = p
	f.b = p2
	f.size = s
	f.z_index = 5
	match k:
		"tracer": f.life = 0.07
		"puff": f.life = 0.35
		"explosion":
			f.life = 0.9
			for i in 10:
				f.bits.append([Vector2.ZERO, Vector2.RIGHT.rotated(randf() * TAU) * randf_range(30, 90) * s])
		"smoke":
			f.life = 2.2
			f.z_index = 6
		"blast": f.life = 0.4
		"trail": f.life = 0.5
	return f

func _process(dt: float) -> void:
	t += dt
	for bit in bits:
		bit[0] += bit[1] * dt
		bit[1] *= 0.9
	if t >= life:
		queue_free()
	queue_redraw()

func _draw() -> void:
	var u := t / life
	match kind:
		"tracer":
			draw_line(a, b, Color(1.0, 0.9, 0.5, 1.0 - u), 1.0, true)
		"puff":
			draw_circle(a, 1.5 + u * 3.0, Color(0.75, 0.68, 0.55, 0.6 * (1.0 - u)))
		"explosion":
			var s := size
			draw_circle(a + Vector2(0, 2), 10.0 * s, Color(0.1, 0.08, 0.05, 0.35 * (1.0 - u)))   # scorch
			if u < 0.35:
				var v := u / 0.35
				draw_circle(a, (4.0 + v * 10.0) * s, Color(1.0, 0.55, 0.15, 1.0 - v))
				draw_circle(a, (2.0 + v * 6.0) * s, Color(1.0, 0.95, 0.6, 1.0 - v))
			var sm = clamp((u - 0.15) / 0.85, 0.0, 1.0)
			draw_circle(a + Vector2(0, -sm * 14.0 * s), (6.0 + sm * 8.0) * s, Color(0.25, 0.23, 0.22, 0.5 * (1.0 - sm)))
			for bit in bits:
				draw_circle(a + bit[0], 1.0, Color(0.2, 0.15, 0.1, 1.0 - u))
		"smoke":
			draw_circle(a + Vector2(u * 6.0, -u * 26.0), 3.0 + u * 7.0 * size, Color(0.55, 0.55, 0.55, 0.45 * (1.0 - u)))
		"trail":
			draw_circle(a + Vector2(0, -u * 3.0), 1.0 + u * 2.5, Color(0.8, 0.78, 0.72, 0.4 * (1.0 - u)))
		"blast":
			draw_circle(a, 2.0 + u * 7.0, Color(0.8, 0.75, 0.65, 0.5 * (1.0 - u)))
