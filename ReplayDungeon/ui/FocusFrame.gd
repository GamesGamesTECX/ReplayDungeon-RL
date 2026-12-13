extends Panel


const COLOR: Color = Color(1.0, 0.96, 0.86, 1.0)
const WIDTH: int = 3
const RADIUS: int = 6
const PADDING: float = 7.0
const PULSE_HZ: float = 1.2
const PULSE_MIN_ALPHA: float = 0.45

var scope: Node = null
var enabled: bool = true
var _pad: Node = null

func _init() -> void:
	name = "FocusFrame"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = COLOR
	style.set_border_width_all(WIDTH)
	style.set_corner_radius_all(RADIUS)
	add_theme_stylebox_override("panel", style)

func _ready() -> void:
	_pad = get_node_or_null("/root/GamepadInput")

func _has_gamepad() -> bool:
	return _pad != null and _pad.has_gamepad()

func _process(_delta: float) -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	var is_on: bool = (
		enabled
		and _has_gamepad()
		and scope != null
		and focused != null
		and scope.is_ancestor_of(focused)
		and focused.is_visible_in_tree()
	)
	visible = is_on
	if not is_on:
		return
	var rect: Rect2 = focused.get_global_rect().grow(PADDING)
	position = rect.position
	size = rect.size
	var seconds: float = Time.get_ticks_msec() / 1000.0
	var wave: float = 0.5 + 0.5 * sin(seconds * TAU * PULSE_HZ)
	modulate.a = lerpf(PULSE_MIN_ALPHA, 1.0, wave)
