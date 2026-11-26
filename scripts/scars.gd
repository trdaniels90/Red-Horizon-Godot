extends Node2D
## Marks left on the ground: shell craters and scorch from every explosion, kept for the whole battle
## (the oldest go once there are too many). Only paint; nothing here affects the rules.

const MAX := 220
var marks := []    # [pos, size, seed, old]

func _ready() -> void:
	add_to_group("scars")

func add(p: Vector2, s: float, old := false) -> void:
	marks.append([p, s, randi(), old])
	if get_parent().has_method("paint_crater"):
		get_parent().paint_crater(p, s, old)
	if marks.size() > MAX:
		marks.pop_front()
	queue_redraw()

func _draw() -> void:
	var r := RandomNumberGenerator.new()
	for m in marks:
		var p: Vector2 = m[0]
		var s: float = m[1]
		r.seed = m[2]
		var rad := 7.0 * s
		draw_set_transform(p, 0.0, Vector2(1.0, 0.8))
		if not m[3]:
			draw_circle(Vector2.ZERO, rad * 1.9, Color(0.08, 0.07, 0.05, 0.28))    # fresh scorch
		# thrown-up earth around the rim
		for k in 10:
			var ang := r.randf() * TAU
			var d := rad * r.randf_range(1.0, 1.6)
			draw_circle(Vector2(cos(ang), sin(ang)) * d, r.randf_range(0.8, 1.8) * s, Color(0.36, 0.29, 0.2, 0.8))
		draw_circle(Vector2.ZERO, rad * 1.15, Color(0.40, 0.33, 0.23, 0.85))     # rim, lit
		draw_circle(Vector2(0.8, 0.8) * s, rad, Color(0.17, 0.13, 0.09, 0.95))   # bowl in shade (upper left wall)
		draw_circle(Vector2(1.6, 1.6) * s, rad * 0.65, Color(0.27, 0.21, 0.15)) # floor, lit lower right
		if m[3]:
			draw_circle(Vector2(1.2, 1.4) * s, rad * 0.45, Color(0.24, 0.27, 0.26, 0.9))   # old crater: rainwater
			draw_circle(Vector2(0.6, 0.9) * s, rad * 0.18, Color(0.45, 0.47, 0.45, 0.6))
		draw_set_transform(Vector2.ZERO)
