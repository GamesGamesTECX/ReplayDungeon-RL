extends Trap

const PUSH_CELLS: int = 3
const TIP_RETRACTED_X: float = 0.4
const HIT_LIFT: Vector3 = Vector3(0.0, 1.0, 0.0)
const HIT_KICK: float = 0.2

@export var switch_interval: float = 4.5

var animation_timer: float = 0.0
var trap_state: TrapState = TrapState.ACTIVE
var is_pushing: bool = false

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var tip: Node3D = $TipMesh
@onready var pusher_hit_sfx: AudioStreamPlayer = $PusherHitSFX
@onready var hit_burst: CPUParticles3D = get_node_or_null("HitBurst")
@onready var hit_flash: CPUParticles3D = get_node_or_null("HitFlash")

func _process(delta: float) -> void:
	if is_inert():
		return
	animation_timer += delta
	if animation_timer >= switch_interval:
		switch_animation()
		animation_timer = 0.0

func switch_animation() -> void:
	if trap_state == TrapState.ACTIVE:
		trap_state = TrapState.HIDDEN
		animation_player.play_backwards("push")
	elif trap_state == TrapState.HIDDEN:
		trap_state = TrapState.ACTIVE
		animation_player.play("push")

func _on_animation_player_animation_started(anim_name: StringName) -> void:
	if anim_name == "push" and trap_state == TrapState.ACTIVE:
		is_pushing = true

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "push":
		is_pushing = false

func _on_area_3d_body_entered(body: Node3D) -> void:
	if not body.has_method("move") or is_inert():
		return
	if trap_state != TrapState.ACTIVE:
		return
	var step: Vector2i = throw_step()
	if step != Vector2i.ZERO:
		body.move(Vector2(step) * PUSH_CELLS, true, self)
	_play_hit_sfx()
	_show_hit(body)

func throw_step() -> Vector2i:
	var deg: int = int(round(rad_to_deg(rotation.y)))
	match ((deg % 360) + 360) % 360:
		0:   return Vector2i(1, 0)
		180: return Vector2i(-1, 0)
		270: return Vector2i(0, 1)
		90:  return Vector2i(0, -1)
	return Vector2i.ZERO

func _play_hit_sfx() -> void:
	if Settings.enable_sound and is_instance_valid(pusher_hit_sfx):
		pusher_hit_sfx.play()

func _on_suppressed() -> void:
	is_pushing = false
	if tip.position.x > TIP_RETRACTED_X + 0.01:
		animation_player.play_backwards("push")

func _show_hit(body: Node3D) -> void:
	for effect: Variant in [hit_burst, hit_flash]:
		if is_instance_valid(effect):
			effect.global_position = body.global_position + HIT_LIFT
			effect.restart()
	var camera: Variant = body.get("camera_ortogonal")
	if not Settings.ai_training_mode and camera is Camera3D and camera.has_method("kick"):
		camera.kick(HIT_KICK)
