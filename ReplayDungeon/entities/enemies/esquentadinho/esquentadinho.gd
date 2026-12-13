extends Enemy

func _on_esquentadinho_model_body_entered(body: Node3D) -> void:
	Enemy.kill_player(body, self)
