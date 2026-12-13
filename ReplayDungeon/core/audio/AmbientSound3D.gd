extends AudioStreamPlayer3D

func _ready() -> void:
	if Settings.enable_sound:
		play()
