extends Node
## A very small computer opponent for testing: trains a mix of infantry at its Barracks and
## sends them at your base in squads. The real AI (src/ai.js) gets ported later.

var side := 1
var train_t := 8.0
var squad := []
var mix := ["rifle", "rifle", "grenadier", "rifle", "rocket"]
var n := 0

func _process(dt: float) -> void:
	if Game.over:
		return
	var s: Dictionary = Game.sides[side]
	s.credits += Game.count_refineries(side) * 6.0 * dt   # stand-in income until ore trucks
	train_t -= dt
	if train_t <= 0:
		train_t = 9.0
		var bar: Node2D = null
		for b in Game.buildings:
			if b.side == side and b.type == "barracks" and b.built >= 1.0:
				bar = b
		var type: String = mix[n % mix.size()]
		if bar != null and s.credits >= Data.INFANTRY[type].cost:
			s.credits -= Data.INFANTRY[type].cost
			n += 1
			var u = Game.spawn_infantry(side, type, bar.exit_point())
			u.order_move(bar.exit_point() + Vector2(randf_range(-40, 40), randf_range(20, 60)))
			squad.append(u)
	squad = squad.filter(func(u): return Game.is_alive(u))
	if squad.size() >= 5:
		var goal := Vector2.ZERO
		for b in Game.buildings:
			if b.side != side:
				goal = b.center()
				break
		if goal != Vector2.ZERO:
			for u in squad:
				u.order_amove(goal + Vector2(randf_range(-30, 30), randf_range(-30, 30)))
		squad.clear()
