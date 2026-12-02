extends Node2D
## Brother Tanks — endless top-down tank battles. Built from Game1's Tank Arena (the game behind
## its red door): the same arena, tanks, bullets and stages, but standalone and endless.
## 27x27 grid of 20x20 px cells. You roll in from the red doorway in the left wall; enemies
## come through 3 doors on the other walls (top, right, bottom). Bullets fly at constant speed
## and bounce off walls, stone blocks and doorways. Clear a stage and the next one starts, with
## more and tougher tanks, forever (see _queue_stage_enemies). Lose your 3 lives and the run's
## over: Space / R to go again, Esc for the menu. Esc mid-game pauses.

const GRID_COLS := 27
const GRID_ROWS := 27
const CELL_SIZE := 20.0
const ARENA_ORIGIN := Vector2(306.0, 54.0)
const ARENA_SIZE := Vector2(GRID_COLS * CELL_SIZE, GRID_ROWS * CELL_SIZE)

## The red doorway in the left wall you roll in (and respawn) from.
const EXIT_DOOR_ROWS := Vector2i(12, 13)
## Three enemy spawn doors on the walls you didn't enter from (top, right, bottom).
const SPAWN_DOORS: Array[Dictionary] = [
	{"wall": "top", "cells": [Vector2i(12, -1), Vector2i(13, -1), Vector2i(14, -1)], "spawn_cell": Vector2i(13, 1), "dir": Vector2.DOWN},
	{"wall": "right", "cells": [Vector2i(27, 12), Vector2i(27, 13)], "spawn_cell": Vector2i(25, 12), "dir": Vector2.LEFT},
	{"wall": "bottom", "cells": [Vector2i(12, 27), Vector2i(13, 27), Vector2i(14, 27)], "spawn_cell": Vector2i(13, 25), "dir": Vector2.UP},
]

const PLAYER_SPEED := 105.0
const PLAYER_RADIUS := 8.5
## The player carries a small magazine of shells. Shells reload one at a time.
const PLAYER_MAX_SHELLS := 5
const PLAYER_SHELL_RELOAD := 1.3
const PLAYER_SHOT_GAP := 0.25
const PLAYER_BULLET_SPEED := 215.0
const PLAYER_BULLET_BOUNCES := 2
## Lives per visit. After losing one you respawn at the red door, briefly invulnerable.
const PLAYER_LIVES := 3
const RESPAWN_DELAY := 1.2
const RESPAWN_INVULN := 2.0

const TANK_RADIUS := 8.5
const BULLET_RADIUS := 3.5

enum Tile { EMPTY, STONE, WOOD }

## Enemy tier definitions:
## Tier 1: slow, slow fire, 0 bounces
## Tier 2: faster, faster fire, 1 bounce
## Tier 3: even faster, more shots (2-shot burst), slightly faster bullets, 1 bounce
const ENEMY_TIERS: Array[Dictionary] = [
	{
		"name": "Scout",
		"color": Color(0.95, 0.72, 0.2),
		"speed": 55.0,
		"fire_interval": 3.8,
		"burst": 1,
		"burst_delay": 0.0,
		"bullet_speed": 185.0,
		"bounces": 0,
		"points": 15,
	},
	{
		"name": "Striker",
		"color": Color(0.22, 0.85, 0.78),
		"speed": 84.0,
		"fire_interval": 2.6,
		"burst": 1,
		"burst_delay": 0.0,
		"bullet_speed": 195.0,
		"bounces": 1,
		"points": 25,
	},
	{
		"name": "Viper",
		"color": Color(0.78, 0.34, 1.0),
		"speed": 112.0,
		"fire_interval": 2.3,
		"burst": 2,
		"burst_delay": 0.24,
		"bullet_speed": 235.0,
		"bounces": 1,
		"points": 40,
		"bank_shots": true,
	},
]

## How far a shot is traced when an enemy checks whether it can hit you.
const SHOT_TRACE_LENGTH := 900.0
const SHOT_TRACE_STEP := 5.0
const BANK_SHOT_ANGLES := 72

const DOOR_COLOR := Color(1.0, 0.3, 0.3)
## Points for clearing a stage: this × the stage number (same scale as Elephant Gauntlet's waves).
const STAGE_BONUS := 50

var _grid: Array = []  # 2D array [y][x] of Tile
var _player: Dictionary = {}
var _enemies: Array[Dictionary] = []
var _bullets: Array[Dictionary] = []
var _particles: Array[Dictionary] = []
var _pending_spawns: Array[Dictionary] = []
var _door_flash: Array[float] = [0.0, 0.0, 0.0]

var _stage: int = 1
var _lives: int = PLAYER_LIVES
var _respawn_timer: float = -1.0
var _score: int = 0
var _high_score: int = 0
var _game_over: bool = false
var _game_over_time: float = 0.0
var _stage_clear_timer: float = -1.0
var _time: float = 0.0
var _shake: float = 0.0

var _touch_joystick: Control = null
var _aim_joystick: Control = null
var _using_mouse_aim: bool = true

@onready var _camera: Camera2D = $Camera2D
@onready var _camera_origin: Vector2 = $Camera2D.position
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	_score = Game.run_score()
	_high_score = maxi(Game.high_score, _score)
	_init_player()
	_setup_touch_controls()
	_start_stage(1)
	_hud.update_score(_score, _high_score)
	_hud.update_lives(_lives)


func _setup_touch_controls() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)

	var joy_script := preload("res://scripts/ui/virtual_joystick.gd")

	# Left thumb drives, right thumb aims; lifting the right thumb fires.
	_touch_joystick = joy_script.new()
	_touch_joystick.accent_color = DOOR_COLOR
	_touch_joystick.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_touch_joystick.offset_left = 28
	_touch_joystick.offset_top = -156
	_touch_joystick.offset_right = 152
	_touch_joystick.offset_bottom = -32
	layer.add_child(_touch_joystick)

	_aim_joystick = joy_script.new()
	_aim_joystick.accent_color = Color(1.0, 0.85, 0.4)
	_aim_joystick.zone_on_right = true
	_aim_joystick.deadzone = 0.2
	_aim_joystick.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_aim_joystick.offset_left = -152
	_aim_joystick.offset_top = -156
	_aim_joystick.offset_right = -28
	_aim_joystick.offset_bottom = -32
	layer.add_child(_aim_joystick)
	_aim_joystick.released.connect(_on_aim_released)

	layer.visible = Game.is_touch_device
	Game.touch_mode_changed.connect(func(enabled: bool) -> void: layer.visible = enabled)


func _player_start_pos() -> Vector2:
	return _cell_center(Vector2i(1, EXIT_DOOR_ROWS.x)) + Vector2(0.0, CELL_SIZE * 0.5)


func _init_player() -> void:
	var start_pos := _player_start_pos()
	_player = {
		"pos": start_pos,
		"vel": Vector2.ZERO,
		"body_angle": 0.0,
		"turret_angle": 0.0,
		"cooldown": 0.0,
		"shells": PLAYER_MAX_SHELLS,
		"reload": 0.0,
		"invuln": 0.0,
		"alive": true,
	}


## Lifting the aiming thumb fires: along the stick if it was pushed, or straight ahead on a tap.
func _on_aim_released(last_axis: Vector2) -> void:
	if _game_over or not _player.get("alive", false):
		return
	if last_axis.length() > 0.05:
		_player["turret_angle"] = last_axis.angle()
	_try_player_shoot()


func _aim_stick_axis() -> Vector2:
	if _aim_joystick and _aim_joystick.is_visible_in_tree():
		return _aim_joystick.axis
	return Vector2.ZERO


func _input(event: InputEvent) -> void:
	# Touches also arrive as fake mouse events; the joysticks handle touch, so skip those.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseMotion:
		_using_mouse_aim = true
	if _game_over or not _player.get("alive", false):
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_using_mouse_aim = true
		_try_player_shoot()


## Esc mid-game pauses. (The HUD, which keeps running while paused, unpauses: it gets the
## key first and marks it handled, so the same press can't pause again straight away.)
func _unhandled_input(event: InputEvent) -> void:
	if not _game_over and event.is_action_pressed("back"):
		_hud.set_paused(true)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_time += delta
	_update_camera_shake(delta)
	_update_particles(delta)
	for i in _door_flash.size():
		_door_flash[i] = maxf(0.0, _door_flash[i] - delta * 1.8)

	if _game_over:
		_game_over_time += delta
		# A moment's pause first, so mashing shoot when you die doesn't skip the score
		if _game_over_time > 0.8:
			if Input.is_action_just_pressed("restart") or Input.is_action_just_pressed("shoot"):
				Game.start_run()
			elif Input.is_action_just_pressed("back"):
				Game.go_to_menu()
		queue_redraw()
		return


	_update_respawn(delta)
	_update_player(delta)
	_update_pending_spawns(delta)
	_update_enemies(delta)
	_resolve_tank_pushes(delta)
	_update_bullets(delta)
	_check_stage_clear(delta)

	_hud.update_ammo(int(_player["shells"]), PLAYER_MAX_SHELLS, float(_player["reload"]) / PLAYER_SHELL_RELOAD)
	_hud.update_tanks_left(_enemies.size() + _pending_spawns.size())
	queue_redraw()


func _update_respawn(delta: float) -> void:
	if _player["alive"] or _respawn_timer < 0.0:
		return
	_respawn_timer -= delta
	if _respawn_timer > 0.0:
		return
	_respawn_timer = -1.0
	var pos := _player_start_pos()
	_player["pos"] = pos
	_player["body_angle"] = 0.0
	_player["turret_angle"] = 0.0
	_player["cooldown"] = 0.0
	_player["shells"] = PLAYER_MAX_SHELLS
	_player["reload"] = 0.0
	_player["invuln"] = RESPAWN_INVULN
	_player["alive"] = true
	_spawn_burst(pos, DOOR_COLOR, 12, 70.0)


func _update_player(delta: float) -> void:
	if not _player["alive"]:
		return
	_player["invuln"] = maxf(0.0, float(_player["invuln"]) - delta)
	_player["cooldown"] = maxf(0.0, float(_player["cooldown"]) - delta)
	if int(_player["shells"]) < PLAYER_MAX_SHELLS:
		_player["reload"] = float(_player["reload"]) + delta
		if float(_player["reload"]) >= PLAYER_SHELL_RELOAD:
			_player["reload"] = 0.0
			_player["shells"] = int(_player["shells"]) + 1
	else:
		_player["reload"] = 0.0

	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if _touch_joystick and _touch_joystick.is_visible_in_tree():
		var tdir: Vector2 = _touch_joystick.axis
		if tdir.length() > 0.12:
			move_dir = tdir
			_using_mouse_aim = false

	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var aim := _aim_stick_axis()
	if move_dir.length() > 0.05:
		_player["body_angle"] = move_dir.angle()
		if not _using_mouse_aim and aim == Vector2.ZERO:
			_player["turret_angle"] = move_dir.angle()
	if aim != Vector2.ZERO:
		_using_mouse_aim = false
		_player["turret_angle"] = aim.angle()

	if _using_mouse_aim and not Game.is_touch_device:
		var mouse_world := get_global_mouse_position()
		var to_mouse := mouse_world - Vector2(_player["pos"])
		if to_mouse.length() > 2.0:
			_player["turret_angle"] = to_mouse.angle()

	var next_pos := _move_tank_with_collision(_player["pos"], move_dir * PLAYER_SPEED * delta, PLAYER_RADIUS)
	_player["pos"] = next_pos

	if Input.is_action_just_pressed("shoot"):
		_try_player_shoot()


func _try_player_shoot() -> void:
	if float(_player["cooldown"]) > 0.0 or int(_player["shells"]) <= 0 or not _player["alive"]:
		return
	_player["cooldown"] = PLAYER_SHOT_GAP
	_player["shells"] = int(_player["shells"]) - 1
	var ang: float = _player["turret_angle"]
	var dir := Vector2.RIGHT.rotated(ang)
	var muzzle := Vector2(_player["pos"]) + dir * (PLAYER_RADIUS + 4.0)
	_spawn_bullet(muzzle, dir, PLAYER_BULLET_SPEED, PLAYER_BULLET_BOUNCES, true, Color(1.0, 0.42, 0.35))
	_spawn_burst(muzzle, Color(1.0, 0.8, 0.4), 5, 55.0)
	_shake = maxf(_shake, 2.0)


func _spawn_bullet(pos: Vector2, dir: Vector2, speed: float, max_bounces: int, from_player: bool, color: Color) -> void:
	_bullets.append({
		"pos": pos,
		"vel": dir.normalized() * speed,
		"bounces_left": max_bounces,
		"bounced": false,
		"from_player": from_player,
		"color": color,
		"age": 0.0,
	})


func _update_bullets(delta: float) -> void:
	var alive_bullets: Array[Dictionary] = []
	for b in _bullets:
		b["age"] = float(b["age"]) + delta
		var pos: Vector2 = b["pos"]
		b["prev_pos"] = pos
		var vel: Vector2 = b["vel"]
		var step := vel * delta
		var destroyed := false

		# Sub-step along movement so fast bullets never tunnel through 20px tiles.
		var steps := maxi(1, int(ceil(step.length() / 4.0)))
		var sub := step / float(steps)
		for _s in steps:
			var next := pos + sub
			var hit_info := _check_bullet_world_hit(pos, next)
			if hit_info["hit"]:
				var hit_tile: int = hit_info["tile"]
				var hit_cell: Vector2i = hit_info["cell"]
				if hit_tile == Tile.WOOD:
					_destroy_wood_box(hit_cell)
					_spawn_burst(next, Color(0.82, 0.55, 0.25), 8, 90.0)
					destroyed = true
					break
				if int(b["bounces_left"]) > 0:
					b["bounces_left"] = int(b["bounces_left"]) - 1
					b["bounced"] = true
					var n: Vector2 = hit_info["normal"]
					vel = vel.bounce(n)
					sub = sub.bounce(n)
					b["vel"] = vel
					pos += n * 1.5
					_spawn_burst(pos, Color(1.0, 0.9, 0.6), 4, 50.0)
				else:
					_spawn_burst(next, b["color"], 5, 65.0)
					destroyed = true
					break
			else:
				pos = next

			# Check tank hits
			if _check_bullet_tank_hit(pos, b):
				destroyed = true
				break

		if not destroyed:
			b["pos"] = pos
			alive_bullets.append(b)
	_bullets = _cancel_colliding_bullets(alive_bullets)


## Bullets that meet in mid-air knock each other out. Checks the closest approach over the
## whole frame so fast bullets flying head-on can't pass through each other.
func _cancel_colliding_bullets(bullets: Array[Dictionary]) -> Array[Dictionary]:
	var dead := {}
	var hit_dist := BULLET_RADIUS * 2.0
	for i in bullets.size():
		if dead.has(i):
			continue
		var a: Dictionary = bullets[i]
		var a0: Vector2 = a.get("prev_pos", a["pos"])
		var a_move: Vector2 = Vector2(a["pos"]) - a0
		for j in range(i + 1, bullets.size()):
			if dead.has(j):
				continue
			var b: Dictionary = bullets[j]
			# Let a burst's own shells fly together without wiping each other out.
			if bool(a["from_player"]) == bool(b["from_player"]) and float(a["age"]) < 0.3 and float(b["age"]) < 0.3:
				continue
			var b0: Vector2 = b.get("prev_pos", b["pos"])
			var rel0 := a0 - b0
			var rel_move := a_move - (Vector2(b["pos"]) - b0)
			var t := 0.0
			var mm := rel_move.length_squared()
			if mm > 0.0001:
				t = clampf(-rel0.dot(rel_move) / mm, 0.0, 1.0)
			if (rel0 + rel_move * t).length() <= hit_dist:
				dead[i] = true
				dead[j] = true
				var meet := a0.lerp(Vector2(a["pos"]), t)
				_spawn_burst(meet, Color(1.0, 0.95, 0.7), 9, 85.0)
				_spawn_burst(meet, b["color"], 5, 60.0)
				_shake = maxf(_shake, 1.5)
				break
	if dead.is_empty():
		return bullets
	var kept: Array[Dictionary] = []
	for i in bullets.size():
		if not dead.has(i):
			kept.append(bullets[i])
	return kept


func _check_bullet_world_hit(prev_pos: Vector2, next_pos: Vector2) -> Dictionary:
	var min_x := ARENA_ORIGIN.x
	var max_x := ARENA_ORIGIN.x + ARENA_SIZE.x
	var min_y := ARENA_ORIGIN.y
	var max_y := ARENA_ORIGIN.y + ARENA_SIZE.y

	# Border walls and all 4 doorways bounce/block bullets identically.
	if next_pos.x - BULLET_RADIUS < min_x:
		return {"hit": true, "normal": Vector2.RIGHT, "tile": Tile.STONE, "cell": Vector2i(-1, 0)}
	if next_pos.x + BULLET_RADIUS > max_x:
		return {"hit": true, "normal": Vector2.LEFT, "tile": Tile.STONE, "cell": Vector2i(GRID_COLS, 0)}
	if next_pos.y - BULLET_RADIUS < min_y:
		return {"hit": true, "normal": Vector2.DOWN, "tile": Tile.STONE, "cell": Vector2i(0, -1)}
	if next_pos.y + BULLET_RADIUS > max_y:
		return {"hit": true, "normal": Vector2.UP, "tile": Tile.STONE, "cell": Vector2i(0, GRID_ROWS)}

	# Check grid obstacles overlapping bullet circle
	var c0 := _world_to_cell(next_pos - Vector2(BULLET_RADIUS, BULLET_RADIUS))
	var c1 := _world_to_cell(next_pos + Vector2(BULLET_RADIUS, BULLET_RADIUS))
	for cy in range(maxi(0, c0.y), mini(GRID_ROWS - 1, c1.y) + 1):
		for cx in range(maxi(0, c0.x), mini(GRID_COLS - 1, c1.x) + 1):
			var t: int = _grid[cy][cx]
			if t == Tile.EMPTY:
				continue
			var rect := _cell_rect(Vector2i(cx, cy))
			var closest := next_pos.clamp(rect.position, rect.end)
			if next_pos.distance_squared_to(closest) <= BULLET_RADIUS * BULLET_RADIUS:
				# Determine bounce normal from previous position relative to tile center
				var diff := prev_pos - rect.get_center()
				var normal := Vector2.RIGHT if diff.x > 0 else Vector2.LEFT
				if absf(diff.y) > absf(diff.x):
					normal = Vector2.DOWN if diff.y > 0 else Vector2.UP
				return {"hit": true, "normal": normal, "tile": t, "cell": Vector2i(cx, cy)}
	return {"hit": false}


func _check_bullet_tank_hit(pos: Vector2, b: Dictionary) -> bool:
	var from_player: bool = b["from_player"]
	# Player can be hit by enemy bullets, or by own bounced bullet after brief grace
	if _player["alive"]:
		var can_hit_player := (not from_player) or (int(b["bounces_left"]) < PLAYER_BULLET_BOUNCES and float(b["age"]) > 0.18)
		can_hit_player = can_hit_player and float(_player["invuln"]) <= 0.0
		if can_hit_player and pos.distance_to(_player["pos"]) <= PLAYER_RADIUS + BULLET_RADIUS:
			_on_player_killed()
			return true

	# Enemy tanks
	for i in _enemies.size():
		var e: Dictionary = _enemies[i]
		# Player bullets always hurt enemies; enemy bullets only hurt other enemies after bouncing
		var can_hit_enemy := from_player or (bool(b["bounced"]) and float(b["age"]) > 0.2)
		if can_hit_enemy and pos.distance_to(e["pos"]) <= TANK_RADIUS + BULLET_RADIUS:
			_kill_enemy(i)
			return true
	return false


func _destroy_wood_box(cell: Vector2i) -> void:
	if cell.x < 0 or cell.x >= GRID_COLS or cell.y < 0 or cell.y >= GRID_ROWS:
		return
	if _grid[cell.y][cell.x] == Tile.WOOD:
		_grid[cell.y][cell.x] = Tile.EMPTY
		_add_points(2)
		_shake = maxf(_shake, 2.0)


func _kill_enemy(index: int) -> void:
	var e: Dictionary = _enemies[index]
	var tier: Dictionary = ENEMY_TIERS[int(e["tier"])]
	_spawn_burst(e["pos"], tier["color"], 16, 125.0)
	_spawn_burst(e["pos"], Color(1.0, 0.75, 0.25), 10, 80.0)
	_shake = maxf(_shake, 5.0)
	_add_points(int(tier["points"]))
	_enemies.remove_at(index)


func _on_player_killed() -> void:
	if _game_over or not _player["alive"]:
		return
	_player["alive"] = false
	_lives -= 1
	_hud.update_lives(_lives)
	_spawn_burst(_player["pos"], DOOR_COLOR, 22, 140.0)
	_spawn_burst(_player["pos"], Color(1.0, 0.85, 0.3), 12, 90.0)
	if _lives > 0:
		_shake = 8.0
		_respawn_timer = RESPAWN_DELAY
		_hud.show_banner("TANK DOWN  -  %d %s LEFT" % [_lives, "LIFE" if _lives == 1 else "LIVES"])
		return
	_game_over = true
	_game_over_time = 0.0
	_shake = 10.0
	var new_best := Game.end_run(_stage)
	_hud.show_game_over(_score, Game.high_score, _stage, new_best)


func _update_enemies(delta: float) -> void:
	for e in _enemies:
		var tier: Dictionary = ENEMY_TIERS[int(e["tier"])]
		var pos: Vector2 = e["pos"]
		var to_player := Vector2(_player["pos"]) - pos
		var dist := to_player.length()

		# Turret smoothly tracks the player, or a locked-in bank shot angle
		var desired_turret := to_player.angle()
		if float(e["aim_lock_time"]) > 0.0:
			e["aim_lock_time"] = float(e["aim_lock_time"]) - delta
			desired_turret = float(e["aim_lock"])
		e["turret_angle"] = lerp_angle(float(e["turret_angle"]), desired_turret, minf(1.0, delta * 5.0))

		# Steering: move toward player at medium range, strafe/wander if blocked
		e["steer_timer"] = float(e["steer_timer"]) - delta
		if float(e["steer_timer"]) <= 0.0:
			e["steer_timer"] = randf_range(0.5, 1.1)
			var base_dir := to_player.normalized() if dist > 110.0 else to_player.normalized().rotated(PI * 0.45 * (1.0 if randf() < 0.5 else -1.0))
			if _is_direction_blocked(pos, base_dir, 26.0):
				var best_dir := base_dir.rotated(PI * 0.5)
				for a in [PI * 0.5, -PI * 0.5, PI * 0.25, -PI * 0.25, PI]:
					var cand := base_dir.rotated(a)
					if not _is_direction_blocked(pos, cand, 28.0):
						best_dir = cand
						break
				e["move_dir"] = best_dir
			else:
				e["move_dir"] = base_dir

		var mdir: Vector2 = e["move_dir"]
		var next_pos := _move_tank_with_collision(pos, mdir * float(tier["speed"]) * delta, TANK_RADIUS)
		if next_pos.distance_to(pos) < 0.15 and float(e["steer_timer"]) > 0.15:
			e["steer_timer"] = 0.05  # Pick a new direction quickly when stuck
		e["pos"] = next_pos
		if mdir.length() > 0.05:
			e["body_angle"] = lerp_angle(float(e["body_angle"]), mdir.angle(), minf(1.0, delta * 8.0))

		# Firing logic (supports multi-shot bursts for Tier 3)
		if int(e["burst_left"]) > 0:
			e["burst_timer"] = float(e["burst_timer"]) - delta
			if float(e["burst_timer"]) <= 0.0:
				_fire_enemy_shot(e, tier)
				e["burst_left"] = int(e["burst_left"]) - 1
				e["burst_timer"] = float(tier["burst_delay"])
		else:
			e["fire_timer"] = float(e["fire_timer"]) - delta
			if float(e["fire_timer"]) <= 0.0 and _player["alive"]:
				# Only shoot along a path that can actually reach the player.
				var shot := _find_enemy_shot(e, tier)
				if is_nan(shot):
					e["fire_timer"] = 0.3
				elif absf(angle_difference(float(e["turret_angle"]), shot)) < 0.12:
					e["turret_angle"] = shot
					e["aim_lock"] = shot
					e["aim_lock_time"] = float(tier["burst_delay"]) * float(tier["burst"]) + 0.15
					_fire_enemy_shot(e, tier)
					e["burst_left"] = int(tier["burst"]) - 1
					e["burst_timer"] = float(tier["burst_delay"])
					e["fire_timer"] = float(tier["fire_interval"]) * randf_range(0.85, 1.15)
				else:
					# Swing the turret onto the shot, then re-check before firing.
					e["aim_lock"] = shot
					e["aim_lock_time"] = 0.6
					e["fire_timer"] = 0.05


## Returns an angle that hits the player, or NAN if there is none. Every tank shoots
## directly when it has a clear line; tiers with "bank_shots" also look for one-bounce shots.
func _find_enemy_shot(e: Dictionary, tier: Dictionary) -> float:
	var pos: Vector2 = e["pos"]
	var direct := (Vector2(_player["pos"]) - pos).angle()
	if _trace_shot(pos, direct, 0):
		return direct
	if not tier.get("bank_shots", false) or int(tier["bounces"]) < 1:
		return NAN
	# Keep a bank shot we already lined up while it still works, instead of searching again.
	if float(e["aim_lock_time"]) > 0.0 and _trace_shot(pos, float(e["aim_lock"]), 1):
		return float(e["aim_lock"])
	var best := NAN
	var best_diff := INF
	for k in BANK_SHOT_ANGLES:
		var ang := TAU * float(k) / float(BANK_SHOT_ANGLES)
		if _trace_shot(pos, ang, 1):
			var diff := absf(angle_difference(float(e["turret_angle"]), ang))
			if diff < best_diff:
				best_diff = diff
				best = ang
	return best


## Simulates a bullet from a tank at `from` and reports whether it reaches the player.
## Wooden boxes and running out of bounces end the trace.
func _trace_shot(from: Vector2, angle: float, bounces: int) -> bool:
	var dir := Vector2.RIGHT.rotated(angle)
	var pos := from + dir * (TANK_RADIUS + 4.0)
	var target: Vector2 = _player["pos"]
	var reach := PLAYER_RADIUS + BULLET_RADIUS
	var travelled := 0.0
	while travelled < SHOT_TRACE_LENGTH:
		var next := pos + dir * SHOT_TRACE_STEP
		var hit_info := _check_bullet_world_hit(pos, next)
		if hit_info["hit"]:
			if int(hit_info["tile"]) == Tile.WOOD or bounces <= 0:
				return false
			bounces -= 1
			var n: Vector2 = hit_info["normal"]
			dir = dir.bounce(n)
			pos += n * 1.5
		else:
			pos = next
		travelled += SHOT_TRACE_STEP
		if pos.distance_to(target) <= reach:
			return true
	return false


func _fire_enemy_shot(e: Dictionary, tier: Dictionary) -> void:
	var dir := Vector2.RIGHT.rotated(float(e["turret_angle"]))
	var muzzle := Vector2(e["pos"]) + dir * (TANK_RADIUS + 4.0)
	_spawn_bullet(muzzle, dir, float(tier["bullet_speed"]), int(tier["bounces"]), false, tier["color"].lightened(0.25))
	_spawn_burst(muzzle, tier["color"], 4, 45.0)


func _is_direction_blocked(pos: Vector2, dir: Vector2, look_ahead: float) -> bool:
	var probe := pos + dir.normalized() * look_ahead
	if probe.x < ARENA_ORIGIN.x + 10.0 or probe.x > ARENA_ORIGIN.x + ARENA_SIZE.x - 10.0:
		return true
	if probe.y < ARENA_ORIGIN.y + 10.0 or probe.y > ARENA_ORIGIN.y + ARENA_SIZE.y - 10.0:
		return true
	var cell := _world_to_cell(probe)
	if cell.x >= 0 and cell.x < GRID_COLS and cell.y >= 0 and cell.y < GRID_ROWS:
		return _grid[cell.y][cell.x] != Tile.EMPTY
	return false


## Softly push tanks apart when they run into each other.
func _resolve_tank_pushes(_delta: float) -> void:
	var all_tanks: Array[Dictionary] = []
	if _player["alive"]:
		all_tanks.append(_player)
	for e in _enemies:
		all_tanks.append(e)

	var min_dist := TANK_RADIUS * 2.0
	for i in all_tanks.size():
		for j in range(i + 1, all_tanks.size()):
			var a: Dictionary = all_tanks[i]
			var b: Dictionary = all_tanks[j]
			var diff := Vector2(b["pos"]) - Vector2(a["pos"])
			var d := diff.length()
			if d < min_dist:
				var n := diff / d if d > 0.001 else Vector2.RIGHT.rotated(randf() * TAU)
				var push := (min_dist - d) * 0.5
				a["pos"] = _move_tank_with_collision(a["pos"], -n * push, TANK_RADIUS)
				b["pos"] = _move_tank_with_collision(b["pos"], n * push, TANK_RADIUS)


func _move_tank_with_collision(pos: Vector2, delta_move: Vector2, radius: float) -> Vector2:
	var p := pos
	p.x += delta_move.x
	p = _clamp_and_push_out(p, radius)
	p.y += delta_move.y
	p = _clamp_and_push_out(p, radius)
	return p


func _clamp_and_push_out(pos: Vector2, radius: float) -> Vector2:
	var p := pos
	var min_x := ARENA_ORIGIN.x + radius
	var max_x := ARENA_ORIGIN.x + ARENA_SIZE.x - radius
	var min_y := ARENA_ORIGIN.y + radius
	var max_y := ARENA_ORIGIN.y + ARENA_SIZE.y - radius
	p.x = clampf(p.x, min_x, max_x)
	p.y = clampf(p.y, min_y, max_y)

	var c0 := _world_to_cell(p - Vector2(radius, radius))
	var c1 := _world_to_cell(p + Vector2(radius, radius))
	for cy in range(maxi(0, c0.y), mini(GRID_ROWS - 1, c1.y) + 1):
		for cx in range(maxi(0, c0.x), mini(GRID_COLS - 1, c1.x) + 1):
			if _grid[cy][cx] == Tile.EMPTY:
				continue
			var rect := _cell_rect(Vector2i(cx, cy))
			var closest := p.clamp(rect.position, rect.end)
			var diff := p - closest
			var d2 := diff.length_squared()
			if d2 < radius * radius:
				var d := sqrt(d2)
				if d > 0.0001:
					p += (diff / d) * (radius - d)
				else:
					p.y = rect.position.y - radius
	return p


func _check_stage_clear(delta: float) -> void:
	if _enemies.is_empty() and _pending_spawns.is_empty():
		if _stage_clear_timer < 0.0:
			_stage_clear_timer = 1.4
			var bonus := _stage * STAGE_BONUS
			_add_points(bonus)
			_hud.show_banner("STAGE %d CLEAR  +%d" % [_stage, bonus])
		else:
			_stage_clear_timer -= delta
			if _stage_clear_timer <= 0.0:
				_stage_clear_timer = -1.0
				_start_stage(_stage + 1)


func _start_stage(stage_num: int) -> void:
	_stage = stage_num
	_bullets.clear()
	_enemies.clear()
	_pending_spawns.clear()
	_build_stage_grid(stage_num)
	_queue_stage_enemies(stage_num)
	_hud.update_stage(_stage)
	_hud.show_banner("STAGE %d" % _stage)


func _build_stage_grid(stage_num: int) -> void:
	_grid.clear()
	for y in GRID_ROWS:
		var row: Array[int] = []
		row.resize(GRID_COLS)
		row.fill(Tile.EMPTY)
		_grid.append(row)

	# Keep spawn/exit doorway zones clear
	var clear_zones: Array[Rect2i] = [
		Rect2i(0, 10, 4, 7),    # Left exit door zone
		Rect2i(11, 0, 5, 4),    # Top spawn door zone
		Rect2i(23, 10, 4, 7),   # Right spawn door zone
		Rect2i(11, 23, 5, 4),   # Bottom spawn door zone
	]

	# Symmetric stone pillars + wooden box clusters that escalate with stage.
	# Stages 1-8 use clean hand-crafted layouts (alternating between denser cover and
	# more open arenas); Stage 9+ cycles through Stages 3-8 so layouts stay crisp.
	var stone_coords: Array[Vector2i] = []
	var wood_coords: Array[Vector2i] = []
	var layout := stage_num if stage_num <= 8 else 3 + ((stage_num - 3) % 6)

	match layout:
		1:
			# Balanced classic: 4 small stone pillars + wooden center cross
			stone_coords = [
				Vector2i(8, 7), Vector2i(8, 8), Vector2i(18, 7), Vector2i(18, 8),
				Vector2i(8, 18), Vector2i(8, 19), Vector2i(18, 18), Vector2i(18, 19),
			]
			for y in range(11, 16):
				wood_coords.append(Vector2i(13, y))
			for x in range(11, 16):
				wood_coords.append(Vector2i(x, 13))
		2:
			# Four Bunkers: vertical stone walls + wooden barricades
			for y in range(6, 10):
				stone_coords.append(Vector2i(7, y))
				stone_coords.append(Vector2i(19, y))
			for y in range(17, 21):
				stone_coords.append(Vector2i(7, y))
				stone_coords.append(Vector2i(19, y))
			for x in range(10, 17):
				wood_coords.append(Vector2i(x, 7))
				wood_coords.append(Vector2i(x, 19))
			wood_coords.append_array([Vector2i(13, 12), Vector2i(13, 14), Vector2i(12, 13), Vector2i(14, 13)])
		3:
			# Open Crossfire (fewer obstacles): wide sightlines + 4 small 2x2 stone blocks
			_add_mirrored_rect(stone_coords, 8, 8, 2, 2)
			_add_mirrored_rect(wood_coords, 12, 12, 1, 1)
		4:
			# Twin Fortresses (more obstacles): stone brackets + wooden center wall
			_add_mirrored_rect(stone_coords, 6, 5, 4, 1)
			_add_mirrored_rect(stone_coords, 6, 6, 1, 3)
			for y in range(9, 18):
				if y != 13:
					wood_coords.append(Vector2i(13, y))
			_add_mirrored_rect(wood_coords, 9, 10, 1, 2)
		5:
			# Minimalist Pillars (fewer obstacles): 4 clean stone bars for bank shots
			_add_mirrored_rect(stone_coords, 9, 5, 3, 1)
			_add_mirrored_rect(wood_coords, 6, 12, 1, 3)
		6:
			# The Courtyard (more obstacles): central stone ring with wooden gates + corner pillars
			_add_mirrored_rect(stone_coords, 5, 5, 2, 2)
			_add_mirrored_rect(stone_coords, 9, 9, 3, 1)
			_add_mirrored_rect(stone_coords, 9, 10, 1, 2)
			for x in range(12, 15):
				wood_coords.append(Vector2i(x, 9))
				wood_coords.append(Vector2i(x, 17))
			for y in range(12, 15):
				wood_coords.append(Vector2i(9, y))
				wood_coords.append(Vector2i(17, y))
		7:
			# Parallel Lanes (more obstacles): clean horizontal stone dividers + wooden gates
			_add_mirrored_rect(stone_coords, 6, 6, 5, 1)
			_add_mirrored_rect(stone_coords, 5, 11, 1, 2)
			for y in range(6, 10):
				wood_coords.append(Vector2i(13, y))
				wood_coords.append(Vector2i(13, GRID_ROWS - 1 - y))
			wood_coords.append_array([Vector2i(11, 13), Vector2i(12, 13), Vector2i(14, 13), Vector2i(15, 13)])
		8:
			# Sparse Diamond (fewer obstacles): 4 diagonal stone chevrons + light wood cover
			_add_mirrored_rect(stone_coords, 7, 7, 2, 1)
			_add_mirrored_rect(stone_coords, 7, 8, 1, 1)
			_add_mirrored_rect(wood_coords, 11, 6, 1, 2)

	for c in stone_coords:
		if not _in_clear_zone(c, clear_zones):
			_grid[c.y][c.x] = Tile.STONE
	for c in wood_coords:
		if not _in_clear_zone(c, clear_zones) and _grid[c.y][c.x] == Tile.EMPTY:
			_grid[c.y][c.x] = Tile.WOOD

	# Make sure player isn't standing inside an obstacle on stage transition
	var pcell := _world_to_cell(_player["pos"])
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cc := pcell + Vector2i(dx, dy)
			if cc.x >= 0 and cc.x < GRID_COLS and cc.y >= 0 and cc.y < GRID_ROWS:
				_grid[cc.y][cc.x] = Tile.EMPTY


func _add_mirrored_rect(out: Array[Vector2i], x0: int, y0: int, w: int, h: int) -> void:
	for dy in h:
		for dx in w:
			var cx := x0 + dx
			var cy := y0 + dy
			out.append(Vector2i(cx, cy))
			out.append(Vector2i(GRID_COLS - 1 - cx, cy))
			out.append(Vector2i(cx, GRID_ROWS - 1 - cy))
			out.append(Vector2i(GRID_COLS - 1 - cx, GRID_ROWS - 1 - cy))


func _in_clear_zone(cell: Vector2i, zones: Array[Rect2i]) -> bool:
	for z in zones:
		if z.has_point(cell):
			return true
	return false


func _queue_stage_enemies(stage_num: int) -> void:
	var tiers: Array[int] = []
	match stage_num:
		1:
			tiers = [0, 0]
		2:
			tiers = [0, 0, 1]
		3:
			tiers = [0, 1, 1, 0]
		4:
			tiers = [0, 1, 1, 2]
		_:
			# Endless: one more tank a stage (up to 14), and from stage 10 Vipers come every
			# other tank instead of every third, and Scouts stop coming from stage 16
			var total := mini(14, 3 + stage_num)
			var viper_every := 3 if stage_num < 10 else 2
			for i in total:
				if i % viper_every == viper_every - 1:
					tiers.append(2)
				elif i % 2 == 1 or stage_num >= 16:
					tiers.append(1)
				else:
					tiers.append(0)

	for i in tiers.size():
		var door_idx := i % SPAWN_DOORS.size()
		_pending_spawns.append({
			"tier": tiers[i],
			"door_idx": door_idx,
			"delay": 0.45 + float(i / 3) * 2.2 + float(i % 3) * 0.35,
		})


func _update_pending_spawns(delta: float) -> void:
	var remaining: Array[Dictionary] = []
	for s in _pending_spawns:
		s["delay"] = float(s["delay"]) - delta
		if float(s["delay"]) <= 0.0:
			var door_idx: int = s["door_idx"]
			var door: Dictionary = SPAWN_DOORS[door_idx]
			var spawn_pos := _cell_center(door["spawn_cell"])
			var dir: Vector2 = door["dir"]
			var tier_idx: int = s["tier"]
			var tier: Dictionary = ENEMY_TIERS[tier_idx]
			_enemies.append({
				"tier": tier_idx,
				"pos": spawn_pos,
				"body_angle": dir.angle(),
				"turret_angle": dir.angle(),
				"move_dir": dir,
				"steer_timer": 0.4,
				"fire_timer": float(tier["fire_interval"]) * randf_range(0.5, 0.9),
				"burst_left": 0,
				"burst_timer": 0.0,
				"aim_lock": 0.0,
				"aim_lock_time": 0.0,
			})
			_door_flash[door_idx] = 1.0
			_spawn_burst(spawn_pos, tier["color"], 8, 60.0)
		else:
			remaining.append(s)
	_pending_spawns = remaining


func _add_points(points: int) -> void:
	_score = Game.add_run_points(points)
	_high_score = maxi(_high_score, _score)
	_hud.update_score(_score, _high_score)


func _spawn_burst(pos: Vector2, color: Color, count: int, speed: float) -> void:
	for _i in count:
		var ang := randf() * TAU
		var spd := randf_range(speed * 0.35, speed)
		_particles.append({
			"pos": pos,
			"vel": Vector2.RIGHT.rotated(ang) * spd,
			"life": randf_range(0.2, 0.45),
			"max_life": 0.45,
			"color": color,
			"size": randf_range(2.0, 4.5),
		})


func _update_particles(delta: float) -> void:
	var alive: Array[Dictionary] = []
	for p in _particles:
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) > 0.0:
			p["pos"] = Vector2(p["pos"]) + Vector2(p["vel"]) * delta
			p["vel"] = Vector2(p["vel"]) * (1.0 - minf(1.0, delta * 5.0))
			alive.append(p)
	_particles = alive


func _update_camera_shake(delta: float) -> void:
	if _shake > 0.1:
		_camera.position = _camera_origin + Vector2(randf_range(-_shake, _shake), randf_range(-_shake, _shake))
		_shake = lerpf(_shake, 0.0, minf(1.0, delta * 14.0))
	else:
		_shake = 0.0
		_camera.position = _camera_origin


func _cell_center(cell: Vector2i) -> Vector2:
	return ARENA_ORIGIN + (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE


func _cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(ARENA_ORIGIN + Vector2(cell) * CELL_SIZE, Vector2(CELL_SIZE, CELL_SIZE))


func _world_to_cell(pos: Vector2) -> Vector2i:
	var rel := (pos - ARENA_ORIGIN) / CELL_SIZE
	return Vector2i(floori(rel.x), floori(rel.y))


func _draw() -> void:
	_draw_floor_and_walls()
	_draw_obstacles()
	_draw_doors()
	_draw_bullets()
	for e in _enemies:
		var tier: Dictionary = ENEMY_TIERS[int(e["tier"])]
		_draw_tank(e["pos"], e["body_angle"], e["turret_angle"], tier["color"], int(e["tier"]) + 1)
	if _player.get("alive", false):
		_draw_aim_line(_aim_stick_axis() != Vector2.ZERO)
	if _player.get("alive", false):
		var invuln := float(_player["invuln"])
		# Blink while invulnerable after a respawn, with a fading shield ring.
		if invuln <= 0.0 or fmod(_time, 0.2) < 0.13:
			_draw_tank(_player["pos"], _player["body_angle"], _player["turret_angle"], DOOR_COLOR, 0)
		if invuln > 0.0:
			var a := clampf(invuln / RESPAWN_INVULN, 0.0, 1.0)
			draw_arc(_player["pos"], PLAYER_RADIUS + 5.0, 0.0, TAU, 28, Color(1.0, 0.75, 0.7, 0.7 * a), 1.5)
	_draw_particles()


## Dashed line from the barrel showing where the tank is aiming. It's always there, faint,
## and gets brighter while you hold the aiming stick. It stops where the shot would first hit.
func _draw_aim_line(aiming: bool) -> void:
	var dir := Vector2.RIGHT.rotated(float(_player["turret_angle"]))
	var start := Vector2(_player["pos"]) + dir * (PLAYER_RADIUS + 6.0)
	var reach := _aim_line_length(start, dir, 150.0)
	var has_shell := int(_player["shells"]) > 0
	var col := Color(1.0, 0.85, 0.4) if has_shell else Color(1.0, 0.4, 0.35)
	var base_alpha := 0.8 if aiming else 0.35
	var dist := 0.0
	while dist < reach:
		var seg := minf(7.0, reach - dist)
		var fade := 1.0 - dist / 170.0
		var a := start + dir * dist
		draw_line(a, a + dir * seg, Color(col, base_alpha * fade), 2.0)
		dist += 14.0
	# Small crosshair at the end of the line
	var tip := start + dir * reach
	var side := dir.orthogonal() * 3.5
	draw_line(tip - side, tip + side, Color(col, base_alpha * 0.9), 2.0)


## How far the aim line runs before reaching a wall, a block, or `max_len`.
func _aim_line_length(start: Vector2, dir: Vector2, max_len: float) -> float:
	var d := 0.0
	var pos := start
	while d < max_len:
		var next := pos + dir * 4.0
		if _check_bullet_world_hit(pos, next)["hit"]:
			return d
		pos = next
		d += 4.0
	return max_len


func _draw_floor_and_walls() -> void:
	# Outer stone border
	var outer := Rect2(ARENA_ORIGIN - Vector2(CELL_SIZE, CELL_SIZE), ARENA_SIZE + Vector2(CELL_SIZE * 2.0, CELL_SIZE * 2.0))
	draw_rect(outer, Color(0.14, 0.15, 0.2), true)
	draw_rect(outer, Color(0.05, 0.06, 0.09), false, 2.0)

	# Checkerboard grid floor matching Snake hub
	for y in GRID_ROWS:
		for x in GRID_COLS:
			var c := Color(0.075, 0.085, 0.125) if (x + y) % 2 == 0 else Color(0.065, 0.075, 0.11)
			draw_rect(_cell_rect(Vector2i(x, y)), c, true)

	# Stone wall bricks around border
	for x in range(-1, GRID_COLS + 1):
		_draw_stone_block(_cell_rect(Vector2i(x, -1)))
		_draw_stone_block(_cell_rect(Vector2i(x, GRID_ROWS)))
	for y in range(0, GRID_ROWS):
		_draw_stone_block(_cell_rect(Vector2i(-1, y)))
		_draw_stone_block(_cell_rect(Vector2i(GRID_COLS, y)))


func _draw_obstacles() -> void:
	for y in GRID_ROWS:
		for x in GRID_COLS:
			var t: int = _grid[y][x]
			if t == Tile.STONE:
				_draw_stone_block(_cell_rect(Vector2i(x, y)))
			elif t == Tile.WOOD:
				_draw_wood_box(_cell_rect(Vector2i(x, y)))


func _draw_stone_block(rect: Rect2) -> void:
	draw_rect(rect, Color(0.24, 0.26, 0.33), true)
	draw_rect(rect.grow(-2.0), Color(0.32, 0.35, 0.43), true)
	draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(rect.size.x - 4, 2)), Color(0.45, 0.49, 0.58), true)
	draw_rect(rect, Color(0.1, 0.11, 0.15), false, 1.0)


func _draw_wood_box(rect: Rect2) -> void:
	draw_rect(rect, Color(0.42, 0.26, 0.12), true)
	draw_rect(rect.grow(-2.0), Color(0.62, 0.4, 0.18), true)
	# Plank cross brace
	draw_line(rect.position + Vector2(3, 3), rect.end - Vector2(3, 3), Color(0.38, 0.22, 0.09), 2.0)
	draw_line(Vector2(rect.end.x - 3, rect.position.y + 3), Vector2(rect.position.x + 3, rect.end.y - 3), Color(0.38, 0.22, 0.09), 2.0)
	draw_rect(rect, Color(0.2, 0.11, 0.05), false, 1.0)


func _draw_doors() -> void:
	var pulse := 0.5 + 0.5 * sin(_time * 3.0)
	# Red exit doorway on left wall
	var exit_rect := Rect2(
		ARENA_ORIGIN + Vector2(-CELL_SIZE, EXIT_DOOR_ROWS.x * CELL_SIZE),
		Vector2(CELL_SIZE, (EXIT_DOOR_ROWS.y - EXIT_DOOR_ROWS.x + 1) * CELL_SIZE)
	)
	draw_rect(exit_rect.grow(3.0), Color(DOOR_COLOR, 0.25 + 0.15 * pulse), true)
	draw_rect(exit_rect, Color(0.02, 0.02, 0.04), true)
	draw_rect(exit_rect, DOOR_COLOR, false, 2.0)
	draw_rect(Rect2(exit_rect.end.x - 3.0, exit_rect.position.y, 3.0, exit_rect.size.y), DOOR_COLOR.lightened(0.4), true)

	# 3 Enemy spawn doors on top, right, bottom walls
	for i in SPAWN_DOORS.size():
		var d: Dictionary = SPAWN_DOORS[i]
		var cells: Array = d["cells"]
		var r := _cell_rect(cells[0])
		for k in range(1, cells.size()):
			r = r.merge(_cell_rect(cells[k]))
		var flash: float = _door_flash[i]
		var door_col := Color(0.9, 0.55, 0.2).lerp(Color(1.0, 0.9, 0.5), flash)
		draw_rect(r.grow(2.0), Color(door_col, 0.2 + 0.4 * flash), true)
		draw_rect(r, Color(0.08, 0.05, 0.06), true)
		draw_rect(r, door_col, false, 2.0)


func _draw_tank(pos: Vector2, body_angle: float, turret_angle: float, color: Color, tier_num: int) -> void:
	# Shadow
	draw_circle(pos + Vector2(1.5, 2.5), TANK_RADIUS, Color(0, 0, 0, 0.35))

	# Tank treads + hull rotated by body_angle
	draw_set_transform(pos, body_angle, Vector2.ONE)
	draw_rect(Rect2(-9, -8, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-9, 4, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-8, -6, 16, 12), color.darkened(0.2), true)
	draw_rect(Rect2(-6, -4, 12, 8), color, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Turret + barrel rotated by turret_angle
	draw_set_transform(pos, turret_angle, Vector2.ONE)
	draw_rect(Rect2(0, -2, 12, 4), color.lightened(0.25), true)
	draw_circle(Vector2.ZERO, 4.8, color.lightened(0.15))
	draw_circle(Vector2.ZERO, 4.8, Color(0.05, 0.06, 0.09), false, 1.0)
	if tier_num >= 2:
		draw_circle(Vector2(-2.0, 0.0), 1.5, Color.WHITE)
	if tier_num >= 3:
		draw_rect(Rect2(2, -3.5, 9, 1.5), color.lightened(0.4), true)
		draw_rect(Rect2(2, 2.0, 9, 1.5), color.lightened(0.4), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bullets() -> void:
	for b in _bullets:
		var pos: Vector2 = b["pos"]
		var col: Color = b["color"]
		draw_circle(pos, BULLET_RADIUS + 2.0, Color(col, 0.3))
		draw_circle(pos, BULLET_RADIUS, col)
		draw_circle(pos, BULLET_RADIUS * 0.45, Color.WHITE)


func _draw_particles() -> void:
	for p in _particles:
		var a := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var sz: float = p["size"] * a
		draw_rect(Rect2(Vector2(p["pos"]) - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), Color(p["color"], a), true)
