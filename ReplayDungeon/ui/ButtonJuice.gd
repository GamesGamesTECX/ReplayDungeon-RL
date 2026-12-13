extends RefCounted

const HOVER_SCALE: float = 1.08
const PRESS_SCALE: float = 0.9
const SECONDS: float = 0.12


static func attach(button: BaseButton) -> void:
	if button.has_meta("juice"):
		return
	button.set_meta("juice", true)
	button.pivot_offset = button.size * 0.5
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)
	button.mouse_entered.connect(func() -> void: _scale_to(button, HOVER_SCALE))
	button.mouse_exited.connect(func() -> void: _scale_to(button, 1.0))
	button.button_down.connect(func() -> void: _scale_to(button, PRESS_SCALE))
	button.button_up.connect(func() -> void: _scale_to(button, HOVER_SCALE if button.is_hovered() else 1.0))


static func _scale_to(button: BaseButton, target: float) -> void:
	if not button.is_inside_tree():
		return
	if button.has_meta("juice_tween"):
		var running: Variant = button.get_meta("juice_tween")
		if running is Tween and running.is_valid():
			running.kill()
	var tween: Tween = button.create_tween()
	tween.tween_property(button, "scale", Vector2.ONE * target, SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	button.set_meta("juice_tween", tween)
