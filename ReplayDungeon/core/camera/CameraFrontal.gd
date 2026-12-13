extends Camera3D

const TRANSITION_DURATION: float = 0.5
const STORE_POSITION: Vector3 = Vector3(22.5, 1.61, 0.34)
const STORE_SIZE: float = 4.0

@onready var camera_ortogonal: Camera3D = $"../CameraOrtogonal"

var original_position: Vector3
var original_rotation: Vector3
var original_size: float


func _ready() -> void:
	original_position = position
	original_rotation = rotation
	original_size = size


func SwitchToPrincipal() -> void:
	position = camera_ortogonal.position
	rotation = camera_ortogonal.rotation
	size = camera_ortogonal.size
	current = false
	camera_ortogonal.current = true


func SwitchToStore() -> void:
	current = true
	await _move_to(STORE_POSITION, Vector3(deg_to_rad(-15), 0, 0), STORE_SIZE)


func SwitchToOriginalPos() -> void:
	current = true
	await _move_to(original_position, original_rotation, original_size)


func _move_to(target_position: Vector3, target_rotation: Vector3, target_size: float) -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
	tween.parallel().tween_property(self, "position", target_position, TRANSITION_DURATION)
	tween.parallel().tween_property(self, "rotation", target_rotation, TRANSITION_DURATION)
	tween.parallel().tween_property(self, "size", target_size, TRANSITION_DURATION)
	await tween.finished
