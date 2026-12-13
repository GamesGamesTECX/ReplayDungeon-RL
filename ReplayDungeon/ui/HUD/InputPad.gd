extends Control

const POWER_LIT_MODULATE: Color = Color(1.8, 1.8, 1.8, 1)

@export var power_button: TouchScreenButton

@onready var styles: Array[Node2D] = [$Circles, $Cross]


func _ready() -> void:
	Settings.button_style_changed.connect(_show_style)
	_show_style(Settings.button_style)


func _process(_delta: float) -> void:
	for style: Node2D in styles:
		for button: TouchScreenButton in style.get_children():
			button.get_node("Lit").visible = Input.is_action_pressed(button.action)
	power_button.modulate = POWER_LIT_MODULATE if Input.is_action_pressed("ability") else Color.WHITE


func _show_style(style: int) -> void:
	for index: int in range(styles.size()):
		styles[index].visible = index == style
