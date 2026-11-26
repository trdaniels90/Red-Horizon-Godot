extends Node2D
## One infantry unit: orders, movement, targeting and firing. The look and the animations live in
## soldier_rig.gd; this script only tells the rig what is happening (walking, aiming, firing, dying).

const TURN_RATE := 9.0          # radians per second
const Rig := preload("res://scripts/soldier_rig.gd")

var type := "rifle"
var side := 0
var def: Dictionary
var hp := 50.0
var dead := false
var selected := false:
	set(v):
		selected = v
		if rig: rig.selected = v

var rig: Node2D
var order := "idle"             # idle, move, attack, amove (attack-move)
var target = null
var forced := false             # the target was ordered, so chase it
var goal := Vector2.ZERO
var path := PackedVector2Array()
var repath_t := 0.0
var scan_t := 0.0
var cooldown := 0.0
var burst_left := 0
var burst_t := 0.0
var throw_wait := -1.0
var dead_t := 0.0
var speed := 0.0
var range_px := 0.0

func setup(t: String, s: int) -> void:
	type = t
	side = s
	def = Data.INFANTRY[t]
	hp = def.hp
	speed = def.speed * Data.SCALE
	if def.has("weapon"):
		range_px = def.weapon.range * Data.SCALE
	rig = Rig.new()
	rig.kind = t
	rig.set_faction(Game.faction(s))
	add_child(rig)
	rig.facing = PI * 0.5
	cooldown = randf() * 0.5

func armor_class() -> String:
	return "inf"

func center() -> Vector2:
	return position + Vector2(0, -10)

# ------------------------------------------------------------------ orders

func order_move(to: Vector2) -> void:
	order = "move"
	target = null
	goal = to
	path = Game.find_path(position, to)

func order_attack(t: Node2D) -> void:
	if not def.has("weapon"):
		order_move(t.position)
		return
	order = "attack"
	target = t
	forced = true
	path = PackedVector2Array()
	repath_t = 0.0

func order_amove(to: Vector2) -> void:
	order = "amove"
	goal = to
	target = null
	path = Game.find_path(position, to)

# ------------------------------------------------------------------ update

func _process(dt: float) -> void:
	if dead:
		dead_t += dt
		if dead_t > 7.0:
			rig.fade = clamp(1.0 - (dead_t - 7.0) / 2.0, 0.0, 1.0)
			if dead_t > 9.0:
				queue_free()
		return
	if Game.over:
		rig.anim = Rig.Anim.IDLE
		return
	cooldown -= dt
	scan_t -= dt
	var moved := 0.0

	match order:
		"idle":
			_acquire(range_px)
			if target != null:
				order = "attack"
				forced = false
		"move":
			moved = _follow(dt)
			if path.is_empty():
				order = "idle"
		"amove":
			_acquire(def.sight * Data.CELL)
			if target != null:
				order = "attack"
				forced = false
			else:
				moved = _follow(dt)
				if path.is_empty():
					order = "idle"
		"attack":
			moved = _attack(dt)

	_burst(dt)
	_separate(dt)
	rig.hp_frac = hp / def.hp
	if moved > 0.01:
		rig.anim = Rig.Anim.WALK
		rig.speed_frac = clamp(moved / (speed * dt), 0.0, 1.0)
		rig.advance_walk(moved)
	elif order == "attack" and target != null and Game.is_alive(target) and _in_range(target):
		rig.anim = Rig.Anim.AIM
	else:
		rig.anim = Rig.Anim.IDLE

func _acquire(reach: float) -> void:
	if range_px <= 0 or scan_t > 0:
		return
	scan_t = 0.35 + randf() * 0.1
	target = Game.nearest_enemy(side, position, reach)

func _in_range(t: Node2D) -> bool:
	return Game.distance_to_target(position, t) <= range_px

func _attack(dt: float) -> float:
	if not Game.is_alive(target):
		target = null
		order = "amove" if goal != Vector2.ZERO and not forced and position.distance_to(goal) > Data.CELL else "idle"
		if order == "amove":
			path = Game.find_path(position, goal)
		return 0.0
	if _in_range(target):
		path = PackedVector2Array()
		var want := (Game.aim_point(target) - position).angle()
		var off := _turn_toward(want, dt)
		if absf(off) < 0.25 and cooldown <= 0 and burst_left == 0:
			_start_shot()
		return 0.0
	# Out of range: a target we picked ourselves is dropped once it leaves sight; an ordered one is chased.
	if not forced and Game.distance_to_target(position, target) > def.sight * Data.CELL:
		target = null
		order = "idle"
		return 0.0
	repath_t -= dt
	if path.is_empty() or repath_t <= 0:
		repath_t = 1.0
		path = Game.find_path(position, target.position)
	return _follow(dt)

func _turn_toward(want: float, dt: float) -> float:
	var off := wrapf(want - rig.facing, -PI, PI)
	rig.facing = wrapf(rig.facing + clamp(off, -TURN_RATE * dt, TURN_RATE * dt), -PI, PI)
	return wrapf(want - rig.facing, -PI, PI)

func _follow(dt: float) -> float:
	if path.is_empty():
		return 0.0
	var next := path[0]
	var to := next - position
	var d := to.length()
	var off := _turn_toward(to.angle(), dt)
	# slow down for sharp turns so the feet keep up with the body
	var step: float = min(d, speed * dt * clamp(1.0 - absf(off) / PI, 0.25, 1.0))
	if d > 0.001:
		position += to / d * step
	if d - step < 2.0:
		path.remove_at(0)
	return step

## Keep a little room between soldiers so a squad does not stand inside itself.
func _separate(dt: float) -> void:
	var push := Vector2.ZERO
	for u in Game.units:
		if u == self:
			continue
		var d = position - u.position
		var l = d.length()
		if l < 9.0:
			if l < 0.01:
				d = Vector2.RIGHT.rotated(randf() * TAU)
				l = 0.01
			push += d / l * (9.0 - l)
	if push != Vector2.ZERO:
		var np := position + push * dt * 4.0
		if Game.is_free(Game.cell_of(np)):
			position = np

func _start_shot() -> void:
	var w: Dictionary = def.weapon
	cooldown = w.rof
	if w.proj == "grenade":
		rig.throw()
		throw_wait = 0.26        # the grenade leaves the hand part way through the throw
		burst_left = 1
		burst_t = throw_wait
	else:
		burst_left = w.get("burst", 1)
		burst_t = 0.0

func _burst(dt: float) -> void:
	if burst_left <= 0:
		return
	burst_t -= dt
	if burst_t > 0:
		return
	if not Game.is_alive(target):
		burst_left = 0
		return
	var w: Dictionary = def.weapon
	burst_left -= 1
	burst_t = w.get("gap", 0.1)
	rig.shoot()
	var f := Vector2(cos(rig.facing), sin(rig.facing))
	var muzzle := position + Vector2(f.x * 9.0, f.y * 9.0 * 0.62 - 12.0)
	Game.fire_weapon(self, target, w, muzzle)

func take_damage(amount: float, wh: String) -> void:
	if dead:
		return
	hp -= amount
	if hp <= 0:
		_die(wh)

func _die(wh: String) -> void:
	dead = true
	selected = false
	z_index = -1          # bodies lie under the living
	var k: int
	if wh == "GR" or wh == "AT":
		k = Rig.Death.BLOWN if randf() < 0.7 else Rig.Death.FALL_BACK
	else:
		k = [Rig.Death.FALL_BACK, Rig.Death.CRUMPLE, Rig.Death.FALL_FORWARD][randi() % 3]
	rig.die(k)
	Game.remove_unit(self)
