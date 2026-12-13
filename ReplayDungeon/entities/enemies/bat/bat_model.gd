extends Node3D

func _ready() -> void:
	$Sketchfab_Scene/AnimationPlayer.play("Armature|idle_bat")
