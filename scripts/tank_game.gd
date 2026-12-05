extends Node2D
## Brother Tanks — top-down tank battles. Built from Game1's Tank Arena (the game behind its red
## door): the same arena, tanks, bullets and stages, standalone, with three ways to play:
##   * Endless: stage after stage of more and tougher tanks (see _queue_stage_enemies).
##   * Campaign: 10 hand-made levels (scripts/campaign.gd), with water, explosive barrels,
##     Brutes and, at the end, the Warlord.
##   * Either of those as LAN co-op: the red brother hosts, the blue brother joins (see net.gd).
## Endless: after each stage every brother picks 1 of 3 upgrades (UPGRADES).
## Brothers: a shell fired through your brother is supercharged (bigger, faster, punches through
## tanks) instead of hurting him, and a brother who goes down leaves a wreck the other can drive
## up to and revive, for free, before it costs a team life.
##
## 19x13 grid of 20x20 px cells, wide for a phone held sideways; the camera zooms in 2x and
## centres the arena, leaving the sides of the screen for the HUD and thumbs. You roll in from the red
## doorway in the left wall; enemies come through 3 doors on the other walls (top, right, bottom). Bullets fly at constant speed and
## bounce off walls, stone and doorways; they break crates, set off barrels and fly over water.
## Ricochets (any player shell that has bounced) hurt players too, brothers included.
##
## LAN: the host runs everything below. The client (net role 2) only reads its controls, sends
## them to the host, and draws the snapshots the host sends back (on_snapshot / on_net_event).

const Campaign := preload("res://scripts/campaign.gd")

const GRID_COLS := 19
const GRID_ROWS := 13
const CELL_SIZE := 20.0
const ARENA_ORIGIN := Vector2(50.0, 100.0)
const ARENA_SIZE := Vector2(GRID_COLS * CELL_SIZE, GRID_ROWS * CELL_SIZE)
## The view: 2x zoom on a 1280x720 screen shows 640x360 of the world. The arena (420x300 with
## its walls) sits in the middle, leaving a strip down each side for the HUD and the thumbs.
const CAMERA_ZOOM := 2.0
const CAMERA_CENTER := ARENA_ORIGIN + ARENA_SIZE * 0.5

## The red doorway in the left wall you roll in (and respawn) from.
const EXIT_DOOR_ROWS := Vector2i(5, 7)
## Three enemy spawn doors on the walls you didn't enter from (top, right, bottom).
const SPAWN_DOORS: Array[Dictionary] = [
	{"wall": "top", "cells": [Vector2i(8, -1), Vector2i(9, -1), Vector2i(10, -1)], "spawn_cell": Vector2i(9, 1), "dir": Vector2.DOWN},
	{"wall": "right", "cells": [Vector2i(19, 5), Vector2i(19, 6), Vector2i(19, 7)], "spawn_cell": Vector2i(17, 6), "dir": Vector2.LEFT},
	{"wall": "bottom", "cells": [Vector2i(8, 13), Vector2i(9, 13), Vector2i(10, 13)], "spawn_cell": Vector2i(9, 11), "dir": Vector2.UP},
]
## Kept clear of blocks in endless layouts: the doors and the cells in front of them.
const CLEAR_ZONES: Array[Rect2i] = [
	Rect2i(0, 4, 3, 5),    # Left (player) door
	Rect2i(7, 0, 5, 3),    # Top door
	Rect2i(16, 4, 3, 5),   # Right door
	Rect2i(7, 10, 5, 3),   # Bottom door
]

const PLAYER_SPEED := 85.0
const PLAYER_RADIUS := 8.5
## The player carries a small magazine of shells. Shells reload one at a time.
const PLAYER_MAX_SHELLS := 5
const PLAYER_SHELL_RELOAD := 1.4
const PLAYER_SHOT_GAP := 0.25
const PLAYER_BULLET_SPEED := 175.0
const PLAYER_BULLET_BOUNCES := 2
## Red brother (host / solo) and blue brother (joins over LAN).
const PLAYER_COLORS: Array[Color] = [Color(1.0, 0.3, 0.3), Color(0.35, 0.6, 1.0)]
const PLAYER_NAMES: Array[String] = ["RED", "BLUE"]
## Spare tanks: solo you have 3 tanks in all; co-op the brothers share 5.
const SOLO_RESERVE := 2
const COOP_RESERVE := 3
const RESPAWN_DELAY := 1.2
const RESPAWN_INVULN := 2.0
## Co-op: a downed brother's wreck can be revived for this long before it costs a team life
## (with no lives left it waits for him until the stage ends). Reviving: the other brother
## stays within REVIVE_RADIUS of it for REVIVE_TIME seconds.
const REVIVE_WINDOW := 8.0
const REVIVE_RADIUS := 26.0
const REVIVE_TIME := 1.5
## A shell supercharged by passing through your brother: this much faster, hits this hard,
## and punches through this many more tanks.
const SUPER_SPEED := 1.25
const SUPER_DAMAGE := 2
const SUPER_PIERCE := 2
const SUPER_COLOR := Color(1.0, 0.82, 0.25)

## Endless upgrades, picked 1 of 3 after each stage. "max" is how many times it can be taken;
## "team" ones are shared by both brothers.
const UPGRADES: Dictionary = {
	"bounce": {"name": "Rubber Shells", "desc": "+1 bounce", "max": 3},
	"pierce": {"name": "Piercing Rounds", "desc": "Shells punch through a tank", "max": 2},
	"shield": {"name": "Shield", "desc": "Blocks a hit, recharges each stage", "max": 2},
	"reload": {"name": "Quick Loader", "desc": "Reload 25% faster", "max": 3},
	"mag": {"name": "Bigger Magazine", "desc": "+2 shells", "max": 2},
	"speed": {"name": "Nitro Treads", "desc": "Drive 15% faster", "max": 2},
	"shellspeed": {"name": "Hot Shells", "desc": "Shells fly 20% faster", "max": 2},
	"twin": {"name": "Twin Barrels", "desc": "Fire two shells at once", "max": 1},
	"blast": {"name": "Big Bang", "desc": "Barrels blow up 40% bigger", "max": 2, "team": true},
	"life": {"name": "Spare Tank", "desc": "+1 life", "max": 99, "team": true},
}
const UPGRADE_ORDER: Array[String] = ["bounce", "pierce", "shield", "reload", "mag", "speed", "shellspeed", "twin", "blast", "life"]

const TANK_RADIUS := 8.5
const BULLET_RADIUS := 3.5

enum Tile { EMPTY, STONE, WOOD, WATER, BARREL }

## Barrels: everything this close to one when it goes off is caught in the blast.
const BARREL_BLAST_RADIUS := 45.0
## Damage a blast does to an enemy (Brutes have 3 hp, the Warlord 16).
const BARREL_DAMAGE := 4
## Delay before a barrel caught in a blast goes off too.
const BARREL_CHAIN_DELAY := 0.12

## Enemy tiers (index = tier):
## 0 Scout: slow, slow fire, 0 bounces
## 1 Striker: faster, faster fire, 1 bounce
## 2 Viper: fastest, 2-shot bursts, hunts for bank shots
## 3 Brute: slow, armoured (3 hits), big shells
## 4 Warlord: the campaign boss: huge, 16 hits, fans of 3 shells, calls for backup when hurt
const ENEMY_TIERS: Array[Dictionary] = [
	{
		"name": "Scout",
		"color": Color(0.95, 0.72, 0.2),
		"speed": 44.0,
		"fire_interval": 4.4,
		"burst": 1,
		"burst_delay": 0.0,
		"bullet_speed": 150.0,
		"bounces": 0,
		"points": 15,
	},
	{
		"name": "Striker",
		"color": Color(0.22, 0.85, 0.78),
		"speed": 67.0,
		"fire_interval": 3.0,
		"burst": 1,
		"burst_delay": 0.0,
		"bullet_speed": 158.0,
		"bounces": 1,
		"points": 25,
	},
	{
		"name": "Viper",
		"color": Color(0.78, 0.34, 1.0),
		"speed": 90.0,
		"fire_interval": 2.6,
		"burst": 2,
		"burst_delay": 0.24,
		"bullet_speed": 190.0,
		"bounces": 1,
		"points": 40,
		"bank_shots": true,
	},
	{
		"name": "Brute",
		"color": Color(0.62, 0.68, 0.78),
		"speed": 37.0,
		"fire_interval": 3.4,
		"burst": 1,
		"burst_delay": 0.0,
		"bullet_speed": 140.0,
		"bounces": 0,
		"points": 60,
		"hp": 3,
		"radius": 10.5,
	},
	{
		"name": "Warlord",
		"color": Color(1.0, 0.55, 0.12),
		"speed": 32.0,
		"fire_interval": 2.3,
		"burst": 2,
		"burst_delay": 0.45,
		"bullet_speed": 165.0,
		"bounces": 1,
		"points": 500,
		"hp": 16,
		"radius": 15.0,
		"fan": 3,
		"fan_spread": 0.26,
		"bank_shots": true,
		"calls_backup": true,
	},
]
## Map letters for tiers (campaign maps).
const TIER_LETTERS := "skvhW"

## How far a shot is traced when an enemy checks whether it can hit you.
const SHOT_TRACE_LENGTH := 900.0
const SHOT_TRACE_STEP := 5.0
const BANK_SHOT_ANGLES := 72

const DOOR_COLOR := Color(1.0, 0.3, 0.3)
## Points for clearing an endless stage: this × the stage number.
const STAGE_BONUS := 50
## Points for clearing a campaign level: this × the level number.
const LEVEL_BONUS := 100

## LAN: the host sends where everything is at most this often.
const SNAPSHOT_INTERVAL := 1.0 / 60.0
## LAN: numbers per player in a snapshot (see _pack_snapshot).
const PLAYER_FIELDS := 12
## LAN: the host starts anyway if the brother's game hasn't loaded by then.
const PEER_WAIT_TIMEOUT := 6.0

var _grid: Array = []  # 2D array [y][x] of Tile
var _players: Array[Dictionary] = []
var _enemies: Array[Dictionary] = []
var _bullets: Array[Dictionary] = []
var _particles: Array[Dictionary] = []
var _pending_spawns: Array[Dictionary] = []
var _pending_blasts: Array[Dictionary] = []  # barrels about to go off: {cell, delay}
var _rings: Array[Dictionary] = []  # blast rings being drawn: {pos, t, r}
var _barrel_radius: float = BARREL_BLAST_RADIUS  # grows with the Big Bang upgrade
## Endless upgrades shared by both brothers (Big Bang, Spare Tank): id -> times taken.
var _team_up: Dictionary = {}
## Between endless stages: the cards each brother still has to pick from (idx -> ids).
var _picking: bool = false
var _offers: Dictionary = {}
var _door_flash: Array[float] = [0.0, 0.0, 0.0]
var _next_id: int = 1

var _mode: String = "endless"
var _level: int = 0  # campaign level (0-based)
var _stage: int = 1
var _reserve: int = SOLO_RESERVE
var _score: int = 0
var _high_score: int = 0
var _game_over: bool = false
var _level_done: bool = false
var _end_time: float = 0.0
var _stage_clear_timer: float = -1.0
var _time: float = 0.0
var _shake: float = 0.0
var _tanks_left: int = 0

## 0 = playing alone, 1 = LAN host, 2 = LAN client.
var _net_role: int = 0
## Which of _players this machine drives (0 red, 1 blue).
var _local_idx: int = 0
var _local_turret: float = 0.0
var _pending_local_shot: bool = false
var _client_shots: int = 0
var _remote_input: Dictionary = {"move": Vector2.ZERO, "turret": 0.0, "seen": 0, "pending": 0}
var _waiting_for_peer: bool = false
var _wait_time: float = 0.0
var _snapshot_timer: float = 0.0
var _fx_out: Array = []  # host: bursts to send with the next snapshot
var _grid_dirty: bool = false

var _touch_joystick: Control = null
var _aim_joystick: Control = null
var _using_mouse_aim: bool = true

@onready var _camera: Camera2D = $Camera2D
@onready var _camera_origin: Vector2 = $Camera2D.position
@onready var _hud: CanvasLayer = $HUD


func _ready() -> void:
	_camera.zoom = Vector2(CAMERA_ZOOM, CAMERA_ZOOM)
	_camera.position = CAMERA_CENTER
	_camera_origin = CAMERA_CENTER
	_mode = Game.mode
	_level = Game.campaign_level
	_net_role = 1 if Net.is_host() else (2 if Net.is_client() else 0)
	_local_idx = 1 if _net_role == 2 else 0
	Net.current_game = self
	_score = Game.run_score()
	_high_score = maxi(Game.high_score, _score) if _mode == "endless" else _score
	var count := 1 if _net_role == 0 else 2
	for i in count:
		_players.append(_new_player(i))
	for p in _players:
		_place_player(p, 0.0)
	_reserve = SOLO_RESERVE if count == 1 else COOP_RESERVE
	_init_empty_grid()
	_setup_touch_controls()
	_hud.setup(_mode, _net_role, _on_continue, _on_menu_pressed)
	_hud.update_score(_score, _high_score)
	_update_lives_hud()
	match _net_role:
		2:
			_hud.show_banner("JOINING...")
			Net.send_client_ready()
		1:
			_waiting_for_peer = true
			_hud.show_banner("WAITING FOR YOUR BROTHER...")
		_:
			_begin()


func _exit_tree() -> void:
	if Net.current_game == self:
		Net.current_game = null


func _begin() -> void:
	_waiting_for_peer = false
	if _mode == "campaign":
		_start_level(_level)
	else:
		_start_stage(1)


func _setup_touch_controls() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)

	var joy_script := preload("res://scripts/ui/virtual_joystick.gd")

	# Left thumb drives, right thumb aims; lifting the right thumb fires.
	_touch_joystick = joy_script.new()
	_touch_joystick.accent_color = PLAYER_COLORS[_local_idx]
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
	_aim_joystick.ignore_controls = [_hud.pause_button]
	layer.add_child(_aim_joystick)
	_aim_joystick.released.connect(_on_aim_released)

	layer.visible = Game.is_touch_device
	Game.touch_mode_changed.connect(func(enabled: bool) -> void: layer.visible = enabled)


# --- Players -----------------------------------------------------------------------------------

## Where player `idx` rolls in. Alone you start in the middle of the doorway; the brothers
## share it, red on the top row and blue on the bottom one.
func _player_start_pos(idx: int) -> Vector2:
	if _players.size() <= 1 and idx == 0:
		return _cell_center(Vector2i(1, (EXIT_DOOR_ROWS.x + EXIT_DOOR_ROWS.y) / 2))
	return _cell_center(Vector2i(1, EXIT_DOOR_ROWS.y if idx == 1 else EXIT_DOOR_ROWS.x))


func _new_player(idx: int) -> Dictionary:
	return {
		"idx": idx,
		"color": PLAYER_COLORS[idx],
		"pos": Vector2.ZERO,
		"body_angle": 0.0,
		"turret_angle": 0.0,
		"cooldown": 0.0,
		"shells": PLAYER_MAX_SHELLS,
		"reload": 0.0,
		"invuln": 0.0,
		"alive": true,
		"respawn": -1.0,  # seconds until this tank rolls back in, or -1
		"gone": false,  # the brother left the LAN game
		"down": false,  # co-op: knocked out, his wreck waiting for a revive
		"revive": 0.0,  # seconds his brother has spent reviving him
		"shield": 0,  # hits the Shield upgrade will still block this stage
		"up": {},  # endless upgrades: id -> times taken
	}


func _up(p: Dictionary, id: String) -> int:
	return int(p["up"].get(id, 0))


func _max_shells(p: Dictionary) -> int:
	return PLAYER_MAX_SHELLS + 2 * _up(p, "mag")


func _reload_time(p: Dictionary) -> float:
	return PLAYER_SHELL_RELOAD * pow(0.75, _up(p, "reload"))


func _coop() -> bool:
	return _players.size() > 1 and not _players[1]["gone"]


## Puts a tank back at the red doorway, full of shells and briefly invulnerable.
func _place_player(p: Dictionary, invuln: float) -> void:
	p["pos"] = _player_start_pos(int(p["idx"]))
	p["body_angle"] = 0.0
	p["turret_angle"] = 0.0
	p["cooldown"] = 0.0
	p["shells"] = _max_shells(p)
	p["reload"] = 0.0
	p["invuln"] = invuln
	p["alive"] = true
	p["respawn"] = -1.0
	p["down"] = false
	p["revive"] = 0.0
	p["shield"] = _up(p, "shield")
	if int(p["idx"]) == _local_idx:
		_local_turret = 0.0


## Lifting the aiming thumb fires: along the stick if it was pushed, or in the last aimed direction on a tap.
func _on_aim_released(last_axis: Vector2) -> void:
	if _hud.is_menu_open():
		return  # that was a tap on a menu button, not a shot
	if last_axis.length() > 0.05:
		_local_turret = last_axis.angle()
	_pending_local_shot = true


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
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_using_mouse_aim = true
		_pending_local_shot = true


## Esc mid-game pauses (or, in a LAN game, opens the menu without stopping the game).
## The HUD gets the key first while its menu is open, so the same press can't reopen it.
func _unhandled_input(event: InputEvent) -> void:
	if not _game_over and not _level_done and event.is_action_pressed("back"):
		_hud.set_paused(true)
		get_viewport().set_input_as_handled()


## This machine's controls: {move, turret, shoot}.
func _read_local_input() -> Dictionary:
	var p: Dictionary = _players[_local_idx]
	var move_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if _touch_joystick and _touch_joystick.is_visible_in_tree():
		var tdir: Vector2 = _touch_joystick.axis
		if tdir.length() > 0.12:
			move_dir = tdir
			_using_mouse_aim = false
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var aim := _aim_stick_axis()
	if aim != Vector2.ZERO:
		_using_mouse_aim = false
		_local_turret = aim.angle()
	if _using_mouse_aim and not Game.is_touch_device:
		var to_mouse := get_global_mouse_position() - Vector2(p["pos"])
		if to_mouse.length() > 2.0:
			_local_turret = to_mouse.angle()

	var shoot := _pending_local_shot or Input.is_action_just_pressed("shoot")
	_pending_local_shot = false
	return {"move": move_dir, "turret": _local_turret, "shoot": shoot}


## The brother's controls, as last heard from the network.
func _take_remote_input() -> Dictionary:
	var shoot := int(_remote_input["pending"]) > 0
	if shoot:
		_remote_input["pending"] = int(_remote_input["pending"]) - 1
	return {"move": _remote_input["move"], "turret": _remote_input["turret"], "shoot": shoot}


# --- Main loop ---------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	_update_camera_shake(delta)
	_update_particles(delta)
	_update_rings(delta)
	for i in _door_flash.size():
		_door_flash[i] = maxf(0.0, _door_flash[i] - delta * 1.8)

	if _net_role == 2:
		_client_process()
		queue_redraw()
		return

	if _waiting_for_peer:
		_wait_time += delta
		if _wait_time > PEER_WAIT_TIMEOUT:
			_begin()
		queue_redraw()
		return

	if _game_over or _level_done:
		_end_time += delta
		# A moment's pause first, so mashing shoot when you die doesn't skip the score
		if _end_time > 0.8:
			if Input.is_action_just_pressed("restart") or Input.is_action_just_pressed("shoot"):
				_on_continue()
			elif Input.is_action_just_pressed("back"):
				_on_menu_pressed()
		_net_send(delta)
		queue_redraw()
		return

	if _picking:
		_net_send(delta)
		queue_redraw()
		return

	var local_in := _read_local_input()
	_update_revives(delta)
	for p in _players:
		if p["gone"]:
			continue
		_update_respawn(p, delta)
		var inp: Dictionary = local_in if int(p["idx"]) == _local_idx else _take_remote_input()
		_update_player(p, inp, delta)
	_update_pending_spawns(delta)
	_update_enemies(delta)
	_resolve_tank_pushes()
	_update_bullets(delta)
	_update_pending_blasts(delta)
	_check_stage_clear(delta)

	_tanks_left = _enemies.size() + _pending_spawns.size()
	_update_local_hud()
	_net_send(delta)
	queue_redraw()


func _update_local_hud() -> void:
	var p: Dictionary = _players[_local_idx]
	_hud.update_ammo(int(p["shells"]), _max_shells(p), float(p["reload"]) / _reload_time(p))
	_hud.update_tanks_left(_tanks_left)


## Game over / level clear: Space carries on (play again, retry, or the next level).
func _on_continue() -> void:
	if _net_role == 2:
		return
	if _mode == "endless":
		Game.start_run()
	elif _level_done:
		if _level + 1 < Campaign.LEVELS.size():
			Game.start_campaign(_level + 1, true)
		else:
			Game.go_to_menu()
	else:
		Game.start_campaign(_level)


func _on_menu_pressed() -> void:
	if _net_role == 2:
		Net.leave()
		Game.go_to_menu_local()
	else:
		Game.go_to_menu()


func _update_respawn(p: Dictionary, delta: float) -> void:
	if p["alive"] or float(p["respawn"]) < 0.0:
		return
	p["respawn"] = float(p["respawn"]) - delta
	if float(p["respawn"]) > 0.0:
		return
	if p["down"]:
		# Co-op: nobody revived him in time. A team life brings him back at the door; with
		# none left, the wreck waits (his brother can still revive him).
		if _reserve > 0:
			_reserve -= 1
		else:
			p["respawn"] = -1.0
			_check_all_dead()
			return
	_place_player(p, RESPAWN_INVULN)
	_spawn_burst(p["pos"], p["color"], 12, 70.0)
	_update_lives_hud()


func _update_player(p: Dictionary, inp: Dictionary, delta: float) -> void:
	if not p["alive"]:
		return
	p["invuln"] = maxf(0.0, float(p["invuln"]) - delta)
	p["cooldown"] = maxf(0.0, float(p["cooldown"]) - delta)
	if int(p["shells"]) < _max_shells(p):
		p["reload"] = float(p["reload"]) + delta
		if float(p["reload"]) >= _reload_time(p):
			p["reload"] = 0.0
			p["shells"] = int(p["shells"]) + 1
	else:
		p["reload"] = 0.0

	var move_dir: Vector2 = inp["move"]
	if move_dir.length() > 0.05:
		p["body_angle"] = move_dir.angle()
	p["turret_angle"] = float(inp["turret"])
	var speed := PLAYER_SPEED * (1.0 + 0.15 * _up(p, "speed"))
	p["pos"] = _move_tank_with_collision(p["pos"], move_dir * speed * delta, PLAYER_RADIUS)
	if inp["shoot"]:
		_try_player_shoot(p)


func _try_player_shoot(p: Dictionary) -> void:
	if float(p["cooldown"]) > 0.0 or int(p["shells"]) <= 0 or not p["alive"]:
		return
	p["cooldown"] = PLAYER_SHOT_GAP
	p["shells"] = int(p["shells"]) - 1
	var speed := PLAYER_BULLET_SPEED * (1.0 + 0.2 * _up(p, "shellspeed"))
	var bounces := PLAYER_BULLET_BOUNCES + _up(p, "bounce")
	# Twin Barrels: two shells, slightly fanned, for one
	var spread: Array = [-0.09, 0.09] if _up(p, "twin") > 0 else [0.0]
	for off in spread:
		var dir := Vector2.RIGHT.rotated(float(p["turret_angle"]) + off)
		var muzzle := Vector2(p["pos"]) + dir * (PLAYER_RADIUS + 4.0)
		var b := _spawn_bullet(muzzle, dir, speed, bounces, true, int(p["idx"]))
		b["pierce"] = _up(p, "pierce")
		_spawn_burst(muzzle, Color(1.0, 0.8, 0.4), 5, 55.0)
	_shake = maxf(_shake, 2.0)


func _alive_count() -> int:
	var n := 0
	for p in _players:
		if p["alive"]:
			n += 1
	return n


## The nearest living player to `pos`, or {} if nobody's alive.
func _target_for(pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for p in _players:
		if not p["alive"]:
			continue
		var d := pos.distance_squared_to(p["pos"])
		if d < best_d:
			best_d = d
			best = p
	return best


## Hit by a shell or a blast: the Shield upgrade takes it if it can, otherwise the tank's out.
func _hit_player(p: Dictionary) -> void:
	if int(p["shield"]) > 0:
		p["shield"] = int(p["shield"]) - 1
		p["invuln"] = 0.8
		_spawn_burst(p["pos"], Color(0.5, 0.85, 1.0), 14, 100.0)
		_shake = maxf(_shake, 4.0)
		return
	_on_player_killed(p)


func _on_player_killed(p: Dictionary) -> void:
	if _game_over or _level_done or not p["alive"]:
		return
	p["alive"] = false
	_spawn_burst(p["pos"], p["color"], 22, 140.0)
	_spawn_burst(p["pos"], Color(1.0, 0.85, 0.3), 12, 90.0)
	_shake = 8.0
	if _coop():
		# He leaves a wreck. His brother can drive up and revive him for free; if nobody does
		# within REVIVE_WINDOW it costs a team life (see _update_respawn).
		p["down"] = true
		p["revive"] = 0.0
		p["respawn"] = REVIVE_WINDOW if _reserve > 0 else -1.0
		if _alive_count() > 0:
			_banner("%s DOWN!" % PLAYER_NAMES[int(p["idx"])], "Drive to his wreck to revive him")
	elif _reserve > 0:
		_reserve -= 1
		p["respawn"] = RESPAWN_DELAY
		var left := _lives_left()
		_banner("TANK DOWN  -  %d %s LEFT" % [left, "LIFE" if left == 1 else "LIVES"])
	else:
		p["respawn"] = -1.0
	_update_lives_hud()
	_check_all_dead()


func _check_all_dead() -> void:
	if not _game_over and not _level_done and _alive_count() == 0 and not _anyone_respawning():
		_on_all_dead()


## Co-op: a living brother parked by a wreck brings his brother back, where the wreck is.
func _update_revives(delta: float) -> void:
	for p in _players:
		if p["alive"] or not p["down"] or p["gone"]:
			continue
		var helped := false
		for q in _players:
			if q != p and q["alive"] and Vector2(q["pos"]).distance_to(p["pos"]) <= REVIVE_RADIUS:
				helped = true
		if not helped:
			p["revive"] = maxf(0.0, float(p["revive"]) - delta * 0.5)
			continue
		p["revive"] = float(p["revive"]) + delta
		if float(p["revive"]) >= REVIVE_TIME:
			var at: Vector2 = p["pos"]
			_place_player(p, RESPAWN_INVULN)
			p["pos"] = at
			_spawn_burst(at, p["color"], 18, 110.0)
			_spawn_burst(at, Color(1.0, 1.0, 0.8), 10, 70.0)
			_banner("%s IS BACK!" % PLAYER_NAMES[int(p["idx"])])
			_update_lives_hud()


func _anyone_respawning() -> bool:
	for p in _players:
		if not p["alive"] and float(p["respawn"]) >= 0.0:
			# A co-op wreck only comes back by itself if there's a team life to pay for it
			if not p["down"] or _reserve > 0:
				return true
	return false


## Tanks left: the spares, plus every tank on the field or on its way back.
## Tanks left: the spares, plus every tank on the field, on its way back, or waiting as a
## wreck for its brother.
func _lives_left() -> int:
	if _game_over:
		return 0
	var n := _reserve
	for p in _players:
		if not p["gone"] and (p["alive"] or p["down"] or float(p["respawn"]) >= 0.0):
			n += 1
	return n


func _update_lives_hud() -> void:
	var n := _lives_left()
	_hud.update_lives(n, _players.size() > 1)
	_net_event("lives", [n])


func _on_all_dead() -> void:
	_game_over = true
	_end_time = 0.0
	_shake = 10.0
	if _mode == "endless":
		var new_best := Game.end_run(_stage)
		_hud.show_game_over(_score, Game.high_score, _stage, new_best)
		_net_event("game_over", [_score, Game.high_score, _stage, new_best])
	else:
		var lv: Dictionary = Campaign.LEVELS[_level]
		_hud.show_level_failed(_level, lv["name"], _score)
		_net_event("level_failed", [_level, lv["name"], _score])


# --- Bullets -----------------------------------------------------------------------------------

## `owner` is the player's index for player shells, or the tier for enemy shells.
## `owner` is the player's index for player shells, or the tier for enemy shells.
func _spawn_bullet(pos: Vector2, dir: Vector2, speed: float, max_bounces: int, from_player: bool, owner: int) -> Dictionary:
	var kind := owner if from_player else 10 + owner
	var b := {
		"pos": pos,
		"vel": dir.normalized() * speed,
		"bounces_left": max_bounces,
		"bounced": false,
		"from_player": from_player,
		"kind": kind,
		"color": _bullet_color(kind),
		"age": 0.0,
		"pierce": 0,  # tanks it can still punch through
		"damage": 1,
		"big": false,  # supercharged by passing through a brother
		"hit_ids": {},  # tanks it's already hit (so piercing doesn't hit one twice)
	}
	_bullets.append(b)
	return b


## Shell colours: 0-1 a brother's, 10+ an enemy tier's, 100+ supercharged.
func _bullet_color(kind: int) -> Color:
	if kind >= 100:
		return SUPER_COLOR
	if kind < 10:
		return PLAYER_COLORS[kind].lightened(0.15)
	return Color(ENEMY_TIERS[kind - 10]["color"]).lightened(0.25)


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
				if hit_tile == Tile.BARREL:
					_detonate_barrel(hit_cell)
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
			if (rel0 + rel_move * t).length() <= hit_dist * (2.0 if a["big"] or b["big"] else 1.0):
				# A supercharged shell eats ordinary ones and keeps going
				if not (a["big"] and not b["big"]):
					dead[i] = true
				if not (b["big"] and not a["big"]):
					dead[j] = true
				var meet := a0.lerp(Vector2(a["pos"]), t)
				_spawn_burst(meet, Color(1.0, 0.95, 0.7), 9, 85.0)
				_spawn_burst(meet, b["color"], 5, 60.0)
				_shake = maxf(_shake, 1.5)
				if dead.has(i):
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

	# Check grid obstacles overlapping bullet circle (shells fly straight over water)
	var c0 := _world_to_cell(next_pos - Vector2(BULLET_RADIUS, BULLET_RADIUS))
	var c1 := _world_to_cell(next_pos + Vector2(BULLET_RADIUS, BULLET_RADIUS))
	for cy in range(maxi(0, c0.y), mini(GRID_ROWS - 1, c1.y) + 1):
		for cx in range(maxi(0, c0.x), mini(GRID_COLS - 1, c1.x) + 1):
			var t: int = _grid[cy][cx]
			if t == Tile.EMPTY or t == Tile.WATER:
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
	var hit_r := BULLET_RADIUS * (2.0 if b["big"] else 1.0)
	for p in _players:
		if not p["alive"] or pos.distance_to(p["pos"]) > PLAYER_RADIUS + hit_r:
			continue
		if from_player and int(b["kind"]) != int(p["idx"]):
			# Your brother's shell: it passes through you, supercharged
			if not b["big"]:
				_supercharge(b, pos)
			continue
		# Enemy shells hit; your own only once they've ricocheted
		var can_hit := (not from_player) or (bool(b["bounced"]) and float(b["age"]) > 0.18)
		if can_hit and float(p["invuln"]) <= 0.0:
			_hit_player(p)
			return true

	# Enemy tanks
	for i in _enemies.size():
		var e: Dictionary = _enemies[i]
		# Player bullets always hurt enemies; enemy bullets only hurt other enemies after bouncing
		var can_hit_enemy := from_player or (bool(b["bounced"]) and float(b["age"]) > 0.2)
		if not can_hit_enemy or b["hit_ids"].has(e["id"]):
			continue
		if pos.distance_to(e["pos"]) <= float(e["radius"]) + hit_r:
			b["hit_ids"][e["id"]] = true
			_damage_enemy(i, int(b["damage"]))
			if int(b["pierce"]) > 0:
				b["pierce"] = int(b["pierce"]) - 1
				return false  # keeps going
			return true
	return false


## A shell that passes through the other brother: bigger, faster, hits harder, punches through.
func _supercharge(b: Dictionary, at: Vector2) -> void:
	b["big"] = true
	b["damage"] = SUPER_DAMAGE
	b["pierce"] = int(b["pierce"]) + SUPER_PIERCE
	b["vel"] = Vector2(b["vel"]) * SUPER_SPEED
	b["color"] = SUPER_COLOR
	_spawn_burst(at, SUPER_COLOR, 14, 110.0)
	_spawn_burst(at, Color.WHITE, 6, 70.0)
	_shake = maxf(_shake, 3.0)


func _destroy_wood_box(cell: Vector2i) -> void:
	if cell.x < 0 or cell.x >= GRID_COLS or cell.y < 0 or cell.y >= GRID_ROWS:
		return
	if _grid[cell.y][cell.x] == Tile.WOOD:
		_grid[cell.y][cell.x] = Tile.EMPTY
		_grid_dirty = true
		_add_points(2)
		_shake = maxf(_shake, 2.0)


# --- Barrels -----------------------------------------------------------------------------------

## A barrel goes off: crates nearby break, tanks nearby (yours too) are caught, and other
## barrels in reach go off a moment later.
func _detonate_barrel(cell: Vector2i) -> void:
	if cell.x < 0 or cell.x >= GRID_COLS or cell.y < 0 or cell.y >= GRID_ROWS:
		return
	if _grid[cell.y][cell.x] != Tile.BARREL:
		return
	_grid[cell.y][cell.x] = Tile.EMPTY
	_grid_dirty = true
	var center := _cell_center(cell)
	var radius := _barrel_radius
	_spawn_ring(center, radius)
	_spawn_burst(center, Color(1.0, 0.55, 0.15), 26, 190.0)
	_spawn_burst(center, Color(1.0, 0.9, 0.5), 14, 120.0)
	_spawn_burst(center, Color(0.3, 0.28, 0.3), 10, 70.0)
	_shake = maxf(_shake, 9.0)

	var reach := int(ceil(radius / CELL_SIZE))
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c := cell + Vector2i(dx, dy)
			if c.x < 0 or c.x >= GRID_COLS or c.y < 0 or c.y >= GRID_ROWS:
				continue
			if _cell_center(c).distance_to(center) > radius:
				continue
			match int(_grid[c.y][c.x]):
				Tile.WOOD:
					_destroy_wood_box(c)
					_spawn_burst(_cell_center(c), Color(0.82, 0.55, 0.25), 6, 90.0)
				Tile.BARREL:
					_pending_blasts.append({"cell": c, "delay": BARREL_CHAIN_DELAY})

	for p in _players:
		if p["alive"] and float(p["invuln"]) <= 0.0 \
				and Vector2(p["pos"]).distance_to(center) <= radius + PLAYER_RADIUS * 0.5:
			_hit_player(p)
	for i in range(_enemies.size() - 1, -1, -1):
		var e: Dictionary = _enemies[i]
		if Vector2(e["pos"]).distance_to(center) <= radius + float(e["radius"]) * 0.5:
			_damage_enemy(i, BARREL_DAMAGE)
	# Shells caught in the blast are gone too
	var kept: Array[Dictionary] = []
	for b in _bullets:
		if Vector2(b["pos"]).distance_to(center) > radius * 0.8:
			kept.append(b)
	_bullets = kept


func _update_pending_blasts(delta: float) -> void:
	if _pending_blasts.is_empty():
		return
	var due: Array[Vector2i] = []
	var left: Array[Dictionary] = []
	for pb in _pending_blasts:
		pb["delay"] = float(pb["delay"]) - delta
		if float(pb["delay"]) <= 0.0:
			due.append(pb["cell"])
		else:
			left.append(pb)
	_pending_blasts = left
	for c in due:
		_detonate_barrel(c)


# --- Enemies -----------------------------------------------------------------------------------

func _damage_enemy(index: int, damage: int) -> void:
	var e: Dictionary = _enemies[index]
	var tier: Dictionary = ENEMY_TIERS[int(e["tier"])]
	var before := int(e["hp"])
	e["hp"] = before - damage
	if int(e["hp"]) > 0:
		e["flash"] = 0.15
		_spawn_burst(e["pos"], Color(1.0, 1.0, 1.0), 8, 90.0)
		_spawn_burst(e["pos"], tier["color"], 6, 70.0)
		_shake = maxf(_shake, 3.0)
		if tier.get("calls_backup", false):
			_maybe_call_backup(e, before)
		return
	_spawn_burst(e["pos"], tier["color"], 16 + int(e["radius"]), 125.0)
	_spawn_burst(e["pos"], Color(1.0, 0.75, 0.25), 10, 80.0)
	if tier.get("calls_backup", false):
		_spawn_ring(e["pos"], BARREL_BLAST_RADIUS)
		_shake = maxf(_shake, 12.0)
	else:
		_shake = maxf(_shake, 5.0)
	_add_points(int(tier["points"]))
	_enemies.remove_at(index)


## The Warlord sends for help at 2/3 and 1/3 health.
func _maybe_call_backup(e: Dictionary, hp_before: int) -> void:
	var max_hp := int(ENEMY_TIERS[int(e["tier"])]["hp"])
	var hp := int(e["hp"])
	for frac in [2.0 / 3.0, 1.0 / 3.0]:
		var mark := int(ceil(max_hp * frac))
		if hp_before > mark and hp <= mark:
			var waves: Array = [0, 1, 2] if frac < 0.5 else [0, 1]
			for i in waves.size():
				_pending_spawns.append({"tier": waves[i], "door_idx": i % SPAWN_DOORS.size(), "delay": 0.6 + i * 0.5})
			_banner("THE WARLORD CALLS FOR BACKUP!")


func _new_enemy(tier_idx: int, pos: Vector2, facing: Vector2) -> Dictionary:
	var tier: Dictionary = ENEMY_TIERS[tier_idx]
	_next_id += 1
	return {
		"id": _next_id,
		"tier": tier_idx,
		"hp": int(tier.get("hp", 1)),
		"radius": float(tier.get("radius", TANK_RADIUS)),
		"flash": 0.0,
		"pos": pos,
		"body_angle": facing.angle(),
		"turret_angle": facing.angle(),
		"move_dir": facing,
		"steer_timer": 0.4,
		"fire_timer": float(tier["fire_interval"]) * randf_range(0.5, 0.9),
		"burst_left": 0,
		"burst_timer": 0.0,
		"aim_lock": 0.0,
		"aim_lock_time": 0.0,
	}


func _update_enemies(delta: float) -> void:
	for e in _enemies:
		var tier: Dictionary = ENEMY_TIERS[int(e["tier"])]
		var radius: float = e["radius"]
		e["flash"] = maxf(0.0, float(e["flash"]) - delta)
		var pos: Vector2 = e["pos"]
		var target := _target_for(pos)
		var target_pos: Vector2 = target["pos"] if not target.is_empty() else ARENA_ORIGIN + ARENA_SIZE * 0.5
		var to_player := target_pos - pos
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
			var look := 26.0 + (radius - TANK_RADIUS)
			if _is_direction_blocked(pos, base_dir, look):
				var best_dir := base_dir.rotated(PI * 0.5)
				for a in [PI * 0.5, -PI * 0.5, PI * 0.25, -PI * 0.25, PI]:
					var cand := base_dir.rotated(a)
					if not _is_direction_blocked(pos, cand, look + 2.0):
						best_dir = cand
						break
				e["move_dir"] = best_dir
			else:
				e["move_dir"] = base_dir

		var mdir: Vector2 = e["move_dir"]
		var next_pos := _move_tank_with_collision(pos, mdir * float(tier["speed"]) * delta, radius)
		if next_pos.distance_to(pos) < 0.15 and float(e["steer_timer"]) > 0.15:
			e["steer_timer"] = 0.05  # Pick a new direction quickly when stuck
		e["pos"] = next_pos
		if mdir.length() > 0.05:
			e["body_angle"] = lerp_angle(float(e["body_angle"]), mdir.angle(), minf(1.0, delta * 8.0))

		# Firing logic (supports multi-shot bursts)
		if int(e["burst_left"]) > 0:
			e["burst_timer"] = float(e["burst_timer"]) - delta
			if float(e["burst_timer"]) <= 0.0:
				_fire_enemy_shot(e, tier)
				e["burst_left"] = int(e["burst_left"]) - 1
				e["burst_timer"] = float(tier["burst_delay"])
		else:
			e["fire_timer"] = float(e["fire_timer"]) - delta
			if float(e["fire_timer"]) <= 0.0 and not target.is_empty():
				# Only shoot along a path that can actually reach the player.
				var shot := _find_enemy_shot(e, tier, target_pos)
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


## Returns an angle that hits the target, or NAN if there is none. Every tank shoots
## directly when it has a clear line; tiers with "bank_shots" also look for one-bounce shots.
func _find_enemy_shot(e: Dictionary, tier: Dictionary, target: Vector2) -> float:
	var pos: Vector2 = e["pos"]
	var radius: float = e["radius"]
	var direct := (target - pos).angle()
	if _trace_shot(pos, direct, 0, target, radius):
		return direct
	if not tier.get("bank_shots", false) or int(tier["bounces"]) < 1:
		return NAN
	# Keep a bank shot we already lined up while it still works, instead of searching again.
	if float(e["aim_lock_time"]) > 0.0 and _trace_shot(pos, float(e["aim_lock"]), 1, target, radius):
		return float(e["aim_lock"])
	var best := NAN
	var best_diff := INF
	for k in BANK_SHOT_ANGLES:
		var ang := TAU * float(k) / float(BANK_SHOT_ANGLES)
		if _trace_shot(pos, ang, 1, target, radius):
			var diff := absf(angle_difference(float(e["turret_angle"]), ang))
			if diff < best_diff:
				best_diff = diff
				best = ang
	return best


## Simulates a bullet from a tank at `from` and reports whether it reaches `target`.
## Wooden boxes, barrels and running out of bounces end the trace.
func _trace_shot(from: Vector2, angle: float, bounces: int, target: Vector2, tank_radius: float = TANK_RADIUS) -> bool:
	var dir := Vector2.RIGHT.rotated(angle)
	var pos := from + dir * (tank_radius + 4.0)
	var reach := PLAYER_RADIUS + BULLET_RADIUS
	var travelled := 0.0
	while travelled < SHOT_TRACE_LENGTH:
		var next := pos + dir * SHOT_TRACE_STEP
		var hit_info := _check_bullet_world_hit(pos, next)
		if hit_info["hit"]:
			var t := int(hit_info["tile"])
			if t == Tile.WOOD or t == Tile.BARREL or bounces <= 0:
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
	var fan := int(tier.get("fan", 1))
	var spread := float(tier.get("fan_spread", 0.0))
	var radius: float = e["radius"]
	for k in fan:
		var ang := float(e["turret_angle"]) + (float(k) - float(fan - 1) * 0.5) * spread
		var dir := Vector2.RIGHT.rotated(ang)
		var muzzle := Vector2(e["pos"]) + dir * (radius + 4.0)
		_spawn_bullet(muzzle, dir, float(tier["bullet_speed"]), int(tier["bounces"]), false, int(e["tier"]))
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
func _resolve_tank_pushes() -> void:
	var all_tanks: Array[Dictionary] = []
	for p in _players:
		if p["alive"]:
			all_tanks.append(p)
	for e in _enemies:
		all_tanks.append(e)

	for i in all_tanks.size():
		for j in range(i + 1, all_tanks.size()):
			var a: Dictionary = all_tanks[i]
			var b: Dictionary = all_tanks[j]
			var ra: float = a.get("radius", PLAYER_RADIUS)
			var rb: float = b.get("radius", PLAYER_RADIUS)
			var min_dist := ra + rb
			var diff := Vector2(b["pos"]) - Vector2(a["pos"])
			var d := diff.length()
			if d < min_dist:
				var n := diff / d if d > 0.001 else Vector2.RIGHT.rotated(randf() * TAU)
				var push := (min_dist - d) * 0.5
				a["pos"] = _move_tank_with_collision(a["pos"], -n * push, ra)
				b["pos"] = _move_tank_with_collision(b["pos"], n * push, rb)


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


# --- Stages and levels -------------------------------------------------------------------------

func _check_stage_clear(delta: float) -> void:
	if not (_enemies.is_empty() and _pending_spawns.is_empty()):
		return
	if _mode == "campaign":
		_on_level_cleared()
		return
	if _stage_clear_timer < 0.0:
		_stage_clear_timer = 1.4
		var bonus := _stage * STAGE_BONUS
		_add_points(bonus)
		_banner("STAGE %d CLEAR  +%d" % [_stage, bonus])
	else:
		_stage_clear_timer -= delta
		if _stage_clear_timer <= 0.0:
			_stage_clear_timer = -1.0
			_open_upgrade_picks()


# --- Upgrades (endless) ------------------------------------------------------------------------

## Stage cleared: every brother gets 3 upgrade cards to pick from. The next stage starts once
## everyone's picked.
func _open_upgrade_picks() -> void:
	_picking = true
	_offers.clear()
	for p in _players:
		if p["gone"]:
			continue
		var idx := int(p["idx"])
		var ids := _roll_offers(p)
		_offers[idx] = ids
		var cards := _offer_cards(p, ids)
		if idx == _local_idx:
			_hud.show_upgrade_pick(cards, _on_local_pick)
		else:
			_net_event("offer", [cards])


func _upgrade_level(p: Dictionary, id: String) -> int:
	if UPGRADES[id].get("team", false):
		return int(_team_up.get(id, 0))
	return _up(p, id)


func _roll_offers(p: Dictionary) -> Array:
	var pool: Array = []
	for id in UPGRADE_ORDER:
		if _upgrade_level(p, id) < int(UPGRADES[id]["max"]):
			pool.append(id)
	pool.shuffle()
	return pool.slice(0, 3)


## What the cards say: name, what it does, and which level you'd be taking.
func _offer_cards(p: Dictionary, ids: Array) -> Array:
	var cards: Array = []
	for id in ids:
		var def: Dictionary = UPGRADES[id]
		cards.append({"id": id, "name": def["name"], "desc": def["desc"], "level": _upgrade_level(p, id) + 1, "max": def["max"]})
	return cards


func _on_local_pick(id: String) -> void:
	if _net_role == 2:
		Net.send_pick(id)
		_hud.show_pick_waiting()
	else:
		_apply_pick(_local_idx, id)


## Host: the brother picked.
func on_remote_pick(id: String) -> void:
	_apply_pick(1, id)


func _apply_pick(idx: int, id: String) -> void:
	if not _picking or not _offers.has(idx) or not (id in _offers[idx]):
		return
	_offers.erase(idx)
	var p: Dictionary = _players[idx]
	var def: Dictionary = UPGRADES[id]
	if def.get("team", false):
		_team_up[id] = int(_team_up.get(id, 0)) + 1
	else:
		p["up"][id] = _up(p, id) + 1
	match id:
		"life":
			_reserve += 1
			_update_lives_hud()
		"blast":
			_barrel_radius = BARREL_BLAST_RADIUS * (1.0 + 0.4 * int(_team_up["blast"]))
		"mag":
			p["shells"] = _max_shells(p)
	var summary := _upgrade_summary(p)
	if idx == _local_idx:
		_hud.update_upgrades(summary)
	else:
		_net_event("upgrades", [summary])
	if _offers.is_empty():
		_picking = false
		_hud.hide_upgrade_pick()
		_net_event("picks_done", [])
		_start_stage(_stage + 1)
	elif idx == _local_idx:
		_hud.show_pick_waiting()


## "Rubber Shells 2, Shield" — this brother's upgrades, plus the team's.
func _upgrade_summary(p: Dictionary) -> String:
	var parts: PackedStringArray = []
	for id in UPGRADE_ORDER:
		var n := _upgrade_level(p, id)
		if n > 0 and id != "life":
			parts.append(String(UPGRADES[id]["name"]) + (" %d" % n if n > 1 else ""))
	return ", ".join(parts)


func _on_level_cleared() -> void:
	_level_done = true
	_end_time = 0.0
	var bonus := (_level + 1) * LEVEL_BONUS
	_add_points(bonus)
	Game.complete_level(_level)
	var last := _level + 1 >= Campaign.LEVELS.size()
	var lv: Dictionary = Campaign.LEVELS[_level]
	_hud.show_level_clear(_level, lv["name"], _score, bonus, last)
	_net_event("level_clear", [_level, lv["name"], _score, bonus, last])


func _clear_field() -> void:
	_bullets.clear()
	_enemies.clear()
	_pending_spawns.clear()
	_pending_blasts.clear()


## Endless: the next stage. Brothers who are down roll back in, and shields recharge.
func _start_stage(stage_num: int) -> void:
	_stage = stage_num
	_clear_field()
	for p in _players:
		if p["gone"]:
			continue
		if not p["alive"]:
			_place_player(p, RESPAWN_INVULN)
		elif stage_num == 1:
			_place_player(p, 0.0)
		else:
			p["shield"] = _up(p, "shield")
	_build_stage_grid(stage_num)
	_queue_stage_enemies(stage_num)
	_update_lives_hud()
	_set_stage_label("STAGE %d" % _stage)
	_banner("STAGE %d" % _stage)


## Campaign: load level `idx` from campaign.gd.
func _start_level(idx: int) -> void:
	_level = idx
	_stage = idx + 1
	_clear_field()
	for p in _players:
		if not p["gone"]:
			_place_player(p, 0.0)
	var lv: Dictionary = Campaign.LEVELS[idx]
	_init_empty_grid()
	var rows: Array = lv["map"]
	for y in mini(rows.size(), GRID_ROWS):
		var row: String = rows[y]
		for x in mini(row.length(), GRID_COLS):
			var ch := row[x]
			match ch:
				"#": _grid[y][x] = Tile.STONE
				"w": _grid[y][x] = Tile.WOOD
				"~": _grid[y][x] = Tile.WATER
				"B": _grid[y][x] = Tile.BARREL
				_:
					var tier := TIER_LETTERS.find(ch)
					if tier >= 0:
						_enemies.append(_new_enemy(tier, _cell_center(Vector2i(x, y)), Vector2.LEFT))
	_grid_dirty = true
	var reinforce: Array = lv.get("reinforce", [])
	var first := float(lv.get("first", 4.0))
	var gap := float(lv.get("gap", 3.0))
	for i in reinforce.size():
		_pending_spawns.append({"tier": int(reinforce[i]), "door_idx": i % SPAWN_DOORS.size(), "delay": first + gap * i})
	_update_lives_hud()
	_set_stage_label("LEVEL %d" % (idx + 1))
	_banner("LEVEL %d: %s" % [idx + 1, String(lv["name"]).to_upper()], lv.get("brief", ""))


func _set_stage_label(text: String) -> void:
	_hud.update_stage(text)
	_net_event("stage", [text])


func _init_empty_grid() -> void:
	_grid.clear()
	for y in GRID_ROWS:
		var row: Array[int] = []
		row.resize(GRID_COLS)
		row.fill(Tile.EMPTY)
		_grid.append(row)


func _build_stage_grid(stage_num: int) -> void:
	_init_empty_grid()
	_grid_dirty = true

	var clear_zones: Array[Rect2i] = CLEAR_ZONES

	# Symmetric stone pillars + wooden box clusters. Stages 1-8 use hand-made layouts
	# (alternating denser cover and more open arenas); stage 9+ cycles through 3-8.
	# The layouts below are written upright (13 wide, 19 tall, as the arena once was) and
	# turned on their side to fit the wide arena afterwards.
	var stone_coords: Array[Vector2i] = []
	var wood_coords: Array[Vector2i] = []
	var barrel_coords: Array[Vector2i] = []
	var layout := stage_num if stage_num <= 8 else 3 + ((stage_num - 3) % 6)

	match layout:
		1:
			# Classic: 4 stone pillars + wooden center cross
			_add_mirrored_rect(stone_coords, 3, 4, 1, 2)
			for y in range(8, 11):
				wood_coords.append(Vector2i(6, y))
			wood_coords.append_array([Vector2i(5, 9), Vector2i(7, 9)])
		2:
			# Bunkers: stone bars + wooden barricades across the middle of each half
			_add_mirrored_rect(stone_coords, 3, 3, 1, 3)
			_add_mirrored_rect(wood_coords, 5, 4, 2, 1)
			wood_coords.append(Vector2i(6, 9))
		3:
			# Open crossfire: 2x2 stone blocks with a barrel beside each
			_add_mirrored_rect(stone_coords, 3, 4, 2, 2)
			_add_mirrored_rect(barrel_coords, 5, 4, 1, 1)
			wood_coords.append_array([Vector2i(6, 8), Vector2i(6, 10)])
		4:
			# Twin forts: stone brackets + a wooden spine down the middle
			_add_mirrored_rect(stone_coords, 2, 3, 3, 1)
			_add_mirrored_rect(stone_coords, 2, 4, 1, 2)
			for y in range(6, 13):
				if y != 9:
					wood_coords.append(Vector2i(6, y))
		5:
			# Pillars: stone bars for bank shots, wooden posts capped with barrels
			_add_mirrored_rect(stone_coords, 4, 3, 2, 1)
			_add_mirrored_rect(wood_coords, 4, 8, 1, 1)
			_add_mirrored_rect(barrel_coords, 4, 7, 1, 1)
		6:
			# Courtyard: a broken stone ring with wooden gates, stone in the corners
			_add_mirrored_rect(stone_coords, 4, 6, 2, 1)
			_add_mirrored_rect(stone_coords, 4, 7, 1, 1)
			_add_mirrored_rect(stone_coords, 2, 2, 1, 1)
			wood_coords.append_array([Vector2i(6, 6), Vector2i(6, 12), Vector2i(4, 9), Vector2i(8, 9)])
		7:
			# Lanes: two stone dividers with wooden gates
			_add_mirrored_rect(stone_coords, 2, 5, 4, 1)
			wood_coords.append_array([Vector2i(6, 5), Vector2i(6, 13), Vector2i(6, 8), Vector2i(6, 10)])
		8:
			# Diamond: four stone chevrons + light wood cover
			_add_mirrored_rect(stone_coords, 3, 4, 2, 1)
			_add_mirrored_rect(stone_coords, 3, 5, 1, 1)
			wood_coords.append_array([Vector2i(6, 4), Vector2i(6, 14)])

	stone_coords = _transposed(stone_coords)
	wood_coords = _transposed(wood_coords)
	barrel_coords = _transposed(barrel_coords)
	for c in stone_coords:
		if not _in_clear_zone(c, clear_zones):
			_grid[c.y][c.x] = Tile.STONE
	for c in wood_coords:
		if not _in_clear_zone(c, clear_zones) and _grid[c.y][c.x] == Tile.EMPTY:
			_grid[c.y][c.x] = Tile.WOOD
	for c in barrel_coords:
		if not _in_clear_zone(c, clear_zones) and _grid[c.y][c.x] == Tile.EMPTY:
			_grid[c.y][c.x] = Tile.BARREL

	# Make sure no player is standing inside an obstacle on stage transition
	for p in _players:
		if p["gone"]:
			continue
		var pcell := _world_to_cell(p["pos"])
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var cc := pcell + Vector2i(dx, dy)
				if cc.x >= 0 and cc.x < GRID_COLS and cc.y >= 0 and cc.y < GRID_ROWS:
					_grid[cc.y][cc.x] = Tile.EMPTY


## In upright layout coordinates (GRID_ROWS wide, GRID_COLS tall): see _build_stage_grid.
func _add_mirrored_rect(out: Array[Vector2i], x0: int, y0: int, w: int, h: int) -> void:
	for dy in h:
		for dx in w:
			var cx := x0 + dx
			var cy := y0 + dy
			out.append(Vector2i(cx, cy))
			out.append(Vector2i(GRID_ROWS - 1 - cx, cy))
			out.append(Vector2i(cx, GRID_COLS - 1 - cy))
			out.append(Vector2i(GRID_ROWS - 1 - cx, GRID_COLS - 1 - cy))


## Upright layout cells turned on their side, to fit the wide arena.
func _transposed(cells: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(Vector2i(c.y, c.x))
	return out


func _in_clear_zone(cell: Vector2i, zones: Array[Rect2i]) -> bool:
	for z in zones:
		if z.has_point(cell):
			return true
	return false


func _queue_stage_enemies(stage_num: int) -> void:
	var tiers: Array[int] = []
	var coop := _players.size() > 1
	match stage_num:
		1:
			tiers = [0, 0]
		2:
			tiers = [0, 0, 1]
		3:
			tiers = [0, 1, 1]
		4:
			tiers = [0, 1, 2]
		_:
			# Endless: a tank more every other stage (up to 7). From stage 7 every fourth tank is
			# a Brute; from stage 10 Vipers come every other tank instead of every third; from
			# stage 16 there are no more Scouts.
			var total := mini(7, 2 + stage_num / 2)
			var viper_every := 3 if stage_num < 10 else 2
			for i in total:
				if stage_num >= 7 and i % 4 == 3:
					tiers.append(3)
				elif i % viper_every == viper_every - 1:
					tiers.append(2)
				elif i % 2 == 1 or stage_num >= 16:
					tiers.append(1)
				else:
					tiers.append(0)
	# Two brothers, one more tank a stage
	if coop:
		tiers.append(0 if stage_num < 4 else (1 if stage_num < 8 else 2))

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
			var tier_idx: int = s["tier"]
			_enemies.append(_new_enemy(tier_idx, spawn_pos, door["dir"]))
			_door_flash[door_idx] = 1.0
			_spawn_burst(spawn_pos, ENEMY_TIERS[tier_idx]["color"], 8, 60.0)
		else:
			remaining.append(s)
	_pending_spawns = remaining


func _add_points(points: int) -> void:
	_score = Game.add_run_points(points)
	_high_score = maxi(_high_score, _score)
	_hud.update_score(_score, _high_score)
	_net_event("score", [_score, _high_score])


## A banner on both screens.
func _banner(text: String, sub: String = "") -> void:
	_hud.show_banner(text, sub)
	_net_event("banner", [text, sub])


# --- Effects -----------------------------------------------------------------------------------

func _spawn_burst(pos: Vector2, color: Color, count: int, speed: float) -> void:
	if _net_role == 1:
		_fx_out.append([pos.x, pos.y, color.to_rgba32(), count, speed])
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


## The expanding ring of a barrel going off.
func _spawn_ring(pos: Vector2, radius: float) -> void:
	if _net_role == 1:
		_fx_out.append([pos.x, pos.y, 0, -1, radius])
	_rings.append({"pos": pos, "t": 0.0, "r": radius})


func _update_rings(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for r in _rings:
		r["t"] = float(r["t"]) + delta
		if float(r["t"]) < 0.4:
			kept.append(r)
	_rings = kept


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
		# Halved: the view is zoomed in 2x
		var k := _shake * 0.5
		_camera.position = _camera_origin + Vector2(randf_range(-k, k), randf_range(-k, k))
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


# --- LAN: host side ----------------------------------------------------------------------------

## Host: the brother's game has loaded, so start.
func on_client_ready() -> void:
	if _waiting_for_peer:
		_begin()


## Host: the brother's controls.
func on_remote_input(move: Vector2, turret: float, shots: int) -> void:
	_remote_input["move"] = move.limit_length(1.0)
	_remote_input["turret"] = turret
	if shots > int(_remote_input["seen"]):
		_remote_input["pending"] = mini(int(_remote_input["pending"]) + shots - int(_remote_input["seen"]), 3)
		_remote_input["seen"] = shots


## Host: the brother left. Carry on alone.
func on_peer_left() -> void:
	if _players.size() < 2:
		return
	var p: Dictionary = _players[1]
	if p["alive"]:
		_spawn_burst(p["pos"], p["color"], 14, 90.0)
	p["gone"] = true
	p["alive"] = false
	p["down"] = false
	p["respawn"] = -1.0
	_hud.show_banner("YOUR BROTHER LEFT THE GAME")
	if _waiting_for_peer:
		_begin()
	if _picking and _offers.has(1):
		_offers.erase(1)
		if _offers.is_empty():
			_picking = false
			_hud.hide_upgrade_pick()
			_start_stage(_stage + 1)
	_update_lives_hud()
	_check_all_dead()


func _net_event(event: String, args: Array) -> void:
	if _net_role == 1 and Net.has_brother():
		Net.send_event(event, args)


func _net_send(delta: float) -> void:
	if _net_role != 1 or not Net.has_brother():
		_fx_out.clear()
		return
	if _grid_dirty:
		_grid_dirty = false
		var bytes := PackedByteArray()
		bytes.resize(GRID_COLS * GRID_ROWS)
		for y in GRID_ROWS:
			for x in GRID_COLS:
				bytes[y * GRID_COLS + x] = int(_grid[y][x])
		Net.send_event("grid", [bytes])
	_snapshot_timer -= delta
	if _snapshot_timer > 0.0:
		return
	_snapshot_timer = SNAPSHOT_INTERVAL
	Net.send_snapshot(_pack_snapshot())
	_fx_out.clear()


## The snapshot as 16-bit numbers, small enough for one network packet even in a busy fight:
## a header of counts, then each player, enemy, shell and effect. Positions are stored in
## quarter pixels, angles in thousandths of a radian. _unpack_snapshot reads it back.
func _pack_snapshot() -> PackedByteArray:
	var v := PackedInt32Array()
	v.append_array([_players.size(), _enemies.size(), _bullets.size(), _fx_out.size(), _tanks_left,
		roundi(_shake * 10.0), roundi(_door_flash[0] * 100.0), roundi(_door_flash[1] * 100.0), roundi(_door_flash[2] * 100.0)])
	for p in _players:
		var pos: Vector2 = p["pos"]
		var flags := (1 if p["alive"] else 0) | (2 if p["gone"] else 0) | (4 if p["down"] else 0)
		v.append_array([roundi(pos.x * 4.0), roundi(pos.y * 4.0), _ang(p["body_angle"]), _ang(p["turret_angle"]),
			flags, roundi(float(p["invuln"]) * 100.0), int(p["shells"]),
			roundi(float(p["reload"]) / _reload_time(p) * 100.0), _max_shells(p), int(p["shield"]),
			roundi(float(p["revive"]) / REVIVE_TIME * 100.0), roundi(float(p["respawn"]) * 10.0)])
	for e in _enemies:
		var pos: Vector2 = e["pos"]
		v.append_array([int(e["tier"]), roundi(pos.x * 4.0), roundi(pos.y * 4.0), _ang(e["body_angle"]),
			_ang(e["turret_angle"]), int(e["hp"]), roundi(float(e["flash"]) * 100.0)])
	for b in _bullets:
		var pos: Vector2 = b["pos"]
		v.append_array([roundi(pos.x * 4.0), roundi(pos.y * 4.0), int(b["kind"]) + (100 if b["big"] else 0)])
	for fx in _fx_out:
		var c := Color.hex(int(fx[2]))
		v.append_array([roundi(float(fx[0]) * 4.0), roundi(float(fx[1]) * 4.0), roundi(c.r * 255.0),
			roundi(c.g * 255.0), roundi(c.b * 255.0), int(fx[3]), roundi(float(fx[4]))])
	var bytes := PackedByteArray()
	bytes.resize(v.size() * 2)
	for i in v.size():
		bytes.encode_s16(i * 2, clampi(v[i], -32768, 32767))
	return bytes


func _ang(a: float) -> int:
	return roundi(wrapf(a, -PI, PI) * 1000.0)


# --- LAN: client side --------------------------------------------------------------------------

func _client_process() -> void:
	if _game_over or _level_done:
		if Input.is_action_just_pressed("back"):
			_on_menu_pressed()
		return
	var inp := _read_local_input()
	if inp["shoot"]:
		_client_shots += 1
	Net.send_input(inp["move"], inp["turret"], _client_shots)
	var p: Dictionary = _players[_local_idx]
	_hud.update_ammo(int(p["shells"]), int(p.get("max_shells", PLAYER_MAX_SHELLS)), float(p.get("reload_ratio", 0.0)))
	_hud.update_tanks_left(_tanks_left)


## Client: where everything is, from the host (see _pack_snapshot).
func on_snapshot(bytes: PackedByteArray) -> void:
	var n := bytes.size() / 2
	if n < 9:
		return
	var at := [0]  # read position, boxed so the lambda can move it
	var next := func() -> int:
		var val := bytes.decode_s16(at[0] * 2)
		at[0] += 1
		return val
	var np: int = next.call()
	var ne: int = next.call()
	var nb: int = next.call()
	var nf: int = next.call()
	if 9 + np * PLAYER_FIELDS + ne * 7 + nb * 3 + nf * 7 != n:
		return
	_tanks_left = next.call()
	_shake = maxf(_shake, next.call() / 10.0)
	for i in 3:
		_door_flash[i] = next.call() / 100.0
	for i in np:
		var px: int = next.call()
		var py: int = next.call()
		var body: int = next.call()
		var turret: int = next.call()
		var flags: int = next.call()
		var invuln: int = next.call()
		var shells: int = next.call()
		var reload: int = next.call()
		var max_shells: int = next.call()
		var shield: int = next.call()
		var revive: int = next.call()
		var respawn: int = next.call()
		if i >= _players.size():
			continue
		var p: Dictionary = _players[i]
		var was_alive: bool = p["alive"]
		p["pos"] = Vector2(px, py) / 4.0
		p["body_angle"] = body / 1000.0
		p["turret_angle"] = turret / 1000.0
		p["alive"] = (flags & 1) != 0
		p["gone"] = (flags & 2) != 0
		p["down"] = (flags & 4) != 0
		p["invuln"] = invuln / 100.0
		p["shells"] = shells
		p["reload_ratio"] = reload / 100.0
		p["max_shells"] = max_shells
		p["shield"] = shield
		p["revive"] = revive / 100.0 * REVIVE_TIME
		p["respawn"] = respawn / 10.0
		if i == _local_idx and p["alive"] and not was_alive:
			_local_turret = 0.0  # just respawned facing right
	_enemies.clear()
	for i in ne:
		var tier: int = clampi(next.call(), 0, ENEMY_TIERS.size() - 1)
		var ex: int = next.call()
		var ey: int = next.call()
		var body: int = next.call()
		var turret: int = next.call()
		var hp: int = next.call()
		var flash: int = next.call()
		_enemies.append({
			"tier": tier,
			"radius": float(ENEMY_TIERS[tier].get("radius", TANK_RADIUS)),
			"pos": Vector2(ex, ey) / 4.0,
			"body_angle": body / 1000.0,
			"turret_angle": turret / 1000.0,
			"hp": hp,
			"flash": flash / 100.0,
		})
	_bullets.clear()
	for i in nb:
		var bx: int = next.call()
		var by: int = next.call()
		var kind: int = next.call()
		_bullets.append({"pos": Vector2(bx, by) / 4.0, "color": _bullet_color(kind), "big": kind >= 100})
	for i in nf:
		var fx: int = next.call()
		var fy: int = next.call()
		var r: int = next.call()
		var g: int = next.call()
		var b: int = next.call()
		var count: int = next.call()
		var speed: int = next.call()
		var pos := Vector2(fx, fy) / 4.0
		if count < 0:
			_rings.append({"pos": pos, "t": 0.0, "r": float(speed)})
		else:
			_spawn_burst(pos, Color8(r, g, b), count, float(speed))


## Client: the things that mustn't get lost.
func on_net_event(event: String, args: Array) -> void:
	match event:
		"grid":
			var bytes: PackedByteArray = args[0]
			for y in GRID_ROWS:
				for x in GRID_COLS:
					_grid[y][x] = bytes[y * GRID_COLS + x]
		"banner":
			_hud.show_banner(args[0], args[1])
		"stage":
			_hud.update_stage(args[0])
			_hud.hide_upgrade_pick()
		"offer":
			_hud.show_upgrade_pick(args[0], _on_local_pick)
		"upgrades":
			_hud.update_upgrades(args[0])
		"picks_done":
			_hud.hide_upgrade_pick()
		"lives":
			_hud.update_lives(int(args[0]), true)
		"score":
			_score = int(args[0])
			_high_score = maxi(_high_score, int(args[1]))
			Game.set_run_score(_score)
			_hud.update_score(_score, _high_score)
		"game_over":
			_game_over = true
			Game.set_run_score(int(args[0]))
			var new_best := Game.end_run(int(args[2]))
			_hud.show_game_over(int(args[0]), maxi(Game.high_score, int(args[1])), int(args[2]), new_best or bool(args[3]))
		"level_failed":
			_game_over = true
			_hud.show_level_failed(int(args[0]), args[1], int(args[2]))
		"level_clear":
			_level_done = true
			Game.complete_level(int(args[0]))
			_hud.show_level_clear(int(args[0]), args[1], int(args[2]), int(args[3]), bool(args[4]))


# --- Drawing -----------------------------------------------------------------------------------

func _draw() -> void:
	_draw_floor_and_walls()
	_draw_obstacles()
	_draw_doors()
	_draw_bullets()
	for e in _enemies:
		_draw_enemy(e)
	var me: Dictionary = _players[_local_idx]
	if me.get("alive", false) and not (_game_over or _level_done):
		_draw_aim_line(me, _aim_stick_axis() != Vector2.ZERO)
	for p in _players:
		if not p["alive"] and p["down"] and not p["gone"]:
			_draw_wreck(p)
	for p in _players:
		if not p.get("alive", false):
			continue
		var turret: float = _local_turret if int(p["idx"]) == _local_idx and _net_role == 2 else float(p["turret_angle"])
		var invuln := float(p["invuln"])
		# Blink while invulnerable after a respawn, with a fading shield ring.
		if invuln <= 0.0 or fmod(_time, 0.2) < 0.13:
			_draw_tank(p["pos"], p["body_angle"], turret, p["color"], 0)
		if invuln > 0.0:
			var a := clampf(invuln / RESPAWN_INVULN, 0.0, 1.0)
			draw_arc(p["pos"], PLAYER_RADIUS + 5.0, 0.0, TAU, 28, Color(Color(p["color"]).lightened(0.5), 0.7 * a), 1.5)
		if int(p["shield"]) > 0:
			var glow := 0.55 + 0.2 * sin(_time * 5.0)
			draw_circle(p["pos"], PLAYER_RADIUS + 4.0, Color(0.45, 0.8, 1.0, 0.12))
			draw_arc(p["pos"], PLAYER_RADIUS + 4.0, 0.0, TAU, 28, Color(0.55, 0.85, 1.0, glow), 1.5)
			if int(p["shield"]) > 1:
				draw_arc(p["pos"], PLAYER_RADIUS + 6.5, 0.0, TAU, 28, Color(0.55, 0.85, 1.0, glow * 0.7), 1.0)
	_draw_rings()
	_draw_particles()


func _draw_enemy(e: Dictionary) -> void:
	var tier_idx := int(e["tier"])
	var tier: Dictionary = ENEMY_TIERS[tier_idx]
	var radius: float = e["radius"]
	var color: Color = tier["color"]
	if float(e["flash"]) > 0.0:
		color = color.lerp(Color.WHITE, 0.7)
	_draw_tank(e["pos"], e["body_angle"], e["turret_angle"], color, tier_idx + 1, radius / TANK_RADIUS)
	var max_hp := int(tier.get("hp", 1))
	if max_hp > 1:
		var w := radius * 2.2
		var top := Vector2(e["pos"]) + Vector2(-w * 0.5, -radius - 9.0)
		draw_rect(Rect2(top, Vector2(w, 4.0)), Color(0.05, 0.06, 0.09, 0.85), true)
		draw_rect(Rect2(top, Vector2(w * clampf(float(e["hp"]) / max_hp, 0.0, 1.0), 4.0)), Color(1.0, 0.35, 0.3), true)


## Dashed line from the barrel showing where the tank is aiming. It's always there, faint,
## and gets brighter while you hold the aiming stick. It stops where the shot would first hit.
func _draw_aim_line(p: Dictionary, aiming: bool) -> void:
	var turret: float = _local_turret if _net_role == 2 else float(p["turret_angle"])
	var dir := Vector2.RIGHT.rotated(turret)
	var start := Vector2(p["pos"]) + dir * (PLAYER_RADIUS + 6.0)
	var reach := _aim_line_length(start, dir, 150.0)
	var has_shell := int(p["shells"]) > 0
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
	# Water first, so it reads as part of the floor
	for y in GRID_ROWS:
		for x in GRID_COLS:
			if _grid[y][x] == Tile.WATER:
				_draw_water(Vector2i(x, y))
	for y in GRID_ROWS:
		for x in GRID_COLS:
			var t: int = _grid[y][x]
			if t == Tile.STONE:
				_draw_stone_block(_cell_rect(Vector2i(x, y)))
			elif t == Tile.WOOD:
				_draw_wood_box(_cell_rect(Vector2i(x, y)))
			elif t == Tile.BARREL:
				_draw_barrel(_cell_rect(Vector2i(x, y)))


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


func _draw_water(cell: Vector2i) -> void:
	var rect := _cell_rect(cell)
	draw_rect(rect, Color(0.07, 0.2, 0.36), true)
	# Two drifting ripples per tile, in step across the river
	for k in 2:
		var y := rect.position.y + 6.0 + k * 8.0
		var off := fmod(_time * 9.0 + cell.y * 3.0 + k * 7.0, 20.0)
		var x0 := rect.position.x + off - 6.0
		var x1 := minf(x0 + 8.0, rect.end.x)
		x0 = maxf(x0, rect.position.x)
		if x1 > x0:
			draw_line(Vector2(x0, y), Vector2(x1, y), Color(0.35, 0.6, 0.85, 0.55), 1.5)


func _draw_barrel(rect: Rect2) -> void:
	var c := rect.get_center()
	var pulse := 0.5 + 0.5 * sin(_time * 4.0 + rect.position.x * 0.1)
	draw_circle(c + Vector2(1.5, 2.0), 8.5, Color(0, 0, 0, 0.35))
	draw_circle(c, 8.5, Color(0.55, 0.08, 0.06))
	draw_circle(c, 7.0, Color(0.85, 0.16, 0.1).lerp(Color(1.0, 0.3, 0.15), pulse * 0.4))
	draw_arc(c, 4.5, 0.0, TAU, 16, Color(0.45, 0.06, 0.04), 1.5)
	# Hazard mark
	draw_rect(Rect2(c - Vector2(1.0, 3.5), Vector2(2.0, 4.5)), Color(1.0, 0.88, 0.3), true)
	draw_rect(Rect2(c + Vector2(-1.0, 2.0), Vector2(2.0, 1.8)), Color(1.0, 0.88, 0.3), true)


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


## tier_num: 0 for a brother, else enemy tier + 1. `size` scales the whole tank.
func _draw_tank(pos: Vector2, body_angle: float, turret_angle: float, color: Color, tier_num: int, size: float = 1.0) -> void:
	var s := Vector2(size, size)
	# Shadow
	draw_circle(pos + Vector2(1.5, 2.5) * size, TANK_RADIUS * size, Color(0, 0, 0, 0.35))

	# Tank treads + hull rotated by body_angle
	draw_set_transform(pos, body_angle, s)
	draw_rect(Rect2(-9, -8, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-9, 4, 18, 4), Color(0.14, 0.15, 0.18), true)
	draw_rect(Rect2(-8, -6, 16, 12), color.darkened(0.2), true)
	draw_rect(Rect2(-6, -4, 12, 8), color, true)
	if tier_num >= 4:
		# Armour plates
		draw_rect(Rect2(-7, -6, 3, 12), color.darkened(0.45), true)
		draw_rect(Rect2(4, -6, 3, 12), color.darkened(0.45), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Turret + barrel rotated by turret_angle
	draw_set_transform(pos, turret_angle, s)
	if tier_num >= 5:
		# The Warlord's triple barrel
		for off in [-2.6, 0.0, 2.6]:
			draw_rect(Rect2(0, off - 1.0, 12, 2), color.lightened(0.25), true)
	else:
		draw_rect(Rect2(0, -2, 12, 4), color.lightened(0.25), true)
	draw_circle(Vector2.ZERO, 4.8, color.lightened(0.15))
	draw_circle(Vector2.ZERO, 4.8, Color(0.05, 0.06, 0.09), false, 1.0)
	if tier_num >= 2:
		draw_circle(Vector2(-2.0, 0.0), 1.5, Color.WHITE)
	if tier_num == 3:
		draw_rect(Rect2(2, -3.5, 9, 1.5), color.lightened(0.4), true)
		draw_rect(Rect2(2, 2.0, 9, 1.5), color.lightened(0.4), true)
	if tier_num >= 5:
		for k in 4:
			draw_circle(Vector2.RIGHT.rotated(TAU * k / 4.0 + PI / 4.0) * 3.4, 0.9, Color(1.0, 0.92, 0.5))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bullets() -> void:
	for b in _bullets:
		var pos: Vector2 = b["pos"]
		var col: Color = b["color"]
		var r := BULLET_RADIUS * (1.8 if b.get("big", false) else 1.0)
		if b.get("big", false):
			draw_circle(pos, r + 4.0 + sin(_time * 20.0), Color(col, 0.2))
		draw_circle(pos, r + 2.0, Color(col, 0.3))
		draw_circle(pos, r, col)
		draw_circle(pos, r * 0.45, Color.WHITE)


## A downed brother: a smoking wreck, with a ring filling up while he's being revived and a
## shrinking one counting down until it costs a team life.
func _draw_wreck(p: Dictionary) -> void:
	var pos: Vector2 = p["pos"]
	var col: Color = Color(p["color"]).darkened(0.55)
	draw_set_transform(pos, float(p["body_angle"]), Vector2.ONE)
	draw_rect(Rect2(-9, -8, 18, 4), Color(0.1, 0.1, 0.12), true)
	draw_rect(Rect2(-9, 4, 18, 4), Color(0.1, 0.1, 0.12), true)
	draw_rect(Rect2(-8, -6, 16, 12), col, true)
	draw_line(Vector2(-5, -4), Vector2(4, 3), Color(0.05, 0.05, 0.06), 1.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Smoke puffs drifting up
	for k in 3:
		var t := fmod(_time * 0.8 + k * 0.33, 1.0)
		draw_circle(pos + Vector2(sin(_time * 2.0 + k) * 2.0, -4.0 - t * 14.0), 2.0 + t * 3.0, Color(0.35, 0.35, 0.4, 0.45 * (1.0 - t)))
	# Revive progress, in his colour
	var rv := clampf(float(p["revive"]) / REVIVE_TIME, 0.0, 1.0)
	draw_arc(pos, REVIVE_RADIUS, 0.0, TAU, 40, Color(Color(p["color"]), 0.18 + 0.12 * sin(_time * 4.0)), 1.0)
	if rv > 0.0:
		draw_arc(pos, PLAYER_RADIUS + 6.0, -PI / 2.0, -PI / 2.0 + TAU * rv, 32, Color(p["color"]).lightened(0.4), 3.0)
	# Time left before it costs a team life
	var left := float(p["respawn"])
	if left > 0.0:
		draw_arc(pos, PLAYER_RADIUS + 10.0, -PI / 2.0, -PI / 2.0 + TAU * clampf(left / REVIVE_WINDOW, 0.0, 1.0), 32, Color(1.0, 1.0, 1.0, 0.35), 1.0)


func _draw_rings() -> void:
	for r in _rings:
		var k := clampf(float(r["t"]) / 0.4, 0.0, 1.0)
		var radius: float = r.get("r", BARREL_BLAST_RADIUS)
		draw_circle(r["pos"], radius * (0.3 + 0.7 * k), Color(1.0, 0.6, 0.2, 0.25 * (1.0 - k)))
		draw_arc(r["pos"], radius * (0.3 + 0.7 * k), 0.0, TAU, 40, Color(1.0, 0.85, 0.5, 0.8 * (1.0 - k)), 3.0)


func _draw_particles() -> void:
	for p in _particles:
		var a := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var sz: float = p["size"] * a
		draw_rect(Rect2(Vector2(p["pos"]) - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), Color(p["color"], a), true)
