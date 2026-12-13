extends CharacterBody3D
class_name Enemy

static func kill_player(body: Node3D, killer: Node = null) -> void:
	if body.has_method("die"):
		body.die(Player.DeathCause.ENEMY, Player.death_source_name(killer))
