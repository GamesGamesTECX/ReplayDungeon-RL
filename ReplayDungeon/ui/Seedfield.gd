extends Button


signal seed_committed(value: int)

const MENU_BACK_ACTION: StringName = &"menu_back"

var digits: int = 6
var value: int = 0
var editing: bool = false
var disabled_text: String = ""

var _work: PackedInt32Array = PackedInt32Array()
var _cursor: int = 0

func _ready() -> void:
	pressed.connect(_on_pressed)
	focus_exited.connect(func() -> void:
		if editing:
			_commit())
	_refresh()


func set_value(new_value: int) -> void:
	value = clampi(new_value, 0, _max_value())
	if not editing:
		_refresh()


func set_field_disabled(is_disabled: bool, text_when_disabled: String) -> void:
	if is_disabled and editing:
		_cancel()
	disabled = is_disabled
	disabled_text = text_when_disabled
	_refresh()


func _max_value() -> int:
	return int(pow(10, digits)) - 1


func _on_pressed() -> void:
	if editing or disabled:
		return
	editing = true
	_work.resize(digits)
	var rest: int = value
	for i in range(digits - 1, -1, -1):
		_work[i] = rest % 10
		rest /= 10
	_cursor = 0
	_refresh()


func _gui_input(event: InputEvent) -> void:
	if not editing:
		return
	if event.is_action_pressed("ui_left", true):
		_cursor = maxi(_cursor - 1, 0)
	elif event.is_action_pressed("ui_right", true):
		_cursor = mini(_cursor + 1, digits - 1)
	elif event.is_action_pressed("ui_up", true):
		_work[_cursor] = (_work[_cursor] + 1) % 10
	elif event.is_action_pressed("ui_down", true):
		_work[_cursor] = (_work[_cursor] + 9) % 10
	elif event.is_action_pressed("ui_accept"):
		_commit()
	elif event.is_action_pressed("ui_cancel") or _is_menu_back(event):
		_cancel()
	elif not _type_digit(event):
		if event is InputEventMouse:
			return
	accept_event()
	_refresh()


func _type_digit(event: InputEvent) -> bool:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed:
		return false
	var number: int = -1
	if key.keycode >= KEY_0 and key.keycode <= KEY_9:
		number = key.keycode - KEY_0
	elif key.keycode >= KEY_KP_0 and key.keycode <= KEY_KP_9:
		number = key.keycode - KEY_KP_0
	elif key.keycode == KEY_BACKSPACE:
		_cursor = maxi(_cursor - 1, 0)
		_work[_cursor] = 0
		return true
	if number < 0:
		return false
	_work[_cursor] = number
	_cursor = mini(_cursor + 1, digits - 1)
	return true


func _is_menu_back(event: InputEvent) -> bool:
	return InputMap.has_action(MENU_BACK_ACTION) and event.is_action_pressed(MENU_BACK_ACTION)


func _commit() -> void:
	var result: int = 0
	for d: int in _work:
		result = result * 10 + d
	editing = false
	value = result
	_refresh()
	seed_committed.emit(value)
	_release_if_no_gamepad()


func _cancel() -> void:
	editing = false
	_refresh()
	_release_if_no_gamepad()


func _release_if_no_gamepad() -> void:
	var pad: Node = get_node_or_null("/root/GamepadInput")
	if (pad == null or not pad.has_gamepad()) and has_focus():
		release_focus.call_deferred()


func _refresh() -> void:
	if disabled:
		text = disabled_text
		return
	if not editing:
		text = "Seed: %0*d" % [digits, value]
		return
	var parts: PackedStringArray = PackedStringArray()
	for i in digits:
		var d: String = str(_work[i])
		parts.append("[%s]" % d if i == _cursor else d)
	text = "Seed: " + " ".join(parts)
