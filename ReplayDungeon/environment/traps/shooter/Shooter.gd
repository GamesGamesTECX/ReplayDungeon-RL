extends Trap

@export var switch_interval: float = 1.0
var animation_timer: float = 0.0
var trap_state: TrapState = TrapState.HIDDEN

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var arrow: Node3D = $arrow
@onready var arrow_col: CollisionShape3D = $arrow/CollisionShape3D
@onready var shooter_sfx: AudioStreamPlayer3D = $ShooterSFX

func _ready() -> void:
	if animation_player: animation_player.play("idle")
	if arrow: arrow.hide()

func _process(delta: float) -> void:
	if is_inert():
		return
	animation_timer += delta
	if animation_timer >= switch_interval:
		switch_animation()
		animation_timer = 0.0

func switch_animation() -> void:
	if trap_state == TrapState.HIDDEN:
		if arrow_col: arrow_col.disabled = false
		if arrow: arrow.show()
		if animation_player: animation_player.play("Spear Trap_Shoot")
		if Settings.enable_sound and is_instance_valid(shooter_sfx) and shooter_sfx.has_method("play"): shooter_sfx.play()
		trap_state = TrapState.ACTIVE

func _on_arrow_body_entered(body: Node3D) -> void:
	if trap_state == TrapState.ACTIVE:
		Trap.kill_player(body, self)

func _on_arrow_area_entered(area: Area3D) -> void:
	var golem: Node3D = area.get_parent_node_3d()
	if golem and golem.has_method("get_hit_count"):
		if golem.get_hit_count() > 0:
			if animation_player and animation_player.is_playing():
				_on_animation_player_animation_finished("Spear Trap_Shoot")
				golem.hit_count -= 1
		else:
			golem.destroy_golem()

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "Spear Trap_Shoot":
		trap_state = TrapState.HIDDEN
		if arrow_col: arrow_col.disabled = true
		if arrow: arrow.hide()
		if animation_player: animation_player.play("idle")

func disable() -> void:
	if animation_player:
		while animation_player.is_playing():
			await animation_player.animation_finished
	trap_state = TrapState.DISABLED
	if animation_player: animation_player.play("idle")

func enable() -> void:
	trap_state = TrapState.HIDDEN
