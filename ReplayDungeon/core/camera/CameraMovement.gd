extends Camera3D

@export var move_speed: float = 3.0
@export var distance_forward_threshold: float = 4.5
@export var distance_sides_threshold: float = 4.5
@export var distance_backward_threshold: float = 4.5

@onready var player: Player = $"../Player"

const RESET_POSITION: Vector3 = Vector3(22.5, 8.5, 3.5)
const KICK_DECAY_PER_SECOND: float = 1.2
const FLASH_SECONDS: float = 0.25
const SHAKE_MAX_OFFSET: float = 0.6
const SHAKE_NOISE_SPEED: float = 18.0
const DEAD_SHAKE_FADE_PER_SECOND: float = 2.0

var shown_trauma: float = 0.0
var kick_strength: float = 0.0
var kick_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var shake_noise: FastNoiseLite = FastNoiseLite.new()
var shake_time: float = 0.0
var flash_rect: ColorRect = null
var flash_tween: Tween = null


func _ready() -> void:
	shake_noise.frequency = 1.0


func _process(delta: float) -> void:
	_follow_player(delta)
	_shake_camera(delta)


func ResetCamera() -> void:
	position = RESET_POSITION
	kick_strength = 0.0


func kick(strength: float) -> void:
	kick_strength = maxf(kick_strength, strength)


func flash(color: Color) -> void:
	if not is_instance_valid(flash_rect):
		flash_rect = _build_flash()
	if flash_tween and flash_tween.is_valid():
		flash_tween.kill()
	flash_rect.color = color
	flash_tween = flash_rect.create_tween()
	flash_tween.tween_property(flash_rect, "color:a", 0.0, FLASH_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _follow_player(delta: float) -> void:
	var player_position: Vector3 = player.position
	var camera_position: Vector3 = position
	var distance_z: int = round(abs(player_position.z - camera_position.z))

	if distance_z >= distance_forward_threshold:
		camera_position.z = lerp(camera_position.z, player_position.z + distance_forward_threshold, delta * move_speed)
	elif distance_z <= distance_backward_threshold:
		camera_position.z = lerp(camera_position.z, player_position.z + distance_backward_threshold, delta * move_speed)

	camera_position.x = lerp(camera_position.x, player_position.x, delta * move_speed)
	position = camera_position


func _shake_camera(delta: float) -> void:
	if Settings.ai_training_mode:
		h_offset = 0.0
		v_offset = 0.0
		return
	_trauma_shake(_shown_trauma(delta), delta)
	if kick_strength <= 0.0:
		return
	h_offset += kick_rng.randf_range(-kick_strength, kick_strength)
	v_offset += kick_rng.randf_range(-kick_strength, kick_strength)
	kick_strength = move_toward(kick_strength, 0.0, KICK_DECAY_PER_SECOND * delta)


func _shown_trauma(delta: float) -> float:
	if player.current_state != Player.State.DEAD:
		shown_trauma = player.trauma_value
		return shown_trauma
	shown_trauma = move_toward(shown_trauma, 0.0, DEAD_SHAKE_FADE_PER_SECOND * delta)
	return shown_trauma


func _trauma_shake(trauma: float, delta: float) -> void:
	shake_time += delta * SHAKE_NOISE_SPEED
	h_offset = shake_noise.get_noise_2d(shake_time, 0.0) * SHAKE_MAX_OFFSET * trauma
	v_offset = shake_noise.get_noise_2d(shake_time, 100.0) * SHAKE_MAX_OFFSET * trauma


func _build_flash() -> ColorRect:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var rect: ColorRect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color(1, 1, 1, 0)
	layer.add_child(rect)
	return rect
