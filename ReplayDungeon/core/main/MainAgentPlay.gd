extends "res://core/main/Main.gd"


const AgentVisionVisualizerScript = preload("res://entities/player/AgentVisionVisualizer.gd")


func _enter_tree() -> void:
	Settings.ai_training_mode = false


func _ready() -> void:
	super._ready()
	var vision: Node = get_node_or_null("Player/AgentVisionVisualizer")
	if vision != null:
		vision.mode = AgentVisionVisualizerScript.VisionMode.OFF
		vision.visible = false
