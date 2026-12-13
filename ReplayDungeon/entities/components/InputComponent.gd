extends Node
class_name InputComponent


signal ability_requested

var is_ai: bool = false
var is_move_requested: bool = false
var requested_direction: Vector2 = Vector2.ZERO


func _ready() -> void:
	is_ai = Settings.ai_training_mode
	set_process_unhandled_input(not is_ai)


func _unhandled_input(event: InputEvent) -> void:
	if is_ai or not _is_run_live():
		return
	if event.is_action_pressed("up"):
		_request(Vector2.UP)
	elif event.is_action_pressed("down"):
		_request(Vector2.DOWN)
	elif event.is_action_pressed("left"):
		_request(Vector2.LEFT)
	elif event.is_action_pressed("right"):
		_request(Vector2.RIGHT)
	elif event.is_action_pressed("ability"):
		ability_requested.emit()


func _is_run_live() -> bool:
	var player: Node = get_parent()
	return not ("is_game_started" in player) or player.is_game_started


func ai_request_move(direction: Vector2) -> void:
	_request(direction)


func consume_move() -> Vector2:
	var direction: Vector2 = requested_direction
	clear_request()
	return direction


func clear_request() -> void:
	is_move_requested = false
	requested_direction = Vector2.ZERO

func _request(direction: Vector2) -> void:
	requested_direction = direction
	is_move_requested = true
