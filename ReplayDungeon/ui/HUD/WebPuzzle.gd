extends CanvasLayer
class_name WebPuzzle

signal free_player

enum Submission { IGNORED, HIT, MISS }

const SEQUENCE_LENGTH: int = 4
const SHAKE_DURATION: float = 0.05
const SHAKE_INTENSITY: float = 2.5
const TRANSITION_DURATION: float = 0.025
const ARROW_IMAGES: Array[Texture2D] = [
	preload("res://assets/web-trap-input-ui/arrow_e.png"),
	preload("res://assets/web-trap-input-ui/arrow_w.png"),
	preload("res://assets/web-trap-input-ui/arrow_n.png"),
	preload("res://assets/web-trap-input-ui/arrow_s.png"),
]
const ARROW_DIRECTIONS: Array[String] = ["right", "left", "up", "down"]

@onready var first_input: TextureRect = $MarginContainer/Control/Patterns/FirstInput
@onready var hit_sfx: AudioStreamPlayer = $HitSFX
@onready var miss_sfx: AudioStreamPlayer = $MissSFX

var inputs: Array[Dictionary] = []
var is_shaking: bool = false
var is_finished: bool = false 

func _ready() -> void:
	for _i: int in range(SEQUENCE_LENGTH):
		var index: int = randi_range(0, ARROW_DIRECTIONS.size() - 1)
		inputs.append({"Direction": ARROW_DIRECTIONS[index], "image": ARROW_IMAGES[index]})

func _unhandled_input(event: InputEvent) -> void:
	if is_finished:
		return
	if (event is InputEventKey or event is InputEventAction) and not event.pressed:
		submit_direction(_direction_from_event(event))

func current_direction() -> String: 
	if inputs.is_empty():
		return ""
	return inputs[0]["Direction"]

func submit_direction(direction: String) -> Submission:
	if inputs.is_empty():
		_finish()
		return Submission.IGNORED
	if direction == "":
		return Submission.IGNORED
	if direction != current_direction():
		_reject_arrow()
		return Submission.MISS
	_accept_arrow()
	return Submission.HIT

func show_current_arrow() -> void:
	first_input.texture = inputs[0]["image"] if not inputs.is_empty() else null

func skip_arrows(count: int) -> void:
	for _i: int in range(count):
		inputs.pop_front()

func _accept_arrow() -> void:
	if Settings.enable_sound: hit_sfx.play()
	inputs.pop_front()
	if inputs.is_empty():
		_finish()
		return
	_animate_input_transition()

func _reject_arrow() -> void:
	if is_shaking:
		return
	if Settings.enable_sound: miss_sfx.play()
	_shake_input_ui()

func _finish() -> void:
	if is_finished:
		return
	is_finished = true
	queue_free()
	free_player.emit()

func _direction_from_event(event: InputEvent) -> String:
	if event is InputEventAction:
		return event.action
	match event.keycode:
		KEY_D, KEY_RIGHT: return "right"
		KEY_A, KEY_LEFT: return "left"
		KEY_W, KEY_UP: return "up"
		KEY_S, KEY_DOWN: return "down"
	return "nodirection"

func _shake_input_ui() -> void:
	is_shaking = true
	var origin_x: float = first_input.position.x
	var origin_color: Color = first_input.modulate
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUAD)
	tween.parallel().tween_property(first_input, "modulate", Color.RED, SHAKE_DURATION)
	tween.tween_property(first_input, "position:x", origin_x + SHAKE_INTENSITY, SHAKE_DURATION)
	tween.tween_property(first_input, "position:x", origin_x, SHAKE_DURATION)
	tween.tween_property(first_input, "position:x", origin_x - SHAKE_INTENSITY, SHAKE_DURATION)
	tween.tween_property(first_input, "position:x", origin_x, SHAKE_DURATION)
	tween.tween_property(first_input, "modulate", origin_color, SHAKE_DURATION)
	await tween.finished
	is_shaking = false

func _animate_input_transition() -> void:
	var shrink: Tween = create_tween()
	shrink.tween_property(first_input, "scale", Vector2.ZERO, TRANSITION_DURATION)
	await shrink.finished
	show_current_arrow()
	var grow: Tween = create_tween()
	grow.tween_property(first_input, "scale", Vector2.ONE, TRANSITION_DURATION)
	await grow.finished
