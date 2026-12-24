## A player walks, Blinks past a wall, then has a Blink into the wall refused.
extends Node

const WALK_TICK := 60
const STOP_TICK := 90
const BLINK_TICK := 150
const BLOCKED_TICK := 240

var _tick: int = 0
# The two peers of a networked recording land apart, so both stay visible.
var _offset := Vector2(0, 150) if "client" in OS.get_cmdline_user_args() else Vector2.ZERO


func _physics_process(_delta: float) -> void:
	_tick += 1
	match _tick:
		WALK_TICK:
			_key(KEY_S, true)
		STOP_TICK:
			_key(KEY_S, false)
		BLINK_TICK:
			_click(Vector2(700, 270) + _offset)
		BLOCKED_TICK:
			_click(Vector2(480, 270))


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _click(at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = get_viewport().get_screen_transform() * at
	event.pressed = true
	Input.parse_input_event(event)
