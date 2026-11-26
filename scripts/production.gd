extends Node
## The player's build queues, Red Alert style: one structure at a time (built, then placed), and an
## infantry queue at the Barracks. Costs are paid as the bar fills; low power halves the speed.

var side := 0
var struct_type := ""
var struct_progress := 0.0
var struct_ready := false
var inf_queue: Array[String] = []
var inf_progress := 0.0

func _process(dt: float) -> void:
	if Game.over:
		return
	var s: Dictionary = Game.sides[side]
	s.credits += Game.count_refineries(side) * 6.0 * dt   # stand-in income until ore trucks come with vehicles
	var spd := 0.5 if Game.low_power(side) else 1.0
	if struct_type != "" and not struct_ready:
		if not Game.has_building(side, "cy"):
			return
		struct_progress = _advance(struct_progress, Data.STRUCTURES[struct_type].cost, dt * spd)
		if struct_progress >= 1.0:
			struct_ready = true
	if not inf_queue.is_empty():
		var bar := _barracks()
		if bar == null:
			return
		var type := inf_queue[0]
		inf_progress = _advance(inf_progress, Data.INFANTRY[type].cost, dt * spd)
		if inf_progress >= 1.0:
			inf_progress = 0.0
			inf_queue.pop_front()
			var u = Game.spawn_infantry(side, type, bar.exit_point())
			var spot: Vector2 = bar.exit_point() + Vector2(randf_range(-24, 24), randf_range(24, 48))
			u.order_move(spot)

func _advance(progress: float, cost: float, dt: float) -> float:
	var dp: float = min(dt / Data.build_time(cost), 1.0 - progress)
	var pay := dp * cost
	var s: Dictionary = Game.sides[side]
	if s.credits < pay:
		return progress
	s.credits -= pay
	return progress + dp

func _barracks() -> Node2D:
	for b in Game.buildings:
		if b.side == side and b.type == "barracks" and b.built >= 1.0:
			return b
	return null

func start_structure(type: String) -> void:
	if struct_type == "":
		struct_type = type
		struct_progress = 0.0
		struct_ready = false

func cancel_structure() -> void:
	# refund what was paid
	if struct_type != "":
		Game.sides[side].credits += Data.STRUCTURES[struct_type].cost * struct_progress
	struct_type = ""
	struct_progress = 0.0
	struct_ready = false

func placed() -> void:
	struct_type = ""
	struct_progress = 0.0
	struct_ready = false

func queue_infantry(type: String) -> void:
	if inf_queue.size() < 10:
		inf_queue.append(type)

func count_queued(type: String) -> int:
	return inf_queue.count(type)
