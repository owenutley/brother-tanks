extends SceneTree
## Smoke test: runs the menu, then the tank game (stage 1, then a later endless stage, then
## pause and game over) and fails on any script error. Being a -s script, it never touches
## your save file.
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

	var menu: Node = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	await _frames(FRAMES)
	menu.queue_free()
	await _frames(2)
	print("menu        %s" % _status())

	var before := _log.errors.size()
	var game: Node = load("res://scenes/tank_game.tscn").instantiate()
	root.add_child(game)
	await _frames(FRAMES * 2)
	game._start_stage(12)  # deep into the endless stages: Vipers every other tank
	await _frames(FRAMES * 2)
	game._hud.set_paused(true)
	await _frames(10)
	game._hud.set_paused(false)
	for i in 3:
		game._player["invuln"] = 0.0
		game._on_player_killed()
		game._respawn_timer = 0.0
		await _frames(5)
	await _frames(FRAMES)
	print("tank game   %s" % ("ok" if _log.errors.size() == before else "errors"))
	game.queue_free()
	await _frames(2)

	OS.remove_logger(_log)
	if _log.errors.is_empty():
		print("SMOKE TEST PASSED")
		quit(0)
	else:
		printerr("SMOKE TEST FAILED: %d error(s)" % _log.errors.size())
		for e in _log.errors.slice(0, 30):
			printerr("  - " + e)
		quit(1)


func _status() -> String:
	return "ok" if _log.errors.is_empty() else "errors"


func _frames(n: int) -> void:
	for i in n:
		await process_frame
