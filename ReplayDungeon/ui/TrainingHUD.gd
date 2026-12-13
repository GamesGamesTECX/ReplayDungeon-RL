extends CanvasLayer


const VISION_LATERAL: int = 3
const VISION_FORWARD: int = 9
const VISION_BEHIND: int = 5

@export var agent_controller: Node3D
@export var player: Player

@onready var state_label: Label = $MarginContainer/HBoxContainer/ColAgente/StateLabel
@onready var action_label: Label = $MarginContainer/HBoxContainer/ColAgente/ActionLabel
@onready var steps_label: Label = $MarginContainer/HBoxContainer/ColAgente/StepsLabel
@onready var is_over_trap_label: Label = $MarginContainer/HBoxContainer/ColAgente/OverTrapLabel

@onready var section_label: Label = $MarginContainer/HBoxContainer/ColAmbiente/SectionLabel
@onready var map_name_label: Label = $MarginContainer/HBoxContainer/ColAmbiente/SectionAheadLabel
@onready var threats_label: Label = $MarginContainer/HBoxContainer/ColAmbiente/ThreatsLabel

@onready var distance_label: Label = $MarginContainer/HBoxContainer/ColMetricas/DistanceLabel
@onready var trauma_label: Label = $MarginContainer/HBoxContainer/ColMetricas/TraumaLabel
@onready var reward_label: Label = $MarginContainer/HBoxContainer/ColMetricas/RewardLabel
@onready var coins_label: Label = $MarginContainer/HBoxContainer/ColMetricas/CoinsLabel
@onready var fps_label: Label = $MarginContainer/HBoxContainer/ColMetricas/FPSLabel


func _ready() -> void:
	if not agent_controller and get_parent().has_node("Player/AIController3D"):
		agent_controller = get_parent().get_node("Player/AIController3D")
	if not player and get_parent().has_node("Player"):
		player = get_parent().get_node("Player")
	if is_instance_valid(player) and not player.state_changed.is_connected(_on_player_state_changed):
		player.state_changed.connect(_on_player_state_changed)
		_on_player_state_changed(player.current_state)


func _process(_delta: float) -> void:
	if not is_instance_valid(agent_controller) or not is_instance_valid(player):
		return
	_update_agent_column()
	_update_environment_column()
	_update_metrics_column()


func _update_agent_column() -> void:
	action_label.text = "Action: " + agent_controller.get_current_action_name()
	steps_label.text = "Steps: " + str(agent_controller.n_steps)
	is_over_trap_label.text = "Over Trap: " + str(player.over_trap)


func _update_environment_column() -> void:
	if not is_instance_valid(player.grid_map):
		return
	var section_id: int = player.grid_map.get_current_section_id(player.position.z)
	var category: String = player.grid_map.MapSection.keys()[section_id]
	section_label.text = "Category: %s (%d)" % [category, section_id]
	map_name_label.text = "Section: " + player.grid_map.get_current_map_name(player.position.z)
	threats_label.text = "Threats (5x5): " + str(_count_threats())


func _update_metrics_column() -> void:
	distance_label.text = "Distance: " + str(player.distance)
	trauma_label.text = "Trauma: " + str(snapped(player.trauma_value, 0.01)) + _stale_suffix()
	reward_label.text = "Ep.Reward: " + str(snapped(agent_controller.episode_reward, 0.01))
	coins_label.text = "Coins: " + str(player.coins)
	fps_label.text = "FPS: " + str(Engine.get_frames_per_second())


func _count_threats() -> int:
	var vision: Array[float] = player.grid_map.get_agent_vision(player.position, VISION_LATERAL, VISION_FORWARD, VISION_BEHIND)
	var threats: int = 0
	for cell: float in vision:
		if cell < 0.0:
			threats += 1
	return threats


func _stale_suffix() -> String:
	var handler: Node = player.trauma_handler
	if not is_instance_valid(handler) or not ("stale_frames" in handler):
		return ""
	return " (stale %d/%d)" % [handler.stale_frames, handler.STAGNATION_DEATH_FRAMES]


func _on_player_state_changed(new_state: int) -> void:
	if not is_instance_valid(player):
		return
	var suffix: String = ""
	if new_state == Player.State.DEAD:
		suffix = " (" + str(Player.DeathCause.keys()[player.death_cause]).to_lower() + ")"
	state_label.text = "State: " + str(player.State.keys()[new_state]) + suffix
