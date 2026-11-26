extends Node2D
## The map's ground colours and scenery positions. The 3D view (view3d.gd) shows the baked ground texture on its
## terrain and builds trees, rocks, fences and ore from the lists here; the flat drawing below is kept but hidden.
## Style (after Company of Heroes): dry golden grass,
## a rutted dirt road between the bases, ploughed fields, mud and puddles, old shell craters, woods and boulders.
## Ore fields, woods and rocks are the same rules as before; everything else is only paint.
## The ground is baked once into a texture (8 texels a cell); the rest is drawn once and kept by Godot.

const C := Data.CELL
const RES := 8        # texels per cell
var tex: ImageTexture
var ground_img: Image      # kept so explosions can paint craters into it
var detail: ImageTexture   # fine grit and grass blades, tiled over the whole map at full resolution
var trees := []        # [pos, size, seed]
var rocks := []        # [pos, size, seed]
var fields := []       # [Rect2 in px] ploughed fields, for fences
var road := PackedVector2Array()   # px
var seed_v := 7
var scars: Node2D

func generate(seed_value: int, keep_clear: Array) -> void:
	seed_v = seed_value
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := Game.map_w
	var h := Game.map_h

	# ore fields: near each base and one in the middle (rules, unchanged)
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
				trees.append([Game.cell_center(c2) + Vector2(rng.randf_range(-4, 4), rng.randf_range(-3, 3)), rng.randf_range(0.85, 1.2), rng.randi()])
	# a few rocks
	for k in 10:
		var c3 := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
		var bad2 := false
		for kc in keep_clear:
			if Vector2(c3).distance_to(Vector2(kc)) < 8:
				bad2 = true
		if not bad2 and Game.blocked[Game.idx(c3)] == 0 and Game.ore[Game.idx(c3)] == 0:
			Game.set_blocked(c3, 1)
			rocks.append([Game.cell_center(c3), rng.randf_range(0.8, 1.15), rng.randi()])

	# a winding road between the first two keep-clear points (the bases)
	var a: Vector2 = Vector2(keep_clear[0]) * C
	var b: Vector2 = Vector2(keep_clear[1]) * C
	var n_side := (b - a).orthogonal().normalized()
	for i in 41:
		var u := i / 40.0
		road.append(a.lerp(b, u) + n_side * sin(u * PI * 2.2 + 0.6) * 4.5 * C * sin(u * PI))
	# ploughed fields in open ground
	for k in 12:
		if fields.size() >= 3:
			break
		var fr := Rect2(rng.randi_range(3, w - 12) * C, rng.randi_range(3, h - 10) * C, rng.randi_range(6, 9) * C, rng.randi_range(4, 6) * C)
		var ok := true
		for kc in keep_clear:
			if fr.grow(5 * C).has_point(Vector2(kc) * C):
				ok = false
		for f2 in fields:
			if fr.grow(C * 2).intersects(f2):
				ok = false
		if ok and _rect_free(fr):
			fields.append(fr)

	_bake(rng)

	scars = preload("res://scripts/scars.gd").new()
	scars.z_index = 1
	add_child(scars)
	# old shell craters from earlier fighting, away from the bases
	for k in 26:
		var p := Vector2(rng.randf_range(2, w - 2), rng.randf_range(2, h - 2)) * C
		var near := false
		for kc in keep_clear:
			if p.distance_to(Vector2(kc) * C) < 7 * C:
				near = true
		if not near:
			scars.add(p, rng.randf_range(1.0, 2.0), true)
	queue_redraw()

func _rect_free(r: Rect2) -> bool:
	for y in range(int(r.position.y / C), int(r.end.y / C)):
		for x in range(int(r.position.x / C), int(r.end.x / C)):
			var c := Vector2i(x, y)
			if not Game.in_map(c) or Game.blocked[Game.idx(c)] != 0 or Game.ore[Game.idx(c)] != 0:
				return false
	return true

func _bake(rng: RandomNumberGenerator) -> void:
	var w := Game.map_w * RES
	var h := Game.map_h * RES
	var px := float(C) / RES
	var grass := FastNoiseLite.new()
	grass.seed = seed_v
	grass.frequency = 0.05
	grass.fractal_octaves = 4
	var mud := FastNoiseLite.new()
	mud.seed = seed_v + 1
	mud.frequency = 0.022
	mud.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = seed_v + 2
	fine.frequency = 0.35

	# distance to the road per texel, stamped segment by segment near the road only
	var rd := PackedFloat32Array()
	rd.resize(w * h)
	rd.fill(1e9)
	for i in road.size() - 1:
		var lo := (Vector2(min(road[i].x, road[i + 1].x), min(road[i].y, road[i + 1].y)) / px - Vector2(1.5, 1.5) * RES).floor()
		var hi := (Vector2(max(road[i].x, road[i + 1].x), max(road[i].y, road[i + 1].y)) / px + Vector2(1.5, 1.5) * RES).ceil()
		for y in range(max(0, int(lo.y)), min(h, int(hi.y))):
			for x in range(max(0, int(lo.x)), min(w, int(hi.x))):
				var gp := (Vector2(x, y) + Vector2(0.5, 0.5)) * px
				var d := gp.distance_to(Geometry2D.get_closest_point_to_segment(gp, road[i], road[i + 1]))
				if d < rd[y * w + x]:
					rd[y * w + x] = d

	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var g_dark := Color(0.36, 0.39, 0.22)
	var g_lite := Color(0.56, 0.52, 0.33)
	var g_dry := Color(0.64, 0.57, 0.39)
	var mud_wet := Color(0.35, 0.29, 0.21)
	var mud_dry := Color(0.56, 0.48, 0.35)
	for y in h:
		for x in w:
			var gp := Vector2(x, y) * px
			var n := grass.get_noise_2d(x, y) * 0.5 + 0.5
			var f := fine.get_noise_2d(x, y)
			var col := g_dark.lerp(g_lite, clamp(n * 1.3 - 0.1, 0.0, 1.0))
			var dry := mud.get_noise_2d(x * 0.7 + 300, y * 0.7)
			if dry > 0.2:
				col = col.lerp(g_dry, clamp((dry - 0.2) * 2.5, 0.0, 0.6))
			# churned mud patches
			var m := mud.get_noise_2d(x, y)
			if m > 0.28:
				var mm: float = clamp((m - 0.28) * 4.0, 0.0, 1.0)
				col = col.lerp(mud_dry.lerp(mud_wet, clamp((m - 0.4) * 3.0, 0.0, 1.0)), mm * 0.9)
			# ploughed fields: furrows across the short side
			for fr in fields:
				if fr.has_point(gp):
					var furrow := sin(gp.y * 0.9) * 0.5 + 0.5
					col = Color(0.54, 0.45, 0.31).lerp(Color(0.41, 0.34, 0.23), furrow)
					col = col.lerp(Color(0.62, 0.58, 0.36), clamp(n - 0.45, 0.0, 0.4))
			# ore ground: dark churned earth
			var oc := Vector2i(int(gp.x / C), int(gp.y / C))
			if Game.ore[Game.idx(oc)] > 0:
				col = col.lerp(Color(0.40, 0.33, 0.23), 0.55 + f * 0.15)
			# road with two wheel ruts and a grassy crown
			var d: float = rd[y * w + x] / C
			if d < 1.35:
				var edge: float = clamp((1.35 - d) * 3.0, 0.0, 1.0)
				var rc := Color(0.63, 0.56, 0.42)
				if abs(d - 0.5) < 0.16:
					rc = Color(0.46, 0.39, 0.29)          # rut
					if m > 0.32:
						rc = Color(0.30, 0.29, 0.26)      # standing water in the rut
				elif d < 0.25:
					rc = rc.lerp(Color(0.56, 0.54, 0.34), 0.5)   # grass crown
				col = col.lerp(rc, edge * (0.85 + f * 0.1))
			col = col * (0.95 + f * 0.06 + rng.randf() * 0.04)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	ground_img = img
	tex = ImageTexture.create_from_image(img)
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var dimg := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	dimg.fill(Color(0, 0, 0, 0))
	for i in 3400:
		var p := Vector2(rng.randf() * 128, rng.randf() * 128)
		var dark := rng.randf() < 0.6
		var dc := Color(0.22, 0.2, 0.1, rng.randf_range(0.2, 0.45)) if dark else Color(0.86, 0.8, 0.6, rng.randf_range(0.15, 0.3))
		var dir := Vector2(rng.randf_range(-0.5, 0.5), -1.0).normalized()
		for k in rng.randi_range(1, 4):
			var q := p + dir * k
			var xi := posmod(int(q.x), 128)
			var yi := posmod(int(q.y), 128)
			var prev := dimg.get_pixel(xi, yi)
			dimg.set_pixel(xi, yi, dc if dc.a > prev.a else prev)
	detail = ImageTexture.create_from_image(dimg)

func _draw() -> void:
	if tex == null:
		return
	draw_texture_rect(tex, Rect2(0, 0, Game.map_w * C, Game.map_h * C), false)
	draw_texture_rect(detail, Rect2(0, 0, Game.map_w * C, Game.map_h * C), true)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v + 99
	var sd := Data.SHADOW_DIR
	# tufts of taller grass and weeds, a shade darker than the ground
	for i in 1400:
		var p := Vector2(rng.randf() * Game.map_w * C, rng.randf() * Game.map_h * C)
		var oc := Vector2i(int(p.x / C), int(p.y / C))
		if Game.ore[Game.idx(oc)] > 0:
			continue
		var gc := Color(0.17, 0.21, 0.09, 0.8).lerp(Color(0.33, 0.33, 0.17, 0.8), rng.randf())
		draw_circle(p + sd * 2.0, 1.6, Color(0, 0, 0, 0.12))
		for k in 5:
			var tip := p + Vector2(rng.randf_range(-2.2, 2.2), -rng.randf_range(1.5, 3.2))
			draw_line(p + Vector2(rng.randf_range(-0.8, 0.8), 0), tip, gc, 0.6, true)
	# pebbles and clods
	for i in 900:
		var p2 := Vector2(rng.randf() * Game.map_w * C, rng.randf() * Game.map_h * C)
		var r := rng.randf_range(0.5, 1.3)
		draw_circle(p2 + sd * 1.2, r, Color(0, 0, 0, 0.2))
		draw_circle(p2, r, Color(0.5, 0.47, 0.4).lerp(Color(0.34, 0.29, 0.21), rng.randf()))
	# fences around the fields: weathered posts and rails
	for fr in fields:
		_fence(fr, rng)
	# ore: dull ochre and rust lumps in the churned earth
	for y in Game.map_h:
		for x in Game.map_w:
			var o: int = Game.ore[y * Game.map_w + x]
			if o == 0:
				continue
			var base := Vector2(x * C, y * C)
			for k in o * 3 + 2:
				var p3 := base + Vector2(rng.randf_range(3, C - 3), rng.randf_range(3, C - 3))
				var r3 := rng.randf_range(1.0, 2.3)
				var oc2 := Color(0.66, 0.52, 0.24).lerp(Color(0.55, 0.33, 0.18), rng.randf())
				draw_circle(p3 + sd * 1.6, r3, Color(0.1, 0.07, 0.03, 0.35))
				draw_circle(p3, r3, oc2.darkened(0.3))
				draw_circle(p3 - Vector2(r3, r3) * 0.2, r3 * 0.75, oc2)
				draw_circle(p3 - Vector2(r3, r3) * 0.4, r3 * 0.3, oc2.lightened(0.35))
	# shadows first so a wood reads as one dark mass
	for rk in rocks:
		_rock_shadow(rk)
	for tr in trees:
		var p4: Vector2 = tr[0]
		var s: float = tr[1]
		_blob_shadow(p4 + sd * 18.0 * s, 13.0 * s, 0.32)
	for rk in rocks:
		_rock(rk)
	var sorted := trees.duplicate()
	sorted.sort_custom(func(x, y): return x[0].y < y[0].y)
	for tr in sorted:
		_tree(tr)

func _blob_shadow(p: Vector2, r: float, a: float) -> void:
	draw_set_transform(p, 0.0, Vector2(1.0, 0.7))
	draw_circle(Vector2.ZERO, r, Color(0.02, 0.03, 0.0, a * 0.6))
	draw_circle(Vector2.ZERO, r * 0.75, Color(0.02, 0.03, 0.0, a * 0.5))
	draw_set_transform(Vector2.ZERO)

func _tree(tr: Array) -> void:
	var p: Vector2 = tr[0]
	var s: float = tr[1]
	var r := RandomNumberGenerator.new()
	r.seed = tr[2]
	# trunk
	draw_line(p + Vector2(0, 3), p + Vector2(0, -8 * s), Color(0.22, 0.17, 0.12), 3.0 * s)
	var top := p + Vector2(0, -14.0 * s)
	var blobs := []
	for k in 9:
		var ang := r.randf() * TAU
		var dist := r.randf_range(0, 8.0) * s
		blobs.append([top + Vector2(cos(ang), sin(ang) * 0.8) * dist, r.randf_range(5.0, 8.0) * s])
	blobs.sort_custom(func(x, y): return x[0].y < y[0].y)
	var dark := Color(0.12, 0.17, 0.08)
	var mid := Color(0.20, 0.27, 0.12).lerp(Color(0.27, 0.29, 0.13), r.randf())
	var lite := Color(0.36, 0.41, 0.20)
	for bl in blobs:
		draw_circle(bl[0], bl[1], dark)
	for bl in blobs:
		draw_circle(bl[0] + Vector2(-0.6, -0.8) * bl[1] * 0.2, bl[1] * 0.85, mid)
	for bl in blobs:
		draw_circle(bl[0] + Vector2(-1.0, -1.2) * bl[1] * 0.3, bl[1] * 0.45, lite)
		# leaf speckle
		for k in 3:
			var q: Vector2 = bl[0] + Vector2(r.randf_range(-1, 1), r.randf_range(-1, 1)) * bl[1] * 0.7
			draw_circle(q, 0.9 * s, lite.lightened(0.12) if q.x + q.y < bl[0].x + bl[0].y else dark)

func _rock_shadow(rk: Array) -> void:
	_blob_shadow(rk[0] + Data.SHADOW_DIR * 9.0 * rk[1], 9.0 * rk[1], 0.35)

func _rock(rk: Array) -> void:
	var p: Vector2 = rk[0]
	var s: float = rk[1]
	var r := RandomNumberGenerator.new()
	r.seed = rk[2]
	var pts := PackedVector2Array()
	for k in 9:
		var ang := TAU * k / 9.0
		pts.append(p + Vector2(cos(ang), sin(ang) * 0.75) * r.randf_range(7.5, 10.0) * s + Vector2(0, -3 * s))
	draw_colored_polygon(pts, Color(0.32, 0.31, 0.28))
	# lit upper-left facets
	var lit := PackedVector2Array([p + Vector2(0, -3 * s)])
	for k in range(4, 8):
		lit.append(pts[k])
	draw_colored_polygon(lit, Color(0.52, 0.50, 0.45))
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -3 * s), pts[3], pts[4]]), Color(0.44, 0.42, 0.38))
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.18, 0.17, 0.15), 0.8, true)
	# moss
	draw_circle(pts[6].lerp(p, 0.4), 1.6 * s, Color(0.3, 0.36, 0.18, 0.8))

func _fence(fr: Rect2, rng: RandomNumberGenerator) -> void:
	var wood := Color(0.36, 0.30, 0.22)
	var corners := [fr.position, Vector2(fr.end.x, fr.position.y), fr.end, Vector2(fr.position.x, fr.end.y)]
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var gap := rng.randf_range(0.25, 0.7)    # a gate or a broken stretch on each side
		var n := int(a.distance_to(b) / 12.0)
		for k in n + 1:
			var u := float(k) / n
			if abs(u - gap) < 0.08:
				continue
			var p := a.lerp(b, u)
			draw_line(p + Data.SHADOW_DIR * 0.0, p + Data.SHADOW_DIR * 5.0, Color(0, 0, 0, 0.25), 1.2)
			draw_line(p, p + Vector2(0, -5), wood.darkened(0.2), 1.4)
			if k < n and abs(u + 0.5 / n - gap) > 0.1:
				var q := a.lerp(b, float(k + 1) / n)
				draw_line(p + Vector2(0, -4), q + Vector2(0, -4), wood, 0.9)
				draw_line(p + Vector2(0, -2), q + Vector2(0, -2), wood.darkened(0.1), 0.8)

## Paint a crater into the ground texture (the 3D view shows the ground through it).
func paint_crater(p: Vector2, s: float, old: bool) -> void:
	if ground_img == null:
		return
	ground_img.clear_mipmaps()
	var c := p / C * RES
	var r := 0.22 * RES * s
	var g := RandomNumberGenerator.new()
	g.seed = hash(p)
	for y in range(int(c.y - r * 2.2), int(c.y + r * 2.2) + 1):
		for x in range(int(c.x - r * 2.2), int(c.x + r * 2.2) + 1):
			if x < 0 or y < 0 or x >= ground_img.get_width() or y >= ground_img.get_height():
				continue
			var d := Vector2(x, y).distance_to(c) / r * (0.9 + g.randf() * 0.2)
			var col := ground_img.get_pixel(x, y)
			if d < 0.75:
				col = Color(0.20, 0.16, 0.11) if not old else Color(0.27, 0.27, 0.24)
			elif d < 1.15:
				col = col.lerp(Color(0.30, 0.24, 0.17), 0.9)
			elif d < 1.5:
				col = col.lerp(Color(0.47, 0.39, 0.28), 0.75)       # thrown-up earth
			elif d < 2.2 and not old:
				col = col.lerp(Color(0.18, 0.15, 0.11), 0.35 * (2.2 - d))   # scorch
			else:
				continue
			ground_img.set_pixel(x, y, col)
	ground_img.generate_mipmaps()
	tex.update(ground_img)
