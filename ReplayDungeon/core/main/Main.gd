extends Node


@export var disable_trauma_for_inspection: bool = false
@export var start_on_title: bool = false

const WORLD_DECOR: Script = preload("res://core/visual/WorldDecor.gd")

@onready var map: GridMap = $GridMap


func _ready() -> void:
	randomize()
	Settings.trauma_enabled = not disable_trauma_for_inspection
	if start_on_title:
		setup_human_presentation()
		return
	reset_for_agent()


func setup_human_presentation() -> void:
	hide_agent_vision()
	if has_node("WorldDecor"):
		return
	var decor: Node = WORLD_DECOR.new()
	decor.name = "WorldDecor"
	add_child(decor)


func clear_world() -> void:
	if has_node("Player"):
		$Player.end_ability_wave()
		$Player.is_game_started = false
	if has_node("GridMap"):
		map.ResetMap()


func hide_agent_vision() -> void:
	var vision: Node = get_node_or_null("Player/AgentVisionVisualizer")
	if vision == null:
		return
	vision.visible = false
	vision.process_mode = Node.PROCESS_MODE_DISABLED


func reset_for_agent() -> void:
	_stop_music()
	if has_node("Player"):
		$Player.end_ability_wave()
		$Player.set_default_position()
		if not get_tree().paused:
			await get_tree().physics_frame
	if has_node("GridMap"):
		map.ResetMap()
		map.Init()
		if not get_tree().paused:
			await get_tree().process_frame
			await get_tree().physics_frame
	if has_node("Player"):
		$Player.reset_for_agent_training()


func _stop_music() -> void:
	if has_node("MenuMusic"):
		$MenuMusic.stop()
	if has_node("GameMusic"):
		$GameMusic.stop()
