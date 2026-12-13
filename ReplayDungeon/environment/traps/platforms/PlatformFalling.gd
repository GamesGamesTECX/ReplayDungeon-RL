extends Area3D

signal erase_platform_falling

const SHAKE_AMPLITUDE: float = 0.5
const SHAKE_FREQUENCY: float = 20.0
const BOB_FREQUENCY: float = 10.0
const FALL_DEPTH: float = 20.0
const FALL_DURATION: float = 1.0

var time: float = 0.0
var active: bool = false
var fall_from_y: float = 0.0

@onready var timer: Timer = $Timer
@onready var falling_sfx: AudioStreamPlayer3D = $FallingSFX

func _process(delta: float) -> void:
	if not active:
		return
	_shake(delta)

func _shake(delta: float) -> void:
	var shake: float = (cos(time * SHAKE_FREQUENCY) * SHAKE_AMPLITUDE) * delta
	position.x += shake
	position.y += (cos(time * BOB_FREQUENCY) * SHAKE_AMPLITUDE) * delta
	position.z += shake
	rotation.x += shake
	rotation.z += shake
	time += delta

func _on_body_entered(body: Node3D) -> void:
	if active:
		return
	active = true
	fall_from_y = body.position.y
	_play_falling_sfx()
	timer.start()

func _play_falling_sfx() -> void:
	if Settings.enable_sound and is_instance_valid(falling_sfx):
		falling_sfx.play()

func _on_fall_timer_timeout() -> void:
	erase_platform_falling.emit()
	await _sink()
	queue_free()

func _sink() -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "position:y", fall_from_y - FALL_DEPTH, FALL_DURATION)
	await tween.finished

func get_phase_progress() -> float:
	var remaining: float = time_until_fall()
	if remaining < 0.0:
		return -1.0
	return clampf(1.0 - remaining / timer.wait_time, 0.0, 1.0)

func time_until_fall() -> float:
	if not active:
		return -1.0
	if timer == null or timer.is_stopped() or timer.wait_time <= 0.0:
		return -1.0
	return timer.time_left
