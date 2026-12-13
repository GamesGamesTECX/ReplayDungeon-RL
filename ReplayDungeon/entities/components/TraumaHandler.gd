extends Node


const STAGNATION_DEATH_FRAMES: int = 600
const PROGRESS_EPSILON: float = 0.1
const TRAUMA_FADE_PER_SECOND: float = 0.5
const STALE_REFUND_PER_CELL: int = 120

@export var player: Player

var stale_frames: int = 0
var max_depth: float = 0.0
var is_baseline_pending: bool = true


func _ready() -> void:
	if is_instance_valid(player) and player.has_signal("golem_pushed"):
		player.golem_pushed.connect(_on_golem_pushed)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if player.current_state == Player.State.DEAD:
		return
	if not Settings.trauma_enabled:
		stale_frames = 0
		player.trauma_value = 0.0
		return
	if not player.is_game_started:
		_take_depth_baseline()
		return
	if is_baseline_pending:
		_take_depth_baseline()

	var depth: float = -player.position.z
	if depth > max_depth + PROGRESS_EPSILON:
		var gained: float = depth - max_depth
		max_depth = depth
		stale_frames = maxi(stale_frames - int(round(gained * STALE_REFUND_PER_CELL)), 0)
	else:
		stale_frames += 1
	_drift_trauma(pow(float(stale_frames) / STAGNATION_DEATH_FRAMES, 2.0), delta)


func _on_golem_pushed() -> void:
	stale_frames = maxi(stale_frames - STALE_REFUND_PER_CELL, 0)


func reset() -> void:
	is_baseline_pending = true
	_clear_trauma()


func _take_depth_baseline() -> void:
	max_depth = -player.position.z
	is_baseline_pending = false
	_clear_trauma()


func _drift_trauma(target: float, delta: float) -> void:
	if not is_instance_valid(player):
		return
	if target >= player.trauma_value:
		player.trauma_value = target
		return
	player.trauma_value = move_toward(player.trauma_value, target, TRAUMA_FADE_PER_SECOND * delta)


func _clear_trauma() -> void:
	stale_frames = 0
	if is_instance_valid(player):
		player.trauma_value = 0.0
