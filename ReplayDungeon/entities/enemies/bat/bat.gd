extends Enemy

var initial_y: int
var speed: float = 1.5


func _on_bat_model_body_entered(body: Node3D) -> void:
	Enemy.kill_player(body, self)
