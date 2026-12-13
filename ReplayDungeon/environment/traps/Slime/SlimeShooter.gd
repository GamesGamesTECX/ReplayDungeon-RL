extends Trap

const SPLASH_SCENE: PackedScene = preload("res://environment/traps/Slime/slime_screen.tscn")

@export var switch_interval: float = 1.0

var animation_timer: float = 0.0
var trap_state: TrapState = TrapState.HIDDEN

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var slime_1: Area3D = get_node_or_null("Slime")
@onready var slime_2: Area3D = get_node_or_null("Slime2")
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
	for slime: Node3D in [slime_1, slime_2]:
		_arm_slime(slime)
	animation_player.play("shot")
	_play_shot_sfx()
	trap_state = TrapState.ACTIVE

func _rest() -> void:
	animation_player.play("idle")
	trap_state = TrapState.HIDDEN
	_stow_slimes()

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "shot" and not is_inert():
		_rest()

func _on_slime_body_entered(body: Node3D) -> void:
	if not _is_firing() or not body.is_in_group("player"):
		return
	for slime: Area3D in [slime_1, slime_2]:
		if slime and slime.overlaps_body(body):
			_stow_slime(slime)
	_splash_screen(body)

func _splash_screen(body: Node3D) -> void:
	var splash: CanvasLayer = SPLASH_SCENE.instantiate()
	add_child(splash)
	splash.assign_splash_positions()
	splash.clear_when_dead(body)

func _on_slime_area_entered(area: Area3D) -> void:
	if _is_firing() and Trap.golem_soaks_shot(area):
		_stow_slime(slime_1)

func _on_slime_2_area_entered(area: Area3D) -> void:
	if _is_firing() and Trap.golem_soaks_shot(area):
		_stow_slime(slime_2)

func _is_firing() -> bool:
	return animation_player.is_playing() and animation_player.current_animation == "shot"

func _arm_slime(slime: Node3D) -> void:
	if not slime:
		return
	var col: CollisionShape3D = slime.get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = false
	slime.show()

func _stow_slimes() -> void:
	for slime: Node3D in [slime_1, slime_2]:
		_stow_slime(slime)

func _stow_slime(slime: Node3D) -> void:
	if not slime:
		return
	var col: CollisionShape3D = slime.get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", true)
	slime.hide()

func _on_suppressed() -> void:
	animation_player.play("idle")
	_stow_slimes()

func _play_shot_sfx() -> void:
	if Settings.enable_sound and is_instance_valid(shot_sfx):
		shot_sfx.play()
