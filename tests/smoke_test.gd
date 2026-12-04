extends SceneTree
## Smoke test: runs the menu (all three screens), then the tank game: endless (stage 1, a late
## stage, pause, game over), then every campaign level, setting off barrels and hurting the
## Warlord on the way. Fails on any script error. Being a -s script, it never touches your
## save file. (The LAN game has its own test: tests/net_test.gd.)
##     godot --headless --path . -s res://tests/smoke_test.gd

const FRAMES := 120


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


func _initialize() -> void:
	OS.add_logger(_log)
	root.get_node("Game").saving_enabled = false
	Engine.max_fps = 60

	var game_node: Node = root.get_node("Game")
	var menu: Node = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	await _frames(FRAMES / 2)
	menu._show("campaign")
	await _frames(10)
	menu._show("lan")
	await _frames(10)
	menu._show("main")
	await _frames(10)
	menu.queue_free()
	await _frames(2)
	print("menu        %s" % _status())

	var before := _log.errors.size()
	game_node.mode = "endless"
	var game: Node = load("res://scenes/tank_game.tscn").instantiate()
	root.add_child(game)
	await _frames(FRAMES * 2)
	game._start_stage(12)  # deep into the endless stages: Vipers and Brutes
	await _frames(FRAMES * 2)
	game._hud.set_paused(true)
	await _frames(10)
	game._hud.set_paused(false)
	for i in 3:
		var p: Dictionary = game._players[0]
		p["invuln"] = 0.0
		game._on_player_killed(p)
		p["respawn"] = 0.0
		await _frames(5)
	await _frames(FRAMES)
	print("endless     %s" % ("ok" if _log.errors.size() == before else "errors"))
	game.queue_free()
	await _frames(2)

	# Upgrades and the brother moves, with a second (local) brother added by hand
	before = _log.errors.size()
	game = load("res://scenes/tank_game.tscn").instantiate()
	root.add_child(game)
	await _frames(10)
	var red: Dictionary = game._players[0]
	var blue: Dictionary = game._new_player(1)
	game._players.append(blue)
	game._reserve = 3
	game._place_player(blue, 0.0)
	# Clear the stage: three cards each, pick them, stage 2 starts
	game._pending_spawns.clear()
	while not game._enemies.is_empty():
		game._damage_enemy(0, 99)
	await _frames(120)
	_expect(game._picking, "no upgrade pick after the stage")
	_expect(game._offers.size() == 2 and game._offers[0].size() == 3, "wrong offers")
	game._apply_pick(0, game._offers[0][0])
	game._apply_pick(1, game._offers[1][0])
	await _frames(5)
	_expect(not game._picking and game._stage == 2, "stage 2 didn't start after picking")
	# Every upgrade at once, then fire
	for id in game.UPGRADE_ORDER:
		red["up"][id] = 1
	game._place_player(red, 0.0)
	_expect(game._max_shells(red) == 7 and int(red["shield"]) == 1, "upgrades not applied")
	red["turret_angle"] = 0.0
	game._try_player_shoot(red)
	_expect(game._bullets.size() >= 2, "twin barrels didn't fire two")
	# Shield takes a hit
	game._hit_player(red)
	_expect(red["alive"] and int(red["shield"]) == 0, "shield didn't block")
	# Supercharge: red fires straight through blue
	game._bullets.clear()
	red["invuln"] = 0.0
	blue["pos"] = Vector2(red["pos"]) + Vector2(30, 0)
	red["turret_angle"] = 0.0
	red["cooldown"] = 0.0
	red["up"]["twin"] = 0
	game._try_player_shoot(red)
	var big := false
	for _k in 30:
		await _frames(1)
		for b in game._bullets:
			big = big or b["big"]
	_expect(big, "shell through brother wasn't supercharged")
	_expect(blue["alive"], "brother's shell hurt him")
	# Revive: blue goes down, red parks beside the wreck
	game._bullets.clear()
	game._pending_spawns.clear()
	while not game._enemies.is_empty():
		game._damage_enemy(0, 99)
	blue["invuln"] = 0.0
	blue["shield"] = 0
	var lives_before: int = game._lives_left()
	game._on_player_killed(blue)
	_expect(blue["down"] and not blue["alive"], "blue didn't go down")
	red["pos"] = Vector2(blue["pos"]) + Vector2(12, 0)
	for _k in 120:
		game._update_revives(1.0 / 60.0)
		if blue["alive"]:
			break
	_expect(blue["alive"], "blue wasn't revived")
	_expect(game._lives_left() == lives_before, "the revive cost a life")
	# Blue down again with nobody to help: after the window it costs a team life
	blue["invuln"] = 0.0
	game._on_player_killed(blue)
	var reserve: int = game._reserve
	red["pos"] = game._player_start_pos(0)
	game._update_respawn(blue, game.REVIVE_WINDOW + 0.1)
	_expect(blue["alive"] and game._reserve == reserve - 1, "wreck didn't respawn for a life")
	await _frames(30)
	print("upgrades    %s" % ("ok" if _log.errors.size() == before else "errors"))
	game.queue_free()
	await _frames(2)

	var Campaign := load("res://scripts/campaign.gd")
	game_node.mode = "campaign"
	game_node.campaign_unlocked = 0
	for lv in Campaign.LEVELS.size():
		before = _log.errors.size()
		game_node.campaign_level = lv
		game = load("res://scenes/tank_game.tscn").instantiate()
		root.add_child(game)
		await _frames(FRAMES)
		# Set off every barrel
		for y in game.GRID_ROWS:
			for x in game.GRID_COLS:
				if game._grid[y][x] == game.Tile.BARREL:
					game._detonate_barrel(Vector2i(x, y))
		await _frames(30)
		# Hurt every tank one hit at a time (the Warlord calls for backup on the way)
		for _k in 40:
			if game._enemies.is_empty():
				break
			game._damage_enemy(0, 1)
			await _frames(2)
		# Mop up any reinforcements so the level clears
		for _k in 60:
			if game._level_done:
				break
			game._pending_spawns.clear()
			while not game._enemies.is_empty():
				game._damage_enemy(0, 99)
			await _frames(3)
		var ok: bool = _log.errors.size() == before and game._level_done
		print("level %-2d    %s%s" % [lv + 1, "ok" if ok else "errors", "" if game._level_done else " (didn't clear)"])
		if not game._level_done:
			_log.errors.append("level %d didn't clear" % (lv + 1))
		game.queue_free()
		await _frames(2)
	if game_node.campaign_unlocked != Campaign.LEVELS.size() - 1:
		_log.errors.append("campaign didn't unlock every level")

	OS.remove_logger(_log)
	if _log.errors.is_empty():
		print("SMOKE TEST PASSED")
		quit(0)
	else:
		printerr("SMOKE TEST FAILED: %d error(s)" % _log.errors.size())
		for e in _log.errors.slice(0, 30):
			printerr("  - " + e)
		quit(1)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_log.errors.append(what)
		printerr("  expected: " + what)


func _status() -> String:
	return "ok" if _log.errors.is_empty() else "errors"


func _frames(n: int) -> void:
	for i in n:
		await process_frame
