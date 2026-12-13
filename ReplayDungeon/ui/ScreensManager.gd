extends Node


signal game_started
signal screen_changed(new_screen: CanvasLayer)

const MUSIC_BUTTON_TEXTURES: Dictionary = {
	true: preload("res://assets/buttons/flat-dark/flatDark16.png"),
	false: preload("res://assets/buttons/flat-dark/flatDark18.png")
}
const SOUND_BUTTON_TEXTURES: Dictionary = {
	true: preload("res://assets/buttons/flat-dark/flatDark12.png"),
	false: preload("res://assets/buttons/flat-dark/flatDark14.png")
}
const BUTTON_STYLE_ICONS: Array[Texture2D] = [
	preload("res://assets/ui/input_pad/icon_circles.png"),
	preload("res://assets/ui/input_pad/icon_cross.png"),
]

const BUTTON_JUICE: Script = preload("res://ui/ButtonJuice.gd")
const SHOP_PLAY_PATH: String = "CharacterScreen/MarginContainer/VBoxContainer/Buttons2/Play"
const TITLE_FONT: FontFile = preload("res://assets/fonts/DungeonFont.ttf")
const TITLE_ORANGE: Color = Color(1, 0.682353, 0.258824, 1)
const LOCKED_DIM: float = 0.35
const NOTICE_SECONDS: float = 1.8
const GAME_OVER_DELAY: float = 0.6
const NOTICE_HEIGHT_RATIO: float = 0.68

const DEFAULT_FOCUS: Dictionary = {
	"TittleScreen":		["Play", "participar"],
	"SettingsScreen":	["Sound"],
	"CharacterScreen":	["Play"],
	"GameOverScreen":	["Play"],
}
const BACK_SCREENS: Array[String] = ["SettingsScreen", "CharacterScreen"]
const BACK_BUTTON_NAME: String = "Return"
const MENU_BACK_ACTION: StringName = &"menu_back"
const MENU_INPUT_GRACE_MS: int = 250
const FOCUS_FRAME: Script = preload("res://ui/FocusFrame.gd")

const MAP_SETTINGS = preload("res://core/global/MapSettings.gd")
const SEED_FIELD = preload("res://ui/Seedfield.gd")
const MAP_OPTIONS_PATH: String = "SettingsScreen/MarginContainer/VBoxContainer"
const MAP_OPTION_FONT_SIZE: int = 20

@export var player: Player

var current_screen: CanvasLayer = null
var shop_silhouette: Node3D = null
var coming_soon_notice: PanelContainer = null
var notice_tween: Tween = null
var is_entering_gameplay: bool = false
var is_game_over_enabled: bool = true

var _focus_frames: Dictionary = {}
var _last_focus: Dictionary = {}
var _menu_input_unlock_ms: int = 0

@export var show_map_options: bool = true

var _map_mode_button: Button = null
var _random_seed_button: Button = null
var _seed_field = null

@onready var game_over_coins: Label = $GameOverScreen/MarginContainer/VBoxContainer/Stats/Lines/CoinLabel
@onready var game_over_distance: Label = $GameOverScreen/MarginContainer/VBoxContainer/Stats/Lines/DistanceInfoLabel


func _ready() -> void:
	_build_map_options()
	_register_buttons()
	_build_focus_frames()
	get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)
	var pad: Node = get_node_or_null("/root/GamepadInput")
	if pad and pad.has_signal("gamepad_presence_changed"):
		pad.gamepad_presence_changed.connect(_on_gamepad_presence_changed)
	player.state_changed.connect(_on_player_state_changed)
	change_screen($TittleScreen)


func start_game() -> void:
	if is_entering_gameplay:
		return
	is_entering_gameplay = true
	var main: Node = get_parent()
	if main.has_method("reset_for_agent"):
		await main.reset_for_agent()
	show_gameplay()
	is_entering_gameplay = false


func show_gameplay() -> void:
	change_screen(null)
	$"../HUD".show()
	$"../CameraFrontal".SwitchToPrincipal()
	player.player_light_on()
	$"../MenuMusic".stop()
	if Settings.enable_music and not $"../GameMusic".playing:
		$"../GameMusic".play()
	game_started.emit()


func go_to_title() -> void:
	_go_to_title()


func change_screen(new_screen: CanvasLayer) -> void:
	if current_screen:
		current_screen.disappear()
		_set_screen_focusable(current_screen, false)
	get_viewport().gui_release_focus()
	current_screen = new_screen
	if new_screen:
		current_screen.appear()
		_set_screen_focusable(new_screen, true)
		if new_screen == get_node_or_null("SettingsScreen"):
			_refresh_map_options()
		_menu_input_unlock_ms = Time.get_ticks_msec() + MENU_INPUT_GRACE_MS
		_focus_screen.call_deferred(new_screen)
	_show_world_for(new_screen)
	screen_changed.emit(new_screen)


func _show_world_for(new_screen: CanvasLayer) -> void:
	var is_gameplay: bool = new_screen == null
	player.visible = is_gameplay or new_screen == get_node_or_null("CharacterScreen")
	var dust: Node3D = player.get_node_or_null("VoidDust") as Node3D
	if dust:
		dust.visible = is_gameplay
	if new_screen != get_node_or_null("CharacterScreen"):
		_leave_shop_preview()


func _register_buttons() -> void:
	for button: BaseButton in get_tree().get_nodes_in_group("buttons"):
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_on_button_pressed.bind(button))
		BUTTON_JUICE.attach(button)
		match button.name:
			"Sound":
				_show_toggle(button, SOUND_BUTTON_TEXTURES, Settings.enable_sound)
			"Music":
				_show_toggle(button, MUSIC_BUTTON_TEXTURES, Settings.enable_music)
			"Colors":
				_show_dim_toggle(button, Settings.soft_colors)
			"ButtonStyle":
				_show_button_style(button)


func _go_to_title() -> void:
	var main: Node = get_parent()
	if main.has_method("clear_world"):
		main.clear_world()
	$"../GameMusic".stop()
	if Settings.enable_music:
		$"../MenuMusic".play()
	change_screen($TittleScreen)


func _on_button_pressed(button: BaseButton) -> void:
	if Settings.enable_sound:
		$Click.play()
	match button.name:
		"Home":
			_go_to_title()
		"Play":
			if Store.is_locked(Store.CURRENT_CHARACTER):
				_show_coming_soon()
				return
			start_game()
		"Settings":
			change_screen($SettingsScreen)
		"Shop":
			player.init_player()
			Store.select(Store.CURRENT_CHARACTER)
			$"../CameraFrontal".SwitchToStore()
			player.player_light_on()
			change_screen($CharacterScreen)
			_refresh_shop_preview()
		"Return":
			player.player_light_off()
			$"../CameraFrontal".SwitchToOriginalPos()
			_go_to_title()
		"Sound":
			Settings.enable_sound = not Settings.enable_sound
			_show_toggle(button, SOUND_BUTTON_TEXTURES, Settings.enable_sound)
			Settings.save_settings()
		"Music":
			Settings.enable_music = not Settings.enable_music
			_show_toggle(button, MUSIC_BUTTON_TEXTURES, Settings.enable_music)
			Settings.save_settings()
			if Settings.enable_music:
				$"../MenuMusic".play()
			else:
				$"../MenuMusic".stop()
		"Colors":
			Settings.soft_colors = not Settings.soft_colors
			_show_dim_toggle(button, Settings.soft_colors)
			Settings.save_settings()
		"ButtonStyle":
			Settings.toggle_button_style()
			_show_button_style(button)
		"MapMode":
			var to_procedural: bool = not _effective_procedural()
			MAP_SETTINGS.set_mode(MAP_SETTINGS.Mode.PROCEDURAL if to_procedural else MAP_SETTINGS.Mode.MANUAL)
			_refresh_map_options()
		"RandomSeed":
			_materialize_map_mode()
			MAP_SETTINGS.set_random_seed(not MAP_SETTINGS.random_seed)
			_refresh_map_options()
		"Left":
			Store.navigate_left()
			_refresh_shop_preview()
		"Right":
			Store.navigate_right()
			_refresh_shop_preview()


func _refresh_shop_preview() -> void:
	_clear_silhouette()
	var is_locked: bool = Store.is_locked(Store.CURRENT_CHARACTER)
	var shop_play: CanvasItem = get_node_or_null(SHOP_PLAY_PATH) as CanvasItem
	if shop_play:
		shop_play.modulate.a = LOCKED_DIM if is_locked else 1.0
	if player.player_character:
		player.player_character.visible = not is_locked
	if not is_locked:
		return
	shop_silhouette = _silhouette_of(Store.CHARACTERS[Store.CURRENT_CHARACTER])
	if shop_silhouette == null:
		return
	get_parent().add_child(shop_silhouette)
	if player.player_character:
		shop_silhouette.global_transform = player.player_character.global_transform
	var animation: AnimationPlayer = shop_silhouette.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if animation and animation.has_animation("idle"):
		animation.play("idle")


func _leave_shop_preview() -> void:
	_clear_silhouette()
	if player.player_character:
		player.player_character.visible = true
		Store.select(player.player_character.name)


func _clear_silhouette() -> void:
	if is_instance_valid(shop_silhouette):
		shop_silhouette.queue_free()
	shop_silhouette = null


func _silhouette_of(character: Resource) -> Node3D:
	var full: Node = character.scene.instantiate()
	var skin: Node = full.get_node_or_null("Skin")
	if skin == null:
		full.free()
		return null
	var silhouette: Node3D = Node3D.new()
	silhouette.name = "ShopSilhouette"
	for part_name: String in ["Skin", "AnimationPlayer"]:
		var part: Node = full.get_node_or_null(part_name)
		if part:
			full.remove_child(part)
			part.owner = null
			silhouette.add_child(part)
	full.free()
	var shadow: StandardMaterial3D = StandardMaterial3D.new()
	shadow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.albedo_color = Color(0.02, 0.02, 0.05)
	_paint(silhouette, shadow)
	return silhouette


func _paint(node: Node, material: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = material
	for child: Node in node.get_children():
		_paint(child, material)


func _show_coming_soon() -> void:
	var shop: CanvasLayer = get_node_or_null("CharacterScreen") as CanvasLayer
	if shop == null:
		return
	if not is_instance_valid(coming_soon_notice):
		coming_soon_notice = _build_notice()
		shop.add_child(coming_soon_notice)
	var notice: PanelContainer = coming_soon_notice
	if notice_tween and notice_tween.is_valid():
		notice_tween.kill()
	notice.visible = true
	notice.scale = Vector2(0.6, 0.6)
	notice.modulate.a = 1.0
	notice_tween = notice.create_tween()
	notice_tween.tween_property(notice, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	notice_tween.tween_interval(NOTICE_SECONDS)
	notice_tween.tween_property(notice, "modulate:a", 0.0, 0.3)
	notice_tween.tween_callback(notice.hide)


func _build_notice() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.05, 0.13, 0.96)
	style.border_color = TITLE_ORANGE
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = NOTICE_HEIGHT_RATIO
	panel.anchor_bottom = NOTICE_HEIGHT_RATIO
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var label: Label = Label.new()
	label.text = "Em breve!\nChega numa proxima versao."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", TITLE_FONT)
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", TITLE_ORANGE)
	panel.add_child(label)
	panel.resized.connect(func() -> void: panel.pivot_offset = panel.size * 0.5)
	return panel


func _show_toggle(button: BaseButton, textures: Dictionary, is_on: bool) -> void:
	var texture_button: TextureButton = button as TextureButton
	if texture_button:
		texture_button.texture_normal = textures[is_on]


func _show_dim_toggle(button: BaseButton, is_on: bool) -> void:
	button.modulate.a = 1.0 if is_on else 0.35


func _show_button_style(button: BaseButton) -> void:
	var texture_button: TextureButton = button as TextureButton
	if texture_button:
		texture_button.texture_normal = BUTTON_STYLE_ICONS[Settings.button_style]


func _on_player_state_changed(new_state: Player.State) -> void:
	if new_state != Player.State.DEAD or not is_game_over_enabled:
		return
	await get_tree().create_timer(GAME_OVER_DELAY).timeout
	if player.current_state != Player.State.DEAD or current_screen != null:
		return
	_fill_game_over_stats()
	change_screen($GameOverScreen)


func _fill_game_over_stats() -> void:
	game_over_coins.text = "Moedas Coletadas: " + str(player.coins)
	game_over_distance.text = "Distancia Percorrida: " + str(player.distance) + " m"


func _screen_buttons(screen: CanvasLayer) -> Array[BaseButton]:
	var result: Array[BaseButton] = []
	for node: Node in screen.find_children("*", "BaseButton", true, false):
		result.append(node as BaseButton)
	return result


func _is_run_live() -> bool:
	if player == null or not ("is_game_started" in player):
		return false
	return player.is_game_started and player.current_state != Player.State.DEAD


func _set_screen_focusable(screen: CanvasLayer, focusable: bool) -> void:
	var on_screen: bool = focusable
	focusable = focusable and _has_gamepad()
	for button: BaseButton in _screen_buttons(screen):
		button.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	if on_screen and not focusable and is_instance_valid(_seed_field) and screen.is_ancestor_of(_seed_field):
		_seed_field.focus_mode = Control.FOCUS_CLICK


func _can_focus(button: BaseButton, screen: CanvasLayer) -> bool:
	return (
		button != null
		and is_instance_valid(button)
		and screen.is_ancestor_of(button)
		and button.is_visible_in_tree()
		and not button.disabled
	)


func focus_current_screen() -> void:
	if current_screen and not _owns_focus(current_screen):
		_focus_screen(current_screen)


func _has_gamepad() -> bool:
	var pad: Node = get_node_or_null("/root/GamepadInput")
	return pad != null and pad.has_gamepad()


func _on_gamepad_presence_changed(has_gamepad: bool) -> void:
	if current_screen == null:
		return
	_set_screen_focusable(current_screen, true)
	if has_gamepad:
		_focus_screen(current_screen)
	elif _owns_focus(current_screen):
		get_viewport().gui_release_focus()


func _owns_focus(screen: CanvasLayer) -> bool:
	var focused: Control = get_viewport().gui_get_focus_owner()
	return focused != null and screen.is_ancestor_of(focused)


func _focus_screen(screen: CanvasLayer) -> void:
	if screen != current_screen or _is_run_live() or not _has_gamepad():
		return
	var target: BaseButton = _last_focus.get(screen) as BaseButton
	if not _can_focus(target, screen):
		target = null
		for default_name: String in DEFAULT_FOCUS.get(String(screen.name), []):
			var candidate: BaseButton = screen.find_child(default_name, true, false) as BaseButton
			if _can_focus(candidate, screen):
				target = candidate
				break
	if not _can_focus(target, screen):
		target = null
		for button: BaseButton in _screen_buttons(screen):
			if _can_focus(button, screen):
				target = button
				break
	if target:
		target.grab_focus()


func _on_gui_focus_changed(node: Control) -> void:
	if current_screen and node is BaseButton and current_screen.is_ancestor_of(node):
		_last_focus[current_screen] = node


func _input(event: InputEvent) -> void:
	if current_screen == null or _is_run_live():
		return
	if not (event.is_action("ui_accept") or _is_menu_back(event, false)):
		return
	if is_entering_gameplay or Time.get_ticks_msec() < _menu_input_unlock_ms:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if current_screen == null or _is_run_live() or not _is_menu_back(event, true):
		return
	if not BACK_SCREENS.has(String(current_screen.name)):
		return
	var back: BaseButton = current_screen.find_child(BACK_BUTTON_NAME, true, false) as BaseButton
	if not _can_focus(back, current_screen):
		return
	get_viewport().set_input_as_handled()
	back.pressed.emit()


func _is_menu_back(event: InputEvent, pressed_only: bool) -> bool:
	if not InputMap.has_action(MENU_BACK_ACTION):
		return false
	if pressed_only:
		return event.is_action_pressed(MENU_BACK_ACTION)
	return event.is_action(MENU_BACK_ACTION)


func _build_focus_frames() -> void:
	for screen_name: String in DEFAULT_FOCUS:
		var screen: CanvasLayer = get_node_or_null(screen_name) as CanvasLayer
		if screen == null:
			continue
		var frame = FOCUS_FRAME.new()
		frame.scope = screen
		frame.enabled = false
		screen.add_child(frame)
		_focus_frames[screen] = frame


func _process(_delta: float) -> void:
	var is_live: bool = _is_run_live()
	if is_live:
		for screen: CanvasLayer in _focus_frames:
			if _owns_focus(screen):
				get_viewport().gui_release_focus()
				break
	for screen: CanvasLayer in _focus_frames:
		_focus_frames[screen].enabled = screen == current_screen and not is_live


func _build_map_options() -> void:
	var column: VBoxContainer = get_node_or_null(MAP_OPTIONS_PATH) as VBoxContainer
	if column == null or not show_map_options:
		return
	MAP_SETTINGS.ensure_loaded()
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "MapOptions"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	_map_mode_button = _make_option_button("MapMode")
	_random_seed_button = _make_option_button("RandomSeed")
	var field = SEED_FIELD.new()
	_style_option_button(field, "SeedField")
	field.digits = MAP_SETTINGS.SEED_DIGITS
	field.seed_committed.connect(func(value: int) -> void:
		_materialize_map_mode()
		MAP_SETTINGS.set_fixed_seed(value)
		_refresh_map_options())
	_seed_field = field
	for button: Button in [_map_mode_button, _random_seed_button, _seed_field]:
		box.add_child(button)
	column.add_child(box)
	var back_row: Node = column.get_node_or_null("Buttons2")
	if back_row:
		column.move_child(box, back_row.get_index())
	_refresh_map_options()


func _make_option_button(button_name: String) -> Button:
	var button: Button = Button.new()
	_style_option_button(button, button_name)
	return button


func _style_option_button(button: Button, button_name: String) -> void:
	button.name = button_name
	button.add_to_group("buttons")
	button.custom_minimum_size = Vector2(300, 48)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_override("font", TITLE_FONT)
	button.add_theme_font_size_override("font_size", MAP_OPTION_FONT_SIZE)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(color_name, TITLE_ORANGE)
	button.add_theme_color_override("font_disabled_color", Color(TITLE_ORANGE, 0.45))
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0.06, 0.05, 0.13, 0.96)
	normal.border_color = TITLE_ORANGE
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(5)
	normal.set_content_margin_all(8)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.12, 0.09, 0.22, 0.96)
	var dimmed: StyleBoxFlat = normal.duplicate()
	dimmed.border_color = Color(TITLE_ORANGE, 0.45)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("hover_pressed", hover)
	button.add_theme_stylebox_override("disabled", dimmed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _effective_procedural() -> bool:
	MAP_SETTINGS.ensure_loaded()
	if MAP_SETTINGS.mode != MAP_SETTINGS.Mode.SCENE:
		return MAP_SETTINGS.mode == MAP_SETTINGS.Mode.PROCEDURAL
	var grid: Node = player.grid_map if player and "grid_map" in player else null
	return grid != null and "use_procedural" in grid and grid.use_procedural


func _materialize_map_mode() -> void:
	if MAP_SETTINGS.mode == MAP_SETTINGS.Mode.SCENE:
		var procedural: bool = _effective_procedural()
		MAP_SETTINGS.set_mode(MAP_SETTINGS.Mode.PROCEDURAL if procedural else MAP_SETTINGS.Mode.MANUAL)


func _refresh_map_options() -> void:
	if not is_instance_valid(_map_mode_button):
		return
	var procedural: bool = _effective_procedural()
	_map_mode_button.text = "Mapas: Procedurais" if procedural else "Mapas: Manuais"
	_random_seed_button.visible = procedural
	_seed_field.visible = procedural
	_random_seed_button.text = "Seed aleatoria: Sim" if MAP_SETTINGS.random_seed else "Seed aleatoria: Nao"
	_seed_field.set_value(MAP_SETTINGS.fixed_seed)
	var disabled_text: String = "Seed: aleatoria"
	if MAP_SETTINGS.last_seed >= 0:
		disabled_text = "Seed: aleatoria (ultima %0*d)" % [MAP_SETTINGS.SEED_DIGITS, MAP_SETTINGS.last_seed]
	_seed_field.set_field_disabled(MAP_SETTINGS.random_seed, disabled_text)
