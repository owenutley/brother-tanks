extends Node2D
## The title menu: BROTHER TANKS over a dim arena where a few tanks roam about, with Play,
## the best score and stage, and Quit (not on the web). Space / Enter plays too.

const TANK_COLORS: Array[Color] = [
	Color(1.0, 0.3, 0.3),    # the brothers: red
	Color(0.35, 0.6, 1.0),   # and blue
	Color(0.95, 0.72, 0.2),  # Scout
	Color(0.22, 0.85, 0.78), # Striker
	Color(0.78, 0.34, 1.0),  # Viper
]
const CELL := 24.0

var _tanks: Array[Dictionary] = []
var _time: float = 0.0
var _screen := Vector2(1152, 648)


func _ready() -> void:
	for i in TANK_COLORS.size():
		var pos := Vector2(randf_range(120, _screen.x - 120), randf_range(380, _screen.y - 60))
		_tanks.append({
			"pos": pos,
			"target": pos,
			"angle": randf() * TAU,
			"turret": randf() * TAU,
			"speed": randf_range(40.0, 70.0),
			"color": TANK_COLORS[i],
		})
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("shoot"):
		Game.start_run()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_time += delta
	for t in _tanks:
		var to: Vector2 = t["target"] - t["pos"]
		if to.length() < 6.0:
			# Next stop somewhere in the lower part of the screen, below the title
			t["target"] = Vector2(randf_range(80, _screen.x - 80), randf_range(360, _screen.y - 50))
			continue
		var want := to.angle()
		t["angle"] = lerp_angle(t["angle"], want, minf(1.0, delta * 3.0))
		t["turret"] = lerp_angle(t["turret"], want + sin(_time + t["speed"]) * 0.8, minf(1.0, delta * 2.0))
		t["pos"] += Vector2.from_angle(t["angle"]) * t["speed"] * delta
	queue_redraw()


func _draw() -> void:
	# Arena floor (the tank game's checkerboard, bigger) and a stone border
	var cols := int(_screen.x / CELL) + 1
	var rows := int(_screen.y / CELL) + 1
	for y in rows:
		for x in cols:
			var c := Color(0.075, 0.085, 0.125) if (x + y) % 2 == 0 else Color(0.065, 0.075, 0.11)
			draw_rect(Rect2(x * CELL, y * CELL, CELL, CELL), c, true)
	for t in _tanks:
		_draw_tank(t["pos"], t["angle"], t["turret"], t["color"])
	# Darken behind the title so it reads
	draw_rect(Rect2(Vector2.ZERO, Vector2(_screen.x, 330)), Color(0.02, 0.02, 0.04, 0.55), true)


## The tank game's tank, drawn 1.6x bigger.
func _draw_tank(pos: Vector2, body_angle: float, turret_angle: float, color: Color) -> void:
	var s := Vector2(1.6, 1.6)
	draw_circle(pos + Vector2(2.5, 4.0), 13.6, Color(0, 0, 0, 0.35))
	draw_set_transform(pos, body_angle, s)
	draw_rect(Rect2(-9, -8, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-9, 4, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-8, -6, 16, 12), color.darkened(0.2), true)
	draw_rect(Rect2(-6, -4, 12, 8), color, true)
	draw_set_transform(pos, turret_angle, s)
	draw_rect(Rect2(0, -2, 12, 4), color.lightened(0.25), true)
	draw_circle(Vector2.ZERO, 4.8, color.lightened(0.15))
	draw_circle(Vector2.ZERO, 4.8, Color(0.05, 0.06, 0.09), false, 1.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.offset_left = -220
	box.offset_right = 220
	box.offset_top = 60
	box.add_theme_constant_override("separation", 12)
	layer.add_child(box)

	var title := _label("BROTHER TANKS", 64, Color(1.0, 0.35, 0.32))
	title.add_theme_constant_override("outline_size", 10)
	box.add_child(title)
	box.add_child(_label("ENDLESS", 20, Color(1.0, 0.85, 0.55)))

	var best := _label("", 16, Color(0.75, 0.8, 0.92))
	if Game.high_score > 0:
		best.text = "BEST: %d   |   FURTHEST STAGE: %d" % [Game.high_score, Game.best_stage]
	else:
		best.text = "Clear stages. Survive. How far can you go?"
	box.add_child(best)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	box.add_child(gap)

	var play := _button("PLAY", Color(1.0, 0.3, 0.3), Game.start_run)
	box.add_child(play)
	if not OS.has_feature("web"):
		box.add_child(_button("QUIT", Color(0.55, 0.62, 0.75), get_tree().quit))

	var hint := _label("WASD / Arrows: drive   |   Mouse or Space: shoot   |   Esc: pause", 14, Color(0.7, 0.74, 0.82, 0.85))
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_left = -400
	hint.offset_right = 400
	hint.offset_top = -40
	hint.offset_bottom = -16
	layer.add_child(hint)


func _label(text: String, size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	return lbl


func _button(text: String, color: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 50)
	btn.focus_mode = Control.FOCUS_NONE  # Space / Enter are handled above
	btn.add_theme_font_size_override("font_size", 22)
	btn.add_theme_color_override("font_color", color.lightened(0.3))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.1, 0.11, 0.16, 0.95)
	normal.set_border_width_all(3)
	normal.border_color = color
	var hover := normal.duplicate()
	hover.bg_color = Color(color.darkened(0.6), 0.95)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.pressed.connect(on_press)
	return btn
