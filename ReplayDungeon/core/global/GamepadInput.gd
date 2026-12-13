extends Node

const MENU_BACK_ACTION: StringName = &"menu_back"

signal gamepad_presence_changed(has_gamepad: bool)

const PRESS_THRESHOLD:		float = 0.6
const RELEASE_THRESHOLD:	float = 0.3
const DIAGONAL_MARGIN:		float = 0.15

const DIRECTION_KEYS: Dictionary = {
	Vector2i.UP:	KEY_UP,
	Vector2i.DOWN:	KEY_DOWN,
	Vector2i.LEFT:	KEY_LEFT,
	Vector2i.RIGHT:	KEY_RIGHT,
}

const DPAD_DIRECTIONS: Dictionary = {
	JOY_BUTTON_DPAD_UP:		Vector2i.UP,
	JOY_BUTTON_DPAD_DOWN:	Vector2i.DOWN,
	JOY_BUTTON_DPAD_LEFT:	Vector2i.LEFT,
	JOY_BUTTON_DPAD_RIGHT:	Vector2i.RIGHT,
}

var _axes: Dictionary = {}
var _dirty: Dictionary = {}
var _stick_held: Dictionary = {}
var _dpad_held: Dictionary = {}
var _key_holders: Dictionary = {}
var _has_gamepad: bool = false
var _used_devices: Dictionary = {}
const STICK_WAKE: Vector2i = Vector2i(99, 99)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bind_buttons()
	_strip_joypad_directions_from_ui()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	for device: int in Input.get_connected_joypads():
		_describe(device)
	_refresh_presence()

func has_gamepad() -> bool:
	return _has_gamepad

func _refresh_presence(ignore_device: int = -1) -> void:
	var present: bool = false
	for device: int in Input.get_connected_joypads():
		if device != ignore_device and Input.is_joy_known(device):
			present = true
			break
	for device: int in _used_devices:
		if device != ignore_device:
			present = true
			break
	_set_presence(present)

func _mark_used(device: int) -> bool:
	if _used_devices.has(device):
		return false
	var had_gamepad: bool = _has_gamepad
	_used_devices[device] = true
	_refresh_presence()
	return _has_gamepad and not had_gamepad

func _describe(device: int) -> void:
	print("[gamepad] controle %d: %s | guid %s | mapeamento %s" % [
		device, Input.get_joy_name(device), Input.get_joy_guid(device),
		"sim" if Input.is_joy_known(device) else "nao (reconhecido no primeiro toque)"])

func _set_presence(present: bool) -> void:
	if present == _has_gamepad:
		return
	_has_gamepad = present
	gamepad_presence_changed.emit(present)

func _bind_buttons() -> void:
	if not InputMap.has_action(MENU_BACK_ACTION):
		InputMap.add_action(MENU_BACK_ACTION)
	_bind(MENU_BACK_ACTION, JOY_BUTTON_B)
	_bind(&"ability", JOY_BUTTON_B)
	_bind(&"ui_accept", JOY_BUTTON_A)

func _bind(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		push_warning("[gamepad] acao '%s' nao existe no projeto" % action)
		return
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	if not InputMap.action_has_event(action, event):
		InputMap.action_add_event(action, event)

func _strip_joypad_directions_from_ui() -> void:
	for action in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion:
				InputMap.action_erase_event(action, event)
			elif event is InputEventJoypadButton and DPAD_DIRECTIONS.has(event.button_index):
				InputMap.action_erase_event(action, event)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var button: InputEventJoypadButton = event as InputEventJoypadButton
		if button.pressed and _mark_used(button.device):
			get_viewport().set_input_as_handled()
			return
		_on_dpad(button)
	elif event is InputEventJoypadMotion:
		_on_stick_motion(event as InputEventJoypadMotion)

func _on_dpad(event: InputEventJoypadButton) -> void:
	if not DPAD_DIRECTIONS.has(event.button_index):
		return

	get_viewport().set_input_as_handled()
	var held: Dictionary = _dpad_held.get(event.device, {})
	var direction: Vector2i = DPAD_DIRECTIONS[event.button_index]
	if event.pressed and not held.has(event.button_index):
		held[event.button_index] = true
		_dpad_held[event.device] = held
		_hold.call_deferred(direction)
	elif not event.pressed and held.has(event.button_index):
		held.erase(event.button_index)
		_release.call_deferred(direction)

func _on_stick_motion(motion: InputEventJoypadMotion) -> void:
	if motion.axis != JOY_AXIS_LEFT_X and motion.axis != JOY_AXIS_LEFT_Y:
		return
	var stick: Vector2 = _axes.get(motion.device, Vector2.ZERO)
	if motion.axis == JOY_AXIS_LEFT_X:
		stick.x = motion.axis_value
	else:
		stick.y = motion.axis_value
	_axes[motion.device] = stick
	_dirty[motion.device] = true
	if maxf(absf(stick.x), absf(stick.y)) >= PRESS_THRESHOLD and _mark_used(motion.device):
		_stick_held[motion.device] = STICK_WAKE

func _process(_delta: float) -> void:
	if _dirty.is_empty():
		return
	for device: int in _dirty:
		_update_stick(device, _axes.get(device, Vector2.ZERO))
	_dirty.clear()

func _update_stick(device: int, stick: Vector2) -> void:
	var held: Vector2i = _stick_held.get(device, Vector2i.ZERO)
	if held != Vector2i.ZERO:
		if maxf(absf(stick.x), absf(stick.y)) < RELEASE_THRESHOLD:
			_stick_held[device] = Vector2i.ZERO
			_release(held)
		return
	var direction: Vector2i = _direction_of(stick)
	if direction != Vector2i.ZERO:
		_stick_held[device] = direction
		_hold(direction)

func _direction_of(stick: Vector2) -> Vector2i:
	var ax: float = absf(stick.x)
	var ay: float = absf(stick.y)
	if maxf(ax, ay) < PRESS_THRESHOLD:
		return Vector2i.ZERO
	if absf(ax - ay) < DIAGONAL_MARGIN:
		return Vector2i.ZERO
	if ax > ay:
		return Vector2i(1 if stick.x > 0.0 else -1, 0)
	return Vector2i(0, 1 if stick.y > 0.0 else -1)


func _hold(direction: Vector2i) -> void:
	var count: int = _key_holders.get(direction, 0) + 1
	_key_holders[direction] = count
	if count == 1:
		_send_key(direction, true)

func _release(direction: Vector2i) -> void:
	var count: int = _key_holders.get(direction, 0)
	if count <= 0:
		return
	count -= 1
	_key_holders[direction] = count
	if count == 0:
		_send_key(direction, false)

func _send_key(direction: Vector2i, pressed: bool) -> void:
	if Settings.ai_training_mode:
		return
	var key: InputEventKey = InputEventKey.new()
	key.keycode = DIRECTION_KEYS[direction]
	key.physical_keycode = DIRECTION_KEYS[direction]
	key.key_label = DIRECTION_KEYS[direction]
	key.pressed = pressed
	Input.parse_input_event(key)

func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		_describe(device)
	else:
		_used_devices.erase(device)
	_refresh_presence(-1 if connected else device)
	if connected:
		return
	var stick_dir: Vector2i = _stick_held.get(device, Vector2i.ZERO)
	if stick_dir != Vector2i.ZERO:
		_release(stick_dir)
	for button: int in _dpad_held.get(device, {}):
		_release(DPAD_DIRECTIONS[button])
	_stick_held.erase(device)
	_dpad_held.erase(device)
	_axes.erase(device)
	_dirty.erase(device)
