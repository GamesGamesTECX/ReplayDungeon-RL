extends Area3D

const SPIN_SPEED: float = 2.0
const BOB_SPEED: float = 5.0
const BOB_AMPLITUDE: float = 0.1
const HOVER_HEIGHT: float = 0.8
const RISE_SECONDS: float = 0.18
const LAND_SECONDS: float = 0.45
const STILL_PIECES: Array[String] = ["spike", "platform_falling"]
const IGNORED_AREAS: Array[String] = ["ActivationArea"]

var time: float = 0.0
var hover_height: float = 0.0
var is_grabbed: bool = false
var hazards_inside: Dictionary = {}
var hover_tween: Tween = null

@onready var mesh: MeshInstance3D = get_node_or_null("CoinMesh")
@onready var hazard_sensor: Area3D = $HazardSensor

func _ready() -> void:
	if Settings.ai_training_mode or DisplayServer.get_name() == "headless":
		return
	hazard_sensor.set_deferred("monitoring", true)

func _process(delta: float) -> void:
	_coin_animation(delta)
	_drop_freed_hazards()

func _coin_animation(delta: float) -> void:
	rotate_y(SPIN_SPEED * delta)
	time += delta
	if is_instance_valid(mesh):
		mesh.position.y = hover_height + sin(time * BOB_SPEED) * BOB_AMPLITUDE

func _on_body_entered(body: Node3D) -> void:
	if is_grabbed or not body.has_method("collect_coin"):
		return
	is_grabbed = true
	body.collect_coin(1, true, global_position)
	queue_free()

func _on_hazard_entered(other: Node3D) -> void:
	if not _is_passing_hazard(other):
		return
	var was_empty: bool = hazards_inside.is_empty()
	hazards_inside[other.get_instance_id()] = weakref(other)
	if was_empty:
		_rise()

func _on_hazard_exited(other: Node3D) -> void:
	if not hazards_inside.erase(other.get_instance_id()):
		return
	if hazards_inside.is_empty():
		_land()

func _drop_freed_hazards() -> void:
	if hazards_inside.is_empty():
		return
	for id: int in hazards_inside.keys():
		if hazards_inside[id].get_ref() == null:
			hazards_inside.erase(id)
	if hazards_inside.is_empty():
		_land()

func _is_passing_hazard(other: Node) -> bool:
	if IGNORED_AREAS.has(String(other.name)):
		return false
	var piece: Node = _hazard_piece(other)
	if piece == null:
		return false
	return not STILL_PIECES.has(Player.death_source_name(piece))

func _hazard_piece(node: Node) -> Node:
	var current: Node = node
	while current != null and current != get_parent():
		if current is Trap or current is Enemy or current is Golem:
			return current
		current = current.get_parent()
	return null

func _rise() -> void:
	_tween_mesh_height(HOVER_HEIGHT, RISE_SECONDS, Tween.TRANS_BACK)

func _land() -> void:
	_tween_mesh_height(0.0, LAND_SECONDS, Tween.TRANS_BOUNCE)

func _tween_mesh_height(target: float, seconds: float, transition: Tween.TransitionType) -> void:
	if not is_instance_valid(mesh):
		return
	if hover_tween and hover_tween.is_valid():
		hover_tween.kill()
	hover_tween = create_tween().set_ease(Tween.EASE_OUT).set_trans(transition)
	hover_tween.tween_property(self, "hover_height", target, seconds)
