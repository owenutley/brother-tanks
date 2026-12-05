extends SceneTree
## LAN test: run two copies of the game on one computer, a host and a client, and check they
## play together: the client connects, both load the match, the client's shots reach the
## host, the host's world (tanks, barrels going off, score) reaches the client, a restart and a
## trip back to the lobby take both along, and the client notices when the host leaves.
##     godot --headless --path . -s res://tests/net_test.gd -- host
##     godot --headless --path . -s res://tests/net_test.gd -- client      (in a second terminal)

const TIMEOUT_FRAMES := 60 * 20


class ErrorCounter extends Logger:
	var errors: Array[String] = []
	var _lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_lock.lock()
		errors.append("%s (%s:%d in %s)" % [rationale if rationale != "" else code, file, line, function])
		_lock.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _log := ErrorCounter.new()
var _fails: Array[String] = []
var game_node: Node
var net: Node


func _initialize() -> void:
	OS.add_logger(_log)
	Engine.max_fps = 60
	game_node = root.get_node("Game")
	net = root.get_node("Net")
	game_node.saving_enabled = false
	await _frames(5)  # autoloads join the tree after _initialize
	var role := "host"
	if OS.get_cmdline_user_args().size() > 0:
		role = OS.get_cmdline_user_args()[0]
	if role == "host":
		await _host()
	else:
		await _client()
	OS.remove_logger(_log)
	for e in _log.errors:
		_fails.append(e)
	if _fails.is_empty():
		print("[%s] NET TEST PASSED" % role)
		quit(0)
	else:
		printerr("[%s] NET TEST FAILED" % role)
		for f in _fails.slice(0, 30):
			printerr("  - " + f)
		quit(1)


func _host() -> void:
	_check(net.host() == OK, "host() failed")
	_check(await _until(func() -> bool: return net.has_brother()), "brother never joined")
	print("[host] brother joined")
	game_node.campaign_unlocked = 9
	game_node.start_campaign(3)  # Powder Keg: barrels
	_check(await _until(func() -> bool: return _game() != null and not _game()._waiting_for_peer), "client never got ready")
	var g := _game()
	var g_id := g.get_instance_id()
	_check(g._players.size() == 2, "expected 2 players")
	print("[host] campaign level 4 running with %d players" % g._players.size())
	_check(await _until(func() -> bool: return int(g._remote_input["seen"]) >= 3), "client shots never arrived")
	print("[host] client shots received: %d" % int(g._remote_input["seen"]))
	await _frames(30)
	# Blow up every barrel: the client should see the map change and the score go up
	for y in g.GRID_ROWS:
		for x in g.GRID_COLS:
			if g._grid[y][x] == g.Tile.BARREL:
				g._detonate_barrel(Vector2i(x, y))
	await _frames(120)
	print("[host] score after barrels: %d" % g._score)
	# Play again: endless, both machines
	game_node.start_run()
	_check(await _until(func() -> bool: return _game() != null and _game().get_instance_id() != g_id and _game()._mode == "endless" and not _game()._waiting_for_peer), "endless restart didn't sync")
	print("[host] endless restart ok")
	var g2 := _game()
	await _frames(60)
	g2._pending_spawns.clear()
	while not g2._enemies.is_empty():
		g2._damage_enemy(0, 99)
	_check(await _until(func() -> bool: return g2._picking), "no upgrade picks after the stage")
	await _frames(30)
	g2._apply_pick(0, g2._offers[0][0])
	_check(await _until(func() -> bool: return not g2._picking and g2._stage == 2), "the brother's pick never arrived")
	print("[host] both brothers picked; stage 2")
	# Knock the brother down: his screen should show his wreck
	var blue: Dictionary = g2._players[1]
	blue["invuln"] = 0.0
	blue["shield"] = 0
	g2._on_player_killed(blue)
	await _frames(120)
	game_node.go_to_menu()
	await _frames(90)
	_check(root.get_node_or_null("Menu") != null or current_scene.name == "Menu", "host not at the menu")
	_check(net.has_brother(), "brother dropped on the way to the lobby")
	await _frames(60)
	print("[host] leaving")
	net.leave()
	await _frames(30)


func _client() -> void:
	await _frames(30)  # give the host a moment
	# Find the host the way the LAN screen does, then join the address it answered from
	net.start_listening()
	_check(await _until(func() -> bool: return not net.found_hosts.is_empty()), "never found the host on the LAN")
	var host_ip := "127.0.0.1"
	if not net.found_hosts.is_empty():
		var found: Dictionary = net.found_hosts.values()[0]
		host_ip = found["ip"]
		print("[client] found %s at %s" % [found["name"], host_ip])
	net.stop_listening()
	_check(net.join(host_ip) == OK, "join() failed")
	_check(await _until(func() -> bool: return net.is_client()), "never connected")
	print("[client] connected")
	_check(await _until(func() -> bool: return _game() != null), "match never started")
	var g := _game()
	var g_id := g.get_instance_id()
	_check(await _until(func() -> bool: return not g._enemies.is_empty()), "no enemies arrived")
	_check(g._mode == "campaign" and g._level == 3, "wrong level on the client")
	var barrels := _count_barrels(g)
	print("[client] level 4: %d enemies, %d barrels" % [g._enemies.size(), barrels])
	_check(barrels > 0, "map never arrived")
	var start_pos: Vector2 = g._enemies[0]["pos"]
	# Fire a few shells
	for i in 4:
		g._pending_local_shot = true
		await _frames(20)
	_check(await _until(func() -> bool: return _count_barrels(g) == 0), "barrels never went off on the client")
	# The points (tanks caught in the blasts) can land a moment after the map changes
	_check(await _until(func() -> bool: return g._score > 0), "score never arrived")
	print("[client] barrels gone, score %d" % g._score)
	_check(g._enemies.is_empty() or Vector2(g._enemies[0]["pos"]) != start_pos, "enemies never moved on the client")
	_check(await _until(func() -> bool: return _game() != null and _game().get_instance_id() != g_id and _game()._mode == "endless"), "endless restart never arrived")
	print("[client] endless restart ok")
	var g2 := _game()
	_check(await _until(func() -> bool: return g2._hud._pick_overlay.visible and g2._hud._pick_cards.visible), "no upgrade cards on the client")
	print("[client] cards: %s" % str(g2._hud._pick_ids))
	g2._on_local_pick(g2._hud._pick_ids[0])
	_check(await _until(func() -> bool: return g2._hud._stage_label.text == "STAGE 2" and not g2._hud._pick_overlay.visible), "stage 2 never came")
	_check(await _until(func() -> bool: return g2._players[1]["down"]), "never saw my own wreck")
	print("[client] picked, stage 2, saw my wreck (revive %.1f s left)" % float(g2._players[1]["respawn"]))
	_check(await _until(func() -> bool: return _game() == null and current_scene != null and current_scene.name == "Menu"), "never went back to the lobby")
	print("[client] back in the lobby, still connected: %s" % net.is_client())
	_check(net.is_client(), "dropped on the way to the lobby")
	_check(await _until(func() -> bool: return not net.is_online()), "never noticed the host leaving")
	await _frames(60)
	_check(game_node.menu_message != "" or current_scene.name == "Menu", "no message after the host left")
	print("[client] host left, back at the menu")


func _game() -> Node:
	return net.current_game


func _count_barrels(g: Node) -> int:
	var n := 0
	for y in g.GRID_ROWS:
		for x in g.GRID_COLS:
			if g._grid[y][x] == g.Tile.BARREL:
				n += 1
	return n


func _check(ok: bool, what: String) -> void:
	if not ok and what != "":
		_fails.append(what)


func _until(cond: Callable) -> bool:
	for i in TIMEOUT_FRAMES:
		if cond.call():
			return true
		await process_frame
	return false


func _frames(n: int) -> void:
	for i in n:
		await process_frame
