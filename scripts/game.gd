extends Node
## Autoload "Game": the run's score, the saved best and campaign progress, touch detection, and
## fading between the menu and the tank game. (Brother Tanks' stand-in for Game1's Arcade
## autoload.) In a LAN game only the host starts matches; Net passes them on to the brother.

signal touch_mode_changed(enabled: bool)

const MENU_SCENE := "res://scenes/menu.tscn"
const GAME_SCENE := "res://scenes/tank_game.tscn"
const SAVE_PATH := "user://brother_tanks.cfg"

const Campaign := preload("res://scripts/campaign.gd")

## Best score and furthest stage ever (endless), saved between sessions.
var high_score: int = 0
var best_stage: int = 0
## The furthest campaign level unlocked (0-based), saved too.
var campaign_unlocked: int = 0
## What the tank game should play: "endless" or "campaign" (and which level).
var mode: String = "endless"
var campaign_level: int = 0
## Shown once on the menu, e.g. when the host drops out.
var menu_message: String = ""
## Off in test scripts so they never touch the save file.
var saving_enabled: bool = true
## True on phones and tablets (or once anything is touched): shows the on-screen sticks.
var is_touch_device: bool = false

var _score: int = 0
var _fade: ColorRect
var _switching: bool = false
var _queued_scene: Array = []  # [path, color] asked for while a fade was running


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keep fading while the game is paused
	is_touch_device = DisplayServer.is_touchscreen_available() \
		or OS.has_feature("mobile") \
		or OS.has_feature("web_android") \
		or OS.has_feature("web_ios")
	_load()

	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.02, 0.04, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade)


func _input(event: InputEvent) -> void:
	if not is_touch_device and event is InputEventScreenTouch and event.pressed:
		is_touch_device = true
		touch_mode_changed.emit(true)


## A fresh endless run from stage 1.
func start_run() -> void:
	_start("endless", 0, true)


## A campaign level. `carry_score` keeps the score going from the level before.
func start_campaign(level: int, carry_score: bool = false) -> void:
	_start("campaign", clampi(level, 0, Campaign.LEVELS.size() - 1), not carry_score)


func _start(new_mode: String, level: int, reset_score: bool) -> void:
	if Net.is_client():
		return  # the host decides
	if Net.is_host():
		Net.start_match(new_mode, level, reset_score)
	else:
		begin_match(new_mode, level, reset_score)


## Loads the tank game. Called on both machines in a LAN game (through Net).
func begin_match(new_mode: String, level: int, reset_score: bool) -> void:
	mode = new_mode
	campaign_level = level
	if reset_score:
		_score = 0
	get_tree().paused = false
	_switch_scene(GAME_SCENE, Color(0.6, 0.12, 0.1))


## Back to the menu. The host takes the brother along (still connected).
func go_to_menu() -> void:
	if Net.is_host():
		Net.send_go_menu()
	go_to_menu_local()


func go_to_menu_local() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_switch_scene(MENU_SCENE, Color(0.02, 0.02, 0.04))


## The brother's copy of the score, from the host.
func set_run_score(score: int) -> void:
	_score = score
	if mode == "endless":
		high_score = maxi(high_score, _score)


## A campaign level was beaten: unlock the next one.
func complete_level(level: int) -> void:
	var next := mini(level + 1, Campaign.LEVELS.size() - 1)
	if next > campaign_unlocked:
		campaign_unlocked = next
		_save()


func run_score() -> int:
	return _score


## Adds to this run's score and returns the new total. The (endless) best goes up with it, live.
func add_run_points(points: int) -> int:
	_score += points
	if mode == "endless":
		high_score = maxi(high_score, _score)
	return _score


## The endless run's over: remember the best score and stage. Returns true for a new best score.
func end_run(stage: int) -> bool:
	var new_best := _score > 0 and _score >= high_score
	high_score = maxi(high_score, _score)
	best_stage = maxi(best_stage, stage)
	_save()
	return new_best


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		high_score = int(cfg.get_value("best", "score", 0))
		best_stage = int(cfg.get_value("best", "stage", 0))
		campaign_unlocked = clampi(int(cfg.get_value("campaign", "unlocked", 0)), 0, Campaign.LEVELS.size() - 1)


func _save() -> void:
	if not saving_enabled:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("best", "score", high_score)
	cfg.set_value("best", "stage", best_stage)
	cfg.set_value("campaign", "unlocked", campaign_unlocked)
	cfg.save(SAVE_PATH)


func _switch_scene(path: String, color: Color, duration: float = 0.3) -> void:
	if _switching:
		# Mid-fade (say the host restarted straight away): go there as soon as this one's done.
		_queued_scene = [path, color]
		return
	_switching = true
	_fade.color = Color(color, 0.0)
	var out := create_tween()
	out.tween_property(_fade, "color:a", 1.0, duration)
	await out.finished
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame
	_switching = false
	if not _queued_scene.is_empty():
		var next: Array = _queued_scene
		_queued_scene = []
		_switch_scene(next[0], next[1], duration * 0.5)
		return
	var back := create_tween()
	back.tween_property(_fade, "color:a", 0.0, duration)
