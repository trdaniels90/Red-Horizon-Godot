extends Node2D
## Short-lived effects: tracers, dirt kicked up by bullets, explosions (a flash, a fountain of earth, a slow
## column of dark smoke, a crater left on the ground), building smoke. Each draws itself and frees itself.
## Kept realistic rather than flashy: brown earth and grey-black smoke, small brief fire.

var kind := "puff"
var a := Vector2.ZERO
var b := Vector2.ZERO
var size := 1.0
var t := 0.0
var life := 0.3
var bits := []        # debris: [pos (x, ground y), vel, height, vertical vel, size]
var puffs := []       # smoke: [offset, radius, delay, shade]

static func make(k: String, p: Vector2, p2 := Vector2.ZERO, s := 1.0) -> Node2D:
	var f = load("res://scripts/fx.gd").new()
	f.kind = k
	f.a = p
	f.b = p2
	f.size = s
	f.z_index = 5
	match k:
		"tracer": f.life = 0.09
		"puff":
			f.life = 0.6
			for i in 5:
				f.bits.append([Vector2.ZERO, Vector2.RIGHT.rotated(randf() * TAU) * randf_range(4, 14), 0.0, randf_range(10, 30), randf_range(0.5, 0.9)])
		"explosion":
			f.life = 3.2
			for i in 22:
				f.bits.append([Vector2.ZERO, Vector2.RIGHT.rotated(randf() * TAU) * randf_range(8, 45) * s, 0.0, randf_range(40, 120) * s, randf_range(0.5, 1.3)])
			for i in 7:
				f.puffs.append([Vector2(randf_range(-6, 6), randf_range(-3, 3)) * s, randf_range(5, 9) * s, randf_range(0.0, 0.5), randf_range(0.14, 0.3)])
		"smoke":
			f.life = 3.0
			f.z_index = 6
			for i in 3:
				f.puffs.append([Vector2(randf_range(-3, 3), randf_range(-2, 2)), randf_range(3, 5), randf_range(0.0, 0.3), randf_range(0.22, 0.34)])
		"blast": f.life = 0.4
		"trail": f.life = 0.9
	return f

func _ready() -> void:
	if kind == "explosion":
		# crater where it hit the ground (the blast point is aimed at chest height)
		var sc := get_tree().get_first_node_in_group("scars")
		if sc != null:
			sc.add(a + Vector2(0, 8), 0.75 * size)

func _process(dt: float) -> void:
	t += dt
	for bit in bits:
		bit[0] += bit[1] * dt
		bit[2] = max(0.0, bit[2] + bit[3] * dt)
		bit[3] -= 260.0 * dt
		if bit[2] <= 0.0:
			bit[1] *= 0.5
	if t >= life:
		queue_free()
	queue_redraw()

func _draw() -> void:
	var u := t / life
	var sd := Data.SHADOW_DIR
	match kind:
		"tracer":
			draw_line(a, b, Color(1.0, 0.75, 0.35, 0.25 * (1.0 - u)), 2.2, true)
			draw_line(a.lerp(b, u * 0.6), b, Color(1.0, 0.93, 0.7, 1.0 - u), 0.8, true)
		"puff":
			# a little spurt of dirt and dust
			var k: float = clamp(t / 0.5, 0.0, 1.0)
			draw_circle(a + Vector2(0, -k * 4.0), 1.5 + k * 3.5, Color(0.55, 0.48, 0.38, 0.5 * (1.0 - k)))
			for bit in bits:
				draw_circle(a + bit[0] + Vector2(0, -bit[2]), bit[4], Color(0.28, 0.22, 0.15, 1.0 - u))
		"explosion":
			var s := size
			# flash: short and orange, then gone
			if t < 0.18:
				var v := t / 0.18
				draw_circle(a, (16.0 * s) * (0.6 + v), Color(1.0, 0.6, 0.2, 0.25 * (1.0 - v)))
				draw_circle(a, (3.0 + v * 9.0) * s, Color(1.0, 0.62, 0.22, 1.0 - v))
				draw_circle(a, (2.0 + v * 5.0) * s, Color(1.0, 0.92, 0.7, 1.0 - v))
			# fountain of earth: a dark column that collapses
			if t < 0.7:
				var e: float = t / 0.7
				var hgt := 26.0 * s * sin(min(e * 2.2, 1.0) * PI * 0.5) * (1.0 - e * 0.5)
				var wdt := 5.0 * s * (1.0 + e)
				var col := Color(0.3, 0.24, 0.17, 0.85 * (1.0 - e))
				if hgt > 1.0:
					draw_colored_polygon(PackedVector2Array([a + Vector2(-wdt, 0), a + Vector2(-wdt * 0.5, -hgt), a + Vector2(wdt * 0.5, -hgt), a + Vector2(wdt, 0)]), col)
				draw_circle(a + Vector2(0, -hgt), wdt * 0.9, col)
			# debris clods with shadows
			for bit in bits:
				var ga: Vector2 = a + bit[0]
				var al: float = clamp((life - t) / 1.0, 0.0, 1.0)
				if bit[2] > 0.5:
					draw_circle(ga + sd * bit[2] * 0.3, bit[4] * 0.8, Color(0, 0, 0, 0.25 * al))
				draw_circle(ga + Vector2(0, -bit[2]), bit[4], Color(0.22, 0.17, 0.11, al))
			# smoke: rising, drifting, slowly fading grey-black billows
			for pf in puffs:
				var pt: float = t - pf[2]
				if pt <= 0.0:
					continue
				var pu: float = pt / (life - pf[2])
				var ctr: Vector2 = a + pf[0] + Vector2(pu * 10.0, -pu * 34.0 * s)
				var rr: float = pf[1] * (0.7 + pu * 1.4)
				var al2: float = 0.55 * (1.0 - pu) * min(pt * 6.0, 1.0)
				draw_circle(ctr + sd * 10.0, rr, Color(0, 0, 0, al2 * 0.25))
				draw_circle(ctr, rr, Color(pf[3], pf[3] * 0.97, pf[3] * 0.92, al2))
				draw_circle(ctr + Vector2(-rr, -rr) * 0.3, rr * 0.55, Color(pf[3] + 0.12, pf[3] + 0.11, pf[3] + 0.09, al2 * 0.7))
		"smoke":
			for pf in puffs:
				var pt2: float = t - pf[2]
				if pt2 <= 0.0:
					continue
				var pu2: float = pt2 / (life - pf[2])
				var c2: Vector2 = a + pf[0] + Vector2(pu2 * 12.0, -pu2 * 30.0)
				var r2: float = (pf[1] + pu2 * 8.0) * size
				var al3: float = 0.42 * (1.0 - pu2) * min(pt2 * 5.0, 1.0)
				draw_circle(c2, r2, Color(pf[3], pf[3], pf[3] * 0.95, al3))
				draw_circle(c2 + Vector2(-r2, -r2) * 0.3, r2 * 0.5, Color(pf[3] + 0.15, pf[3] + 0.15, pf[3] + 0.13, al3 * 0.6))
		"trail":
			draw_circle(a + Vector2(u * 2.0, -u * 4.0), 1.2 + u * 3.0, Color(0.7, 0.69, 0.66, 0.16 * (1.0 - u) * (1.0 - u)))
		"blast":
			draw_circle(a, 2.0 + u * 7.0, Color(0.7, 0.66, 0.58, 0.5 * (1.0 - u)))
