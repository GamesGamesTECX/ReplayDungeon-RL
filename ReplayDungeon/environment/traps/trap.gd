extends Node3D
class_name Trap


enum TrapState { ACTIVE, DISABLED, HIDDEN, SUPPRESSED }

const SHORT_CIRCUIT_SCENE: String = "res://core/visual/ShortCircuit.tscn"
const SHORT_CIRCUIT_LIFT: float = 0.4

var suppressed_from: int = -1
var suppression_left: float = 0.0
var suppression_total: float = 0.0
var _short_circuit: Node3D = null


func get_phase_progress() -> float:
	if not ("switch_interval" in self) or not ("animation_timer" in self):
		return -1.0
	if is_inert():
		return -1.0
	var interval: float = self.switch_interval
	if interval <= 0.0:
		return -1.0
	return clampf(self.animation_timer / interval, 0.0, 1.0)


func is_inert() -> bool:
	if not ("trap_state" in self):
		return false
	return self.trap_state == TrapState.DISABLED or self.trap_state == TrapState.SUPPRESSED


func is_suppressed() -> bool:
	return suppressed_from >= 0


func suppression_progress() -> float:
	if not is_suppressed() or suppression_total <= 0.0:
		return -1.0
	return clampf(1.0 - suppression_left / suppression_total, 0.0, 1.0)


func suppress(duration: float) -> void:
	if not ("trap_state" in self) or is_suppressed():
		return
	if self.trap_state == TrapState.DISABLED:
		return
	suppressed_from = _state_after_wave()
	self.trap_state = TrapState.SUPPRESSED
	suppression_total = duration
	suppression_left = duration
	_on_suppressed()
	_show_short_circuit(true)


func restore() -> void:
	if not is_suppressed():
		return
	self.trap_state = suppressed_from
	suppressed_from = -1
	suppression_left = 0.0
	suppression_total = 0.0
	_restart_cycle()
	_on_restored()
	_show_short_circuit(false)


func _show_short_circuit(is_on: bool) -> void:
	if Settings.ai_training_mode:
		return
	if not is_on:
		if is_instance_valid(_short_circuit):
			_short_circuit.queue_free()
		_short_circuit = null
		return
	if is_instance_valid(_short_circuit):
		return
	var scene: PackedScene = load(SHORT_CIRCUIT_SCENE) as PackedScene
	if scene == null:
		return
	_short_circuit = scene.instantiate() as Node3D
	add_child(_short_circuit)
	_short_circuit.global_position = ObjectTracker.tracked_node(self).global_position + Vector3(0.0, SHORT_CIRCUIT_LIFT, 0.0)


func _state_after_wave() -> int:
	return TrapState.HIDDEN


func _restart_cycle() -> void:
	if "animation_timer" in self:
		self.animation_timer = 0.0


func _on_suppressed() -> void:
	pass


func _on_restored() -> void:
	pass


static func golem_soaks_shot(area: Area3D) -> bool:
	var golem: Node3D = area.get_parent_node_3d()
	if not golem or not golem.has_method("get_hit_count"):
		return false
	if golem.get_hit_count() > 0:
		golem.hit_count -= 1
		return true
	golem.destroy_golem()
	return false


static func kill_player(body: Node3D, killer: Node = null) -> void:
	if body.has_method("die"):
		body.die(Player.DeathCause.TRAP, Player.death_source_name(killer))
