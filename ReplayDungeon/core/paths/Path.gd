extends Path3D

enum LoopMode { CYCLE, PING_PONG }

const TURN_DURATION: float = 0.5

@export var loop_mode: int = LoopMode.CYCLE

@onready var path_follow: PathFollow3D = $PathFollow3D
@onready var turn_timer: Timer = $Timer

var model: Node3D
var speed: float = 0.0
var direction: int = 1


func _ready() -> void:
	speed = $"../Speed".speed
	_apply_loop_mode()
	for node: Node in get_parent().get_children():
		if node is Area3D:
			model = node.duplicate()
			node.queue_free()
			path_follow.add_child(model)


func _physics_process(delta: float) -> void:
	if loop_mode == LoopMode.CYCLE:
		path_follow.progress += speed * delta * direction
		return
	if loop_mode != LoopMode.PING_PONG:
		push_error("Path: loop_mode invalido: %d" % loop_mode)
		return
	if turn_timer.time_left > 0:
		return
	path_follow.progress += speed * delta * direction
	if path_follow.progress_ratio >= 1.0 or path_follow.progress_ratio <= 0.0:
		_rotate_180(direction)
		direction *= -1
		turn_timer.start()


func _apply_loop_mode() -> void:
	path_follow.loop = loop_mode == LoopMode.CYCLE
	turn_timer.one_shot = true


func _rotate_180(turn_direction: int) -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_BOUNCE)
	tween.tween_property(model, "rotation_degrees:y", model.rotation_degrees.y + 180 * turn_direction, TURN_DURATION)
	await tween.finished
