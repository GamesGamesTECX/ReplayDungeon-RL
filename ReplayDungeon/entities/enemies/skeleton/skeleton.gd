extends Enemy


const STEP_SECONDS: float = 0.7
const SOLID_MESHES: Array = [
	MeshIds.CHEST_MESH,
	MeshIds.GOLEM_MESH,
	MeshIds.SPINNER_DOUBLE_MESH,
	MeshIds.PUSHER_MESH,
	MeshIds.FIRE_SHOOTER_MESH,
	MeshIds.ONE_FIRE_SHOOTER_MESH,
	MeshIds.SLIME_SHOOTER_MESH,
	MeshIds.ONE_SLIME_SHOOTER_MESH,
]
const AVOID_VOID: bool = false
const ATTACK_ANIMATIONS: Array = [
	"Unarmed_Melee_Attack_Kick",
	"Unarmed_Melee_Attack_Punch_A",
	"Unarmed_Melee_Attack_Punch_B",
]
const CLAIMS_META: StringName = &"skeleton_claims"
const NO_CELL: Vector2i = Vector2i(1 << 30, 1 << 30)

@onready var grid_map = get_parent()

@onready var animation_player: AnimationPlayer = $Skeleton_Warrior/AnimationPlayer

enum State { ACTIVE, IDLE }

var player_group: String = "player"
var on: bool = false
var is_moving: bool = false
var is_falling: bool = false
var turn: State = State.IDLE
var temp_body: Node3D = null

var grid_cell: Vector2i = NO_CELL
var grid_target: Vector2i = NO_CELL
var grid_floor_y: int = 0
var _world_ok: bool = false

func _ready() -> void:
	if animation_player:
		animation_player.play("Death_C_Pose")
	grid_cell = _cell_of(position)
	grid_floor_y = roundi(position.y)
	_world_ok = grid_map != null and "objects_instances" in grid_map
	if _world_ok and not _claim(grid_cell):
		push_warning("[skeleton] celula %s ja reservada por outro esqueleto" % grid_cell)

func _exit_tree() -> void:
	_release_all()

func _process(_delta: float) -> void:
	if is_falling or is_moving or not _world_ok or is_queued_for_deletion():
		return
	if not _has_floor(grid_cell):
		fall()

func _on_collision_body_entered(body: Node3D) -> void:
	if body is Player:
		_play_attack()
	Enemy.kill_player(body, self)

func _on_activation_area_body_entered(body: Node3D) -> void:
	if not (body is Player) or is_falling:
		return
	if animation_player:
		animation_player.play("Death_C_Skeletons_Resurrect")
	turn = State.ACTIVE
	temp_body = body
	var timer: Timer = get_node_or_null("Timer")
	if timer:
		timer.start()

func _on_activation_area_body_exited(body: Node3D) -> void:
	if body != temp_body:
		return
	turn = State.IDLE
	temp_body = null
	if animation_player and not is_falling:
		animation_player.play_backwards("Death_C_Skeletons_Resurrect")

func _on_timer_timeout() -> void:
	if turn == State.ACTIVE and is_instance_valid(temp_body):
		skeleton_turn(temp_body)

func skeleton_turn(body: Node3D) -> void:
	if is_moving or is_falling or not _world_ok:
		return
	var step: Vector2i = _choose_step(_cell_of_body(body))
	if step != Vector2i.ZERO:
		_step_to(grid_cell + step)

func move_skeleton(direction: Vector3) -> void:
	if is_moving or is_falling or not _world_ok:
		return
	var target: Vector2i = grid_cell + Vector2i(roundi(direction.x), roundi(direction.z))
	if _can_enter(target):
		await _step_to(target)

func forecast_cell(player_cell: Vector2i) -> Vector2i:
	if is_moving:
		return grid_target
	if is_falling or turn != State.ACTIVE or not _world_ok:
		return grid_cell
	return grid_cell + _choose_step(player_cell)

func _approach_steps(target: Vector2i) -> Array[Vector2i]:
	var steps: Array[Vector2i] = []
	var d: Vector2i = target - grid_cell
	if d.x != 0:
		steps.append(Vector2i(signi(d.x), 0))
	if d.y != 0:
		steps.append(Vector2i(0, signi(d.y)))
	return steps

func _choose_step(target: Vector2i) -> Vector2i:
	for step in _approach_steps(target):
		if _can_enter(grid_cell + step):
			return step
	return Vector2i.ZERO

func _can_enter(c: Vector2i) -> bool:
	if AVOID_VOID and not _has_floor(c):
		return false
	if _solid_at(c):
		return false
	return not _claimed_by_other(c)

func _step_to(target: Vector2i) -> void:
	if not _claim(target):
		return
	is_moving = true
	grid_target = target

	var dir: Vector2i = target - grid_cell
	rotation_degrees.y = _get_angle_to_direction(Vector2(dir.x, dir.y))
	if is_instance_valid(temp_body) and target == _cell_of_body(temp_body):
		_play_attack()
	elif animation_player:
		animation_player.play("Jump_Full_Long")

	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
	tween.tween_property(self, "position", _cell_center(target), STEP_SECONDS)
	await tween.finished

	var origin: Vector2i = grid_cell
	grid_cell = target
	grid_target = NO_CELL
	is_moving = false
	_release(origin)
	if not _has_floor(grid_cell):
		fall()

func _has_floor(c: Vector2i) -> bool:
	return grid_map.get_cell_item(Vector3i(c.x, grid_floor_y, c.y)) != GridMap.INVALID_CELL_ITEM

func _solid_at(c: Vector2i) -> bool:
	for entry in grid_map.objects_instances:
		if not SOLID_MESHES.has(entry["mesh"]):
			continue
		if _cell_of(entry["position"]) != c:
			continue
		var obj = entry["instance"]
		if not is_instance_valid(obj) or obj.is_queued_for_deletion():
			continue
		if entry["mesh"] == MeshIds.GOLEM_MESH and ObjectTracker.is_golem_falling(obj):
			continue
		return true
	return false

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x), floori(p.z))

func _cell_of_body(body: Node3D) -> Vector2i:
	return _cell_of(grid_map.to_local(body.global_position))

func _cell_center(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, position.y, c.y + 0.5)

static func _claims_of(map: Node) -> Dictionary:
	if not map.has_meta(CLAIMS_META):
		map.set_meta(CLAIMS_META, {})
	return map.get_meta(CLAIMS_META)

static func _owner_alive(owner_id: int) -> bool:
	if owner_id == 0:
		return false
	var owner: Object = instance_from_id(owner_id)
	if owner == null or not (owner is Node):
		return false
	var node: Node = owner
	if node.is_queued_for_deletion():
		return false
	return not bool(node.get("is_falling"))

static func is_cell_claimed(map: Node, c: Vector2i) -> bool:
	if map == null or not map.has_meta(CLAIMS_META):
		return false
	return _owner_alive(map.get_meta(CLAIMS_META).get(c, 0))

func _claimed_by_other(c: Vector2i) -> bool:
	var owner_id: int = _claims_of(grid_map).get(c, 0)
	return owner_id != get_instance_id() and _owner_alive(owner_id)

func _claim(c: Vector2i) -> bool:
	if _claimed_by_other(c):
		return false
	_claims_of(grid_map)[c] = get_instance_id()
	return true

func _release(c: Vector2i) -> void:
	var claims: Dictionary = _claims_of(grid_map)
	if claims.get(c, 0) == get_instance_id():
		claims.erase(c)

func _release_all() -> void:
	if not _world_ok or not is_instance_valid(grid_map):
		return
	_release(grid_cell)
	if grid_target != NO_CELL:
		_release(grid_target)

func _play_attack() -> void:
	if animation_player:
		animation_player.play(ATTACK_ANIMATIONS[randi() % ATTACK_ANIMATIONS.size()])

func _get_angle_to_direction(direction: Vector2) -> float:
	if direction.y == -1:
		return 180.0
	elif direction.y == 1:
		return 0.0
	elif direction.x == -1:
		return -90.0
	elif direction.x == 1:
		return 90.0
	else:
		return 0.0

func _change_animation_speed(speed_multiplier: float) -> void:
	if animation_player:
		animation_player.speed_scale = speed_multiplier

func fall() -> void:
	if is_falling:
		return
	is_falling = true
	turn = State.IDLE
	temp_body = null
	var timer: Timer = get_node_or_null("Timer")
	if timer:
		timer.stop()
	_release_all()
	await _fall_animation()
	is_falling = false

func _fall_animation() -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUINT)
	var rotation_position: Vector3 = Vector3(deg_to_rad(-90), deg_to_rad(180), deg_to_rad(-90))
	tween.parallel().tween_property(self, "position:y", self.position.y - 25, 1.5)
	tween.parallel().tween_property(self, "rotation", rotation_position, 1.5)
	await tween.finished
	queue_free()
