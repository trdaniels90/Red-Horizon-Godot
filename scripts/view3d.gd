extends Node3D
## The 3D view of the battle (look after Company of Heroes: a low perspective camera, sunlight and real shadows,
## haze in the distance, dry golden fields). Drawing only: it reads the game state every frame and never changes
## it, so the rules stay in Game / infantry.gd / building.gd as before (and online play can drive it the same way).
## Map px -> 3D units: one cell (32 px) is one unit; x is east, y is up, z is south.

const C := Data.CELL
const Rig := preload("res://scripts/soldier_rig.gd")
const InfScript := preload("res://scripts/infantry.gd")
const BldScript := preload("res://scripts/building.gd")
const FxScript := preload("res://scripts/fx.gd")
const ProjScript := preload("res://scripts/projectile.gd")
const EDGE := 30          # units of country drawn beyond the map edge

var main: Node
var map: Node2D
var cam: Camera3D
var hills := FastNoiseLite.new()
var views := {}           # instance id -> [node, view]
var timed := []           # [node, life, age, kind, data]: short effects owned by the view
var mats := {}
var soft_tex: ImageTexture
var smoke_tex: ImageTexture
var _unit_box := BoxMesh.new()
var _unit_cyl := CylinderMesh.new()
var _unit_sphere := SphereMesh.new()
var _quad := QuadMesh.new()
var pitch := 0.8
var dist := 16.0
var headless := DisplayServer.get_name() == "headless"   # no particle meshes without a screen

func setup(m: Node, mp: Node2D) -> void:
	main = m
	map = mp
	hills.seed = 11
	hills.frequency = 0.045
	hills.fractal_octaves = 3
	_unit_cyl.top_radius = 0.5
	_unit_cyl.bottom_radius = 0.5
	_unit_cyl.height = 1.0
	_unit_cyl.radial_segments = 8
	_unit_cyl.rings = 1
	_unit_sphere.radius = 0.5
	_unit_sphere.height = 1.0
	_unit_sphere.radial_segments = 12
	_unit_sphere.rings = 6
	soft_tex = _make_soft(false)
	smoke_tex = _make_soft(true)
	if not headless:      # headless runs (tests) draw nothing
		_environment()
		_terrain()
		_scenery()
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.2
	cam.far = 220.0
	add_child(cam)
	cam.make_current()

# ------------------------------------------------------------------ helpers

## Ground height (units) at a map point in px.
func height_px(p: Vector2) -> float:
	return height_at(p.x / C, p.y / C)

func height_at(x: float, z: float) -> float:
	var h := hills.get_noise_2d(x, z) * 0.35
	var out: float = max(max(-x, x - Game.map_w), max(-z, z - Game.map_h))
	if out > 0.0:
		h += out * 0.16 * (0.6 + hills.get_noise_2d(x * 0.5 + 99.0, z * 0.5)) + sin(x * 0.11) * min(out, 6.0) * 0.3
	return h

func to3(p: Vector2, z_px := 0.0) -> Vector3:
	return Vector3(p.x / C, height_px(p) + z_px / C, p.y / C)

## Effects and projectiles in the flat game are placed at chest height (10 px above their ground point).
func fx3(p: Vector2, extra_z := 0.0) -> Vector3:
	var g := p + Vector2(0, 10)
	return to3(g, 10.0 + extra_z)

func unproject(v: Vector3) -> Vector2:
	return cam.unproject_position(v)

func on_screen(v: Vector3) -> bool:
	return not cam.is_position_behind(v)

## Screen point -> map point (px), following the ray down to the terrain.
func screen_to_map(sp: Vector2) -> Vector2:
	var o := cam.project_ray_origin(sp)
	var d := cam.project_ray_normal(sp)
	var y := height_px(main.cam.position)
	var hit := o
	for i in 4:
		if absf(d.y) < 0.001:
			break
		var t := (y - o.y) / d.y
		hit = o + d * t
		y = height_at(hit.x, hit.z)
	return Vector2(hit.x, hit.z) * C

## Map px moved per screen px when dragging (x, y), at the focus point.
func px_per_screen() -> Vector2:
	var vh := get_viewport().get_visible_rect().size.y
	var s := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / vh * C
	return Vector2(s, s / max(0.3, sin(pitch)))

func _mat(key: String, col: Color, rough := 0.9) -> StandardMaterial3D:
	if mats.has(key):
		return mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	mats[key] = m
	return m

func _weathered(col: Color, grime := 0.6, nscale := 3.0, ribs := 0.0, metal := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/weathered.gdshader")
	m.set_shader_parameter("base", col)
	m.set_shader_parameter("grime", grime)
	m.set_shader_parameter("scale", nscale)
	m.set_shader_parameter("ribs", ribs)
	m.set_shader_parameter("metal", metal)
	m.set_shader_parameter("rough", 0.6 if metal > 0.0 else 0.92)
	return m

func _mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, scl: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return _mi(parent, _unit_box, mat, pos, size, rot)

func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	return _mi(parent, _unit_cyl, mat, pos, Vector3(r * 2, h, r * 2), rot)

## A segment (cylinder, box) from a to b with thickness r.
func _seg(mi: MeshInstance3D, a: Vector3, b: Vector3, r: float, r2 := -1.0) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.0001:
		d = Vector3(0, 0.0001, 0)
		l = 0.0001
	var y := d / l
	var x := y.cross(Vector3.FORWARD)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y)
	if r2 < 0.0:
		r2 = r
	mi.transform = Transform3D(Basis(x * r * 2.0, y * l, z * r2 * 2.0), (a + b) * 0.5)

func _make_soft(puffy: bool) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var nz := FastNoiseLite.new()
	nz.frequency = 0.09
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 31.5
			var a: float = clamp(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			var v := 1.0
			if puffy:
				var n := nz.get_noise_2d(x, y) * 0.5 + 0.5
				a *= clamp(0.45 + n * 0.9, 0.0, 1.0)
				v = 0.75 + n * 0.25 + (31.5 - y) / 31.5 * 0.15   # lit from above
			img.set_pixel(x, y, Color(v, v, v, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _particle_mat(tex: Texture2D, additive := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	m.disable_receive_shadows = true
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m

func _sprite(pos: Vector3, size: float, col: Color, tex: Texture2D, additive := false) -> Sprite3D:
	var s := Sprite3D.new()
	s.texture = tex
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.shaded = false
	s.transparent = true
	s.modulate = col
	s.pixel_size = size / 64.0
	s.position = pos
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if additive:
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		s.material_override = _particle_add_sprite_mat()
	add_child(s)
	return s

func _particle_add_sprite_mat() -> StandardMaterial3D:
	if mats.has("addsprite"):
		return mats["addsprite"]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_texture = soft_tex
	m.vertex_color_use_as_albedo = true
	mats["addsprite"] = m
	return m

# ------------------------------------------------------------------ world

func _environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.72, 0.72, 0.68)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.68)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.82
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.72, 0.68)
	env.fog_density = 0.0045
	env.fog_sky_affect = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.85
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 55.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)
	# from the upper left (north-west), low in the sky: shadows fall to the lower right as before
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.62, -0.62, 0.42), Vector3.UP)

func _terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 0.5
	var x0 := -EDGE
	var n := int((Game.map_w + EDGE * 2) / step)
	for iz in n + 1:
		for ix in n + 1:
			var x := x0 + ix * step
			var z := x0 + iz * step
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, height_at(x, z), z))
	for iz in n:
		for ix in n:
			var i := iz * (n + 1) + ix
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + n + 1)
			st.add_index(i + 1)
			st.add_index(i + n + 2)
			st.add_index(i + n + 1)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/ground.gdshader")
	m.set_shader_parameter("base_tex", map.tex)
	m.set_shader_parameter("detail_tex", map.detail)
	m.set_shader_parameter("map_size", Vector2(Game.map_w, Game.map_h))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# grass tufts: three shades, many thousands, none on roads, fields, ore or rocks
	var shades := [[Color(0.5, 0.46, 0.28), Color(0.78, 0.7, 0.48)], [Color(0.42, 0.43, 0.24), Color(0.64, 0.62, 0.36)], [Color(0.55, 0.48, 0.3), Color(0.85, 0.77, 0.55)]]
	var gm := ShaderMaterial.new()
	gm.shader = preload("res://shaders/grass.gdshader")
	for sh in shades:
		var mesh := _tuft_mesh(rng, sh[0], sh[1])
		var pts := []
		for i in 7000:
			var p := Vector2(rng.randf_range(-EDGE * 0.5, Game.map_w + EDGE * 0.5), rng.randf_range(-EDGE * 0.5, Game.map_h + EDGE * 0.5))
			var px := p * C
			var c := Game.cell_of(px)
			if Game.in_map(c):
				if Game.ore[Game.idx(c)] > 0 or Game.blocked[Game.idx(c)] != 0:
					continue
				var skip := false
				for fr in map.fields:
					if fr.has_point(px):
						skip = true
				if skip or _near_road(px, 1.5 * C):
					continue
			pts.append(p)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = pts.size()
		for i in pts.size():
			var p2: Vector2 = pts[i]
			var s := rng.randf_range(0.7, 1.5)
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.3), s)), Vector3(p2.x, height_at(p2.x, p2.y) - 0.01, p2.y)))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = gm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	# trees in the map's woods, and more out in the country
	var tree_list: Array = map.trees.duplicate()
	for i in 90:
		var p3 := Vector2(rng.randf_range(-EDGE, Game.map_w + EDGE), rng.randf_range(-EDGE, Game.map_h + EDGE))
		if p3.x < -1.5 or p3.y < -1.5 or p3.x > Game.map_w + 1.5 or p3.y > Game.map_h + 1.5:
			for k in rng.randi_range(1, 5):
				tree_list.append([(p3 + Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))) * C, rng.randf_range(0.9, 1.3), rng.randi()])
	for tr in tree_list:
		_tree(tr)
	for rk in map.rocks:
		_rock(rk)
	_fences(rng)
	_ore(rng)

func _near_road(px: Vector2, d: float) -> bool:
	for i in map.road.size() - 1:
		if px.distance_to(Geometry2D.get_closest_point_to_segment(px, map.road[i], map.road[i + 1])) < d:
			return true
	return false

func _tuft_mesh(rng: RandomNumberGenerator, base: Color, tip: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 9:
		var ang := rng.randf() * TAU
		var o := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.0, 0.06)
		var side := Vector3(-sin(ang), 0, cos(ang)) * 0.018
		var lean := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.02, 0.07)
		var h := rng.randf_range(0.09, 0.2)
		var tc := tip.lerp(base, rng.randf() * 0.3)
		st.set_color(base)
		st.add_vertex(o - side)
		st.set_color(base)
		st.add_vertex(o + side)
		st.set_color(tc)
		st.add_vertex(o + lean + Vector3(0, h, 0))
	return st.commit()

func _tree(tr: Array) -> void:
	var p: Vector2 = tr[0]
	var s: float = tr[1]
	var r := RandomNumberGenerator.new()
	r.seed = tr[2]
	var root := Node3D.new()
	root.position = to3(p)
	add_child(root)
	var bark := _mat("bark", Color(0.24, 0.2, 0.16))
	var h := r.randf_range(0.8, 1.2) * s
	_cyl(root, 0.075 * s, h, Vector3(0, h * 0.5, 0), bark, Vector3(r.randf_range(-0.08, 0.08), 0, r.randf_range(-0.08, 0.08)))
	var key := "leaf%d" % (tr[2] % 4)
	if not mats.has(key):
		var lm := ShaderMaterial.new()
		lm.shader = preload("res://shaders/foliage.gdshader")
		var tones := [[Color(0.27, 0.33, 0.15), Color(0.44, 0.44, 0.2)], [Color(0.3, 0.35, 0.17), Color(0.5, 0.48, 0.24)], [Color(0.24, 0.3, 0.14), Color(0.38, 0.42, 0.19)], [Color(0.36, 0.36, 0.17), Color(0.58, 0.5, 0.25)]]
		lm.set_shader_parameter("leaf_a", tones[tr[2] % 4][0])
		lm.set_shader_parameter("leaf_b", tones[tr[2] % 4][1])
		mats[key] = lm
	for k in r.randi_range(8, 12):
		var ang := r.randf() * TAU
		var d := r.randf_range(0.0, 0.5) * s
		var rad := r.randf_range(0.3, 0.55) * s
		var pos := Vector3(cos(ang) * d, h * r.randf_range(0.7, 1.3) + rad * 0.5 - d * 0.4, sin(ang) * d)
		_mi(root, _unit_sphere, mats[key], pos, Vector3(rad, rad * 0.85, rad) * 2.0)

func _rock(rk: Array) -> void:
	var p: Vector2 = rk[0]
	var s: float = rk[1]
	var r := RandomNumberGenerator.new()
	r.seed = rk[2]
	if not mats.has("rock"):
		var rm := ShaderMaterial.new()
		rm.shader = preload("res://shaders/foliage.gdshader")
		rm.set_shader_parameter("leaf_a", Color(0.36, 0.35, 0.32))
		rm.set_shader_parameter("leaf_b", Color(0.55, 0.53, 0.48))
		rm.set_shader_parameter("lump", 0.1)
		mats["rock"] = rm
	var root := Node3D.new()
	root.position = to3(p)
	add_child(root)
	for k in r.randi_range(2, 4):
		var sz := Vector3(r.randf_range(0.35, 0.6), r.randf_range(0.2, 0.4), r.randf_range(0.3, 0.5)) * s
		_mi(root, _unit_sphere, mats["rock"], Vector3(r.randf_range(-0.2, 0.2), sz.y * 0.25, r.randf_range(-0.2, 0.2)), sz * 2.0, Vector3(r.randf_range(-0.3, 0.3), r.randf() * TAU, r.randf_range(-0.3, 0.3)))

func _fences(rng: RandomNumberGenerator) -> void:
	var posts := []
	var rails := []
	for fr in map.fields:
		var corners := [fr.position, Vector2(fr.end.x, fr.position.y), fr.end, Vector2(fr.position.x, fr.end.y)]
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[(i + 1) % 4]
			var gap := rng.randf_range(0.25, 0.7)
			var n := int(a.distance_to(b) / 18.0)
			for k in n + 1:
				var u := float(k) / n
				if abs(u - gap) < 0.07:
					continue
				var p := a.lerp(b, u)
				posts.append(Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)).rotated(Vector3.RIGHT, rng.randf_range(-0.08, 0.08)).scaled(Vector3(0.05, 0.32, 0.05)), to3(p) + Vector3(0, 0.14, 0)))
				if k < n and abs(u + 0.5 / n - gap) > 0.08 and rng.randf() > 0.12:
					var q := a.lerp(b, float(k + 1) / n)
					for hh in [0.12, 0.24]:
						var p3 := to3(p, 0) + Vector3(0, hh, 0)
						var q3 := to3(q, 0) + Vector3(0, hh + rng.randf_range(-0.03, 0.03), 0)
						var d := q3 - p3
						var x := d.normalized()
						var z := x.cross(Vector3.UP).normalized()
						var y := z.cross(x)
						rails.append(Transform3D(Basis(x * d.length(), y * 0.03, z * 0.025), (p3 + q3) * 0.5))
	for grp in [[posts, Color(0.3, 0.25, 0.19)], [rails, Color(0.4, 0.34, 0.26)]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _unit_box
		mm.instance_count = grp[0].size()
		for i in grp[0].size():
			mm.set_instance_transform(i, grp[0][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = _mat("fence%s" % grp[1], grp[1])
		add_child(mmi)

func _ore(rng: RandomNumberGenerator) -> void:
	var xs := []
	for y in Game.map_h:
		for x in Game.map_w:
			var o: int = Game.ore[y * Game.map_w + x]
			if o == 0:
				continue
			for k in o * 4 + 2:
				var p := Vector2(x + rng.randf(), y + rng.randf()) * C
				var s := rng.randf_range(0.03, 0.065)
				xs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.3, s, s)), to3(p) + Vector3(0, s * 0.2, 0)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 6
	sm.rings = 3
	mm.mesh = sm
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _weathered(Color(0.55, 0.4, 0.2), 0.0, 14.0, 0.0, 0.35)
	add_child(mmi)

# ------------------------------------------------------------------ per frame

func _process(dt: float) -> void:
	# camera: closer in = lower and more level, like a film camera on a crane
	var z: float = main.cam.zoom.x
	var t: float = clamp(inverse_lerp(0.6, 3.5, z), 0.0, 1.0)
	dist = lerp(36.0, 6.0, pow(t, 0.7))
	pitch = deg_to_rad(lerp(50.0, 28.0, t))
	var focus := to3(main.cam.position)
	focus.y = lerp(focus.y, 0.0, 0.5)
	cam.position = focus + Vector3(0, sin(pitch), cos(pitch)) * dist
	cam.look_at(focus, Vector3.UP)

	if headless:
		return
	var seen := {}
	for n in Game.world.get_children():
		seen[n.get_instance_id()] = true
		if not views.has(n.get_instance_id()):
			if n.get_script() == InfScript:
				views[n.get_instance_id()] = [n, _soldier_view(n)]
			elif n.get_script() == BldScript:
				views[n.get_instance_id()] = [n, _building_view(n)]
	for n in Game.effects.get_children():
		var id := n.get_instance_id()
		seen[id] = true
		if views.has(id):
			continue
		if n.get_script() == ProjScript:
			views[id] = [n, _projectile_view(n)]
		elif n.get_script() == FxScript:
			_spawn_fx(n)
			views[id] = [n, null]
	for id in views.keys():
		var e: Array = views[id]
		if not seen.has(id) or not is_instance_valid(e[0]):
			if e[1] != null:
				e[1].queue_free()
			views.erase(id)
			continue
		if e[1] == null:
			continue
		var node: Node = e[0]
		if node.get_script() == InfScript:
			_update_soldier(node, e[1])
		elif node.get_script() == BldScript:
			_update_building(node, e[1], dt)
		else:
			_update_projectile(node, e[1], dt)
	_update_timed(dt)

# ------------------------------------------------------------------ soldiers

func _faction_mats(f: String) -> Dictionary:
	var key := "sold_" + f
	if mats.has(key):
		return mats[key]
	var cols: Dictionary = Data.FACTION_COLORS[f]
	var d := {
		"uni": _mat(key + "u", cols.uniform),
		"trou": _mat(key + "t", cols.trousers.darkened(0.15)),
		"helm": _mat(key + "h", cols.helmet, 0.7),
		"skin": _mat("skin", Color(0.8, 0.62, 0.5)),
		"boot": _mat("boot", Color(0.14, 0.12, 0.1)),
		"metal": _mat("metal", Color(0.12, 0.12, 0.13), 0.5),
		"wood": _mat("wood", Color(0.36, 0.24, 0.14)),
		"kit": _mat(key + "k", Color(0.36, 0.33, 0.24)),
		"team": _mat(key + "team", cols.team),
		"red": _mat("toolbox", Color(0.55, 0.14, 0.1)),
		"flash": _particle_add_sprite_mat(),
	}
	mats[key] = d
	return d

func _soldier_view(u: Node) -> Node3D:
	var v := Node3D.new()
	add_child(v)
	var m := _faction_mats(u.rig.faction)
	var parts := {}
	for k in ["thigh_l", "shin_l", "thigh_r", "shin_r"]:
		parts[k] = _mi(v, _unit_cyl, m.trou, Vector3.ZERO, Vector3.ONE)
	for k in ["upper_l", "fore_l", "upper_r", "fore_r"]:
		parts[k] = _mi(v, _unit_cyl, m.uni, Vector3.ZERO, Vector3.ONE)
	parts.torso = _mi(v, _unit_box, m.uni, Vector3.ZERO, Vector3.ONE)
	parts.pack = _mi(v, _unit_box, m.kit, Vector3.ZERO, Vector3.ONE)
	parts.belt = _mi(v, _unit_box, m.kit, Vector3.ZERO, Vector3.ONE)
	parts.head = _mi(v, _unit_sphere, m.skin, Vector3.ZERO, Vector3.ONE)
	var hs := SphereMesh.new()
	hs.is_hemisphere = true
	hs.radius = 0.5
	hs.height = 0.5
	hs.radial_segments = 12
	hs.rings = 4
	parts.helmet = _mi(v, hs, m.helm, Vector3.ZERO, Vector3.ONE)
	parts.boot_l = _mi(v, _unit_box, m.boot, Vector3.ZERO, Vector3.ONE)
	parts.boot_r = _mi(v, _unit_box, m.boot, Vector3.ZERO, Vector3.ONE)
	parts.hand_l = _mi(v, _unit_sphere, m.skin, Vector3.ZERO, Vector3.ONE)
	parts.hand_r = _mi(v, _unit_sphere, m.skin, Vector3.ZERO, Vector3.ONE)
	parts.mark = _mi(v, _unit_box, m.team, Vector3.ZERO, Vector3.ONE)
	match u.type:
		"rocket":
			parts.weapon = _mi(v, _unit_cyl, _mat("tube", Color(0.26, 0.29, 0.21), 0.6), Vector3.ZERO, Vector3.ONE)
		"engineer":
			parts.weapon = _mi(v, _unit_box, m.red, Vector3.ZERO, Vector3.ONE)
		_:
			parts.weapon = _mi(v, _unit_box, m.metal, Vector3.ZERO, Vector3.ONE)
			parts.stock = _mi(v, _unit_box, m.wood, Vector3.ZERO, Vector3.ONE)
	var fl := Sprite3D.new()
	fl.texture = soft_tex
	fl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fl.material_override = m.flash
	fl.pixel_size = 0.0045
	fl.modulate = Color(1.0, 0.75, 0.35)
	fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fl.visible = false
	v.add_child(fl)
	parts.flash = fl
	v.set_meta("parts", parts)
	return v

func _update_soldier(u: Node, v: Node3D) -> void:
	var rig = u.rig
	var j: Dictionary = rig.world_joints()
	var base := to3(u.position)
	base.y -= (1.0 - rig.fade) * 0.35
	v.position = base
	var p: Dictionary = v.get_meta("parts")
	var k := 1.0 / C
	var J := {}
	for key in j.keys():
		J[key] = j[key] * k
	_seg(p.thigh_l, J.hip_l, J.knee_l, 1.3 * k)
	_seg(p.shin_l, J.knee_l, J.foot_l + Vector3(0, 0.6 * k, 0), 1.1 * k)
	_seg(p.thigh_r, J.hip_r, J.knee_r, 1.3 * k)
	_seg(p.shin_r, J.knee_r, J.foot_r + Vector3(0, 0.6 * k, 0), 1.1 * k)
	_seg(p.upper_l, J.sh_l, J.elbow_l, 1.0 * k)
	_seg(p.fore_l, J.elbow_l, J.hand_l, 0.9 * k)
	_seg(p.upper_r, J.sh_r, J.elbow_r, 1.0 * k)
	_seg(p.fore_r, J.elbow_r, J.hand_r, 0.9 * k)
	# torso: a box from the hips to the shoulders, as wide as the shoulders
	var hip: Vector3 = J.hip
	var sh_mid: Vector3 = (J.sh_l + J.sh_r) * 0.5
	var across: Vector3 = (J.sh_r - J.sh_l)
	var up := (sh_mid - hip)
	var yl := up.length()
	var y := up / maxf(yl, 0.0001)
	var x := (across - y * across.dot(y)).normalized()
	var zz := x.cross(y)
	p.torso.transform = Transform3D(Basis(x * (across.length() + 1.2 * k), y * (yl + 1.0 * k), zz * 2.8 * k), (hip + sh_mid) * 0.5)
	p.belt.transform = Transform3D(Basis(x * (across.length() + 1.5 * k), y * 1.0 * k, zz * 3.1 * k), hip + y * 1.2 * k)
	p.pack.transform = Transform3D(Basis(x * 3.0 * k, y * 3.2 * k, zz * 1.6 * k), sh_mid - y * 2.4 * k - zz * 2.0 * k)
	p.mark.transform = Transform3D(Basis(x * 0.6 * k, y * 1.0 * k, zz * 0.6 * k), J.sh_l - y * 1.2 * k - x * 0.5 * k)
	var head: Vector3 = J.head
	p.head.transform = Transform3D(Basis().scaled(Vector3.ONE * 4.2 * k), head)
	p.helmet.transform = Transform3D(Basis(x, y, zz).scaled(Vector3(5.2, 4.6, 5.2) * k), head + y * 0.4 * k)
	for side in ["l", "r"]:
		var f: Vector3 = J["foot_" + side]
		var dir := Vector3(cos(rig.facing), 0, sin(rig.facing))
		var bx := dir.cross(Vector3.UP).normalized()
		if rig.anim == Rig.Anim.DIE:
			dir = (J.foot_l - J.hip).normalized()
			bx = dir.cross(y).normalized()
		p["boot_" + side].transform = Transform3D(Basis(bx * 1.4 * k, Vector3.UP * 1.2 * k, dir * 2.8 * k), f + Vector3(0, 0.6 * k, 0) + dir * 0.6 * k)
		p["hand_" + side].transform = Transform3D(Basis().scaled(Vector3.ONE * 1.8 * k), J["hand_" + side])
	var w0: Vector3 = J.w0
	var w1: Vector3 = J.w1
	match u.type:
		"rocket":
			_seg(p.weapon, w0, w1, 1.1 * k)
		"engineer":
			_seg(p.weapon, w0, w1, 1.4 * k, 1.0 * k)
		_:
			_seg(p.weapon, w0.lerp(w1, 0.3), w1, 0.45 * k, 0.55 * k)
			_seg(p.stock, w0, w0.lerp(w1, 0.4), 0.7 * k, 0.9 * k)
	var firing: bool = rig.anim != Rig.Anim.DIE and ((u.type == "rifle" and rig.fire_t < 0.06) or (u.type == "rocket" and rig.fire_t < 0.09))
	p.flash.visible = firing
	if firing:
		p.flash.position = w1 + (w1 - w0).normalized() * 1.5 * k

# ------------------------------------------------------------------ structures

func _building_view(b: Node) -> Node3D:
	var v := Node3D.new()
	add_child(v)
	var w: float = b.def.w
	var d: float = b.def.h
	var sov: bool = Game.faction(b.side) == "soviets"
	var conc := _weathered(Color(0.5, 0.48, 0.44) if not sov else Color(0.52, 0.45, 0.39), 0.8, 3.0)
	var dark := _weathered(Color(0.38, 0.37, 0.34), 0.6, 4.0)
	var roof := _weathered(Color(0.40, 0.36, 0.30) if not sov else Color(0.45, 0.30, 0.24), 0.5, 5.0, 3.0, 0.15)
	var olive := _weathered(Color(0.42, 0.43, 0.32), 0.6, 4.0, 4.0, 0.1)
	var steel := _weathered(Color(0.45, 0.45, 0.43), 0.4, 6.0, 0.0, 0.4)
	var team: Color = Data.FACTION_COLORS[Game.faction(b.side)].team
	var glass := _mat("glass", Color(0.12, 0.14, 0.15), 0.2)
	var hazard := _mat("hazard", Color(0.62, 0.52, 0.2))
	var all_mats := [conc, dark, roof, olive, steel]
	var body := Node3D.new()     # rises while building
	v.add_child(body)
	# foundation slab, deep enough to sit on a slope
	_box(v, Vector3(w + 0.1, 1.2, d + 0.1), Vector3(0, -0.47, 0), dark)
	var extra := {}
	match b.type:
		"cy":
			_box(body, Vector3(2.5, 1.0, 1.7), Vector3(0, 0.63, -0.55), conc)
			_gable(body, Vector3(2.6, 0.5, 1.8), Vector3(0, 1.13, -0.55), roof)
			_box(body, Vector3(2.6, 0.62, 0.95), Vector3(0, 0.44, 0.85), conc)
			_box(body, Vector3(2.65, 0.05, 1.0), Vector3(0, 0.77, 0.85), dark)
			for dx in [-0.65, 0.65]:
				_box(body, Vector3(0.75, 0.48, 0.04), Vector3(dx, 0.38, 1.33), dark)
				for kk in 4:
					_box(body, Vector3(0.12, 0.04, 0.045), Vector3(dx - 0.28 + kk * 0.19, 0.6, 1.34), hazard, Vector3(0, 0, 0.6))
			_box(body, Vector3(0.6, 0.38, 0.5), Vector3(0.85, 0.98, 0.8), conc)
			_box(body, Vector3(0.62, 0.12, 0.52), Vector3(0.85, 1.02, 0.8), glass)
			# crane: mast, slewing boom, cable
			_cyl(body, 0.07, 1.4, Vector3(-0.9, 1.45, 0.85), steel)
			var slew := Node3D.new()
			slew.position = Vector3(-0.9, 2.15, 0.85)
			body.add_child(slew)
			_box(slew, Vector3(2.0, 0.1, 0.12), Vector3(0.55, 0, 0), _mat("crane", Color(0.55, 0.47, 0.22), 0.7))
			_box(slew, Vector3(0.3, 0.22, 0.22), Vector3(-0.5, 0, 0), dark)
			var cable := _cyl(slew, 0.008, 0.9, Vector3(1.45, -0.45, 0), _mat("cable", Color(0.1, 0.1, 0.1)))
			_box(slew, Vector3(0.1, 0.06, 0.1), Vector3(1.45, -0.92, 0), dark)
			extra.slew = slew
			extra.cable = cable
			_flag(body, Vector3(-1.35, 0.15, 1.35), 1.4, team, extra)
		"power":
			_box(body, Vector3(1.8, 0.7, 0.85), Vector3(0, 0.45, 0.45), conc)
			_gable(body, Vector3(1.9, 0.32, 0.95), Vector3(0, 0.96, 0.45), roof)
			for sx in [-0.45, 0.45]:
				var tower := CylinderMesh.new()
				tower.top_radius = 0.22
				tower.bottom_radius = 0.34
				tower.height = 1.5
				tower.radial_segments = 16
				_mi(body, tower, conc, Vector3(sx, 0.85, -0.4), Vector3.ONE)
				_cyl(body, 0.23, 0.08, Vector3(sx, 1.62, -0.4), dark)
			_box(body, Vector3(0.9, 0.06, 0.06), Vector3(0, 0.6, -0.05), steel)
			var win := StandardMaterial3D.new()
			win.albedo_color = Color(0.2, 0.15, 0.1)
			win.emission_enabled = true
			win.emission = Color(1.0, 0.6, 0.2)
			_box(body, Vector3(1.2, 0.16, 0.03), Vector3(0, 0.55, 0.88), win)
			extra.window = win
			for sx2 in [-0.75, 0.75]:
				_box(body, Vector3(0.25, 0.3, 0.25), Vector3(sx2, 0.3, -0.75), steel)
			extra.smoke = [_smoke_emitter(body, Vector3(-0.45, 1.7, -0.4), 0.9), _smoke_emitter(body, Vector3(0.45, 1.7, -0.4), 0.9)]
		"refinery":
			_box(body, Vector3(1.6, 0.9, 1.5), Vector3(-0.6, 0.55, -0.1), conc)
			_gable(body, Vector3(1.7, 0.4, 1.6), Vector3(-0.6, 1.2, -0.1), roof)
			_box(body, Vector3(0.6, 0.55, 0.04), Vector3(-0.6, 0.37, 0.66), dark)
			for sz in [-0.45, 0.35]:
				_cyl(body, 0.33, 1.25, Vector3(0.85, 0.72, sz), steel)
				var dome := SphereMesh.new()
				dome.is_hemisphere = true
				dome.radius = 0.33
				dome.height = 0.2
				_mi(body, dome, steel, Vector3(0.85, 1.34, sz), Vector3.ONE)
				_box(body, Vector3(0.68, 0.03, 0.03), Vector3(0.85, 0.5, sz + 0.33), dark)
			var belt := _box(body, Vector3(1.3, 0.08, 0.22), Vector3(0.2, 0.6, 0.65), dark, Vector3(0, 0, -0.55))
			extra.belt = belt
			_box(v, Vector3(0.9, 0.06, 0.6), Vector3(0, 0.08, d * 0.5 + 0.25), dark)   # dock pad
		"barracks":
			var hut := CylinderMesh.new()
			hut.top_radius = 0.62
			hut.bottom_radius = 0.62
			hut.height = 1.6
			hut.radial_segments = 20
			_mi(body, hut, olive, Vector3(0, 0.12, -0.05), Vector3.ONE, Vector3(PI * 0.5, 0, 0))
			for kz in 5:
				_cyl(body, 0.635, 0.03, Vector3(0, 0.12, -0.8 + kz * 0.38), dark, Vector3(PI * 0.5, 0, 0))
			_box(body, Vector3(0.28, 0.4, 0.04), Vector3(0, 0.33, 0.76), _mat("door", Color(0.2, 0.17, 0.13)))
			# sandbag walls at the front corners
			var bag := _mat("bag", Color(0.55, 0.5, 0.38))
			var cap := CapsuleMesh.new()
			cap.radius = 0.06
			cap.height = 0.22
			cap.radial_segments = 6
			cap.rings = 2
			for sx in [-1, 1]:
				for row in 2:
					for kk in 4:
						_mi(body, cap, bag, Vector3(sx * (0.35 + kk * 0.17 + row * 0.08), 0.2 + row * 0.1, 0.95), Vector3.ONE, Vector3(0, 0, PI * 0.5))
			_flag(body, Vector3(0.8, 0.15, -0.8), 1.3, team, extra)
	_props(v, w, d, b.cell.x * 31 + b.cell.y)
	body.set_meta("mats", all_mats)
	v.set_meta("body", body)
	v.set_meta("extra", extra)
	var gy := height_px(b.position - Vector2(0, b.depth * 0.5))
	for m in all_mats:
		m.set_shader_parameter("ground_y", gy + 0.08)
	if b.type != "power":
		extra.smoke = []
	extra.damage_smoke = _smoke_emitter(body, Vector3(0.2, 1.0, 0.0), 1.4, true)
	return v

func _gable(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var pm := PrismMesh.new()
	pm.size = Vector3(size.z, size.y, size.x)
	_mi(parent, pm, mat, pos, Vector3.ONE, Vector3(0, PI * 0.5, 0))

func _flag(parent: Node3D, base: Vector3, h: float, team: Color, extra: Dictionary) -> void:
	_cyl(parent, 0.018, h, base + Vector3(0, h * 0.5, 0), _mat("pole", Color(0.6, 0.6, 0.58), 0.4))
	var qm := QuadMesh.new()
	qm.size = Vector2(0.5, 0.32)
	qm.center_offset = Vector3(0.25, 0, 0)
	qm.subdivide_width = 8
	var fm := ShaderMaterial.new()
	fm.shader = preload("res://shaders/flag.gdshader")
	fm.set_shader_parameter("team", team)
	fm.set_shader_parameter("phase", randf() * 10.0)
	_mi(parent, qm, fm, base + Vector3(0.02, h - 0.18, 0), Vector3.ONE)

func _smoke_emitter(parent: Node3D, pos: Vector3, size: float, dark := false) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 14
	p.lifetime = 3.5
	if not headless:
		p.mesh = _quad_for(smoke_tex)
	p.direction = Vector3(0.2, 1, 0.1)
	p.spread = 12.0
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.45
	p.gravity = Vector3(0.12, 0.05, 0.08)
	p.scale_amount_min = 0.4 * size
	p.scale_amount_max = 0.6 * size
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.4))
	sc.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	var c0 := Color(0.25, 0.24, 0.23) if dark else Color(0.78, 0.78, 0.76)
	g.set_color(0, Color(c0, 0.0))
	g.set_color(1, Color(c0.lightened(0.2), 0.0))
	g.add_point(0.15, Color(c0, 0.55 if dark else 0.4))
	p.color_ramp = g
	p.emitting = false
	parent.add_child(p)
	return p

func _quad_for(tex: Texture2D, additive := false) -> QuadMesh:
	var key := "quad%d%s" % [tex.get_instance_id(), additive]
	if mats.has(key):
		return mats[key]
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = _particle_mat(tex, additive)
	mats[key] = q
	return q

func _update_building(b: Node, v: Node3D, dt: float) -> void:
	var ctr: Vector2 = b.position - Vector2(0, b.depth * 0.5)
	v.position = to3(ctr)
	var body: Node3D = v.get_meta("body")
	var rise: float = b._ease(b.built)
	body.scale = Vector3(1.0, max(0.02, rise), 1.0)
	var extra: Dictionary = v.get_meta("extra")
	var hf: float = b.health_frac()
	for m in body.get_meta("mats"):
		m.set_shader_parameter("damage", clamp((0.6 - hf) * 1.6, 0.0, 0.8))
	var done: bool = b.built >= 1.0
	var lowp: bool = Game.low_power(b.side)
	if extra.has("slew"):
		extra.slew.rotation.y = sin(b.t * 0.35) * 1.3 - 0.4
		extra.cable.scale.y = 0.9 + sin(b.t * 1.3) * 0.15
	if extra.has("window"):
		var g: float = (0.6 + 0.4 * sin(b.t * 3.0)) * 2.2 if not lowp and done else 0.05
		extra.window.emission_energy_multiplier = g
	for s in extra.smoke:
		s.emitting = done and not lowp
	extra.damage_smoke.emitting = done and hf < 0.5

# ------------------------------------------------------------------ projectiles and effects

func _projectile_view(pr: Node) -> Node3D:
	var v := Node3D.new()
	add_child(v)
	if pr.w.proj == "rocket":
		var mi := _cyl(v, 0.025, 0.18, Vector3.ZERO, _mat("rocket", Color(0.3, 0.3, 0.26)), Vector3(0, 0, PI * 0.5))
		mi.name = "body"
		var glow := Sprite3D.new()
		glow.texture = soft_tex
		glow.material_override = _particle_add_sprite_mat()
		glow.modulate = Color(1.0, 0.7, 0.3)
		glow.pixel_size = 0.004
		glow.position = Vector3(-0.12, 0, 0)
		v.add_child(glow)
	else:
		_mi(v, _unit_sphere, _mat("grenade", Color(0.22, 0.25, 0.18)), Vector3.ZERO, Vector3.ONE * 0.07)
	return v

func _update_projectile(pr: Node, v: Node3D, _dt: float) -> void:
	var p := fx3(pr.pos, pr.height)
	if pr.w.proj == "rocket":
		var d := fx3(pr.to) - fx3(pr.from)
		if d.length() > 0.01:
			v.look_at_from_position(p, p + d, Vector3.UP)
			v.rotate_object_local(Vector3.UP, PI * 0.5)
	v.position = p

func _spawn_fx(f: Node) -> void:
	match f.kind:
		"tracer":
			var mi := MeshInstance3D.new()
			mi.mesh = _unit_box
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(1.0, 0.85, 0.5)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mi.material_override = m
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			var a := fx3(f.a, 1.0)
			var b := fx3(f.b)
			timed.append([mi, 0.09, 0.0, "tracer", [a, b, m]])
		"puff":
			var g := fx3(f.a, -10.0)
			timed.append([_burst(g, 8, 0.35, Color(0.33, 0.27, 0.19), 0.05, 1.2, 0.6), 1.0, 0.0, "free", null])
			var s := _sprite(g + Vector3(0, 0.05, 0), 0.25, Color(0.66, 0.6, 0.5, 0.5), smoke_tex)
			timed.append([s, 0.7, 0.0, "dust", [0.25]])
		"explosion":
			var g2 := fx3(f.a, -10.0)
			var sz: float = f.size
			var fl := _sprite(g2 + Vector3(0, 0.25, 0), 1.6 * sz, Color(1.0, 0.62, 0.25), soft_tex, true)
			timed.append([fl, 0.22, 0.0, "flash", [1.6 * sz]])
			# earth thrown up, clods falling back, then a slow column of smoke
			timed.append([_burst(g2, 40, 2.2 * sz, Color(0.26, 0.2, 0.14), 0.08, 1.6, 0.55, 35.0), 2.0, 0.0, "free", null])
			timed.append([_burst(g2, 14, 1.2 * sz, Color(0.45, 0.38, 0.28), 0.5 * sz, 1.1, 0.25, 30.0, smoke_tex, 0.6), 1.6, 0.0, "free", null])
			var sm := _smoke_column(g2, sz)
			timed.append([sm, 5.0, 0.0, "free", null])
		"trail":
			var s2 := _sprite(fx3(f.a), 0.12, Color(0.75, 0.73, 0.7, 0.5), smoke_tex)
			timed.append([s2, 0.9, 0.0, "dust", [0.12]])

## A one-shot burst of particles (dirt, clods).
func _burst(pos: Vector3, n: int, vel: float, col: Color, size: float, life: float, spread_up: float, spread := 40.0, tex: Texture2D = null, alpha := 1.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = n
	p.lifetime = life
	if not headless:
		p.mesh = _quad_for(tex if tex != null else soft_tex)
	p.direction = Vector3.UP
	p.spread = spread
	p.initial_velocity_min = vel * 0.4
	p.initial_velocity_max = vel
	p.gravity = Vector3(0, -6.0, 0) if tex == null else Vector3(0, -0.6, 0)
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.4
	p.damping_min = 0.0 if tex == null else 1.5
	p.damping_max = 0.0 if tex == null else 2.0
	var g := Gradient.new()
	g.set_color(0, Color(col, alpha))
	g.set_color(1, Color(col, 0.0))
	g.add_point(0.7, Color(col, alpha * 0.9))
	p.color_ramp = g
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.05 + spread_up * 0.1
	add_child(p)
	p.emitting = true
	return p

func _smoke_column(pos: Vector3, sz: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos + Vector3(0, 0.2, 0)
	p.one_shot = true
	p.explosiveness = 0.7
	p.amount = 12
	p.lifetime = 4.0
	if not headless:
		p.mesh = _quad_for(smoke_tex)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.0
	p.damping_min = 0.3
	p.damping_max = 0.5
	p.gravity = Vector3(0.15, 0.1, 0.1)
	p.scale_amount_min = 0.7 * sz
	p.scale_amount_max = 1.1 * sz
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 2.0))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(0.3, 0.28, 0.25, 0.7))
	g.set_color(1, Color(0.62, 0.61, 0.58, 0.0))
	g.add_point(0.4, Color(0.45, 0.44, 0.41, 0.45))
	p.color_ramp = g
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2 * sz
	add_child(p)
	p.emitting = true
	return p

func _update_timed(dt: float) -> void:
	for i in range(timed.size() - 1, -1, -1):
		var e: Array = timed[i]
		e[2] += dt
		var u: float = e[2] / e[1]
		if u >= 1.0:
			e[0].queue_free()
			timed.remove_at(i)
			continue
		match e[3]:
			"tracer":
				var a: Vector3 = e[4][0]
				var b: Vector3 = e[4][1]
				var head := a.lerp(b, min(1.0, u * 2.0))
				var tail := a.lerp(b, max(0.0, u * 2.0 - 0.6))
				_seg(e[0], tail, head, 0.008)
				e[4][2].albedo_color.a = 1.0 - u * 0.5
			"flash":
				e[0].modulate.a = 1.0 - u
				e[0].pixel_size = e[4][0] * (0.6 + u * 0.6) / 64.0
			"dust":
				e[0].modulate.a = 0.5 * (1.0 - u)
				e[0].pixel_size = e[4][0] * (1.0 + u * 1.5) / 64.0
				e[0].position.y += dt * 0.15

## Clutter around a structure: crates, oil drums, sandbag piles (only paint).
func _props(v: Node3D, w: float, d: float, seed_v: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var crate := _weathered(Color(0.45, 0.38, 0.26), 0.3, 8.0)
	var drums := [_mat("drum1", Color(0.25, 0.3, 0.2), 0.6), _mat("drum2", Color(0.42, 0.26, 0.16), 0.6)]
	var bag := _mat("bag", Color(0.55, 0.5, 0.38))
	var cap := CapsuleMesh.new()
	cap.radius = 0.055
	cap.height = 0.2
	cap.radial_segments = 6
	cap.rings = 2
	for i in r.randi_range(3, 5):
		var side := r.randi() % 3
		var pos := Vector3.ZERO
		if side == 0:
			pos = Vector3(r.randf_range(-w, w) * 0.5, 0, d * 0.5 + 0.18)
		else:
			pos = Vector3((w * 0.5 + 0.18) * (1 if side == 1 else -1), 0, r.randf_range(-d, d) * 0.5)
		match r.randi() % 3:
			0:
				for k in r.randi_range(1, 3):
					var sz := r.randf_range(0.14, 0.22)
					_box(v, Vector3(sz, sz * 0.8, sz), pos + Vector3(r.randf_range(-0.15, 0.15), 0.08 + sz * 0.4 + (0.16 if k == 2 else 0.0), r.randf_range(-0.1, 0.1)), crate, Vector3(0, r.randf() * TAU, 0))
			1:
				for k in r.randi_range(1, 4):
					_cyl(v, 0.065, 0.2, pos + Vector3(r.randf_range(-0.15, 0.15), 0.18, r.randf_range(-0.12, 0.12)), drums[r.randi() % 2])
			_:
				for row in 2:
					for k in 3 - row:
						_mi(v, cap, bag, pos + Vector3(-0.12 + k * 0.12 + row * 0.06, 0.13 + row * 0.08, 0), Vector3.ONE, Vector3(0, 0, PI * 0.5))
