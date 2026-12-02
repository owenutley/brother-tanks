extends CanvasLayer
## HUD for Brother Tanks: Score, Best, Stage, Tanks Left, Lives, shell magazine, Stage banner,
## the pause menu (Esc) and Game Over with Play Again / Menu. It keeps running while the game is
## paused, so it can unpause it.

var _score_label: Label
var _best_label: Label
var _stage_label: Label
var _tanks_label: Label
var _lives_label: Label
var _reload_bar: ProgressBar
var _reload_label: Label
var _banner_label: Label
var _banner_tween: Tween = null
var _game_over_panel: PanelContainer
var _final_label: Label
var _new_best_label: Label
var _pause_overlay: Control


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_build_pause_menu()


func _unhandled_input(event: InputEvent) -> void:
	if _pause_overlay.visible and event.is_action_pressed("back"):
		set_paused(false)
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 20
	top.offset_top = 12
	top.offset_right = -20
	top.offset_bottom = 44
	top.add_theme_constant_override("separation", 24)
	add_child(top)

	_score_label = _make_label("SCORE: 0", 18, Color.WHITE)
	_best_label = _make_label("BEST: 0", 18, Color(0.8, 0.85, 0.95))
	_stage_label = _make_label("STAGE 1", 18, Color(1.0, 0.45, 0.45))
	_tanks_label = _make_label("TANKS: 2", 18, Color(0.95, 0.8, 0.4))
	_lives_label = _make_label("LIVES: 3", 18, Color(1.0, 0.5, 0.45))

	top.add_child(_score_label)
	top.add_child(_best_label)
	top.add_child(_lives_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	top.add_child(_stage_label)
	top.add_child(_tanks_label)

	# Shell magazine + reload bar for the next shell
	var reload_box := VBoxContainer.new()
	reload_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	reload_box.offset_left = 20
	reload_box.offset_top = 56
	reload_box.offset_right = 200
	reload_box.offset_bottom = 104
	add_child(reload_box)

	_reload_label = _make_label("SHELLS 5/5", 14, Color(1.0, 0.55, 0.5))
	reload_box.add_child(_reload_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.custom_minimum_size = Vector2(170, 14)
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 100.0
	reload_box.add_child(_reload_bar)

	var hint := _make_label("WASD/Arrows: Move  |  Mouse/Space: Shoot\nEsc: Pause", 13, Color(0.7, 0.74, 0.82, 0.85))
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 20
	hint.offset_top = -54
	hint.offset_right = 300
	hint.offset_bottom = -14
	add_child(hint)

	_banner_label = _make_label("", 32, Color(1.0, 0.92, 0.75))
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.set_anchors_preset(Control.PRESET_CENTER)
	_banner_label.offset_left = -260
	_banner_label.offset_top = -30
	_banner_label.offset_right = 260
	_banner_label.offset_bottom = 30
	_banner_label.modulate.a = 0.0
	add_child(_banner_label)

	_game_over_panel = PanelContainer.new()
	_game_over_panel.set_anchors_preset(Control.PRESET_CENTER)
	_game_over_panel.offset_left = -180
	_game_over_panel.offset_top = -120
	_game_over_panel.offset_right = 180
	_game_over_panel.offset_bottom = 120
	_game_over_panel.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.08, 0.12, 0.97)
	panel_style.set_border_width_all(3)
	panel_style.border_color = Color(1.0, 0.3, 0.3)
	_game_over_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_game_over_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	_game_over_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var title := _make_label("TANK DESTROYED", 26, Color(1.0, 0.35, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	_final_label = _make_label("Score: 0", 16, Color.WHITE)
	_final_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_final_label)

	_new_best_label = _make_label("NEW BEST!", 18, Color(1.0, 0.85, 0.3))
	_new_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_new_best_label.visible = false
	vbox.add_child(_new_best_label)

	vbox.add_child(_make_button("Play Again (Space)", Color(1.0, 0.3, 0.3), Game.start_run))
	vbox.add_child(_make_button("Menu (Esc)", Color(0.55, 0.62, 0.75), Game.go_to_menu))


## Esc mid-game: a dimmed screen with Resume / Menu. The game is paused underneath.
func _build_pause_menu() -> void:
	_pause_overlay = Control.new()
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.visible = false
	add_child(_pause_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(240, 0)
	vbox.add_theme_constant_override("separation", 12)
	center.add_child(vbox)

	var title := _make_label("PAUSED", 32, Color(1.0, 0.92, 0.75))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	vbox.add_child(_make_button("Resume (Esc)", Color(1.0, 0.3, 0.3), set_paused.bind(false)))
	vbox.add_child(_make_button("Quit to Menu", Color(0.55, 0.62, 0.75), func() -> void:
		set_paused(false)
		Game.go_to_menu()
	))


func set_paused(paused: bool) -> void:
	_pause_overlay.visible = paused
	get_tree().paused = paused


func _make_button(text: String, color: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 38)
	btn.focus_mode = Control.FOCUS_NONE  # Space shoots; it mustn't also press a focused button
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", color.lightened(0.3))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.12, 0.13, 0.19, 1.0)
	normal.set_border_width_all(2)
	normal.border_color = color
	var hover := normal.duplicate()
	hover.bg_color = Color(0.2, 0.21, 0.3, 1.0)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.pressed.connect(on_press)
	return btn


func _make_label(text: String, size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.85))
	lbl.add_theme_constant_override("outline_size", 3)
	return lbl


func update_score(score: int, high_score: int) -> void:
	_score_label.text = "SCORE: %d" % score
	_best_label.text = "BEST: %d" % high_score


func update_stage(stage: int) -> void:
	_stage_label.text = "STAGE %d" % stage


func update_lives(lives: int) -> void:
	_lives_label.text = "LIVES: %d" % lives
	var col := Color(1.0, 0.5, 0.45) if lives > 1 else Color(1.0, 0.25, 0.2)
	_lives_label.add_theme_color_override("font_color", col)


func update_tanks_left(count: int) -> void:
	_tanks_label.text = "TANKS: %d" % count


func update_ammo(shells: int, max_shells: int, reload_ratio: float) -> void:
	_reload_label.text = "SHELLS %d/%d" % [shells, max_shells]
	if shells >= max_shells:
		_reload_bar.value = 100.0
		_reload_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	else:
		_reload_bar.value = clampf(reload_ratio, 0.0, 1.0) * 100.0
		var col := Color(1.0, 0.65, 0.4) if shells > 0 else Color(1.0, 0.35, 0.3)
		_reload_label.add_theme_color_override("font_color", col)


func show_banner(text: String) -> void:
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_label.text = text
	_banner_label.modulate.a = 1.0
	_banner_tween = create_tween()
	_banner_tween.tween_interval(1.0)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 0.5)


func show_game_over(score: int, high_score: int, stage: int, new_best: bool = false) -> void:
	_final_label.text = "Final Score: %d  (Best: %d)\nStage Reached: %d" % [score, high_score, stage]
	_new_best_label.visible = new_best
	_game_over_panel.visible = true
