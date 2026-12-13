extends Node

signal settings_changed(enable_music: bool, enable_sound: bool)
signal highscore_updated(new_score: int)
signal coins_updated(new_coins: int)
signal button_style_changed(style: ButtonStyle)

enum ButtonStyle { CIRCLES, CROSS }

var highscore_file: String = "user://highscore.save"
var settings_file: String = "user://settings.save"
var coins_file: String = "user://coins.save"
var enable_sound: bool = false
var enable_music: bool = false
var soft_colors: bool = true
var button_style: ButtonStyle = ButtonStyle.CIRCLES
var ai_training_mode: bool = false
var is_progress_locked: bool = false
var spike_desync: bool = false
var trauma_enabled: bool = true

func _ready() -> void:
	load_settings()
	for arg: String in OS.get_cmdline_args():
		if arg.begins_with("--port"):
			ai_training_mode = true
			break

func save_settings() -> void:
	var file: FileAccess = FileAccess.open(settings_file, FileAccess.WRITE)
	if file:
		file.store_var(enable_music)
		file.store_var(enable_sound)
		file.store_var(soft_colors)
		file.store_var(button_style)
		file.close()
		settings_changed.emit(enable_music, enable_sound)

func toggle_button_style() -> void:
	button_style = ButtonStyle.CROSS if button_style == ButtonStyle.CIRCLES else ButtonStyle.CIRCLES
	save_settings()
	button_style_changed.emit(button_style)

func load_settings() -> void:
	var file: FileAccess = FileAccess.open(settings_file, FileAccess.READ)
	if file:
		enable_music = file.get_var(enable_music)
		enable_sound = file.get_var(enable_sound)
		if file.get_position() < file.get_length():
			soft_colors = file.get_var()
		if file.get_position() < file.get_length():
			button_style = clampi(file.get_var(), 0, ButtonStyle.size() - 1) as ButtonStyle
		file.close()

func load_highscore() -> int:
	var file: FileAccess = FileAccess.open(highscore_file, FileAccess.READ)
	if file:
		var highscore: int = file.get_var()
		file.close()
		return highscore
	return 0

func load_coins_value() -> int:
	var file: FileAccess = FileAccess.open(coins_file, FileAccess.READ)
	if file:
		var coins: int = file.get_var()
		file.close()
		return coins
	return 0
	
func save_highscore(_value: int) -> void:
	if DisplayServer.get_name() == "headless" or ai_training_mode or is_progress_locked:
		highscore_updated.emit(_value)
		return
	var file: FileAccess = FileAccess.open(highscore_file, FileAccess.WRITE)
	if file:
		file.store_var(_value)
		file.close()
		highscore_updated.emit(_value)

func save_coins(_value: int) -> void:
	var value: int = _value + load_coins_value()
	if DisplayServer.get_name() == "headless" or ai_training_mode or is_progress_locked:
		coins_updated.emit(value)
		return
	var file: FileAccess = FileAccess.open(coins_file, FileAccess.WRITE)
	if file:
		file.store_var(value)
		file.close()
		coins_updated.emit(value)
