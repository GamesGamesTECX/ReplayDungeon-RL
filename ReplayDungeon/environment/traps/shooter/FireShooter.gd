extends Trap

@export var switch_interval: float = 1.0

var animation_timer: float = 0.0
var trap_state: TrapState = TrapState.HIDDEN

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var fireball_1: Node3D = get_node_or_null("FireBall")
@onready var fireball_2: Node3D = get_node_or_null("FireBall2")
@onready var shot_sfx: AudioStreamPlayer3D = $SlimeSFX

func _process(delta: float) -> void:
	if is_inert():
		return
	animation_timer += delta
	if animation_timer >= switch_interval:
		animation_timer = 0.0
		if trap_state == TrapState.HIDDEN:
			_shoot()

func _shoot() -> void:
	for fireball: Node3D in [fireball_1, fireball_2]:
		_arm_fireball(fireball)
	animation_player.play("shot")
	_play_shot_sfx()
	trap_state = TrapState.ACTIVE

func _rest() -> void:
	animation_player.play("idle")
	trap_state = TrapState.HIDDEN
	_stow_fireballs()

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "shot" and not is_inert():
		_rest()

func _on_fire_ball_body_entered(body: Node3D) -> void:
	Trap.kill_player(body, self)

func _on_fire_ball_area_entered(area: Area3D) -> void:
	if _is_firing() and Trap.golem_soaks_shot(area):
		_stow_fireball(fireball_1)

func _on_fire_ball_2_area_entered(area: Area3D) -> void:
	if _is_firing() and Trap.golem_soaks_shot(area):
		_stow_fireball(fireball_2)

func _is_firing() -> bool:
	return animation_player.is_playing() and animation_player.current_animation == "shot"

func _arm_fireball(fireball: Node3D) -> void:
	if not fireball:
		return
	var col: CollisionShape3D = fireball.get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = false
	fireball.show()

func _stow_fireballs() -> void:
	for fireball: Node3D in [fireball_1, fireball_2]:
		_stow_fireball(fireball)

func _stow_fireball(fireball: Node3D) -> void:
	if not fireball:
		return
	var col: CollisionShape3D = fireball.get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", true)
	fireball.hide()

func _on_suppressed() -> void:
	animation_player.play("idle")
	_stow_fireballs()

func _play_shot_sfx() -> void:
	if Settings.enable_sound and is_instance_valid(shot_sfx):
		shot_sfx.play()
