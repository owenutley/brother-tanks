extends CanvasLayer
## HUD for Brother Tanks: Score, Best, Stage, Tanks Left, Lives, shell magazine, banners, the
## pause menu (Esc), and the end-of-round panel (game over, level failed, level clear). It keeps
## running while the game is paused, so it can unpause it. In a LAN game Esc opens the menu
## without pausing (the other brother is still playing), and the joining brother's end panel
## waits for the host instead of offering Play Again.

var _score_label: Label
var _best_label: Label
var _stage_label: Label
var _tanks_label: Label
var _lives_label: Label
var _reload_bar: ProgressBar
var _reload_label: Label
var _banner_label: Label
var _sub_label: Label
var _banner_tween: Tween = null
var _game_over_panel: PanelContainer
var _panel_style: StyleBoxFlat
var _title_label: Label
var _final_label: Label
var _new_best_label: Label
var _wait_label: Label
var _primary_button: Button
var _secondary_button: Button
var _pause_overlay: Control
var _pause_title: Label
var _pause_quit: Button
var _hint: Label
## Touch screens only: opens the pause menu (Esc does on a keyboard).
var pause_button: Button
var _upgrades_label: Label
var _pick_overlay: Control
var _pick_title: Label
var _pick_cards: VBoxContainer
var _pick_callback: Callable = func(_id: String) -> void: pass
var _pick_ids: Array = []

var _mode: String = "endless"
var _net_role: int = 0
var _on_continue: Callable = func() -> void: pass
var _on_menu: Callable = func() -> void: pass


## Called by the tank game once: what's being played, and what the end-panel buttons do.
func setup(mode: String, net_role: int, on_continue: Callable, on_menu: Callable) -> void:
	_mode = mode
	_net_role = net_role
	_on_continue = on_continue
	_on_menu = on_menu
	if net_role != 0:
		_pause_title.text = "MENU"
		_pause_quit.text = "Leave Game" if net_role == 2 else "Back to Lobby"
		_hint.text = "Shoot through your brother to supercharge the shell. Drive to his wreck to revive him."


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_build_upgrade_picker()
	_build_pause_menu()


func _unhandled_input(event: InputEvent) -> void:
	if _pause_overlay.visible and event.is_action_pressed("back"):
		set_paused(false)
		get_viewport().set_input_as_handled()
	elif _pick_overlay.visible and _pick_cards.visible and event is InputEventKey and event.pressed and not event.echo:
		# 1 / 2 / 3 pick a card
		var n: int = event.keycode - KEY_1
		if n >= 0 and n < _pick_ids.size():
			_pick(_pick_ids[n])
			get_viewport().set_input_as_handled()


## Between endless stages: three big upgrade cards, easy to hit with a thumb.
func _build_upgrade_picker() -> void:
	_pick_overlay = Control.new()
	_pick_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick_overlay.visible = false
	add_child(_pick_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick_overlay.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(560, 0)
	vbox.add_theme_constant_override("separation", 16)
	center.add_child(vbox)

	_pick_title = _make_label("PICK AN UPGRADE", 34, Color(1.0, 0.85, 0.4))
	_pick_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_pick_title)
	_pick_cards = VBoxContainer.new()
	_pick_cards.add_theme_constant_override("separation", 14)
	vbox.add_child(_pick_cards)


## `cards`: [{id, name, desc, level, max}], from tank_game.gd. `on_pick` gets the chosen id.
func show_upgrade_pick(cards: Array, on_pick: Callable) -> void:
	_pick_callback = on_pick
	_pick_ids.clear()
	for c in _pick_cards.get_children():
		c.queue_free()
	for i in cards.size():
		var card: Dictionary = cards[i]
		_pick_ids.append(card["id"])
		var level := int(card["level"])
		var tag := "" if int(card["max"]) <= 1 or int(card["max"]) > 9 else "  (%d/%d)" % [level, int(card["max"])]
		var btn := _make_button("%d.  %s%s\n%s" % [i + 1, card["name"], tag, card["desc"]], Color(1.0, 0.8, 0.35), _pick.bind(String(card["id"])))
		btn.custom_minimum_size = Vector2(0, 110)
		btn.add_theme_font_size_override("font_size", 24)
		_pick_cards.add_child(btn)
	_pick_title.text = "PICK AN UPGRADE"
	_pick_cards.visible = true
	_pause_overlay.visible = false
	_pick_overlay.visible = true


func _pick(id: String) -> void:
	if not _pick_cards.visible:
		return
	_pick_callback.call(id)


## Picked; the brother hasn't yet.
func show_pick_waiting() -> void:
	if not _pick_overlay.visible:
		return
	_pick_cards.visible = false
	_pick_title.text = "WAITING FOR YOUR BROTHER..."


func hide_upgrade_pick() -> void:
	_pick_overlay.visible = false


func update_upgrades(summary: String) -> void:
	_upgrades_label.text = summary


func _build_ui() -> void:
	# The arena fills the middle of the wide screen; the stats sit in the strips either side.
	# Left: score, best and lives. Right: stage, tanks left, shells, and this run's upgrades.
	var left := VBoxContainer.new()
	left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left.offset_left = 18
	left.offset_top = 16
	left.offset_right = 210
	left.offset_bottom = 300
	left.add_theme_constant_override("separation", 6)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(left)

	var right := VBoxContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -210
	right.offset_top = 16
	right.offset_right = -18
	right.offset_bottom = 400
	right.add_theme_constant_override("separation", 6)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(right)

	_score_label = _make_label("SCORE: 0", 24, Color.WHITE)
	_best_label = _make_label("BEST: 0", 20, Color(0.8, 0.85, 0.95))
	_lives_label = _make_label("LIVES: 3", 20, Color(1.0, 0.5, 0.45))
	_stage_label = _make_label("STAGE 1", 22, Color(1.0, 0.45, 0.45))
	_tanks_label = _make_label("TANKS: 2", 20, Color(0.95, 0.8, 0.4))
	for l in [_score_label, _best_label, _lives_label]:
		left.add_child(l)

	# Touch screens have no Esc key: a pause button in the top right corner instead.
	pause_button = _make_button("II", Color(0.55, 0.62, 0.75), func() -> void:
		if not is_menu_open():
			set_paused(true)
	)
	pause_button.custom_minimum_size = Vector2(64, 56)
	pause_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	pause_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	pause_button.visible = Game.is_touch_device
	right.add_child(pause_button)
	Game.touch_mode_changed.connect(func(enabled: bool) -> void: pause_button.visible = enabled)

	for l in [_stage_label, _tanks_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right.add_child(l)

	# Shell magazine + reload bar for the next shell
	_reload_label = _make_label("SHELLS 5/5", 18, Color(1.0, 0.55, 0.5))
	_reload_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_reload_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.custom_minimum_size = Vector2(150, 14)
	_reload_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 100.0
	_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(_reload_bar)

	_upgrades_label = _make_label("", 15, Color(1.0, 0.85, 0.5))
	_upgrades_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_upgrades_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upgrades_label.max_lines_visible = 6
	right.add_child(_upgrades_label)

	_hint = _make_label("WASD/Arrows: Move  |  Mouse/Space: Shoot  |  Esc: Pause", 16, Color(0.7, 0.74, 0.82, 0.85))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_left = 24
	_hint.offset_top = -52
	_hint.offset_right = -24
	_hint.offset_bottom = -12
	_hint.visible = not Game.is_touch_device
	add_child(_hint)
	Game.touch_mode_changed.connect(func(enabled: bool) -> void: _hint.visible = not enabled)

	_banner_label = _make_label("", 36, Color(1.0, 0.92, 0.75))
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.set_anchors_preset(Control.PRESET_CENTER)
	_banner_label.offset_left = -340
	_banner_label.offset_top = -30
	_banner_label.offset_right = 340
	_banner_label.offset_bottom = 30
	_banner_label.modulate.a = 0.0
	add_child(_banner_label)

	_sub_label = _make_label("", 22, Color(0.85, 0.88, 0.95))
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_label.set_anchors_preset(Control.PRESET_CENTER)
	_sub_label.offset_left = -300
	_sub_label.offset_top = 30
	_sub_label.offset_right = 300
	_sub_label.offset_bottom = 100
	_sub_label.modulate.a = 0.0
	add_child(_sub_label)

	_game_over_panel = PanelContainer.new()
	_game_over_panel.set_anchors_preset(Control.PRESET_CENTER)
	_game_over_panel.offset_left = -250
	_game_over_panel.offset_top = -170
	_game_over_panel.offset_right = 250
	_game_over_panel.offset_bottom = 170
	_game_over_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_game_over_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_game_over_panel.visible = false
	_panel_style = StyleBoxFlat.new()
	_panel_style.bg_color = Color(0.07, 0.08, 0.12, 0.97)
	_panel_style.set_border_width_all(3)
	_panel_style.border_color = Color(1.0, 0.3, 0.3)
	_game_over_panel.add_theme_stylebox_override("panel", _panel_style)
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

	_title_label = _make_label("TANK DESTROYED", 34, Color(1.0, 0.35, 0.35))
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)

	_final_label = _make_label("Score: 0", 22, Color.WHITE)
	_final_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_final_label)

	_new_best_label = _make_label("NEW BEST!", 24, Color(1.0, 0.85, 0.3))
	_new_best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_new_best_label.visible = false
	vbox.add_child(_new_best_label)

	_wait_label = _make_label("Waiting for the host...", 20, Color(0.7, 0.8, 1.0))
	_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait_label.visible = false
	vbox.add_child(_wait_label)

	_primary_button = _make_button("Play Again (Space)", Color(1.0, 0.3, 0.3), func() -> void: _on_continue.call())
	vbox.add_child(_primary_button)
	_secondary_button = _make_button("Menu (Esc)", Color(0.55, 0.62, 0.75), func() -> void: _on_menu.call())
	vbox.add_child(_secondary_button)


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
	vbox.custom_minimum_size = Vector2(360, 0)
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	_pause_title = _make_label("PAUSED", 40, Color(1.0, 0.92, 0.75))
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_pause_title)
	vbox.add_child(_make_button("Resume (Esc)", Color(1.0, 0.3, 0.3), set_paused.bind(false)))
	_pause_quit = _make_button("Quit to Menu", Color(0.55, 0.62, 0.75), func() -> void:
		set_paused(false)
		_on_menu.call()
	)
	vbox.add_child(_pause_quit)


## True while a menu, the upgrade cards or the end-of-round panel covers the arena.
func is_menu_open() -> bool:
	return _pause_overlay.visible or _pick_overlay.visible or _game_over_panel.visible


## In a LAN game the menu opens but the game keeps going: your brother's still playing.
func set_paused(paused: bool) -> void:
	_pause_overlay.visible = paused
	get_tree().paused = paused and _net_role == 0


func _make_button(text: String, color: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 60)
	btn.focus_mode = Control.FOCUS_NONE  # Space shoots; it mustn't also press a focused button
	btn.add_theme_font_size_override("font_size", 22)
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


func update_stage(text: String) -> void:
	_stage_label.text = text


func update_lives(lives: int, team: bool = false) -> void:
	_lives_label.text = ("TEAM LIVES: %d" if team else "LIVES: %d") % lives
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


## A big line in the middle of the arena, with an optional smaller line under it (which keeps
## the banner up a little longer, so there's time to read it).
func show_banner(text: String, sub: String = "") -> void:
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_label.text = text
	_banner_label.modulate.a = 1.0
	_sub_label.text = sub
	_sub_label.modulate.a = 1.0 if sub != "" else 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_interval(1.0 if sub == "" else 2.6)
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 0.5)
	_banner_tween.tween_property(_sub_label, "modulate:a", 0.0, 0.5)


func show_game_over(score: int, high_score: int, stage: int, new_best: bool = false) -> void:
	var title := "BROTHERS DOWN" if _net_role != 0 else "TANK DESTROYED"
	_show_panel(title, Color(1.0, 0.3, 0.3),
		"Final Score: %d  (Best: %d)\nStage Reached: %d" % [score, high_score, stage],
		new_best, "Play Again (Space)", "Menu (Esc)")


func show_level_failed(level: int, level_name: String, score: int) -> void:
	_show_panel("LEVEL FAILED", Color(1.0, 0.3, 0.3),
		"Level %d: %s\nScore: %d" % [level + 1, level_name, score],
		false, "Retry (Space)", "Menu (Esc)")


func show_level_clear(level: int, level_name: String, score: int, bonus: int, last: bool) -> void:
	if last:
		_show_panel("CAMPAIGN COMPLETE!", Color(1.0, 0.8, 0.3),
			"The Warlord has fallen.\nFinal Score: %d" % score,
			false, "Menu (Space)", "Menu (Esc)")
		_secondary_button.visible = _net_role == 2  # the host's Space already goes to the menu
	else:
		_show_panel("LEVEL %d CLEAR" % (level + 1), Color(0.45, 1.0, 0.55),
			"%s  +%d\nScore: %d" % [level_name, bonus, score],
			false, "Next Level (Space)", "Menu (Esc)")


func _show_panel(title: String, color: Color, body: String, new_best: bool, primary: String, secondary: String) -> void:
	_title_label.text = title
	_title_label.add_theme_color_override("font_color", color)
	_panel_style.border_color = color
	_final_label.text = body
	_new_best_label.visible = new_best
	_primary_button.text = primary
	_secondary_button.text = secondary
	_secondary_button.visible = true
	# The joining brother waits for the host to pick what's next.
	var client := _net_role == 2
	_primary_button.visible = not client
	_wait_label.visible = client
	if client:
		_secondary_button.text = "Leave (Esc)"
	_pause_overlay.visible = false
	_game_over_panel.visible = true
