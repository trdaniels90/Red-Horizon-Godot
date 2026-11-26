extends Node2D
## The map: grass from noise (a small image scaled up smoothly), dirt, ore fields and woods.
## Trees and rocks block movement. Draw calls are kept by Godot, so the map is drawn once.

const C := Data.CELL
var tex: ImageTexture
var trees := []        # [pos, size]
var rocks := []
var seed_v := 7

func generate(seed_value: int, keep_clear: Array) -> void:
	seed_v = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := Game.map_w
	var h := Game.map_h
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.035
	var dirt := FastNoiseLite.new()
	dirt.seed = seed_value + 1
	dirt.frequency = 0.02
	var res := 4    # texels per cell
	var img := Image.create(w * res, h * res, false, Image.FORMAT_RGB8)
	for y in h * res:
		for x in w * res:
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var d := dirt.get_noise_2d(x, y)
			var g := Color(0.30, 0.42, 0.20).lerp(Color(0.40, 0.50, 0.25), n)
			if d > 0.25:
				g = g.lerp(Color(0.50, 0.43, 0.30), clamp((d - 0.25) * 4.0, 0.0, 0.85))
			g = g * (0.94 + rng.randf() * 0.08)
			img.set_pixel(x, y, g)
	tex = ImageTexture.create_from_image(img)

	# ore fields: near each base and one in the middle
	for f in [Vector2i(14, 36), Vector2i(34, 11), Vector2i(24, 24)]:
		for y in range(-4, 5):
			for x in range(-4, 5):
				var c: Vector2i = f + Vector2i(x, y)
				var r := Vector2(x, y).length()
				if Game.in_map(c) and r < 4.2 - rng.randf() * 1.2:
					Game.ore[Game.idx(c)] = int(clamp(5.0 - r, 1.0, 4.0))

	# woods: clumps away from bases and ore
	for k in 14:
		var cc := Vector2i(rng.randi_range(2, w - 3), rng.randi_range(2, h - 3))
		var bad := false
		for kc in keep_clear:
			if Vector2(cc).distance_to(Vector2(kc)) < 10:
				bad = true
		if bad:
			continue
		for i in rng.randi_range(3, 9):
			var c2 := cc + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			if Game.in_map(c2) and Game.blocked[Game.idx(c2)] == 0 and Game.ore[Game.idx(c2)] == 0:
				Game.set_blocked(c2, 1)
				trees.append([Game.cell_center(c2) + Vector2(rng.randf_range(-4, 4), rng.randf_range(-3, 3)), rng.randf_range(0.85, 1.2)])
	# a few rocks
	for k in 10:
		var c3 := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
		var bad2 := false
		for kc in keep_clear:
			if Vector2(c3).distance_to(Vector2(kc)) < 8:
				bad2 = true
		if not bad2 and Game.blocked[Game.idx(c3)] == 0 and Game.ore[Game.idx(c3)] == 0:
			Game.set_blocked(c3, 1)
			rocks.append(Game.cell_center(c3))
	queue_redraw()

func _draw() -> void:
	if tex == null:
		return
	draw_texture_rect(tex, Rect2(0, 0, Game.map_w * C, Game.map_h * C), false)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 99
	# grass tufts
	for i in 2500:
		var p := Vector2(rng.randf() * Game.map_w * C, rng.randf() * Game.map_h * C)
		draw_line(p, p + Vector2(rng.randf_range(-1, 1), -2.5), Color(0.25, 0.36, 0.16, 0.6), 1.0)
	# ore
	for y in Game.map_h:
		for x in Game.map_w:
			var o: int = Game.ore[y * Game.map_w + x]
			if o == 0:
				continue
			var base := Vector2(x * C, y * C)
			draw_rect(Rect2(base, Vector2(C, C)), Color(0.45, 0.37, 0.2, 0.25))
			for k in o * 2 + 1:
				var p2 := base + Vector2(rng.randf_range(4, C - 4), rng.randf_range(4, C - 4))
				var r := rng.randf_range(1.0, 2.0)
				draw_circle(p2 + Vector2(0.8, 0.8), r, Color(0.2, 0.15, 0.05, 0.5))
				draw_circle(p2, r, Color(0.72, 0.58, 0.2))
				draw_circle(p2 - Vector2(r * 0.3, r * 0.3), r * 0.35, Color(0.95, 0.85, 0.5))
	for p3 in rocks:
		draw_circle(p3 + Vector2(2, 3), 9, Color(0, 0, 0, 0.25))
		draw_circle(p3, 9, Color(0.48, 0.46, 0.42))
		draw_circle(p3 + Vector2(-3, -3), 4, Color(0.6, 0.58, 0.54))
	for tr in trees:
		var p4: Vector2 = tr[0]
		var s: float = tr[1]
		draw_circle(p4 + Vector2(5, 4) * s, 12 * s, Color(0, 0, 0, 0.25))
		draw_line(p4 + Vector2(0, 4), p4 + Vector2(0, -4), Color(0.35, 0.25, 0.15), 3)
		draw_circle(p4 + Vector2(0, -8) * s, 12 * s, Color(0.16, 0.30, 0.12))
		draw_circle(p4 + Vector2(-3, -11) * s, 8 * s, Color(0.22, 0.38, 0.16))
		draw_circle(p4 + Vector2(-5, -13) * s, 4 * s, Color(0.30, 0.46, 0.22))
