extends Node
## Game state shared by every script: the two sides, the map grid, pathfinding, combat.
## Side 0 is the player (Allies), side 1 the computer (Soviets). Single player only for now;
## see plans/godot-port.md for how online play will slot in (a host-run simulation, orders over the net).

const C := Data.CELL

var map_w := 48
var map_h := 48
var blocked := PackedByteArray()     # 1 = tree/rock, 2 = structure
var ore := PackedByteArray()         # ore amount per cell (drawn only until ore trucks arrive with vehicles)
var astar := AStarGrid2D.new()

var sides := []                      # [{faction, credits, power_made, power_used}]
var units := []                      # living Infantry
var buildings := []                  # living Building
var world: Node2D                    # y-sorted container for units and buildings
var effects: Node2D
var over := false
var winner := -1

signal message(text: String)

func new_game(entities: Node2D, fx: Node2D) -> void:
	world = entities
	effects = fx
	over = false
	winner = -1
	units.clear()
	buildings.clear()
	sides = [
		{"faction": "allies", "credits": 5000.0, "power_made": 0, "power_used": 0},
		{"faction": "soviets", "credits": 3000.0, "power_made": 0, "power_used": 0},
	]
	blocked.resize(map_w * map_h)
	blocked.fill(0)
	ore.resize(map_w * map_h)
	ore.fill(0)
	astar.region = Rect2i(0, 0, map_w, map_h)
	astar.cell_size = Vector2(C, C)
	astar.offset = Vector2(C, C) * 0.5
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()

func idx(c: Vector2i) -> int:
	return c.y * map_w + c.x

func in_map(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < map_w and c.y < map_h

func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / C), floori(p.y / C))

func cell_center(c: Vector2i) -> Vector2:
	return Vector2(c) * C + Vector2(C, C) * 0.5

func is_free(c: Vector2i) -> bool:
	return in_map(c) and blocked[idx(c)] == 0

func set_blocked(c: Vector2i, v: int) -> void:
	blocked[idx(c)] = v
	astar.set_point_solid(c, v != 0)

## Nearest free cell to c (spiral search).
func nearest_free(c: Vector2i) -> Vector2i:
	if is_free(c):
		return c
	for r in range(1, 12):
		var best := Vector2i(-1, -1)
		var bd := INF
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if is_free(n):
					var d := Vector2(dx, dy).length()
					if d < bd:
						bd = d
						best = n
		if best.x >= 0:
			return best
	return c

func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := nearest_free(cell_of(from))
	var b := nearest_free(cell_of(to))
	if a == b:
		return PackedVector2Array([to if is_free(cell_of(to)) else cell_center(b)])
	var pts := astar.get_point_path(a, b)
	if pts.size() > 0:
		pts.remove_at(0)
		if is_free(cell_of(to)) and pts.size() > 0:
			pts[pts.size() - 1] = to
	return pts

# ------------------------------------------------------------------ sides and power

func faction(side: int) -> String:
	return sides[side].faction

func recompute_power(side: int) -> void:
	var made := 0
	var used := 0
	for b in buildings:
		if b.side == side and b.built >= 1.0:
			var pw: int = b.def.power
			if pw > 0:
				made += int(pw * b.health_frac())   # damaged plants make less (Red Alert rule)
			else:
				used -= pw
	sides[side].power_made = made
	sides[side].power_used = used

func low_power(side: int) -> bool:
	return sides[side].power_used > sides[side].power_made

func count_refineries(side: int) -> int:
	var n := 0
	for b in buildings:
		if b.side == side and b.type == "refinery" and b.built >= 1.0:
			n += 1
	return n

func has_building(side: int, type: String) -> bool:
	for b in buildings:
		if b.side == side and b.type == type and b.built >= 1.0:
			return true
	return false

func reqs_met(side: int, reqs: Array) -> bool:
	for r in reqs:
		if not has_building(side, r):
			return false
	return true

# ------------------------------------------------------------------ structures

func can_place(side: int, type: String, cell: Vector2i) -> bool:
	var d: Dictionary = Data.STRUCTURES[type]
	var near := false
	for y in d.h:
		for x in d.w:
			var c := cell + Vector2i(x, y)
			if not is_free(c):
				return false
	var r := Rect2i(cell, Vector2i(d.w, d.h))
	for u in units:
		if r.has_point(cell_of(u.position)):
			return false
	for b in buildings:
		if b.side != side:
			continue
		var br: Rect2i = b.rect().grow(Data.PLACE_REACH)
		if br.intersects(r):
			near = true
	return near

func place_building(side: int, type: String, cell: Vector2i, instant := false) -> Node2D:
	var b := preload("res://scripts/building.gd").new()
	b.setup(type, side, cell)
	if instant:
		b.built = 1.0
	world.add_child(b)
	buildings.append(b)
	var d: Dictionary = Data.STRUCTURES[type]
	for y in d.h:
		for x in d.w:
			set_blocked(cell + Vector2i(x, y), 2)
	recompute_power(side)
	return b

func remove_building(b: Node2D) -> void:
	buildings.erase(b)
	var r: Rect2i = b.rect()
	for y in r.size.y:
		for x in r.size.x:
			set_blocked(r.position + Vector2i(x, y), 0)
	recompute_power(b.side)
	check_win()

# ------------------------------------------------------------------ infantry

func spawn_infantry(side: int, type: String, pos: Vector2) -> Node2D:
	var u := preload("res://scripts/infantry.gd").new()
	u.setup(type, side)
	u.position = pos
	world.add_child(u)
	units.append(u)
	return u

func remove_unit(u: Node2D) -> void:
	units.erase(u)
	check_win()

## The nearest enemy (unit or structure) to pos within reach px, or null.
func nearest_enemy(side: int, pos: Vector2, reach: float) -> Node2D:
	var best: Node2D = null
	var bd := reach
	for u in units:
		if u.side != side:
			var d := pos.distance_to(u.position)
			if d < bd:
				bd = d
				best = u
	if best != null:
		return best
	for b in buildings:
		if b.side != side:
			var d2: float = b.distance_from(pos)
			if d2 < bd:
				bd = d2
				best = b
	return best

func is_alive(t) -> bool:
	return t != null and is_instance_valid(t) and not t.dead

func distance_to_target(pos: Vector2, t: Node2D) -> float:
	if t.has_method("distance_from"):
		return t.distance_from(pos)
	return pos.distance_to(t.position)

## Where to aim at a target (the middle of a structure, the chest of a soldier).
func aim_point(t: Node2D) -> Vector2:
	if t.has_method("center"):
		return t.center()
	return t.position + Vector2(0, -10)

# ------------------------------------------------------------------ combat

## A weapon goes off: bullets hit at once (with a tracer), rockets and grenades fly.
func fire_weapon(shooter: Node2D, target: Node2D, w: Dictionary, muzzle: Vector2) -> void:
	var to := aim_point(target)
	var fx := preload("res://scripts/fx.gd")
	match w.proj:
		"bullet":
			var miss := Vector2(randf_range(-3, 3), randf_range(-3, 3))
			effects.add_child(fx.make("tracer", muzzle, to + miss))
			effects.add_child(fx.make("puff", to + miss))
			hit(target, w, shooter.side, to)
		_:
			var p := preload("res://scripts/projectile.gd").new()
			p.setup(w, shooter.side, muzzle, target)
			effects.add_child(p)

## Damage a target, and with splash everything of the enemy's near the point.
func hit(target, w: Dictionary, from_side: int, at: Vector2) -> void:
	var wh: Dictionary = Data.WARHEADS[w.wh]
	if is_alive(target):
		target.take_damage(w.dmg * wh[target.armor_class()], w.wh)
	var splash: float = w.get("splash", 0) * Data.SCALE
	if splash > 0:
		for u in units.duplicate():
			if u != target and u.side != from_side and u.position.distance_to(at) < splash:
				u.take_damage(w.dmg * 0.5 * wh.inf, w.wh)

## Rockets and grenades landing.
func explode(at: Vector2, w: Dictionary, from_side: int, target) -> void:
	var fx := preload("res://scripts/fx.gd")
	effects.add_child(fx.make("explosion", at, Vector2.ZERO, 0.8 if w.proj == "rocket" else 1.0))
	var direct: Node2D = null
	if is_alive(target) and distance_to_target(at, target) < 14:
		direct = target
	hit(direct, w, from_side, at)

func check_win() -> void:
	if over:
		return
	for s in 2:
		var alive := false
		for b in buildings:
			if b.side == s:
				alive = true
				break
		if not alive:
			for u in units:
				if u.side == s:
					alive = true
					break
		if not alive:
			over = true
			winner = 1 - s
			message.emit("Mission accomplished" if winner == 0 else "Mission failed")
			return
