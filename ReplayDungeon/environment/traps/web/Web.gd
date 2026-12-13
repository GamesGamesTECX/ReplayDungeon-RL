extends Area3D

const WEB_PUZZLE: PackedScene = preload("res://ui/HUD/WebPuzzle.tscn")

var temp_body: Player = null
var active: bool = true

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

func _on_body_entered(body: Node3D) -> void:
	if not active or not body is Player:
		return
	temp_body = body as Player
	temp_body.can_move = false
	_open_puzzle()

func _open_puzzle() -> void:
	var puzzle: WebPuzzle = WEB_PUZZLE.instantiate()
	add_child(puzzle)
	temp_body.active_web_puzzle = puzzle
	puzzle.free_player.connect(free_player)
	_apply_blaze_skip(puzzle)
	puzzle.show_current_arrow()

func _apply_blaze_skip(puzzle: WebPuzzle) -> void:
	var character: Node = temp_body.player_character
	if character and character.has_method("PassCobWeb"):
		puzzle.skip_arrows(character.PassCobWeb(character.getPassiveLevel()))

func free_player() -> void:
	if not active: return
	active = false
	animation_player.play("disappear")
	collision_shape.set_deferred("disabled", true)
	_release_player()

func _release_player() -> void:
	if temp_body == null: return
	temp_body.can_move = true
	temp_body.cancel_pending_move()
	temp_body.active_web_puzzle = null
	temp_body = null
