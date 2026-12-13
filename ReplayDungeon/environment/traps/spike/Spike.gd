extends Trap


@export var switch_interval: float = 3.0

var trap_state: TrapState = TrapState.HIDDEN
var animation_timer: float = 0.0

@onready var animation_player: AnimationPlayer = $trap/AnimationPlayer
@onready var raycast: RayCast3D = $RayCast3D
@onready var spike_active_sfx: AudioStreamPlayer3D = $SpikeActiveSFX

func _ready() -> void:
	if Settings.spike_desync:
		animation_timer = randf() * switch_interval
		trap_state = TrapState.HIDDEN if randf() < 0.5 else TrapState.ACTIVE
	_play_state_animation()

func _process(delta: float) -> void:
	if is_inert():
		return
	if trap_state == TrapState.ACTIVE and raycast.is_colliding():
		_kill(raycast.get_collider() as Node3D)
		return
	animation_timer += delta
	if animation_timer >= switch_interval:
		switch_animation()
		animation_timer = 0.0

func switch_animation() -> void:
	trap_state = TrapState.ACTIVE if trap_state == TrapState.HIDDEN else TrapState.HIDDEN
	_play_state_animation()
	if trap_state == TrapState.ACTIVE:
		_play_active_sfx()

func _play_state_animation() -> void:
	animation_player.play("show" if trap_state == TrapState.ACTIVE else "hide")

func _on_body_entered(body: Node3D) -> void:
	if trap_state == TrapState.ACTIVE:
		_kill(body)

func _kill(body: Node3D) -> void:
	trap_state = TrapState.DISABLED
	Trap.kill_player(body, self)

func _on_suppressed() -> void:
	animation_player.play("hide")

func _play_active_sfx() -> void:
	if Settings.enable_sound and is_instance_valid(spike_active_sfx):
		spike_active_sfx.play()
