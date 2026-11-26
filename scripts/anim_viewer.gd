extends Node2D
## Animation test bench: every soldier type of both sides, in a ring of 8 facings, playing one
## animation. Tap the buttons to switch animation, speed and zoom. "Back" returns to the battle.

const Rig := preload("res://scripts/soldier_rig.gd")
var rigs := []
var anim := "walk"
var speed := 1.0
var t := 0.0
var cam: Camera2D
var label: Label

func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.33, 0.43, 0.22))
	var types := [["rifle", "allies"], ["rocket", "allies"], ["engineer", "allies"], ["rifle", "soviets"], ["grenadier", "soviets"], ["rocket", "soviets"]]
	for i in types.size():
		var centre := Vector2(160 + (i % 3) * 200, 150 + (i / 3) * 210)
		for k in 8:
			var r := Rig.new()
			r.kind = types[i][0]
			r.set_faction(types[i][1])
			r.facing = k * TAU / 8.0
			r.position = centre + Vector2(cos(r.facing), sin(r.facing) * 0.75) * 62.0
			add_child(r)
			rigs.append(r)
		var name_l := Label.new()
		name_l.text = "%s (%s)" % [Data.INFANTRY[types[i][0]].name, types[i][1]]
		name_l.position = centre + Vector2(-60, 92)
		add_child(name_l)
	cam = Camera2D.new()
	cam.position = Vector2(460, 300)
	cam.zoom = Vector2(1.3, 1.3)
	add_child(cam)
	cam.make_current()
	var ui := CanvasLayer.new()
	add_child(ui)
	var bar := HBoxContainer.new()
	bar.position = Vector2(10, 10)
	bar.add_theme_constant_override("separation", 6)
	ui.add_child(bar)
	for a in ["idle", "walk", "aim", "fire", "die", "blown"]:
		_btn(bar, a.capitalize(), func(): _set_anim(a))
	_btn(bar, "Slow", func(): speed = 0.25 if speed == 1.0 else 1.0)
	_btn(bar, "Zoom", func(): cam.zoom = Vector2(2.6, 2.6) if cam.zoom.x < 2 else Vector2(1.3, 1.3))
	_btn(bar, "Back", func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	label = Label.new()
	label.position = Vector2(12, 64)
	ui.add_child(label)
	var start := "walk"
	# for recording previews: godot ... res://scenes/anim_viewer.tscn -- anim=fire zoom=4 focus=0
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=")
		if kv.size() == 2:
			match kv[0]:
				"anim": start = kv[1]
				"zoom": cam.zoom = Vector2(float(kv[1]), float(kv[1]))
				"focus": cam.position = Vector2(160 + (int(kv[1]) % 3) * 200, 150 + (int(kv[1]) / 3) * 210)
	_set_anim(start)

func _btn(parent: Node, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(80, 44)
	b.pressed.connect(cb)
	parent.add_child(b)

func _set_anim(a: String) -> void:
	anim = a
	t = 0.0
	for r in rigs:
		r.fade = 1.0
		r.death_t = 0.0
		r.fire_t = 99.0
		match a:
			"idle": r.anim = Rig.Anim.IDLE
			"walk": r.anim = Rig.Anim.WALK
			"aim", "fire": r.anim = Rig.Anim.AIM
			"die": r.die([Rig.Death.FALL_BACK, Rig.Death.CRUMPLE, Rig.Death.FALL_FORWARD][rigs.find(r) % 3])
			"blown": r.die(Rig.Death.BLOWN)

func _process(dt: float) -> void:
	Engine.time_scale = speed
	t += dt
	label.text = "Animation: %s   speed x%s" % [anim, speed]
	for r in rigs:
		if anim == "walk":
			r.speed_frac = 1.0
			r.advance_walk(32 * Data.SCALE * dt)
		elif anim == "fire" and r.fire_t > 1.3:
			if r.kind == "grenadier":
				r.throw()
				r.fire_t = 0.0
			elif r.kind != "engineer":
				r.shoot()
	if (anim == "die" or anim == "blown") and t > 2.5:
		_set_anim(anim)

func _exit_tree() -> void:
	Engine.time_scale = 1.0
