extends Trap

const SINK_DEPTH: float = 0.25
const SINK_SECONDS: float = 0.5

@export var move_speed: float = 1.75
@export var rotation_speed: float = 5.0
@export var x_range: float = 2.0
@export var direction: int = 1

var trap_state: TrapState = TrapState.ACTIVE
var start_x: float = 0.0
var base_height: float = 0.0
var has_base_height: bool = false
var sink_tween: Tween = null
var spark_offset: Vector3 = Vector3.ZERO
var spark_spray: Vector3 = Vector3.ZERO

@onready var center: Node3D = $Center
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var sparks: CPUParticles3D = get_node_or_null("Sparks")

func _ready() -> void:
	start_x = center.position.x
	_setup_sparks()

func _process(delta: float) -> void:
	if trap_state != TrapState.ACTIVE:
		_set_sparks(false)
		return
	_set_sparks(true)
	_slide(delta)
	collision_shape.position = center.position
	_trail_sparks()

func _slide(delta: float) -> void:
	center.rotation.z += rotation_speed * delta
	center.position.x += move_speed * delta * direction
	var offset: float = center.position.x - start_x
	if absf(offset) >= x_range and signf(offset) == signf(float(direction)):
		direction *= -1
		center.position.x = start_x + x_range * signf(offset)

func blade_position_after(seconds: float) -> Vector3:
	var blade: Vector3 = collision_shape.position
	var offset: float = blade.x + move_speed * seconds * direction - start_x
	var limit: float = absf(x_range)
	if absf(offset) > limit:
		offset = signf(offset) * (2.0 * limit - absf(offset))
	return Vector3(start_x + offset, blade.y, blade.z)

func _on_body_entered(body: Node3D) -> void:
	if trap_state == TrapState.ACTIVE:
		Trap.kill_player(body, self)

func _state_after_wave() -> int:
	return TrapState.ACTIVE

func _on_suppressed() -> void:
	if not has_base_height:
		base_height = position.y
		has_base_height = true
	_tween_height(base_height - SINK_DEPTH)

func _on_restored() -> void:
	if has_base_height:
		_tween_height(base_height)

func _tween_height(target: float) -> void:
	if sink_tween and sink_tween.is_valid():
		sink_tween.kill()
	sink_tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
	sink_tween.tween_property(self, "position:y", target, SINK_SECONDS)

func _setup_sparks() -> void:
	if not is_instance_valid(sparks):
		return
	if Settings.ai_training_mode:
		sparks.queue_free()
		sparks = null
		return
	spark_offset = sparks.position - center.position
	spark_spray = sparks.direction

func _trail_sparks() -> void:
	if not is_instance_valid(sparks):
		return
	var side: float = float(direction)
	sparks.position = center.position + Vector3(spark_offset.x * side, spark_offset.y, spark_offset.z)
	sparks.direction = Vector3(spark_spray.x * side, spark_spray.y, spark_spray.z)

func _set_sparks(is_on: bool) -> void:
	if is_instance_valid(sparks) and sparks.emitting != is_on:
		sparks.emitting = is_on
