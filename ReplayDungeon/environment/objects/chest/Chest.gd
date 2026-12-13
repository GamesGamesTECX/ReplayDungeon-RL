extends StaticBody3D
class_name CHEST

const PLAYER_GROUP: String = "player"
const CHEST_COINS: int = 5
@export var coin_burst_lift: Vector3 = Vector3(0.0, 0.6, 0.0)

var opened: bool = false
var temp_body: Node3D = null

@onready var raycast: RayCast3D 				 = $RayCast3D
@onready var animation_player: AnimationPlayer 	 = $AnimationPlayer
@onready var chest_sfx: AudioStreamPlayer3D 	 = $ChestSFX
@onready var chest_open_sfx: AudioStreamPlayer 	 = $ChestOpenSFX

func get_front_direction() -> Vector3:
	var ray: RayCast3D = get_node_or_null("RayCast3D")
	if not is_instance_valid(ray):
		return Vector3.ZERO
	return (ray.to_global(ray.target_position) - ray.global_position).normalized()

func _process(_delta: float) -> void:
	_register_player_in_front()

func _register_player_in_front() -> void:
	if opened:
		return
	var body: Node3D = _player_in_front()
	if body:
		temp_body = body

func _player_in_front() -> Node3D:
	var collider: Node3D = raycast.get_collider() as Node3D
	if collider and collider.is_in_group(PLAYER_GROUP):
		return collider
	return null

func open_chest() -> void:
	if not temp_body or opened: return
	opened = true
	_pay(temp_body)
	_play_open_feedback()

func open_for(body: Node3D) -> void:
	if opened or not _is_in_front(body):
		return
	temp_body = body
	open_chest()

func _is_in_front(body: Node3D) -> bool:
	var front: Vector3 = global_position + get_front_direction()
	return floori(front.x) == floori(body.global_position.x) and floori(front.z) == floori(body.global_position.z)

func _pay(body: Node3D) -> void:
	if body.has_method("collect_coin"):
		body.collect_coin(CHEST_COINS, true, global_position + coin_burst_lift)
	if "chests_opened" in body:
		body.chests_opened += 1

func _play_open_feedback() -> void:
	if is_instance_valid(chest_sfx):
		chest_sfx.stop()
	if Settings.enable_sound and is_instance_valid(chest_open_sfx):
		chest_open_sfx.play()
	animation_player.play("open")
