extends CharacterBody3D
class_name Player


enum State { IDLE, MOVING, FALLING, DEAD, WAITING }
enum DeathCause { NONE, FALL, TRAP, ENEMY, TRAUMA }

signal state_changed(new_state: State)
signal coin_collected(total_coins: int)
signal coin_burst(world_position: Vector3, count: int)
signal update_distance(current_distance: int)
signal update_highscore()
signal player_moved(direction: Vector2)
signal golem_pushed
signal player_moved_first_time()
signal power_percentage_update(value: float)
signal ability_used(drain_seconds: float)

const MOVE_TWEEN_DURATION: float = 0.075
const FALL_ANIM_DURATION: float = 1.0
const FALL_SINK_DISTANCE: float = 9.0
const TRAUMA_DEATH_THRESHOLD: float = 1.0
const MAPS_BEFORE_CLEANUP: int = 4
const LIGHT_RANGE_UNDER_TRAUMA: float = 3.0
const LIGHT_COLOR_UNDER_TRAUMA: Color = Color(1.0, 0.25, 0.2)
const TRAUMA_DARKEN_FROM_SECONDS: float = 7.0
const TRAUMA_DARKEN_SHARE: float = 1.0 / 3.0
const STEP_SQUASH: Array = [
	[Vector3(0.85, 1.2, 0.85), 0.04, Tween.TRANS_QUAD],
	[Vector3(1.2, 0.8, 1.2), 0.06, Tween.TRANS_QUAD],
	[Vector3.ONE, 0.14, Tween.TRANS_BACK],
]
const DEATH_FLASH: Color = Color(1.0, 0.35, 0.3, 0.55)
const DEATH_KICK: float = 0.3
const FALL_KICK: float = 0.15
const ABILITY_KICK: float = 0.12
const DEATH_HOLD_SECONDS: float = 0.1
const BUMP_SQUASH: Array = [
	[Vector3(1.12, 0.88, 1.12), 0.05, Tween.TRANS_QUAD],
	[Vector3.ONE, 0.12, Tween.TRANS_BACK],
]

@export var character: Character
@export var grid_map: Node3D
@export var hud: CanvasLayer
@export var world_environment: WorldEnvironment
@export var camera_ortogonal: Camera3D

@onready var face_direction: Node3D = get_node_or_null("FaceDirection")
@onready var audio_listener: AudioListener3D = get_node_or_null("AudioListener3D")
@onready var collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D")
@onready var around_light: OmniLight3D = get_node_or_null("AroundLight")
@onready var cpu_particles: CPUParticles3D = get_node_or_null("CPUParticles3D")
@onready var trauma_handler: Node = get_node_or_null("ComponentTrauma")
@onready var input_component: InputComponent = get_node_or_null("ComponentInput")
@onready var jump_sfx: AudioStreamPlayer = get_node_or_null("JumpSFX")
@onready var teleport_sfx: AudioStreamPlayer = get_node_or_null("TeleportSFX")
@onready var coin_sfx: AudioStreamPlayer = get_node_or_null("CoinSFX")
@onready var fall_sfx: AudioStreamPlayer = get_node_or_null("FallSFX")
@onready var die_sfx: AudioStreamPlayer = get_node_or_null("DieSFX")
@onready var static_body_detection_down: RayCast3D = $StaticBodyDetectionGroup/StaticBodyDetection
@onready var static_body_detection_left: RayCast3D = $StaticBodyDetectionGroup/StaticBodyDetection2
@onready var static_body_detection_up: RayCast3D = $StaticBodyDetectionGroup/StaticBodyDetection3
@onready var static_body_detection_right: RayCast3D = $StaticBodyDetectionGroup/StaticBodyDetection4

var current_state: State = State.IDLE:
	set(value):
		if current_state != value:
			current_state = value
			state_changed.emit(current_state)

var player_character: 	Node = null
var animation_player: 	AnimationPlayer
var starting_position: 	Vector3 = Vector3(22.5, 0.5, -1.5)
var active_web_puzzle: 	Node = null
var chests_opened: 	int = 0
var death_cause: 	DeathCause = DeathCause.NONE
var death_source: 	String = "none"
var push_source: 	String = ""
var over_trap: 	bool = false
var can_move: 	bool = true
var has_moved: 	bool = false
var is_game_started: bool = false

var trauma_value: float = 0.0
var coins: 		  int = 0 
var pickups: 	  int = 0
var distance: 	  int = 0
var highscore: 	  int = 0
var ability_uses: int = 0

var _step_tween: Tween = null
var _run_id: int = 0
var _squash_tween: Tween = null
var _light_calm_range: float = 5.0
var _light_calm_color: Color = Color.WHITE
var _ambient_calm_color: Color = Color.WHITE


func _ready() -> void:
	_remember_calm_light()
	player_light_off()
	if Settings.ai_training_mode:
		_disable_presentation_nodes()
	update_character()
	if input_component:
		input_component.ability_requested.connect(_on_ability_requested)


func _process(_delta: float) -> void:
	if not Settings.ai_training_mode:
		_tint_light_by_trauma()
	if current_state == State.DEAD or not is_game_started:
		return
	if current_state == State.IDLE:
		_check_ground_under_player()
	if Settings.trauma_enabled and current_state != State.DEAD and trauma_value >= TRAUMA_DEATH_THRESHOLD:
		die(DeathCause.TRAUMA, "trauma")
	if is_instance_of(player_character, BLAZE):
		_blaze_fill_ability_method()


func _physics_process(_delta: float) -> void:
	if current_state == State.IDLE and can_move and input_component and input_component.is_move_requested:
		move(input_component.consume_move())


func move(direction: Vector2, external_force: bool = false, pusher: Node = null) -> void:
	if current_state != State.IDLE: return
	push_source = death_source_name(pusher) if pusher != null else ""
	current_state = State.MOVING

	if not has_moved:
		_start_run()
	if grid_map and grid_map.count > MAPS_BEFORE_CLEANUP:
		grid_map.RemoveDistantMap()

	var step: Vector2 = direction.sign()
	_face_direction(step)
	var blocker_hit: Object = null
	if external_force:
		var thrown: Vector2 = _throw_within_reach(direction)
		blocker_hit = _blocker_beyond(thrown, direction)
		direction = thrown

	if direction == Vector2.ZERO or _is_collision_in_direction(external_force, _direction_name(direction)):
		await _end_blocked_move(blocker_hit, step, _run_id)
		return

	var target_position: Vector3 = player_character.transform.origin + _direction_to_vector3(direction)
	var next_position_values: Array = []
	if grid_map:
		next_position_values = grid_map.CheckNextPlayerPosition(target_position)
	_create_next_map(target_position)

	if next_position_values.is_empty():
		current_state = State.IDLE
		return
	await _verify_and_move(next_position_values, direction, target_position, _run_id, blocker_hit)


func cancel_pending_move() -> void:
	if input_component:
		input_component.clear_request()


func _verify_and_move(next_position_values: Array, direction: Vector2, next_position: Vector3, run_id: int, blocker_hit: Object = null) -> void:
	var has_ground: bool = next_position_values[0]
	var object_instance: Object = next_position_values[2]
	var did_move: bool = await _check_static_body(object_instance, direction, next_position)
	if run_id != _run_id:
		return

	if not has_ground:
		fall(push_source if push_source != "" else "void")
	if current_state == State.DEAD:
		return
	if animation_player:
		animation_player.play("idle")

	if did_move:
		_update_distance()
		player_moved.emit(direction)

	if is_instance_valid(blocker_hit) and current_state == State.MOVING:
		await _hit_blocker(blocker_hit, direction.sign())
		if run_id != _run_id:
			return

	if current_state == State.MOVING:
		current_state = State.IDLE


func _check_static_body(object_instance: Object, direction: Vector2, next_position: Vector3) -> bool:
	if is_instance_valid(object_instance) and object_instance.get_class() == "StaticBody3D":
		if object_instance.has_method("open_chest"):
			object_instance.open_chest()
		if object_instance.has_method("move"):
			await _shove_golem(object_instance, direction)
		_squash(BUMP_SQUASH)
		return false
	await _animate_move(next_position)
	return true


func _shove_golem(golem: Object, direction: Vector2) -> void:
	var old_position: Vector3 = golem.position
	var new_position: Vector3 = await golem.move(direction)
	if grid_map:
		grid_map.UpdateObjectInstancePositionOnMapData(old_position, new_position)
	if not new_position.is_equal_approx(old_position):
		golem_pushed.emit()


func _hit_blocker(blocker: Object, step: Vector2) -> void:
	if blocker.has_method("move"):
		await _shove_golem(blocker, step)
	elif blocker.has_method("open_for"):
		blocker.open_for(self)


func _end_blocked_move(blocker_hit: Object, step: Vector2, run_id: int) -> void:
	if is_instance_valid(blocker_hit):
		await _hit_blocker(blocker_hit, step)
		if run_id != _run_id:
			return
	if current_state == State.MOVING:
		current_state = State.IDLE
	_squash(BUMP_SQUASH)


func _throw_within_reach(direction: Vector2) -> Vector2:
	var step: Vector2 = direction.sign()
	var cells: int = roundi(direction.length())
	for i: int in range(1, cells + 1):
		if _throw_blocker_at(step * i) != null:
			return step * (i - 1)
	return step * cells


func _blocker_beyond(thrown: Vector2, direction: Vector2) -> Object:
	if thrown.length() >= direction.length():
		return null
	return _throw_blocker_at(thrown + direction.sign())


func _throw_blocker_at(offset: Vector2) -> Object:
	if not grid_map:
		return null
	var cell: Vector3 = player_character.transform.origin + _direction_to_vector3(offset)
	var object_instance: Object = grid_map.CheckNextPlayerPosition(cell)[2]
	if is_instance_valid(object_instance) and object_instance.get_class() == "StaticBody3D":
		return object_instance
	return null


func _animate_move(next_position: Vector3) -> void:
	if animation_player:
		if Settings.enable_sound and is_instance_valid(jump_sfx) and jump_sfx.has_method("play"):
			jump_sfx.play()
		animation_player.play("walk")
		if is_instance_valid(cpu_particles):
			cpu_particles.emitting = true
	_squash(STEP_SQUASH)

	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
	_step_tween = tween
	tween.parallel().tween_property(self, "position", next_position, MOVE_TWEEN_DURATION)
	tween.parallel().tween_property(player_character, "position", next_position, MOVE_TWEEN_DURATION)
	await tween.finished


func _is_collision_in_direction(external_force: bool, direction: String) -> bool:
	if external_force:
		return false
	var collisions: Dictionary = {
		"down":  static_body_detection_down.is_colliding()  if static_body_detection_down  else false,
		"left":  static_body_detection_left.is_colliding()  if static_body_detection_left  else false,
		"up":    static_body_detection_up.is_colliding()    if static_body_detection_up    else false,
		"right": static_body_detection_right.is_colliding() if static_body_detection_right else false,
	}
	return collisions.has(direction) and collisions[direction]


func _create_next_map(player_map_position: Vector3) -> void:
	if grid_map and ceil(abs(player_map_position.z)) >= (grid_map.global_max_z - 10):
		grid_map.GenerateMap()


func _squash(keys: Array) -> void:
	if Settings.ai_training_mode:
		return
	var model: Node3D = _model_root()
	if model == null:
		return
	if _squash_tween and _squash_tween.is_valid():
		_squash_tween.kill()
	_squash_tween = create_tween()
	for key: Array in keys:
		_squash_tween.tween_property(model, "scale", key[0], key[1]).set_trans(key[2]).set_ease(Tween.EASE_OUT)


func _model_root() -> Node3D:
	if not player_character:
		return null
	return player_character.get_node_or_null("Offset") as Node3D


func _face_direction(direction: Vector2) -> void:
	var angle: float = _angle_for_direction(direction)
	player_character.rotation_degrees.y = angle
	face_direction.rotation_degrees.y = angle


func _start_run() -> void:
	has_moved = true
	trauma_value = 0.0
	player_moved_first_time.emit()
	if Settings.ai_training_mode:
		is_game_started = true


func fall(source: String = "void") -> void:
	if current_state == State.DEAD:
		return
	death_cause = DeathCause.FALL
	death_source = source
	current_state = State.FALLING

	if Settings.enable_sound and is_instance_valid(fall_sfx) and fall_sfx.has_method("play"):
		fall_sfx.play()
	collision_shape.set_deferred("disabled", true)

	if Settings.ai_training_mode:
		current_state = State.DEAD
		return
	_death_feedback(FALL_KICK)
	await _fall_animation()
	current_state = State.DEAD


func die(cause: DeathCause = DeathCause.TRAP, source: String = "unknown") -> void:
	if current_state == State.DEAD:
		return
	death_cause = cause
	death_source = source
	collision_shape.set_deferred("disabled", true)

	if Settings.ai_training_mode:
		current_state = State.DEAD
		return
	if not animation_player:
		current_state = State.DEAD
		return
	if Settings.enable_sound and is_instance_valid(die_sfx) and die_sfx.has_method("play"):
		die_sfx.play()
	animation_player.play("die")
	_death_feedback(DEATH_KICK)
	_hold_animation(DEATH_HOLD_SECONDS)


func _death_feedback(kick_strength: float) -> void:
	_kick_camera(kick_strength)
	if is_instance_valid(camera_ortogonal) and camera_ortogonal.has_method("flash"):
		camera_ortogonal.flash(DEATH_FLASH)


func _kick_camera(strength: float) -> void:
	if Settings.ai_training_mode or not is_instance_valid(camera_ortogonal):
		return
	if camera_ortogonal.has_method("kick"):
		camera_ortogonal.kick(strength)


func _hold_animation(seconds: float) -> void:
	if not is_instance_valid(animation_player):
		return
	var held: AnimationPlayer = animation_player
	var normal_speed: float = held.speed_scale
	held.speed_scale = 0.0
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(held):
		held.speed_scale = normal_speed


static func death_source_name(killer: Node) -> String:
	if not is_instance_valid(killer):
		return "unknown"
	if killer.scene_file_path != "":
		return killer.scene_file_path.get_file().get_basename().to_snake_case()
	var killer_script: Script = killer.get_script() as Script
	if killer_script == null:
		return "unknown"
	return killer_script.resource_path.get_file().get_basename().to_snake_case()


func _check_ground_under_player() -> void:
	if not grid_map:
		return
	var ground_check: Array = grid_map.CheckNextPlayerPosition(player_character.position)
	if ground_check.size() > 0 and not ground_check[0]:
		fall("falling_platform")


func _fall_animation() -> void:
	var sink: Vector3 = Vector3.DOWN
	if is_instance_valid(camera_ortogonal):
		sink = -camera_ortogonal.global_transform.basis.z.normalized()
	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(player_character, "position", player_character.position + sink * FALL_SINK_DISTANCE, FALL_ANIM_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var tumble: Vector3 = Vector3(deg_to_rad(-90), deg_to_rad(540), deg_to_rad(-90))
	tween.tween_property(player_character, "rotation", tumble, FALL_ANIM_DURATION).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_IN_OUT)
	var model: Node3D = _model_root()
	if model:
		tween.tween_property(model, "scale", Vector3.ZERO, FALL_ANIM_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tween.finished


func collect_coin(value: int, burst_to_coin_hud: bool = false, burst_from_world: Vector3 = Vector3.INF) -> void:
	if burst_to_coin_hud:
		coin_burst.emit(burst_from_world, value)
	pickups += 1
	if is_instance_of(player_character, ROBOT):
		_robot_fill_ability_method(value)
	coins += value
	Settings.save_coins(value)
	if Settings.enable_sound and is_instance_valid(coin_sfx) and coin_sfx.has_method("play"):
		coin_sfx.play()
	coin_collected.emit(coins)

func _update_distance() -> void:
	distance = abs(position.z - starting_position.z) as int
	if is_instance_valid(hud):
		update_distance.emit(distance)
	if distance <= highscore:
		return
	Settings.save_highscore(distance)
	highscore = Settings.load_highscore()
	if is_instance_valid(hud):
		update_highscore.emit()


func init_player() -> void:
	visible = true
	player_light_off()
	update_character()
	if is_instance_valid(camera_ortogonal):
		camera_ortogonal.ResetCamera()

	_reset_run_state()
	is_game_started = false
	highscore = Settings.load_highscore()
	_refresh_hud()


func reset_for_agent_training() -> void:
	visible = true
	player_light_on()

	_reset_run_state()
	is_game_started = true
	over_trap = false

	_reset_ability()
	set_default_position()
	if is_instance_valid(camera_ortogonal) and camera_ortogonal.has_method("ResetCamera"):
		camera_ortogonal.ResetCamera()
	if animation_player:
		animation_player.play("idle")
	_refresh_hud()


func _refresh_hud() -> void:
	if not is_instance_valid(hud):
		return
	highscore = Settings.load_highscore()
	coin_collected.emit(coins)
	update_distance.emit(distance)
	update_highscore.emit()
	if player_character:
		power_percentage_update.emit(player_character.power_percentage)


func set_default_position() -> void:
	if _step_tween and _step_tween.is_valid():
		_step_tween.kill()
	if _squash_tween and _squash_tween.is_valid():
		_squash_tween.kill()
	var model: Node3D = _model_root()
	if model:
		model.scale = Vector3.ONE
	transform.origin = starting_position
	if player_character:
		player_character.position = starting_position
		player_character.rotation_degrees = Vector3.ZERO
	if face_direction:
		face_direction.rotation_degrees = Vector3.ZERO


func update_character() -> void:
	if player_character:
		player_character.queue_free()
	if not character or not character.scene:
		return
	player_character = character.scene.instantiate()
	Store.CURRENT_CHARACTER = player_character.name
	add_child(player_character)
	transform.origin = starting_position
	player_character.set_as_top_level(true)
	animation_player = _get_animation_player()
	_play_idle_animation()
	add_collision_to_player()


func add_collision_to_player() -> void:
	var character_collision_shape: CollisionShape3D = player_character.get_child(2) as CollisionShape3D
	if not character_collision_shape:
		return
	collision_shape.shape = character_collision_shape.shape
	collision_shape.scale = character_collision_shape.scale
	collision_shape.position.y = 0.5
	player_character.remove_child(character_collision_shape)
	character_collision_shape.queue_free()


func _reset_run_state() -> void:
	_run_id += 1
	collision_shape.disabled = false
	current_state = State.IDLE
	can_move = true
	has_moved = false
	coins = 0
	pickups = 0
	chests_opened = 0
	distance = 0
	trauma_value = 0.0
	death_cause = DeathCause.NONE
	death_source = "none"
	push_source = ""
	active_web_puzzle = null
	if input_component:
		input_component.clear_request()
	if is_instance_valid(trauma_handler) and trauma_handler.has_method("reset"):
		trauma_handler.reset()


func _disable_presentation_nodes() -> void:
	if is_instance_valid(hud):
		hud.visible = false
		hud.process_mode = Node.PROCESS_MODE_DISABLED
	for presentation: Node in [cpu_particles, jump_sfx, coin_sfx, fall_sfx, die_sfx]:
		if is_instance_valid(presentation):
			presentation.queue_free()
	if is_instance_valid(audio_listener):
		audio_listener.current = false


func player_light_off() -> void:
	_set_light_energy(0.0, 0.0)


func player_light_on() -> void:
	_set_light_energy(1.0, 0.1)


func _set_light_energy(light: float, ambient: float) -> void:
	if is_instance_valid(around_light):
		around_light.light_energy = light
	if is_instance_valid(world_environment):
		world_environment.environment.ambient_light_energy = ambient


func _remember_calm_light() -> void:
	if is_instance_valid(around_light):
		_light_calm_range = around_light.omni_range
		_light_calm_color = around_light.light_color
	if is_instance_valid(world_environment):
		_ambient_calm_color = world_environment.environment.ambient_light_color


func _tint_light_by_trauma() -> void:
	var weight: float = trauma_darken_weight()
	if is_instance_valid(around_light):
		around_light.light_color = _light_calm_color.lerp(LIGHT_COLOR_UNDER_TRAUMA, weight)
		around_light.omni_range = lerpf(_light_calm_range, LIGHT_RANGE_UNDER_TRAUMA, weight)
	if is_instance_valid(world_environment):
		world_environment.environment.ambient_light_color = _ambient_calm_color.lerp(Color.BLACK, weight)


func trauma_darken_weight() -> float:
	if not is_instance_valid(trauma_handler):
		return 0.0
	var death_seconds: float = float(trauma_handler.STAGNATION_DEATH_FRAMES) / Engine.physics_ticks_per_second
	var start: float = pow(TRAUMA_DARKEN_FROM_SECONDS / death_seconds, 2.0)
	if trauma_value <= start:
		return 0.0
	return inverse_lerp(start, 1.0, minf(trauma_value, 1.0)) * TRAUMA_DARKEN_SHARE


func _robot_fill_ability_method(value: int) -> void:
	if not player_character or not player_character.has_method("FillAbilityRadial"):
		return
	var charge: float = player_character.FillAbilityRadial(value)
	if is_instance_valid(hud):
		power_percentage_update.emit(charge)


func _blaze_fill_ability_method() -> void:
	if not player_character or player_character.can_use_power:
		return
	if not player_character.has_method("FillAbilityRadial"):
		return
	if is_instance_valid(hud):
		power_percentage_update.emit(player_character.FillAbilityRadial())


func _reset_ability() -> void:
	if not player_character:
		return
	ability_uses = 0
	player_character.power_percentage = ROBOT.CHARGE_INITIAL if is_instance_of(player_character, ROBOT) else 0.0
	player_character.can_use_power = false
	if player_character.has_method("clear_wave"):
		player_character.clear_wave()
	if player_character.has_method("clear_lock"):
		player_character.clear_lock()
	_reset_ability_area()
	if player_character.has_node("AbilityCooldown"):
		player_character.get_node("AbilityCooldown").stop()
	if player_character.has_node("AbilityTimer"):
		player_character.get_node("AbilityTimer").stop()


func _reset_ability_area() -> void:
	if not player_character.has_node("AbilityArea3D"):
		return
	var area: Node = player_character.get_node("AbilityArea3D")
	area.set_deferred("monitoring", false)
	if area.has_node("AbilityCooldownTimer"):
		area.get_node("AbilityCooldownTimer").stop()
	if not area.has_node("CollisionShape3D"):
		return
	var shape: Shape3D = area.get_node("CollisionShape3D").shape
	if shape and "radius" in shape:
		shape.radius = player_character.get("min_radius") if "min_radius" in player_character else 3.0


func _direction_to_vector3(direction: Vector2) -> Vector3:
	return Vector3(direction.x, 0, direction.y)


func _angle_for_direction(direction: Vector2) -> float:
	if direction.y == -1: return 180.0
	if direction.y == 1:  return 0.0
	if direction.x == -1: return -90.0
	if direction.x == 1:  return 90.0
	return 0.0


func _direction_name(direction: Vector2) -> String:
	if direction == Vector2(0, 1):  return "down"
	if direction == Vector2(0, -1): return "up"
	if direction == Vector2(-1, 0): return "left"
	if direction == Vector2(1, 0):  return "right"
	return ""


func _get_animation_player() -> AnimationPlayer:
	if not player_character:
		return null
	for child: Node in player_character.get_children():
		if child is AnimationPlayer:
			return child as AnimationPlayer
	return null


func _play_idle_animation() -> void:
	if not animation_player:
		return
	animation_player.play("idle")
	if not animation_player.animation_started.is_connected(_on_animation_started):
		animation_player.animation_started.connect(_on_animation_started)


func _on_power_is_up() -> void:
	if player_character.has_method("charge_ratio") and player_character.charge_ratio() < 1.0:
		return
	if not player_character.can_use_power:
		player_character.can_use_power = true


func use_ability() -> bool:
	if not player_character or not player_character.has_method("ActiveAbility"):
		return false
	if not player_character.can_use_power:
		return false
	player_character.ActiveAbility(player_character.getAbilityLevel())
	_kick_camera(ABILITY_KICK)
	ability_uses += 1
	ability_used.emit(player_character.ability_reset_time)
	return true


func end_ability_wave() -> void:
	if player_character and player_character.has_method("clear_wave"):
		player_character.clear_wave()


func ability_charge_ratio() -> float:
	if not player_character or not player_character.has_method("charge_ratio"):
		return 0.0
	return player_character.charge_ratio()


func ability_wave_ratio() -> float:
	if not player_character or not player_character.has_method("wave_ratio"):
		return 0.0
	return player_character.wave_ratio()


func ability_lock_ratio() -> float:
	if not player_character or not player_character.has_method("lock_ratio"):
		return 0.0
	return player_character.lock_ratio()


func _on_power_used() -> void:
	use_ability()


func _on_ability_requested() -> void:
	if current_state == State.DEAD:
		return
	use_ability()


func _on_screens_manager_game_started() -> void:
	is_game_started = true


func _on_animation_started(animation_name: String) -> void:
	if animation_name == "die":
		current_state = State.DEAD
