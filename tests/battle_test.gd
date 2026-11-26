extends SceneTree
## Headless play-through: builds a Power Plant, Barracks and Refinery, trains infantry, fights the
## computer, and prints what happened. Run:
##   godot --headless --path godot --fixed-fps 30 -s res://tests/battle_test.gd

var main: Node
var f := 0
var step := 0
var order := ["power", "barracks", "refinery"]
var game: Node

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	game = root.get_node("Game")

func _try_place(type: String) -> bool:
	var cy: Node2D = null
	for b in game.buildings:
		if b.side == 0 and b.type == "cy":
			cy = b
	for r in range(1, 6):
		for dy in range(-r - 2, r + 3):
			for dx in range(-r - 2, r + 4):
				var c: Vector2i = cy.cell + Vector2i(dx, dy)
				if game.can_place(0, type, c):
					game.place_building(0, type, c)
					return true
	return false

func _process(_dt: float) -> bool:
	f += 1
	if f == 2:
		game.sides[0].credits = 20000.0
	var prod = main.prod
	if step < order.size():
		if prod.struct_type == "":
			prod.start_structure(order[step])
		elif prod.struct_ready:
			if _try_place(order[step]):
				prod.placed()
				print("placed ", order[step], " at frame ", f)
				step += 1
			else:
				print("could not place ", order[step])
				return true
	elif step == order.size() and game.has_building(0, "barracks"):
		for t in ["rifle", "rifle", "rifle", "rocket", "rifle", "engineer", "rocket", "rifle"]:
			prod.queue_infantry(t)
		step += 1
	if f == 30 * 150:
		var mine = game.units.filter(func(u): return u.side == 0)
		print("t=150s units: mine=%d enemy=%d power=%d/%d credits=%d" % [mine.size(), game.units.size() - mine.size(), game.sides[0].power_used, game.sides[0].power_made, game.sides[0].credits])
		for u in mine:
			u.order_amove(Vector2(41, 8) * 32)
	if f % (30 * 30) == 0:
		var dead := 0
		for n in game.world.get_children():
			if n.get("dead") == true:
				dead += 1
		print("t=%ds units=%d bodies=%d buildings=%d" % [f / 30, game.units.size(), dead, game.buildings.size()])
	if game.over or f > 30 * 480:
		print("over=", game.over, " winner=", game.winner, " at t=", f / 30, "s; buildings left: ", game.buildings.map(func(b): return "%s/%d" % [b.type, b.side]))
		return true
	return false
