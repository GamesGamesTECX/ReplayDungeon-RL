extends CanvasLayer


signal use_power
signal power_up

const POWER_FULL: float = 0.99
const POWER_REARM: float = 0.5
const POWER_TWEEN_DURATION: float = 0.25
const PUNCH_SCALE: float = 1.4
const PUNCH_SECONDS: float = 0.2
const COIN_SCENE: PackedScene = preload("res://environment/objects/coin/Coin.tscn")
const FLY_BURST_SECONDS: float = 0.3
const FLY_TRAVEL_SECONDS: float = 0.45
const FLY_STAGGER_SECONDS: float = 0.08
const FLY_BURST_SPREAD: float = 1.0
const FLY_BURST_RISE: float = 0.6
const FLY_SPIN_TURNS: float = 3.0
const FLY_END_SCALE: float = 0.5
const FLY_TARGET_DEPTH: float = 2.0

@export var player: Player

var is_power_up: bool = false
var power_failsafe: bool = false
var power_tween: Tween = null
var is_power_pulsing: bool = false
var last_coins: int = 0
var punch_tween: Tween = null
var pending_coins: int = 0
var flying_coins: Array[MeshInstance3D] = []
var coin_mesh: Mesh = null
var fly_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var best_at_run_start: int = 0
var has_celebrated_record: bool = false

@onready var power_percentage: ColorRect = $MarginContainer/Power/PowerPercentage
@onready var power_pulse: AnimationPlayer = $PowerPulse
@onready var coins_label: Label = $MarginContainerCoin/Control/Plus/Coins
@onready var coin_icon: Sprite2D = $MarginContainerCoin/Control/Plus/Sprite2D
@onready var distance_label: Label = $MarginContainerDistance/Control/Distance
@onready var highscore_label: Label = $MarginContainerDistance/Control/HighScore
@onready var record_pop: AnimationPlayer = $RecordPop

func _ready() -> void:
	player.state_changed.connect(_on_player_state_changed)
	player.power_percentage_update.connect(_on_player_power_percentage_update)
	player.ability_used.connect(_on_player_ability_used)
	player.coin_collected.connect(_on_player_coin_collected)
	player.coin_burst.connect(fly_coins)
	player.update_distance.connect(_on_player_update_distance)
	player.update_highscore.connect(_on_player_update_highscore)
	use_power.connect(player._on_power_used)
	power_up.connect(player._on_power_is_up)
	_on_player_update_highscore()

func _process(_delta: float) -> void:
	power_percentage.material.set_shader_parameter("lock", player.ability_lock_ratio())
	var value: float = power_percentage.material.get_shader_parameter("value")
	_update_power_pulse(value >= POWER_FULL)
	if value < POWER_REARM:
		power_failsafe = false
	if value >= POWER_FULL and not power_failsafe and not is_power_up:
		is_power_up = true
		power_failsafe = true
		power_up.emit()

func _on_player_power_percentage_update(new_percentage: float) -> void:
	_tween_power_to(new_percentage / 100.0, POWER_TWEEN_DURATION)

func _on_player_ability_used(drain_seconds: float) -> void:
	_tween_power_to(0.0, drain_seconds)

func _on_power_pressed() -> void:
	is_power_up = false
	use_power.emit()

func _tween_power_to(target: float, duration: float) -> void:
	if power_tween and power_tween.is_valid():
		power_tween.kill()
	power_tween = get_tree().create_tween()
	power_tween.tween_method(_set_power_fill, power_percentage.material.get_shader_parameter("value"), target, duration)

func _set_power_fill(value: float) -> void:
	power_percentage.material.set_shader_parameter("value", value)

func _update_power_pulse(is_full: bool) -> void:
	if is_full == is_power_pulsing:
		return
	is_power_pulsing = is_full
	power_pulse.play("ready" if is_full else "RESET")

func _on_player_coin_collected(coins: int) -> void:
	if coins < last_coins:
		_drop_flying_coins()
	elif coins > last_coins and pending_coins == 0:
		_punch(coins_label)
	last_coins = coins
	coins_label.text = str(coins - pending_coins)

func _punch(label: Control) -> void:
	if punch_tween and punch_tween.is_valid():
		punch_tween.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * PUNCH_SCALE
	punch_tween = label.create_tween()
	punch_tween.tween_property(label, "scale", Vector2.ONE, PUNCH_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func fly_coins(world_position: Vector3, count: int) -> void:
	if not visible or get_viewport().get_camera_3d() == null:
		return
	if coin_mesh == null:
		coin_mesh = _floor_coin_mesh()
	pending_coins += count
	for index: int in range(count):
		_launch_coin(world_position, index * FLY_STAGGER_SECONDS)

func _floor_coin_mesh() -> Mesh:
	var sample: Node = COIN_SCENE.instantiate()
	var mesh_node: MeshInstance3D = sample.get_node_or_null("CoinMesh") as MeshInstance3D
	var mesh: Mesh = mesh_node.mesh if mesh_node else null
	sample.free()
	return mesh

func _launch_coin(start: Vector3, delay: float) -> void:
	var coin: MeshInstance3D = MeshInstance3D.new()
	coin.mesh = coin_mesh
	var stage: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
	stage.add_child(coin)
	coin.global_position = start
	flying_coins.append(coin)
	var burst: Vector3 = start + Vector3(fly_rng.randf_range(-FLY_BURST_SPREAD, FLY_BURST_SPREAD),
		FLY_BURST_RISE + fly_rng.randf_range(0.0, FLY_BURST_SPREAD * 0.5), fly_rng.randf_range(-FLY_BURST_SPREAD, FLY_BURST_SPREAD))
	var spin: Tween = coin.create_tween()
	spin.tween_property(coin, "rotation:y", TAU * FLY_SPIN_TURNS, FLY_BURST_SECONDS + delay + FLY_TRAVEL_SECONDS)
	var flight: Tween = coin.create_tween()
	flight.tween_property(coin, "global_position", burst, FLY_BURST_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	flight.tween_interval(delay)
	flight.tween_method(_steer_coin.bind(coin, burst), 0.0, 1.0, FLY_TRAVEL_SECONDS)
	flight.tween_callback(_on_flying_coin_landed.bind(coin))

func _steer_coin(progress: float, coin: MeshInstance3D, from: Vector3) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or not is_instance_valid(coin):
		return
	var target: Vector3 = camera.project_position(coin_icon.global_position, FLY_TARGET_DEPTH)
	var eased: float = progress * progress
	coin.global_position = from.lerp(target, eased)
	coin.scale = Vector3.ONE * lerpf(1.0, FLY_END_SCALE, eased)

func _on_flying_coin_landed(coin: MeshInstance3D) -> void:
	flying_coins.erase(coin)
	coin.queue_free()
	pending_coins = maxi(pending_coins - 1, 0)
	coins_label.text = str(last_coins - pending_coins)
	_punch(coins_label)

func _drop_flying_coins() -> void:
	for coin: MeshInstance3D in flying_coins:
		if is_instance_valid(coin):
			coin.queue_free()
	flying_coins.clear()
	pending_coins = 0

func _on_player_update_distance(distance: int) -> void:
	distance_label.text = str(distance) + "m"
	_check_new_record(distance)

func _on_player_update_highscore() -> void:
	highscore_label.text = "	Best: " + str(Settings.load_highscore()) + "m"

func _check_new_record(distance: int) -> void:
	if distance == 0:
		best_at_run_start = Settings.load_highscore()
		has_celebrated_record = false
		return
	if has_celebrated_record or best_at_run_start <= 0 or distance <= best_at_run_start:
		return
	if not highscore_label.is_visible_in_tree():
		return
	has_celebrated_record = true
	record_pop.play("show")

func _on_player_state_changed(new_state: Player.State) -> void:
	if new_state == Player.State.DEAD:
		hide()
