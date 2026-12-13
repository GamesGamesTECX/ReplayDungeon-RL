extends ColorRect

func _process(_delta: float) -> void:
	if material.get_shader_parameter("value") >= 1:
		material.set_shader_parameter("value", 1)
