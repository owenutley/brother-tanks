extends Control
## Multi-touch virtual analog joystick. Tracks a single finger index so it can
## be used alongside other touch buttons or look pads simultaneously.
## It's hidden until a finger touches down anywhere on the left side of the screen; then it
## appears centred under that finger, works while the finger stays down, and disappears when
## it's lifted.
## Like the look pad (touch_look_pad.gd), it follows its finger by position as well as number:
## browsers renumber fingers when one lifts, and going by number alone another finger could
## take over the stick.

@export var radius: float = 54.0
@export var knob_radius: float = 22.0
@export var deadzone: float = 0.15
@export var accent_color: Color = Color(0.22, 0.85, 1.0)
## How much of the screen's width, from the left, a touch can start the joystick in.
@export var zone_width: float = 0.45
## Take touches from the right side of the screen instead (for a second, aiming stick).
@export var zone_on_right: bool = false

## Touches that start on one of these (while it's showing) are left to it, e.g. a pause button.
var ignore_controls: Array = []

## Sent when the finger lifts, with where the stick was pointing just before (ZERO for a tap).
signal released(last_axis: Vector2)

var axis: Vector2 = Vector2.ZERO

var _touch_index: int = -1
var _knob_offset: Vector2 = Vector2.ZERO
## Where our finger was last seen (screen px), and when.
var _last: Vector2 = Vector2.ZERO
var _last_msec: int = 0
## How far (px) a finger can move between two of its own events and still be the same finger.
const SAME_FINGER := 130.0


func _ready() -> void:
	custom_minimum_size = Vector2(radius * 2.0 + 16.0, radius * 2.0 + 16.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var free := _touch_index == -1 or Time.get_ticks_msec() - _last_msec > 600
			if free and _in_zone(touch.position):
				_touch_index = touch.index
				# Appear centred under the finger
				global_position = touch.position - size * 0.5
				_follow(touch.position)
				_update_stick(touch.position)
		elif _touch_index != -1 and touch.position.distance_to(_last) < SAME_FINGER:
			var last_axis := axis
			_reset_stick()
			released.emit(last_axis)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _touch_index != -1 and drag.position.distance_to(_last) < SAME_FINGER:
			_touch_index = drag.index  # it may have been renumbered
			_follow(drag.position)
			_update_stick(drag.position)


func _in_zone(p: Vector2) -> bool:
	for c in ignore_controls:
		if is_instance_valid(c) and c.is_visible_in_tree() and c.get_global_rect().has_point(p):
			return false
	var w := get_viewport_rect().size.x
	if zone_on_right:
		return p.x > w * (1.0 - zone_width)
	return p.x < w * zone_width


func _follow(p: Vector2) -> void:
	_last = p
	_last_msec = Time.get_ticks_msec()


func _update_stick(global_pos: Vector2) -> void:
	var center := get_global_rect().get_center()
	var delta := global_pos - center
	var dist := delta.length()
	if dist > radius:
		delta = delta.normalized() * radius
	_knob_offset = delta

	var normalized := delta / maxf(radius, 1.0)
	if normalized.length() < deadzone:
		axis = Vector2.ZERO
	else:
		axis = normalized
	queue_redraw()


func _reset_stick() -> void:
	_touch_index = -1
	_knob_offset = Vector2.ZERO
	axis = Vector2.ZERO
	queue_redraw()


func _draw() -> void:
	if _touch_index == -1:
		return  # only shown while a finger is on it
	var center := size * 0.5
	draw_circle(center, radius, Color(0.06, 0.08, 0.14, 0.45))
	draw_arc(center, radius, 0.0, TAU, 32, Color(accent_color.r, accent_color.g, accent_color.b, 0.65), 2.5)
	var knob_alpha := 0.85
	draw_circle(center + _knob_offset, knob_radius, Color(accent_color.r, accent_color.g, accent_color.b, knob_alpha))
	draw_arc(center + _knob_offset, knob_radius, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.7), 2.0)
