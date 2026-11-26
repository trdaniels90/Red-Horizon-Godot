extends Node2D
## Draws one soldier from a small 3D rig (joints in a/b/z: forward, right, up), projected to the
## top-down 3/4 view. Animations are computed, not sprite frames, so turning is smooth in every
## direction and walking is tied to the distance moved (feet do not slide).
## States: IDLE (breathing, fidgets, looking around), WALK, AIM/FIRE (recoil, muzzle flash), THROW, DIE (4 kinds).

enum Anim { IDLE, WALK, AIM, DIE }
enum Death { FALL_BACK, CRUMPLE, FALL_FORWARD, BLOWN }

const STRIDE_AMP := 2.4        # how far a foot swings in front of / behind the hips
const LIFT := 1.6              # how high a swinging foot lifts
const SQUASH := 0.62           # ground plane depth squash for the 3/4 view
const HIP_H := 7.5
const CHEST_H := 12.8
const HEAD_H := 16.2

var kind := "rifle"            # rifle, grenadier, rocket, engineer
var faction := "allies"
var facing := 0.0              # radians, 0 = east, PI/2 = south (toward the camera)
var anim := Anim.IDLE
var walk_phase := 0.0
var speed_frac := 0.0          # 0..1 of full speed, for lean and arm swing
var fire_t := 99.0             # seconds since the last shot (recoil, flash)
var throw_t := 99.0            # seconds since a throw began (grenadier)
var death_t := 0.0
var death_kind := Death.FALL_BACK
var selected := false
var hp_frac := 1.0
var fade := 1.0

var _t := 0.0
var _look := 0.0
var _look_to := 0.0
var _next_fidget := 2.0
var _shift := 0.0
var _seed := 0.0
var _cols: Dictionary

func _ready() -> void:
	_seed = randf() * 100.0
	_next_fidget = randf_range(1.5, 5.0)
	_cols = Data.FACTION_COLORS[faction]

func set_faction(f: String) -> void:
	faction = f
	_cols = Data.FACTION_COLORS[f]

## Advance the walk cycle by a distance actually travelled (call from the unit logic).
func advance_walk(dist: float) -> void:
	walk_phase = fmod(walk_phase + dist * PI / (2.0 * STRIDE_AMP), TAU)

func shoot() -> void:
	fire_t = 0.0

func throw() -> void:
	throw_t = 0.0

func die(k: int) -> void:
	anim = Anim.DIE
	death_kind = k
	death_t = 0.0

func _process(dt: float) -> void:
	_t += dt
	fire_t += dt
	throw_t += dt
	if anim == Anim.DIE:
		death_t += dt
	elif anim == Anim.IDLE:
		_next_fidget -= dt
		if _next_fidget <= 0.0:
			_next_fidget = randf_range(2.0, 6.0)
			_look_to = randf_range(-0.9, 0.9) if randf() < 0.7 else 0.0
			_shift = randf_range(-0.5, 0.5)
	else:
		_look_to = 0.0
	_look = move_toward(_look, _look_to, dt * 2.5)
	queue_redraw()

# ---------------------------------------------------------------- pose

## Joints in local (a, b, z). Returns a dictionary of Vector3.
func _pose() -> Dictionary:
	var j := {}
	var p := walk_phase
	var breathe := sin(_t * 2.1 + _seed) * 0.22
	var hip := Vector3(0, 0, HIP_H)
	var chest := Vector3(0, 0, CHEST_H + breathe)
	var fl := Vector3(0.2, -1.5, 0)
	var fr := Vector3(-0.2, 1.5, 0)
	var walking := anim == Anim.WALK
	var aiming := anim == Anim.AIM or fire_t < 0.4

	if walking:
		var amp = STRIDE_AMP * clamp(speed_frac, 0.4, 1.0)
		fl = Vector3(sin(p) * amp, -1.3, max(0.0, cos(p)) * LIFT)
		fr = Vector3(sin(p + PI) * amp, 1.3, max(0.0, cos(p + PI)) * LIFT)
		var bob := absf(cos(p)) * 0.55
		hip.z += bob
		chest.z += bob
	elif aiming and kind != "engineer":
		fl = Vector3(1.4, -1.4, 0)    # braced: left foot forward
		fr = Vector3(-1.2, 1.6, 0)
		hip.z -= 0.5
		chest.z -= 0.4
	else:
		hip.y += _shift * 0.4          # weight shift while standing
		chest.y += _shift * 0.25

	var lean := 0.0
	if walking:
		lean = 1.1 * speed_frac
	elif aiming:
		lean = 0.7
	chest.x += lean

	# Recoil pushes the upper body back for a moment.
	var kick := 0.0
	if kind == "rifle":
		kick = exp(-fire_t * 28.0) * 1.2
	elif kind == "rocket":
		kick = exp(-fire_t * 12.0) * 1.8
	chest.x -= kick

	j.foot_l = fl
	j.foot_r = fr
	j.hip = hip
	j.chest = chest
	j.knee_l = _knee(Vector3(hip.x, hip.y - 1.1, hip.z), fl)
	j.knee_r = _knee(Vector3(hip.x, hip.y + 1.1, hip.z), fr)
	j.hip_l = Vector3(hip.x, hip.y - 1.1, hip.z)
	j.hip_r = Vector3(hip.x, hip.y + 1.1, hip.z)
	var sh_l := Vector3(chest.x, chest.y - 2.3, chest.z)
	var sh_r := Vector3(chest.x, chest.y + 2.3, chest.z)
	j.sh_l = sh_l
	j.sh_r = sh_r
	j.head = Vector3(chest.x + lean * 0.4, chest.y, HEAD_H + breathe + (hip.z - HIP_H))
	j.look = _look

	# Arms and weapon.
	var hl: Vector3
	var hr: Vector3
	var w0 := Vector3.ZERO       # weapon back end
	var w1 := Vector3.ZERO       # weapon muzzle
	match kind:
		"rifle", "grenadier":
			if aiming and kind == "rifle":
				w0 = Vector3(chest.x - 0.3 - kick, sh_r.y - 0.4, chest.z - 0.6)
				w1 = w0 + Vector3(8.5, -0.6, 0.1)
				hr = w0 + Vector3(1.6, -0.1, -0.4)
				hl = w0 + Vector3(4.8, -0.4, -0.3)
			elif walking:
				# port arms: rifle across the chest, swaying with the stride
				var sway := sin(p) * 0.3
				w0 = Vector3(chest.x - 0.8, sh_r.y - 0.2, chest.z - 2.6 + sway)
				w1 = w0 + Vector3(7.6, -1.0, -2.2)
				hr = w0.lerp(w1, 0.18)
				hl = w0.lerp(w1, 0.55)
			else:
				# at ease: rifle held low, muzzle forward and down
				w0 = Vector3(chest.x - 0.6, sh_r.y + 0.2, chest.z - 5.0)
				w1 = w0 + Vector3(6.8, -1.2, -2.6)
				hr = w0.lerp(w1, 0.2)
				hl = w0.lerp(w1, 0.6)
			if kind == "grenadier":
				w1 = w0.lerp(w1, 0.8)   # a shorter carbine
				if throw_t < 0.5:
					# throw: wind the right arm back and up, then whip it over and forward
					var u := throw_t / 0.5
					var ang: float
					if u < 0.45:
						ang = lerp(-1.2, 2.6, u / 0.45)
					else:
						ang = lerp(2.6, -0.4, clamp((u - 0.45) / 0.3, 0.0, 1.0))
					hr = sh_r + Vector3(cos(ang) * 5.2, 0.6, sin(ang) * 5.2)
					hl = sh_l + Vector3(4.0, 0.3, -1.5)
					w0 = Vector3(chest.x - 1.0, sh_l.y - 0.2, chest.z - 5.5)   # carbine slung low
					w1 = w0 + Vector3(4.5, -0.8, -2.0)
		"rocket":
			if aiming:
				w0 = Vector3(chest.x - 4.0 - kick, sh_r.y - 0.6, chest.z + 1.2)
				w1 = w0 + Vector3(10.0, -0.2, 0.0)
				hr = w0 + Vector3(5.2, 0.0, -1.3)
				hl = w0 + Vector3(7.8, -0.4, -1.2)
			else:
				# launcher carried on the shoulder, angled up a little
				var sway := sin(p) * 0.3 if walking else 0.0
				w0 = Vector3(chest.x - 3.8, sh_r.y + 0.3, chest.z + 0.2 + sway)
				w1 = Vector3(chest.x + 5.0, sh_r.y - 0.4, chest.z + 2.4 + sway)
				hr = w0.lerp(w1, 0.45) + Vector3(0, 0, -1.0)
				var swing := sin(p) * 2.0 * speed_frac if walking else 0.0
				hl = sh_l + Vector3(swing, -0.3, -5.0)
		"engineer":
			var swing := sin(p) * 2.6 * speed_frac if walking else 0.0
			hl = sh_l + Vector3(swing, -0.4, -5.2)
			hr = sh_r + Vector3(-swing, 0.4, -5.2)
			w0 = hr + Vector3(-1.2, 0.6, -0.4)   # toolbox
			w1 = hr + Vector3(1.2, 0.6, -0.4)
	j.hand_l = hl
	j.hand_r = hr
	j.elbow_l = _elbow(sh_l, hl, -1.0)
	j.elbow_r = _elbow(sh_r, hr, 1.0)
	j.w0 = w0
	j.w1 = w1
	return j

func _knee(hip: Vector3, foot: Vector3) -> Vector3:
	var m := (hip + foot) * 0.5
	var bend := 0.9 + foot.z * 0.6
	return Vector3(m.x + bend, m.y, m.z + 0.2)

func _elbow(sh: Vector3, hand: Vector3, side: float) -> Vector3:
	var m := (sh + hand) * 0.5
	return Vector3(m.x - 0.6, m.y + side * 0.9, m.z - 0.6)

# ---------------------------------------------------------------- death transform

func _ease_out(u: float) -> float:
	u = clamp(u, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 3.0)

## A falling body tips over with a small bounce at the end.
func _fall(u: float) -> float:
	u = clamp(u, 0.0, 1.0)
	if u < 0.8:
		var v := u / 0.8
		return v * v
	var w := (u - 0.8) / 0.2
	return 1.0 - sin(w * PI) * 0.06

## Returns [pitch, roll, slide_a, lift_z, sink] for the current death time.
func _death_params() -> Array:
	var t := death_t
	match death_kind:
		Death.FALL_BACK:
			var u := _fall(t / 0.6)
			return [-PI * 0.5 * u, 0.0, -1.5 * _ease_out(t / 0.6), 0.0, 0.0]
		Death.FALL_FORWARD:
			var u := _fall((t - 0.1) / 0.55)
			return [PI * 0.5 * u, 0.0, 2.5 * _ease_out(t / 0.6), 0.0, 0.0]
		Death.CRUMPLE:
			var sink := _ease_out(t / 0.35) * 4.0
			var u := _fall((t - 0.3) / 0.5)
			return [0.25 * u, PI * 0.5 * u, 0.0, 0.0, sink]
		_:
			# BLOWN: thrown back through the air, one flip, lands on the back
			var u: float = clamp(t / 0.75, 0.0, 1.0)
			var pitch = lerp(0.0, -PI * 0.5 - TAU, _ease_out(u))
			return [pitch, 0.0, -14.0 * _ease_out(u), 11.0 * sin(u * PI), 0.0]

func _xf(v: Vector3, dp: Array) -> Vector3:
	if anim != Anim.DIE:
		return v
	var sink: float = dp[4]
	if sink > 0.0 and v.z > 2.0:
		v.z = max(1.0, v.z - sink * min(1.0, (v.z - 2.0) / 5.0))
	var pitch: float = dp[0]
	if pitch != 0.0:
		var c := cos(pitch)
		var s := sin(pitch)
		v = Vector3(v.x * c + v.z * s, v.y, -v.x * s + v.z * c)
	var roll: float = dp[1]
	if roll != 0.0:
		var c2 := cos(roll)
		var s2 := sin(roll)
		v = Vector3(v.x, v.y * c2 + v.z * s2, -v.y * s2 + v.z * c2)
	v.x += dp[2]
	v.z = max(v.z, 0.2) + dp[3]
	return v

## The posed joints in map space for the 3D view: Vector3(east px, up px, south px) from the soldier's feet.
func world_joints() -> Dictionary:
	var fw := Vector2(cos(facing), sin(facing))
	var sd := Vector2(-fw.y, fw.x)
	var dp := _death_params() if anim == Anim.DIE else []
	var j := _pose()
	var out := {}
	for k in j.keys():
		if j[k] is Vector3:
			var v := _xf(j[k], dp)
			var g := fw * v.x + sd * v.y
			out[k] = Vector3(g.x, v.z, g.y)
	return out

# ---------------------------------------------------------------- drawing

var _fw := Vector2.RIGHT
var _sd := Vector2.DOWN

func _proj(v: Vector3) -> Vector2:
	var w := _fw * v.x + _sd * v.y
	return Vector2(w.x, w.y * SQUASH - v.z)

func _depth(v: Vector3) -> float:
	return (_fw * v.x + _sd * v.y).y

func _draw() -> void:
	_fw = Vector2(cos(facing), sin(facing))
	_sd = Vector2(-_fw.y, _fw.x)
	var dying := anim == Anim.DIE
	var dp := _death_params() if dying else []
	var j := _pose()
	for k in j.keys():
		if j[k] is Vector3:
			j[k] = _xf(j[k], dp)

	# shadow and selection ring
	var lift := 0.0
	if dying and death_kind == Death.BLOWN:
		lift = dp[3]
	var sh_scale := 1.0 - lift * 0.04
	var shadow_c := Color(0, 0, 0, 0.28 * fade)
	var sh_at := Vector2.ZERO
	if dying:
		var mid: Vector3 = (j.hip + j.chest) * 0.5   # under the middle of the fallen body
		sh_at = _proj(Vector3(mid.x, mid.y, 0))
	draw_set_transform(sh_at, 0, Vector2(1, 0.45) * sh_scale)
	draw_circle(Vector2.ZERO, 4.0 if not dying else 7.0, shadow_c)
	draw_set_transform(Vector2.ZERO)
	if not dying:
		# long shadow from the low sun, toward the lower right
		var sdir := Data.SHADOW_DIR
		var tipp := sdir * HEAD_H
		var nrm := sdir.orthogonal().normalized()
		draw_colored_polygon(PackedVector2Array([nrm * 2.6, tipp + nrm * 1.8, tipp + sdir.normalized() * 1.6, tipp - nrm * 1.8, -nrm * 2.6]), Color(0, 0, 0, 0.2 * fade))
	if selected and not dying:
		_draw_ellipse(Vector2.ZERO, 8.0, 3.6, Color(0.85, 0.9, 0.7, 0.85))

	var uni: Color = _cols.uniform.lerp(_cols.team, 0.05)
	var trou: Color = _cols.trousers.darkened(0.25)
	var team: Color = _cols.team
	var helm: Color = _cols.helmet
	var skin := Color(0.86, 0.69, 0.55)
	var boot := Color(0.16, 0.14, 0.12)
	var metal := Color(0.17, 0.17, 0.18)
	var a := fade
	uni.a = a; trou.a = a; team.a = a; helm.a = a; skin.a = a; boot.a = a; metal.a = a

	var parts := []
	parts.append([_depth(j.foot_l) - 0.5, func(): _limb([j.hip_l, j.knee_l, j.foot_l], trou, 2.2); _dot(j.foot_l, 1.2, boot)])
	parts.append([_depth(j.foot_r) - 0.5, func(): _limb([j.hip_r, j.knee_r, j.foot_r], trou, 2.2); _dot(j.foot_r, 1.2, boot)])
	parts.append([_depth(j.chest), func(): _torso(j, uni, team)])
	parts.append([_depth(j.sh_l) + 0.3, func(): _limb([j.sh_l, j.elbow_l, j.hand_l], uni.darkened(0.08), 1.7); _dot(j.hand_l, 0.9, skin)])
	parts.append([_depth(j.sh_r) + 0.3, func(): _limb([j.sh_r, j.elbow_r, j.hand_r], uni.darkened(0.08), 1.7); _dot(j.hand_r, 0.9, skin)])
	parts.append([_depth(j.head) + 0.2, func(): _head(j, skin, helm, team)])
	if j.w0 != j.w1:
		parts.append([max(_depth(j.w0), _depth(j.w1)) + 0.6, func(): _weapon(j, metal)])
	parts.sort_custom(func(x, y): return x[0] < y[0])
	for part in parts:
		part[1].call()

	# muzzle flash and grenade in hand
	if not dying and kind == "rifle" and fire_t < 0.06:
		var m := _proj(j.w1)
		var dirv := (_proj(j.w1) - _proj(j.w0)).normalized()
		_flash(m + dirv * 1.0, dirv, 0.7)
	if not dying and kind == "rocket" and fire_t < 0.09:
		var m2 := _proj(j.w1)
		var d2 := (_proj(j.w1) - _proj(j.w0)).normalized()
		_flash(m2 + d2 * 1.0, d2, 0.9)
		_flash(_proj(j.w0) - d2 * 1.0, -d2, 0.7)   # backblast
	if not dying and kind == "grenadier" and throw_t < 0.3:
		_dot(j.hand_r, 1.2, Color(0.25, 0.3, 0.2, a))

	if not dying and (selected or hp_frac < 1.0):
		var y := -HEAD_H - 6.0
		draw_rect(Rect2(-7, y, 14, 2.2), Color(0, 0, 0, 0.7))
		var c := Color(0.3, 0.9, 0.3) if hp_frac > 0.5 else (Color(0.95, 0.8, 0.2) if hp_frac > 0.25 else Color(0.95, 0.25, 0.2))
		draw_rect(Rect2(-6.6, y + 0.4, 13.2 * hp_frac, 1.4), c)

func _limb(pts: Array, col: Color, width: float) -> void:
	var p := PackedVector2Array()
	for v in pts:
		p.append(_proj(v))
	draw_polyline(p, col.darkened(0.35), width + 0.9, true)
	draw_polyline(p, col, width, true)

func _dot(v: Vector3, r: float, col: Color) -> void:
	draw_circle(_proj(v), r, col)

func _torso(j: Dictionary, uni: Color, team: Color) -> void:
	var hip := _proj(j.hip)
	var ch := _proj(j.chest)
	var sl := _proj(j.sh_l)
	var sr := _proj(j.sh_r)
	var hl := _proj(j.hip_l)
	var hr := _proj(j.hip_r)
	var poly := PackedVector2Array([hl, hr, sr + (sr - sl) * 0.05, sl + (sl - sr) * 0.05])
	draw_colored_polygon(poly, uni)
	draw_polyline(PackedVector2Array([hl, sl, sr, hr, hl]), uni.darkened(0.4), 0.7, true)
	# belt and webbing
	draw_line(hl.lerp(sl, 0.15), hr.lerp(sr, 0.15), Color(0.2, 0.17, 0.12, uni.a), 1.0, true)
	draw_line(sl.lerp(hr, 0.1), sl.lerp(hr, 0.9), Color(0.25, 0.22, 0.15, uni.a * 0.8), 0.6, true)
	# team colour on the shoulders
	draw_circle(sl.lerp(hl, 0.2), 1.1, team)
	draw_circle(sr.lerp(hr, 0.2), 1.1, team)
	# light from the upper left: shade the far half
	draw_colored_polygon(PackedVector2Array([hip, ch, sr, hr]) if sr.x > sl.x else PackedVector2Array([hip, ch, sl, hl]), Color(0, 0, 0, 0.18 * uni.a))
	if kind == "rocket":
		draw_circle(ch.lerp(hip, 0.4), 1.4, Color(0.3, 0.3, 0.24, uni.a))   # spare rocket pack

func _head(j: Dictionary, skin: Color, helm: Color, team: Color) -> void:
	var h := _proj(j.head)
	var look: float = j.look
	var face := Vector2(cos(facing + look), sin(facing + look))
	draw_circle(h, 2.45, skin.darkened(0.3))
	draw_circle(h, 2.2, skin)
	# helmet: a dome offset slightly backward, brim toward the face
	var back := -face * 0.35
	if faction == "soviets":
		draw_circle(h + back + Vector2(0, -0.8), 2.7, helm.darkened(0.35))
		draw_circle(h + back + Vector2(-0.2, -1.0), 2.45, helm)
		draw_line(h + back + Vector2(-2.4, 0.1), h + back + Vector2(2.4, 0.1), helm.darkened(0.3), 0.9, true)
		draw_circle(h + back + Vector2(-0.8, -1.7), 0.8, helm.lightened(0.15))
	else:
		draw_circle(h + back + Vector2(0, -0.8), 2.75, helm.darkened(0.35))
		draw_circle(h + back + Vector2(-0.2, -1.0), 2.5, helm)
		draw_circle(h + back + Vector2(-0.8, -1.7), 0.9, helm.lightened(0.2))   # highlight
	# face (eyes) when looking toward the camera
	if face.y > 0.1:
		var e := h + Vector2(face.x * 1.1, face.y * 0.6 + 0.3)
		draw_circle(e + Vector2(-0.55, 0), 0.25, Color(0.1, 0.1, 0.1, skin.a))
		draw_circle(e + Vector2(0.55, 0), 0.25, Color(0.1, 0.1, 0.1, skin.a))

func _weapon(j: Dictionary, metal: Color) -> void:
	var a := _proj(j.w0)
	var b := _proj(j.w1)
	match kind:
		"rocket":
			var tube := Color(0.32, 0.36, 0.26, metal.a) if faction == "allies" else Color(0.36, 0.38, 0.22, metal.a)
			var tube2 := Color(0.24, 0.25, 0.22, metal.a)
			draw_line(a, b, Color(0.08, 0.08, 0.08, metal.a), 2.3, true)
			draw_line(a, b, tube2 if faction == "allies" else tube, 1.5, true)
			if anim != Anim.AIM or fire_t > 1.2:
				draw_circle(b, 1.1, Color(0.4, 0.38, 0.3, metal.a))   # warhead loaded
		"engineer":
			draw_line(a, b, Color(0.7, 0.15, 0.1, metal.a), 2.4, true)   # red toolbox
		_:
			var stock := Color(0.38, 0.26, 0.15, metal.a)
			draw_line(a, a.lerp(b, 0.35), stock, 1.6, true)
			draw_line(a.lerp(b, 0.3), b, metal, 1.1, true)

func _flash(p: Vector2, d: Vector2, s: float) -> void:
	var n := Vector2(-d.y, d.x)
	var pts := PackedVector2Array([p - n * 1.2 * s, p + d * 4.5 * s, p + n * 1.2 * s])
	draw_colored_polygon(pts, Color(1.0, 0.85, 0.35, 0.95))
	draw_circle(p, 1.4 * s, Color(1.0, 0.97, 0.75))

func _draw_ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 25:
		var ang := TAU * i / 24.0
		pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
	draw_polyline(pts, col, 1.0, true)
