extends CanvasLayer

const APPEAR_SECONDS: float = 0.35
const DISAPPEAR_SECONDS: float = 0.25

var _slide: Tween = null


func _ready() -> void:
	if Settings.enable_music:
		$"../../MenuMusic".play()


func toggle_buttons(disable: bool) -> void:
	for button: BaseButton in get_tree().get_nodes_in_group("buttons"):
		button.disabled = disable


func appear() -> void:
	get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "buttons", "set_disabled", false)
	if not visible:
		offset.y = _hidden_offset_y()
		show()
	_slide_to(0.0, APPEAR_SECONDS, Tween.TRANS_BACK, Tween.EASE_OUT)


func disappear() -> void:
	get_tree().call_group_flags(SceneTree.GROUP_CALL_DEFERRED, "buttons", "set_disabled", false)
	_slide_to(_hidden_offset_y(), DISAPPEAR_SECONDS, Tween.TRANS_CUBIC, Tween.EASE_IN)
	_slide.tween_callback(hide)


func _hidden_offset_y() -> float:
	return -get_viewport().get_visible_rect().size.y


func _slide_to(target_y: float, seconds: float, transition: Tween.TransitionType, easing: Tween.EaseType) -> void:
	if _slide and _slide.is_valid():
		_slide.kill()
	_slide = create_tween()
	_slide.tween_property(self, "offset:y", target_y, seconds).set_trans(transition).set_ease(easing)
