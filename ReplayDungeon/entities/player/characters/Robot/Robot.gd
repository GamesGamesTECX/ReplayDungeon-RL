extends CharacterBody3D
class_name ROBOT


enum PassiveLevel { LEVEL_1, LEVEL_2, LEVEL_3 }
enum AbilityLevel { LEVEL_1, LEVEL_2, LEVEL_3 }

const CHARGE_FULL: float = 100.0
const CHARGE_COST_COINS: float = 8.0
const CHARGE_INITIAL: float = CHARGE_FULL * 0.5
const RADIAL_FILL_COEF: float = CHARGE_FULL / CHARGE_COST_COINS
const LOCK_SECONDS: float = 10.0
const WAVE_SECONDS: float = 5.0
const EXPAND_DURATION: float = 0.25

var power_percentage: float = 0.0
var max_radius: float = 0.0
var min_radius: float = 0.5
var ability_reset_time: float = 0.01
var can_use_power: bool = false
var lock_left: float = 0.0
var passive_level: PassiveLevel = PassiveLevel.LEVEL_1
var ability_level: AbilityLevel = AbilityLevel.LEVEL_1
var suppressed_traps: Array[Node] = []

@onready var ability_area: Area3D = $AbilityArea3D
@onready var ability_shape: CollisionShape3D = $AbilityArea3D/CollisionShape3D
@onready var ability_timer: Timer = $AbilityArea3D/AbilityCooldownTimer


func _ready() -> void:
	_set_passive_level(PassiveLevel.LEVEL_3)
	_set_ability_level(AbilityLevel.LEVEL_3)


func _physics_process(delta: float) -> void:
	lock_left = maxf(lock_left - delta, 0.0)
	if suppressed_traps.is_empty():
		return
	var left: float = ability_timer.time_left
	for trap: Node in suppressed_traps:
		if is_instance_valid(trap):
			trap.suppression_left = left


func getPassiveLevel() -> int:
	return passive_level


func getAbilityLevel() -> int:
	return ability_level


func ActiveAbility(_level: int) -> void:
	if not can_use_power:
		return
	can_use_power = false
	ability_area.set_deferred("monitoring", true)
	ability_timer.start(WAVE_SECONDS)
	var wave_animation: Node = get_node_or_null("AbilityArea3D/CollisionShape3D/AnimationPlayer")
	if is_instance_valid(wave_animation):
		wave_animation.play("shock_wave")
	_expand_explosion_area()
	ResetAbilityPercentage()


func FillAbilityRadial(value: float) -> float:
	if is_locked():
		return power_percentage
	power_percentage =minf(power_percentage + value * RADIAL_FILL_COEF, CHARGE_FULL)
	if power_percentage >= CHARGE_FULL:
		can_use_power = true
	return power_percentage


func ResetAbilityPercentage() -> float:
	power_percentage = 0.0
	return power_percentage


func charge_ratio() -> float:
	return clampf(power_percentage / CHARGE_FULL, 0.0, 1.0)


func is_locked() -> bool:
	return lock_left > 0.0


func lock_ratio() -> float:
	return clampf(lock_left / LOCK_SECONDS, 0.0, 1.0)


func wave_ratio() -> float:
	if suppressed_traps.is_empty() and ability_timer.is_stopped():
		return 0.0
	return clampf(ability_timer.time_left / WAVE_SECONDS, 0.0, 1.0)


func is_wave_active() -> bool:
	return not ability_timer.is_stopped()


func _set_passive_level(new_level: PassiveLevel) -> void:
	passive_level = new_level


func _set_ability_level(new_level: AbilityLevel) -> void:
	ability_level = new_level
	max_radius = _explosion_radius(ability_level)


func _explosion_radius(level: int) -> float:
	match level:
		AbilityLevel.LEVEL_1: return 8.0
		AbilityLevel.LEVEL_2: return 10.0
		AbilityLevel.LEVEL_3: return 12.0
	return 8.0


func _expand_explosion_area() -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_EXPO)
	tween.tween_property(ability_shape, "shape:radius", max_radius, EXPAND_DURATION)
	await tween.finished


func _on_wave_entered(other: Node3D) -> void:
	if ability_timer.is_stopped():
		return
	var trap: Node = _trap_owner(other)
	if trap == null or trap.is_suppressed():
		return
	trap.suppress(WAVE_SECONDS)
	if trap.is_suppressed():
		suppressed_traps.append(trap)

func _on_ability_timer_timeout() -> void:
	clear_wave()


func clear_wave() -> void:
	ability_timer.stop()
	for trap: Node in suppressed_traps:
		if is_instance_valid(trap):
			trap.restore()
	suppressed_traps.clear()
	ability_area.set_deferred("monitoring", false)
	ability_shape.shape.radius = min_radius


func clear_lock() -> void:
	lock_left = 0.0


func _trap_owner(other: Node3D) -> Node:
	if not is_instance_of(other, Trap):
		return null
	if "trap_state" in other:
		return other
	var parent: Node = other.get_parent()
	if parent != null and is_instance_of(parent, Trap) and "trap_state" in parent:
		return parent
	return null
