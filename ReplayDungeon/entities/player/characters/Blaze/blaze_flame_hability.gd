extends Area3D

var is_ability_active: bool = false
var has_pending_cooldown: bool = false


func _ready() -> void:
	_set_active(false)


func StartFlameFury() -> void:
	$"../AbilityTimer".start()
	_set_active(true)
	has_pending_cooldown = true


func _set_active(active: bool) -> void:
	visible = active
	is_ability_active = active
	$CollisionPolygon3D.disabled = not active
	monitoring = active


func _find_final_parent(node: Node) -> Node:
	if node.get_parent() == null:
		return node
	if is_instance_of(node, Enemy):
		return node
	return _find_final_parent(node.get_parent())


func _on_area_entered(area: Area3D) -> void:
	if not is_ability_active:
		return
	var enemy: Node = _find_final_parent(area)
	if is_instance_of(enemy, Enemy):
		enemy.queue_free()


func _on_ability_timer_timeout() -> void:
	_set_active(false)
	$"..".can_use_power = false
	if has_pending_cooldown:
		$"..".StartAbilityCooldownTimer()
		has_pending_cooldown = false
