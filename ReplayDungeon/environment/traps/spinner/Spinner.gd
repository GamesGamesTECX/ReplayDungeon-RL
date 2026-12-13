extends Trap


signal spin_coming
signal spun

const ROTATION_SPEED: float = 0.1
const SPIN_INTERVAL: float = 2.25
const SPIN_WARNING_SECONDS: float = 0.18
const PUSH_CELLS: int = 3

var trap_state: TrapState = TrapState.ACTIVE
var spin_timer: float = 0.0
var previous_raycast_rotation: float = 0.0
var has_warned: bool = false

@onready var spinner_double: Node3D = $"spinner-double"
@onready var area_col: CollisionShape3D = $Area3D/CollisionShape3D
@onready var shape_2: CollisionShape3D = $CollisionShape3D2
@onready var raycast_1: RayCast3D = $RayCast3D
@onready var raycast_2: RayCast3D = $RayCast3D2

func _ready() -> void:
	if Settings.ai_training_mode or DisplayServer.get_name() == "headless":
		$JuiceAnimation.free()
	_randomize_initial_quarter()
	perform_spin()
	spin_timer = randf() * SPIN_INTERVAL

func _process(delta: float) -> void:
	if is_inert():
		return
	spin_timer += delta
	if not has_warned and spin_timer >= SPIN_INTERVAL - SPIN_WARNING_SECONDS:
		has_warned = true
		spin_coming.emit()
	if spin_timer >= SPIN_INTERVAL:
		perform_spin()

func perform_spin() -> void:
	var start_deg: float = round(rad_to_deg(area_col.rotation.y) / 90.0) * 90.0
	previous_raycast_rotation = start_deg
	_turn_to(deg_to_rad(start_deg + 90.0))
	spin_timer = 0.0
	has_warned = false
	spun.emit()

func _turn_to(target: float) -> void:
	var hitbox_tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_LINEAR)
	for node: Node3D in [area_col, shape_2, raycast_1, raycast_2]:
		hitbox_tween.parallel().tween_property(node, "rotation:y", target, ROTATION_SPEED)
	if not is_instance_valid(spinner_double):
		return
	var mesh_tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_LINEAR)
	mesh_tween.tween_property(spinner_double, "rotation:y", target, ROTATION_SPEED)

func _randomize_initial_quarter() -> void:
	var quarter: float = deg_to_rad(90.0 * randi_range(0, 3))
	for node: Node3D in [spinner_double, area_col, shape_2, raycast_1, raycast_2]:
		if is_instance_valid(node):
			node.rotation.y = quarter

func _on_area_3d_body_entered(body: Node3D) -> void:
	if not body.has_method("move") or is_inert():
		return
	if previous_raycast_rotation == 0.0:
		return
	var step: Vector2 = _push_step(body)
	if step != Vector2.ZERO:
		body.move(step * PUSH_CELLS, true, self)

func _push_step(body: Node3D) -> Vector2:
	var dz: float = absf(position.z) - absf(body.position.z)
	if dz > 0.0:
		return Vector2.RIGHT
	if dz < 0.0:
		return Vector2.LEFT
	var dx: float = absf(position.x) - absf(body.position.x)
	if dx > 0.0:
		return Vector2.DOWN
	if dx < 0.0:
		return Vector2.UP
	return Vector2.ZERO

func _state_after_wave() -> int:
	return TrapState.ACTIVE

func _restart_cycle() -> void:
	spin_timer = 0.0
	has_warned = false

func get_phase_progress() -> float:
	if is_inert():
		return -1.0
	return clampf(spin_timer / SPIN_INTERVAL, 0.0, 1.0)
