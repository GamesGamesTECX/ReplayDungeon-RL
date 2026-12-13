extends CanvasLayer

@onready var splash: Control = $MarginContainer/Control/Splash
@onready var splash_2: Control = $MarginContainer/Control/Splash2
@onready var splash_3: Control = $MarginContainer/Control/Splash3
@onready var splash_4: Control = $MarginContainer/Control/Splash4
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var timer: Timer = $Timer

var random_positions: Array[Vector2] = []

func choose_random_spot() -> Vector2:
	var _x: float = randf_range(0, 202)
	var _y: float = randf_range(0, 448)
	return Vector2(_x, _y)

func assign_splash_positions() -> void:
	for x in range(4):
		random_positions.append(choose_random_spot())
		
	if animation_player: animation_player.play("splash")
	if timer: timer.start()
	
	if splash: splash.position = random_positions[0]
	if splash_2: splash_2.position = random_positions[1]
	if splash_3: splash_3.position = random_positions[2]
	if splash_4: splash_4.position = random_positions[3]

func _on_timer_timeout() -> void:
	if animation_player: animation_player.play("unsplash")

func _on_animation_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == "unsplash":
		queue_free()

func clear_when_dead(player: Node) -> void:
	player.state_changed.connect(_on_player_state_changed)

func _on_player_state_changed(new_state: int) -> void:
	if new_state == Player.State.DEAD:
		queue_free()
