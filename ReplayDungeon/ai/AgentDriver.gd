extends Node
class_name AgentDriver


signal decided(action: int)
signal decided_with_probabilities(probabilities: PackedFloat64Array, action: int)

const MLPPolicyClass = preload("res://ai/MLPPolicy.gd")
const FrameStackClass = preload("res://ai/FrameStack.gd")
const TRAINED_PHYSICS_HZ: int = 60
const ACTION_ABILITY: int = 5
const CHARGE_FROM_END: int = 2
const CHARGE_FULL: float = 1.0 - 1e-6

@export var action_repeat: int = 24
@export var deterministic: bool = false
@export var weights_path: String = "res://ai/policy_weights.json"

var _policy = null
var _stack = null
var _controller: AIController3D = null
var _frames_since_decision: int = 0
var _last_n_steps: int = 0


func _ready() -> void:
	_controller = _find_controller()
	if _controller == null:
		push_error("AgentDriver: no AIController3D in group AGENT")
		set_physics_process(false)
		return

	_policy = MLPPolicyClass.new()
	if not _policy.load_from(weights_path):
		push_error("AgentDriver: weights failed to load from %s" % weights_path)
		set_physics_process(false)
		return

	_stack = FrameStackClass.new(_policy.obs_per_frame, _policy.n_stack)
	_warn_if_physics_rate_differs()
	_frames_since_decision = action_repeat


func _physics_process(_delta: float) -> void:
	if _controller.n_steps < _last_n_steps:
		_stack.reset()
	_last_n_steps = _controller.n_steps

	_frames_since_decision += 1
	if _frames_since_decision < action_repeat:
		return
	_frames_since_decision = 0
	_decide()


func _decide() -> void:
	var frame: Array = _controller.get_obs()["obs"]
	if frame.size() != _policy.obs_per_frame:
		push_error("AgentDriver: obs has %d values but the policy expects %d" % [frame.size(), _policy.obs_per_frame])
		set_physics_process(false)
		return
	var stacked: PackedFloat64Array = _stack.push(frame)
	var logits: PackedFloat64Array = _mask_ability(_policy.forward(stacked), frame)
	var action: int = _policy.sample_action(logits, deterministic)
	_controller.set_action({"move": action})
	decided.emit(action)
	decided_with_probabilities.emit(_policy.softmax(logits), action)


func _mask_ability(logits: PackedFloat64Array, frame: Array) -> PackedFloat64Array:
	if not _policy.masks_ability_without_charge or float(frame[frame.size() - CHARGE_FROM_END]) >= CHARGE_FULL:
		return logits
	var masked: PackedFloat64Array = logits.duplicate()
	masked[ACTION_ABILITY] = -INF
	return masked


func _warn_if_physics_rate_differs() -> void:
	var hz: int = Engine.physics_ticks_per_second
	if hz == TRAINED_PHYSICS_HZ:
		return
	push_warning("AgentDriver: physics at %d Hz but the policy trained at %d Hz (decision every %.2f s instead of %.2f s)"
		% [hz, TRAINED_PHYSICS_HZ, float(action_repeat) / hz, float(action_repeat) / TRAINED_PHYSICS_HZ])


func _find_controller() -> AIController3D:
	for node: Node in get_tree().get_nodes_in_group("AGENT"):
		if node is AIController3D:
			return node
	return null
