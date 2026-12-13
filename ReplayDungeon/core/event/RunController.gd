extends Node


signal seconds_left_changed(seconds_left: int)

const PHYSICS_HZ: int = 60

var frames_elapsed: int = 0
var frames_limit: int = 0
var _last_second_shown: int = -1

@onready var main: Node = get_parent()


func _ready() -> void:
	main.run_started.connect(_on_run_started)


func _physics_process(_delta: float) -> void:
	if main.is_free_run_live():
		frames_elapsed += 1
		return
	if not main.is_run_live():
		return
	frames_elapsed += 1
	_announce_seconds()
	if frames_elapsed >= frames_limit:
		main.end_run("time_up")


func seconds_left() -> int:
	return maxi(ceili(float(frames_limit - frames_elapsed) / PHYSICS_HZ), 0)


func seconds_elapsed() -> float:
	return float(frames_elapsed) / PHYSICS_HZ


func _announce_seconds() -> void:
	var left: int = seconds_left()
	if left == _last_second_shown:
		return
	_last_second_shown = left
	seconds_left_changed.emit(left)


func _on_run_started(_run_mode: int) -> void:
	frames_elapsed = 0
	frames_limit = main.run_seconds * PHYSICS_HZ
	_last_second_shown = -1
	_announce_seconds()
