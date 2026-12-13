extends StaticBody3D
class_name Golem


@onready var grid_map = get_parent()
var temp_body: Node3D
const FALL_ANIM_DURATION: float = 2.5

const PUSH_DURATION: float = 0.30 
var hit_count: int = 2
var is_falling: bool = false
var is_pushing: bool = false
var is_broken: bool = false

@onready var ray_cast_front: RayCast3D = $RayCastFront
@onready var ray_cast_back: RayCast3D = $RayCastBack
@onready var ray_cast_left: RayCast3D = $RayCastLeft
@onready var ray_cast_right: RayCast3D = $RayCastRight
@onready var golem_sfx: AudioStreamPlayer3D = $GolemSFX

func _process(_delta: float) -> void:
	if grid_map and not is_falling and grid_map.get_cell_item(Vector3i(int(floor(position.x)), 0, int(floor(position.z)))) == -1:
		fall_animation()
		
	if ray_cast_front and ray_cast_front.is_colliding():
		if not temp_body: 
			temp_body = ray_cast_front.get_collider() as Node3D
	if ray_cast_back and ray_cast_back.is_colliding():
		if not temp_body: 
			temp_body = ray_cast_back.get_collider() as Node3D

func move(direction: Vector2) -> Vector3:
	if is_falling:
		return position

	if not _check_raycast_collision(direction):
		var target_position: Vector3 = position + _transform_vector2_to_vector3(direction)
		
		var verify_fall: bool = true
		var mesh_index: int = 0
		if grid_map:
			var next_position_values: Array = grid_map.CheckNextPlayerPosition(target_position)
			if next_position_values.size() > 1:
				verify_fall = next_position_values[0]
				if next_position_values[1] != null:
					mesh_index = next_position_values[1]
		
		if not verify_fall or mesh_index == -1: 
			fall_animation()
			
		if Settings.enable_sound and golem_sfx:
			if is_instance_valid(golem_sfx) and golem_sfx.has_method("play"): golem_sfx.play()
			
		var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
		tween.tween_property(self, "position", target_position, PUSH_DURATION)
		is_pushing = true
		await tween.finished
		is_pushing = false
		if is_broken:
			queue_free()

		return target_position
	return position
	
func is_blocked_toward(direction: Vector2) -> bool:
	return _check_raycast_collision(direction)


func is_blocked_by_object_toward(direction: Vector2) -> bool:
	var ray: RayCast3D = _raycast_for(direction)
	if ray == null or not ray.is_colliding():
		return false
	return not (ray.get_collider() is Player)


func _raycast_for(direction: Vector2) -> RayCast3D:
	if direction == Vector2.UP:
		return ray_cast_back
	elif direction == Vector2.DOWN:
		return ray_cast_front
	elif direction == Vector2.LEFT:
		return ray_cast_left
	elif direction == Vector2.RIGHT:
		return ray_cast_right
	return null


func _check_raycast_collision(direction: Vector2) -> bool:
	if direction == Vector2.UP:
		return ray_cast_back.is_colliding() if ray_cast_back else false
	elif direction == Vector2.DOWN:
		return ray_cast_front.is_colliding() if ray_cast_front else false
	elif direction == Vector2.LEFT:
		return ray_cast_left.is_colliding() if ray_cast_left else false
	elif direction == Vector2.RIGHT:
		return ray_cast_right.is_colliding() if ray_cast_right else false
	return false
	
func _transform_vector2_to_vector3(direction: Vector2) -> Vector3:
	return Vector3(direction.x, 0, direction.y)

func fall_animation() -> void:
	if is_falling: return
	is_falling = true
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUINT)
	tween.tween_property(self, "position:y", position.y - 20, FALL_ANIM_DURATION)
	await tween.finished
	is_falling = false
	queue_free()
	
func get_hit_count() -> int:
	return hit_count

func destroy_golem() -> void:
	if is_pushing:
		is_broken = true
		return
	queue_free()
