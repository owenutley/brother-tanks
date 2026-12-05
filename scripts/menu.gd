extends Node2D
## The title menu: BROTHER TANKS over a dim arena where a few tanks roam about.
## Three screens, built in code:
##   * main: Campaign, Endless (Space / Enter), LAN Co-op, Quit (not on the web)
##   * campaign: the 10 levels, the ones you haven't reached yet locked
##   * lan: host a game or join one found on the network (or by typing the host's IP). Once the
##     brothers are connected, the host picks what to play.

const TANK_COLORS: Array[Color] = [
	Color(1.0, 0.3, 0.3),    # the brothers: red
	Color(0.35, 0.6, 1.0),   # and blue
	Color(0.95, 0.72, 0.2),  # Scout
	Color(0.22, 0.85, 0.78), # Striker
	Color(0.78, 0.34, 1.0),  # Viper
]
const CELL := 24.0
const Campaign := preload("res://scripts/campaign.gd")

var _tanks: Array[Dictionary] = []
var _time: float = 0.0
var _screen := Vector2(1280, 720)

var _main_box: VBoxContainer
var _campaign_box: VBoxContainer
var _lan_box: VBoxContainer
var _message: Label
# LAN screen
var _lan_status: Label
var _lan_found: VBoxContainer
var _lan_found_title: Label
var _lan_join_row: HBoxContainer
var _lan_ip: LineEdit
var _lan_host_btn: Button
var _lan_start_box: VBoxContainer
var _lan_level_pick: OptionButton
var _lan_leave_btn: Button


func _ready() -> void:
	_screen = get_viewport_rect().size
	for i in TANK_COLORS.size():
		var pos := Vector2(randf_range(80, _screen.x - 80), randf_range(80, _screen.y - 80))
		_tanks.append({
			"pos": pos,
			"target": pos,
			"angle": randf() * TAU,
			"turret": randf() * TAU,
			"speed": randf_range(40.0, 70.0),
			"color": TANK_COLORS[i],
		})
	_build_ui()
	Net.peer_joined.connect(_refresh_lan)
	Net.peer_left.connect(_refresh_lan)
	Net.joined.connect(_refresh_lan)
	Net.join_failed.connect(_on_join_failed)
	Net.hosts_changed.connect(_refresh_found_hosts)
	# Still connected after a LAN match: straight back to the lobby
	if Net.is_online():
		_show("lan")
	else:
		_show("main")
	if Game.menu_message != "":
		_message.text = Game.menu_message
		Game.menu_message = ""


func _exit_tree() -> void:
	Net.stop_listening()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("back") and not _main_box.visible:
		_on_back()
		get_viewport().set_input_as_handled()
	elif _main_box.visible and (event.is_action_pressed("ui_accept") or event.is_action_pressed("shoot")):
		Game.start_run()
		get_viewport().set_input_as_handled()


func _process_lan() -> void:
	# Keep the status line honest while connecting
	if _lan_box.visible and Net.is_connecting():
		_lan_status.text = "Connecting%s" % ".".repeat(1 + int(_time * 3.0) % 3)


func _process(delta: float) -> void:
	_time += delta
	_process_lan()
	for t in _tanks:
		var to: Vector2 = t["target"] - t["pos"]
		if to.length() < 6.0:
			# Next stop anywhere on screen (the darkening keeps the buttons readable)
			t["target"] = Vector2(randf_range(60, _screen.x - 60), randf_range(60, _screen.y - 60))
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
	# Darken so the title and buttons read
	draw_rect(Rect2(Vector2.ZERO, _screen), Color(0.02, 0.02, 0.04, 0.5), true)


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

	# Wide screen: the title on the left half, the buttons on the right half.
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	top.offset_left = 40
	top.offset_right = 600
	top.offset_top = -220
	top.offset_bottom = 220
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 8)
	layer.add_child(top)

	var title := _label("BROTHER\nTANKS", 84, Color(1.0, 0.35, 0.32))
	title.add_theme_constant_override("outline_size", 10)
	top.add_child(title)
	_message = _label("", 20, Color(1.0, 0.75, 0.5))
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(_message)

	_main_box = _panel_box(layer)
	_campaign_box = _panel_box(layer)
	_lan_box = _panel_box(layer)
	_build_main()
	_build_campaign()
	_build_lan()

	var hint := _label("WASD / Arrows: drive   |   Mouse or Space: shoot   |   Esc: pause", 16, Color(0.7, 0.74, 0.82, 0.85))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_left = -330
	hint.offset_right = 330
	hint.offset_top = -64
	hint.offset_bottom = -16
	hint.visible = not Game.is_touch_device
	layer.add_child(hint)


func _panel_box(layer: CanvasLayer) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.offset_left = 60
	box.offset_right = 580
	box.offset_top = 180
	box.add_theme_constant_override("separation", 16)
	layer.add_child(box)
	return box


func _build_main() -> void:
	var best := _label("", 20, Color(0.75, 0.8, 0.92))
	best.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if Game.high_score > 0:
		best.text = "ENDLESS BEST: %d   |   STAGE %d" % [Game.high_score, Game.best_stage]
	else:
		best.text = "Two brothers. Too many tanks."
	_main_box.add_child(best)
	_main_box.add_child(_button("CAMPAIGN", Color(1.0, 0.75, 0.3), _show.bind("campaign")))
	_main_box.add_child(_button("ENDLESS", Color(1.0, 0.3, 0.3), Game.start_run))
	_main_box.add_child(_button("LAN CO-OP", Color(0.35, 0.6, 1.0), _show.bind("lan")))
	if not OS.has_feature("web"):
		_main_box.add_child(_button("QUIT", Color(0.55, 0.62, 0.75), get_tree().quit))


func _build_campaign() -> void:
	_campaign_box.offset_left = 20
	_campaign_box.offset_right = 610
	_campaign_box.offset_top = 36
	_campaign_box.add_theme_constant_override("separation", 12)
	_campaign_box.add_child(_label("CAMPAIGN", 32, Color(1.0, 0.75, 0.3)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_campaign_box.add_child(grid)
	for i in Campaign.LEVELS.size():
		var locked := i > Game.campaign_unlocked
		var lv: Dictionary = Campaign.LEVELS[i]
		var text := "%d.  %s" % [i + 1, "LOCKED" if locked else lv["name"]]
		var col := Color(0.4, 0.44, 0.52) if locked else (Color(1.0, 0.55, 0.12) if i == Campaign.LEVELS.size() - 1 else Color(1.0, 0.75, 0.3))
		var btn := _button(text, col, Game.start_campaign.bind(i))
		btn.custom_minimum_size = Vector2(290, 62)
		btn.add_theme_font_size_override("font_size", 22)
		btn.disabled = locked
		btn.tooltip_text = "" if locked else String(lv["brief"])
		grid.add_child(btn)
	var note := _label("Beat a level to unlock the next. Play it with your brother from LAN CO-OP.", 18, Color(0.7, 0.74, 0.82))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_campaign_box.add_child(note)
	_campaign_box.add_child(_button("BACK", Color(0.55, 0.62, 0.75), _on_back))


func _build_lan() -> void:
	_lan_box.offset_left = 20
	_lan_box.offset_right = 610
	_lan_box.offset_top = 36
	_lan_box.add_child(_label("LAN CO-OP", 32, Color(0.35, 0.6, 1.0)))
	_lan_status = _label("", 20, Color(0.85, 0.88, 0.95))
	_lan_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_box.add_child(_lan_status)

	_lan_host_btn = _button("HOST A GAME", Color(1.0, 0.3, 0.3), _on_host)
	_lan_box.add_child(_lan_host_btn)

	_lan_found_title = _label("GAMES ON YOUR NETWORK", 18, Color(0.7, 0.74, 0.82))
	_lan_box.add_child(_lan_found_title)
	_lan_found = VBoxContainer.new()
	_lan_found.add_theme_constant_override("separation", 6)
	_lan_box.add_child(_lan_found)

	_lan_join_row = HBoxContainer.new()
	_lan_join_row.add_theme_constant_override("separation", 8)
	_lan_ip = LineEdit.new()
	_lan_ip.placeholder_text = "or type the host's IP"
	_lan_ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_ip.custom_minimum_size = Vector2(0, 64)
	_lan_ip.add_theme_font_size_override("font_size", 22)
	_lan_ip.text_submitted.connect(func(_t: String) -> void: _on_join(_lan_ip.text))
	_lan_join_row.add_child(_lan_ip)
	var join_btn := _button("JOIN", Color(0.35, 0.6, 1.0), func() -> void: _on_join(_lan_ip.text))
	join_btn.custom_minimum_size = Vector2(130, 64)
	_lan_join_row.add_child(join_btn)
	_lan_box.add_child(_lan_join_row)

	# Host only, once the brother's in
	_lan_start_box = VBoxContainer.new()
	_lan_start_box.add_theme_constant_override("separation", 8)
	_lan_box.add_child(_lan_start_box)
	_lan_start_box.add_child(_button("PLAY ENDLESS TOGETHER", Color(1.0, 0.3, 0.3), Game.start_run))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_lan_level_pick = OptionButton.new()
	_lan_level_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_level_pick.custom_minimum_size = Vector2(0, 70)
	_lan_level_pick.add_theme_font_size_override("font_size", 20)
	for i in Game.campaign_unlocked + 1:
		_lan_level_pick.add_item("Level %d: %s" % [i + 1, Campaign.LEVELS[i]["name"]], i)
	_lan_level_pick.select(Game.campaign_unlocked)
	row.add_child(_lan_level_pick)
	var go := _button("PLAY LEVEL", Color(1.0, 0.75, 0.3), func() -> void:
		Game.start_campaign(_lan_level_pick.get_selected_id())
	)
	go.custom_minimum_size = Vector2(170, 70)
	row.add_child(go)
	_lan_start_box.add_child(row)

	_lan_leave_btn = _button("BACK", Color(0.55, 0.62, 0.75), _on_back)
	_lan_box.add_child(_lan_leave_btn)


func _show(screen: String) -> void:
	_main_box.visible = screen == "main"
	_campaign_box.visible = screen == "campaign"
	_lan_box.visible = screen == "lan"
	_message.text = ""
	if screen == "lan":
		Net.start_listening()
		_refresh_lan()
	else:
		Net.stop_listening()


func _on_back() -> void:
	if _lan_box.visible:
		Net.leave()
	_show("main")


func _on_host() -> void:
	var err := Net.host()
	_refresh_lan()
	if err != OK:
		_lan_status.text = "Couldn't host (port %d busy?). Is another copy of the game hosting?" % Net.PORT


func _on_join(ip: String) -> void:
	if ip.strip_edges() == "":
		_lan_status.text = "Type the host's IP address first (it's shown on their screen)."
		return
	if Net.join(ip) != OK:
		_lan_status.text = "That doesn't look like an IP address."
		return
	_refresh_lan()


## Shows what fits the connection: not connected, hosting (waiting / brother here), joined.
func _refresh_lan() -> void:
	var hosting := Net.is_host()
	var joined := Net.is_client()
	var busy := hosting or joined or Net.is_connecting()
	_lan_host_btn.visible = not busy
	_lan_found_title.visible = not busy
	_lan_found.visible = not busy
	_lan_join_row.visible = not busy
	_lan_start_box.visible = Net.has_brother()
	_lan_leave_btn.text = "LEAVE" if busy else "BACK"
	if hosting and Net.has_brother():
		_lan_status.text = "Your brother is here! Pick what to play."
	elif hosting:
		var ips := Net.local_ips()
		var where := (" Your IP: %s" % ", ".join(ips)) if ips.size() > 0 else ""
		_lan_status.text = "Hosting. Waiting for your brother to join...%s" % where
	elif joined:
		_lan_status.text = "Connected! Waiting for the host to pick what to play..."
	elif not Net.is_connecting():
		_lan_status.text = "Both computers on the same Wi-Fi or network. One hosts, the other joins."
	_refresh_found_hosts()


func _on_join_failed() -> void:
	_refresh_lan()
	_lan_status.text = "Couldn't connect. Check the IP, that you're on the same Wi-Fi, and that the firewall lets Brother Tanks through."


func _refresh_found_hosts() -> void:
	for c in _lan_found.get_children():
		c.queue_free()
	if Net.found_hosts.is_empty():
		_lan_found.add_child(_label("Looking for games...", 18, Color(0.55, 0.6, 0.7)))
		return
	for id in Net.found_hosts.keys():
		var host_name: String = Net.found_hosts[id]["name"]
		var ip: String = Net.found_hosts[id]["ip"]
		var btn := _button("JOIN  %s  (%s)" % [host_name, ip], Color(0.35, 0.6, 1.0), _on_join.bind(ip))
		btn.custom_minimum_size = Vector2(0, 64)
		btn.add_theme_font_size_override("font_size", 20)
		_lan_found.add_child(btn)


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
	btn.custom_minimum_size = Vector2(0, 76)
	btn.focus_mode = Control.FOCUS_NONE  # Space / Enter are handled above
	btn.add_theme_font_size_override("font_size", 28)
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
