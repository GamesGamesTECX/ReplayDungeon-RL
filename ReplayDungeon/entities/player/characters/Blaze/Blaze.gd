extends CharacterBody3D
class_name BLAZE


enum PassiveLevel { LEVEL_1, LEVEL_2, LEVEL_3 }
enum AbilityLevel { LEVEL_1, LEVEL_2, LEVEL_3 }

const COOLDOWN_TO_PERCENT: float = 10.0

var power_percentage: float = 0.0
var ability_reset_time: float = 10.0
var can_use_power: bool = false
var passive_level: PassiveLevel = PassiveLevel.LEVEL_1
var ability_level: AbilityLevel = AbilityLevel.LEVEL_1


func _ready() -> void:
	get_parent().connect("player_moved_first_time", StartAbilityCooldownTimer)
	_set_passive_level(PassiveLevel.LEVEL_3)
	_set_ability_level(AbilityLevel.LEVEL_3)
	_set_flame_fury_timer(ability_level)


func getPassiveLevel() -> int:
	return passive_level


func getAbilityLevel() -> int:
	return ability_level


func ActiveAbility(_level: int) -> void:
	if can_use_power:
		$FlameFury.StartFlameFury()


func PassCobWeb(level: int) -> int:
	match level:
		PassiveLevel.LEVEL_1: return 1
		PassiveLevel.LEVEL_2: return 2
		PassiveLevel.LEVEL_3: return 4
	return 1


func FlamesFury(_level: int) -> float:
	return 0.0


func FillAbilityRadial() -> float:
	if $AbilityCooldown.is_stopped() or can_use_power:
		return power_percentage
	power_percentage = abs($AbilityCooldown.time_left - $AbilityCooldown.wait_time) * COOLDOWN_TO_PERCENT
	return power_percentage


func ResetAbilityPercentage() -> void:
	var tween: Tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_LINEAR)
	tween.tween_property(self, "power_percentage", 0.0, $AbilityTimer.wait_time)


func StartAbilityCooldownTimer() -> void:
	$AbilityCooldown.start()


func _set_passive_level(new_level: PassiveLevel) -> void:
	passive_level = new_level


func _set_ability_level(new_level: AbilityLevel) -> void:
	ability_level = new_level


func _set_flame_fury_timer(level: int) -> void:
	match level:
		PassiveLevel.LEVEL_1: $AbilityTimer.wait_time = 3.5
		PassiveLevel.LEVEL_2: $AbilityTimer.wait_time = 5.5
		PassiveLevel.LEVEL_3: $AbilityTimer.wait_time = 8.5
		_: $AbilityTimer.wait_time = 3.5


func _on_ability_timer_timeout() -> void:
	$AbilityCooldown.stop()
