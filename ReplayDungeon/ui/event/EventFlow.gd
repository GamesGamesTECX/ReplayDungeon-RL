extends CanvasLayer


enum Screen { NONE, TITLE, CONSENT, PROFILE, TUTORIAL, RUN, QUIT_CONFIRM, END, SHOWCASE }

const GOLD: Color = Color(1, 0.682353, 0.258824, 1)
const INK: Color = Color(0.96, 0.93, 0.86, 1)
const SHADE: Color = Color(0, 0, 0, 0.9)
const TITLE_FONT: FontFile = preload("res://assets/fonts/DungeonFont.ttf")
const BUTTON_JUICE: Script = preload("res://ui/ButtonJuice.gd")
const BODY_FONT: FontFile = preload("res://assets/fonts/m6x11.ttf")
const EVENT_THEME: Theme = preload("res://ui/event/event_theme.tres")
const CONSENT_PATH: String = "res://ui/event/texts/termo_consentimento.txt"
const PROFILE_PATH: String = "res://ui/event/texts/perfil.json"
const TUTORIAL_PATH: String = "res://ui/event/texts/tutorial.txt"
const GO_SECONDS: float = 0.7
const MODE_LOGGED: int = 1
const MODE_FREE: int = 2
const MODE_AGENT: int = 3
const PHASE_IDLE: int = 0
const SHOWCASE_PROMPT: String = "Aperte qualquer tecla para jogar"
const SHOWCASE_HIDDEN_HUD: Array[String] = ["MarginContainerButtons", "MarginContainer/Power"]
const PROMPT_BLINK_SECONDS: float = 0.6

const FOCUS_FRAME: Script = preload("res://ui/FocusFrame.gd")
const MENU_BACK_ACTION: StringName = &"menu_back"
const PAGE_FOCUS: Dictionary = {
	Screen.TUTORIAL:		"tut_proximo",
	Screen.QUIT_CONFIRM:	"sair_nao",
	Screen.END:				"proximo",
}
const PAGE_INPUT_GRACE_MS: int = 250
const CONSENT_SCROLL_FRACTION: float = 0.6

@export var idle_title_seconds: float = 10.0
@export var idle_menu_seconds: float = 45.0

var screen: Screen = Screen.NONE
var profile_answers: Dictionary = {}
var tutorial_slides: Array[Dictionary] = []
var tutorial_index: int = 0
var tutorial_exit: String = "title"

var _pages: Dictionary = {}
var _countdown_label: Label = null
var _restart_band: Control = null
var _clock_label: Label = null
var _profile_continue: Button = null
var _slide_title: Label = null
var _slide_image: TextureRect = null
var _slide_text: Label = null
var _slide_counter: Label = null
var _slide_next: Button = null
var _end_title: Label = null
var _end_summary: Label = null
var _end_path: Label = null
var _showcase_prompt: Label = null
var _idle_seconds: float = 0.0
var _wake_frame: int = -1
var _consent_text: RichTextLabel = null
var _focus_frame: Panel = null
var _page_unlock_ms: int = 0

@onready var main: Node = get_parent()
@onready var screens: Node = main.get_node("ScreensManager")
@onready var hud: CanvasLayer = main.get_node("HUD")
@onready var logger: Node = main.get_node("RunLogger")
@onready var clock: Node = main.get_node("RunController")
@onready var _title_menu: Control = %EventTitleMenu


func _ready() -> void:
	_build_pages()
	_juice_title_menu()
	var frame = FOCUS_FRAME.new()
	frame.scope = self
	add_child(frame)
	_focus_frame = frame
	var pad: Node = get_node_or_null("/root/GamepadInput")
	if pad and pad.has_signal("gamepad_presence_changed"):
		pad.gamepad_presence_changed.connect(_on_gamepad_presence_changed)
	screens.screen_changed.connect(_on_game_screen_changed)
	main.countdown_tick.connect(_on_countdown_tick)
	main.restart_pending.connect(_on_restart_pending)
	main.attempt_started.connect(_on_attempt_started)
	main.run_started.connect(_on_run_started)
	main.run_ended.connect(_on_run_ended)
	clock.seconds_left_changed.connect(_on_seconds_left_changed)
	_show(Screen.TITLE)


func _process(delta: float) -> void:
	var limit: float = _idle_limit()
	if limit <= 0.0:
		_idle_seconds = 0.0
		return
	_idle_seconds += delta
	if _idle_seconds < limit:
		return
	if _is_title_idle():
		_start_showcase()
	else:
		_back_to_title()


func _input(event: InputEvent) -> void:
	if Engine.get_process_frames() == _wake_frame:
		get_viewport().set_input_as_handled()
		return
	if _pages.has(screen) and Time.get_ticks_msec() < _page_unlock_ms \
			and (event.is_action("ui_accept") or _is_menu_back(event, false)):
		get_viewport().set_input_as_handled()
		return
	if _page_consent_text(event):
		get_viewport().set_input_as_handled()
		_idle_seconds = 0.0
		return
	if not _is_interaction(event):
		return
	_idle_seconds = 0.0
	if screen != Screen.SHOWCASE:
		return
	get_viewport().set_input_as_handled()
	_wake_frame = Engine.get_process_frames()
	_back_to_title()


func _unhandled_input(event: InputEvent) -> void:
	if _is_menu_back(event, true):
		match screen:
			Screen.CONSENT, Screen.PROFILE, Screen.TUTORIAL:
				get_viewport().set_input_as_handled()
				_back_to_title()
			Screen.QUIT_CONFIRM:
				get_viewport().set_input_as_handled()
				_resume_from_confirm()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	match screen:
		Screen.CONSENT, Screen.PROFILE, Screen.TUTORIAL:
			_back_to_title()
		Screen.RUN:
			_on_escape_in_run()
		Screen.QUIT_CONFIRM:
			_resume_from_confirm()


func _show(target: Screen) -> void:
	var was_showcase: bool = screen == Screen.SHOWCASE
	screen = target
	_idle_seconds = 0.0
	for key: Screen in _pages:
		_pages[key].visible = key == target
	_title_menu.visible = target == Screen.TITLE
	_showcase_prompt.visible = target == Screen.SHOWCASE
	if was_showcase != (target == Screen.SHOWCASE):
		_set_showcase_hud(target == Screen.SHOWCASE)
	if target == Screen.TITLE:
		_clock_label.visible = false
		_restart_band.visible = false
		_countdown_label.visible = false
	_update_page_focus(target)


func _on_button(id: String) -> void:
	_click()
	match id:
		"participar":
			_enter_menu_screen(Screen.CONSENT)
		"so_jogar":
			_open_tutorial("free")
		"como_jogar":
			_open_tutorial("title")
		"configuracoes":
			screens.change_screen(screens.get_node("SettingsScreen"))
		"concordo":
			logger.participant_id = logger.new_anonymous_id("p_")
			logger.has_consented = true
			_reset_profile()
			_show(Screen.PROFILE)
		"nao_quero":
			_open_tutorial("free")
		"perfil_voltar":
			_show(Screen.CONSENT)
		"perfil_continuar":
			logger.profile = profile_answers.duplicate()
			_open_tutorial("logged")
		"tut_voltar":
			_show_slide(tutorial_index - 1)
		"tut_proximo":
			if tutorial_index >= tutorial_slides.size() - 1:
				_leave_tutorial()
			else:
				_show_slide(tutorial_index + 1)
		"tut_pular":
			_leave_tutorial()
		"sair_nao":
			_resume_from_confirm()
		"sair_sim":
			get_tree().paused = false
			_show(Screen.RUN)
			main.end_run("aborted")
		"proximo":
			_back_to_title()


func _enter_menu_screen(target: Screen) -> void:
	screens.change_screen(null)
	_show(target)


func _open_tutorial(exit_to: String) -> void:
	tutorial_exit = exit_to
	screens.change_screen(null)
	_show(Screen.TUTORIAL)
	_show_slide(0)


func _leave_tutorial() -> void:
	match tutorial_exit:
		"logged":
			_start_run(MODE_LOGGED)
		"free":
			_start_run(MODE_FREE)
		_:
			_back_to_title()


func _start_run(run_mode: int) -> void:
	_show(Screen.RUN)
	if run_mode == MODE_FREE:
		_forget_participant()
	main.start_run(run_mode)


func _back_to_title() -> void:
	get_tree().paused = false
	_forget_participant()
	main.return_to_title()
	_show(Screen.TITLE)


func _forget_participant() -> void:
	logger.participant_id = ""
	logger.profile = {}
	logger.has_consented = false


func _start_showcase() -> void:
	_forget_participant()
	_show(Screen.SHOWCASE)
	main.start_showcase()


func _idle_limit() -> float:
	if _is_title_idle():
		return idle_title_seconds
	match screen:
		Screen.END:
			return idle_title_seconds
		Screen.TITLE, Screen.CONSENT, Screen.PROFILE, Screen.TUTORIAL:
			return idle_menu_seconds
		Screen.RUN:
			return idle_title_seconds if screens.current_screen == screens.get_node("GameOverScreen") else 0.0
	return 0.0


func _is_title_idle() -> bool:
	return screen == Screen.TITLE and main.phase == PHASE_IDLE \
		and screens.current_screen == screens.get_node("TittleScreen")


func _is_interaction(event: InputEvent) -> bool:
	var can_press: bool = event is InputEventKey or event is InputEventMouseButton \
		or event is InputEventScreenTouch or event is InputEventJoypadButton
	return can_press and event.is_pressed() and not event.is_echo()


func _on_escape_in_run() -> void:
	if main.mode == MODE_FREE or main.mode == 0:
		_back_to_title()
		return
	if not main.is_run_live():
		return
	_show(Screen.QUIT_CONFIRM)
	get_tree().paused = true


func _resume_from_confirm() -> void:
	get_tree().paused = false
	_show(Screen.RUN)


func _on_game_screen_changed(new_screen: CanvasLayer) -> void:
	var is_title: bool = new_screen != null and new_screen == screens.get_node("TittleScreen")
	_idle_seconds = 0.0
	if is_title:
		main.reset_to_title_state()
		_show(Screen.TITLE)
	elif new_screen != null:
		_title_menu.visible = false


func _on_countdown_tick(seconds_left: int) -> void:
	if seconds_left == main.COUNTDOWN_SECONDS:
		_clock_label.text = _format_clock(main.run_seconds)
		_clock_label.visible = true
		_set_best_visible(false)
	_countdown_label.visible = true
	_countdown_label.text = str(seconds_left) if seconds_left > 0 else "VAI!"
	if seconds_left == 0:
		await get_tree().create_timer(GO_SECONDS).timeout
		_countdown_label.visible = false


func _on_run_started(_run_mode: int) -> void:
	_restart_band.visible = false
	if screen != Screen.RUN:
		_show(Screen.RUN)


func _on_restart_pending(_seconds: float) -> void:
	_restart_band.visible = true


func _on_attempt_started(_attempt_number: int) -> void:
	_restart_band.visible = false


func _on_seconds_left_changed(seconds_left: int) -> void:
	_clock_label.text = _format_clock(seconds_left)


func _on_run_ended(reason: String) -> void:
	_restart_band.visible = false
	_countdown_label.visible = false
	_clock_label.visible = false
	_set_best_visible(true)
	if main.mode != MODE_LOGGED:
		return
	_fill_end_screen(reason)
	_show(Screen.END)


func _fill_end_screen(reason: String) -> void:
	_end_title.text = "Obrigado!" if reason == "time_up" else "Sessão encerrada"
	var totals: Dictionary = logger.get_totals()
	var played: int = int(round(clock.seconds_elapsed()))
	_end_summary.text = "Tempo jogado: %s\nTentativas: %d\nMaior distância: %d m\nMoedas: %d" % [
		_format_clock(played), int(totals.get("attempts", 0)), int(totals.get("max_distance", 0)),
		int(totals.get("pickups", 0))]
	_end_path.text = "Registro salvo em:\n" + logger.run_dir_absolute()


func _build_pages() -> void:
	_pages[Screen.CONSENT] = _build_consent()
	_pages[Screen.PROFILE] = _build_profile()
	_pages[Screen.TUTORIAL] = _build_tutorial()
	_pages[Screen.QUIT_CONFIRM] = _build_quit_confirm()
	_pages[Screen.END] = _build_end()
	for key: Screen in _pages:
		add_child(_pages[key])
	_restart_band = _build_restart_band()
	add_child(_restart_band)
	_countdown_label = _make_label("", TITLE_FONT, 180, GOLD)
	_countdown_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.visible = false
	add_child(_countdown_label)
	_clock_label = _make_label("5:00", TITLE_FONT, 48, GOLD)
	_clock_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_clock_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_clock_label.offset_left = 14
	_clock_label.offset_right = 170
	_clock_label.offset_top = 10
	_clock_label.offset_bottom = 70
	_clock_label.visible = false
	add_child(_clock_label)
	_showcase_prompt = _build_showcase_prompt()
	add_child(_showcase_prompt)
	_blink(_showcase_prompt)


func _build_consent() -> Control:
	var page: Control = _page_frame("Termo de Consentimento")
	var body: VBoxContainer = page.get_meta("body")
	var text: RichTextLabel = RichTextLabel.new()
	_consent_text = text
	text.bbcode_enabled = false
	text.text = _read_text(CONSENT_PATH)
	text.custom_minimum_size = Vector2(0, 470)
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_override("normal_font", BODY_FONT)
	text.add_theme_font_size_override("normal_font_size", 20)
	text.add_theme_color_override("default_color", INK)
	body.add_child(text)
	body.add_child(_make_button("Concordo e quero participar", "concordo"))
	body.add_child(_make_button("Não quero participar", "nao_quero"))
	return page


func _build_profile() -> Control:
	var page: Control = _page_frame("Perfil")
	var body: VBoxContainer = page.get_meta("body")
	body.add_child(_make_label("Anônimo: nenhuma resposta identifica você.", BODY_FONT, 18, INK))
	var questions: Array = _read_profile_questions()
	for question: Dictionary in questions:
		body.add_child(_make_label(String(question["texto"]), BODY_FONT, 20, GOLD))
		var options: HFlowContainer = HFlowContainer.new()
		options.alignment = FlowContainer.ALIGNMENT_CENTER
		options.add_theme_constant_override("h_separation", 8)
		options.add_theme_constant_override("v_separation", 8)
		var group: ButtonGroup = ButtonGroup.new()
		for option: Variant in question["opcoes"]:
			var choice: Button = _make_button(String(option), "")
			choice.toggle_mode = true
			choice.button_group = group
			choice.custom_minimum_size = Vector2(0, 40)
			choice.add_theme_font_size_override("font_size", 18)
			choice.pressed.connect(_on_profile_choice.bind(String(question["id"]), String(option), questions.size()))
			options.add_child(choice)
		body.add_child(options)
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	_profile_continue = _make_button("Continuar", "perfil_continuar")
	_profile_continue.disabled = true
	body.add_child(_profile_continue)
	body.add_child(_make_button("Voltar", "perfil_voltar"))
	return page


func _build_tutorial() -> Control:
	tutorial_slides = _read_tutorial()
	var page: Control = _page_frame("Como jogar")
	var body: VBoxContainer = page.get_meta("body")
	_slide_title = _make_label("", TITLE_FONT, 40, GOLD)
	body.add_child(_slide_title)
	_slide_image = TextureRect.new()
	_slide_image.custom_minimum_size = Vector2(0, 260)
	_slide_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_slide_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	body.add_child(_slide_image)
	_slide_text = _make_label("", BODY_FONT, 22, INK)
	_slide_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_slide_text)
	_slide_counter = _make_label("", BODY_FONT, 18, GOLD)
	body.add_child(_slide_counter)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_make_button("Voltar", "tut_voltar"))
	_slide_next = _make_button("Próximo", "tut_proximo")
	row.add_child(_slide_next)
	for child: Node in row.get_children():
		(child as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	body.add_child(_make_button("Pular", "tut_pular"))
	return page


func _build_quit_confirm() -> Control:
	var page: Control = _page_frame("Encerrar?")
	var body: VBoxContainer = page.get_meta("body")
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	body.add_child(_make_label("Encerrar a sessão agora?\nO que você jogou até aqui fica registrado.", BODY_FONT, 22, INK))
	var spacer2: Control = Control.new()
	spacer2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer2)
	body.add_child(_make_button("Continuar jogando", "sair_nao"))
	body.add_child(_make_button("Encerrar", "sair_sim"))
	return page


func _build_end() -> Control:
	var page: Control = _page_frame("")
	var body: VBoxContainer = page.get_meta("body")
	_end_title = page.get_meta("title")
	_end_summary = _make_label("", BODY_FONT, 26, INK)
	_end_summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_end_summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_child(_end_summary)
	_end_path = _make_label("", BODY_FONT, 14, GOLD)
	body.add_child(_end_path)
	body.add_child(_make_button("Próximo participante", "proximo"))
	return page


func _build_restart_band() -> Control:
	var band: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.75)
	band.add_theme_stylebox_override("panel", style)
	band.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	band.offset_left = -240
	band.offset_right = 240
	band.offset_top = -40
	band.offset_bottom = 40
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(_make_label("Recomeçando…", BODY_FONT, 40, GOLD))
	band.visible = false
	return band


func _build_showcase_prompt() -> Label:
	var prompt: Label = _make_label(SHOWCASE_PROMPT, BODY_FONT, 38, GOLD)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	prompt.offset_top = -60
	prompt.offset_bottom = 60
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt.visible = false
	return prompt


func _blink(item: CanvasItem) -> void:
	var blink: Tween = item.create_tween().set_loops()
	blink.tween_property(item, "modulate:a", 0.25, PROMPT_BLINK_SECONDS)
	blink.tween_property(item, "modulate:a", 1.0, PROMPT_BLINK_SECONDS)


func _page_frame(title: String) -> Control:
	var root_control: Control = Control.new()
	root_control.theme = EVENT_THEME
	root_control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_control.visible = false
	var shade: ColorRect = ColorRect.new()
	shade.color = SHADE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_control.add_child(shade)
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 16
	panel.offset_top = 16
	panel.offset_right = -16
	panel.offset_bottom = -16
	root_control.add_child(panel)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	panel.add_child(body)
	var title_label: Label = _make_label(title, TITLE_FONT, 44, GOLD)
	body.add_child(title_label)
	root_control.set_meta("body", body)
	root_control.set_meta("title", title_label)
	return root_control


func _show_slide(index: int) -> void:
	if tutorial_slides.is_empty():
		_leave_tutorial()
		return
	tutorial_index = clampi(index, 0, tutorial_slides.size() - 1)
	var slide: Dictionary = tutorial_slides[tutorial_index]
	_slide_title.text = slide["title"]
	_slide_text.text = slide["text"]
	var texture: Texture2D = null
	if slide["image"] != "" and ResourceLoader.exists(slide["image"]):
		texture = load(slide["image"]) as Texture2D
	_slide_image.texture = texture
	_slide_image.visible = texture != null
	_slide_counter.text = "%d / %d" % [tutorial_index + 1, tutorial_slides.size()]
	var is_last: bool = tutorial_index == tutorial_slides.size() - 1
	_slide_next.text = ("Começar!" if tutorial_exit != "title" else "Fechar") if is_last else "Próximo"


func _on_profile_choice(question_id: String, answer: String, question_count: int) -> void:
	_click()
	profile_answers[question_id] = answer
	_profile_continue.disabled = profile_answers.size() < question_count


func _reset_profile() -> void:
	profile_answers = {}
	_profile_continue.disabled = true
	for button: Node in _pages[Screen.PROFILE].find_children("*", "Button", true, false):
		var choice: Button = button as Button
		if choice.toggle_mode:
			choice.set_pressed_no_signal(false)


func _read_tutorial() -> Array[Dictionary]:
	var slides: Array[Dictionary] = []
	for line: String in _read_text(TUTORIAL_PATH).split("\n"):
		var stripped: String = line.strip_edges()
		if stripped.begins_with("#"):
			continue
		if stripped.begins_with("=="):
			var header: PackedStringArray = stripped.trim_prefix("==").split("|")
			slides.append({"title": header[0].strip_edges(),
				"image": header[1].strip_edges() if header.size() > 1 else "", "text": ""})
		elif not slides.is_empty() and stripped != "":
			var slide: Dictionary = slides[slides.size() - 1]
			slide["text"] = (slide["text"] + "\n" + stripped).strip_edges()
	return slides


func _read_profile_questions() -> Array:
	var data: Variant = JSON.parse_string(_read_text(PROFILE_PATH))
	if data is Dictionary and data.has("perguntas"):
		return data["perguntas"]
	push_error("EventFlow: %s has no 'perguntas' list" % PROFILE_PATH)
	return []


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		push_error("EventFlow: missing text file %s" % path)
		return "[arquivo faltando: %s]" % path
	return FileAccess.get_file_as_string(path)


func _make_label(text: String, font: FontFile, size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(text: String, id: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 56)
	button.focus_mode = Control.FOCUS_NONE
	if id != "":
		button.name = id
		button.pressed.connect(_on_button.bind(id))
	BUTTON_JUICE.attach(button)
	return button


func _juice_title_menu() -> void:
	for button: Node in _title_menu.find_children("*", "BaseButton", true, false):
		BUTTON_JUICE.attach(button as BaseButton)


func _set_best_visible(is_visible: bool) -> void:
	var best: CanvasItem = hud.get("highscore_label") as CanvasItem
	if best:
		best.visible = is_visible


func _set_showcase_hud(is_showcase: bool) -> void:
	for path: String in SHOWCASE_HIDDEN_HUD:
		var item: CanvasItem = hud.get_node_or_null(path) as CanvasItem
		if item:
			item.visible = not is_showcase
	_set_best_visible(not is_showcase)


func _click() -> void:
	var click: AudioStreamPlayer = screens.get_node_or_null("Click") as AudioStreamPlayer
	if click and Settings.enable_sound:
		click.play()


func _format_clock(seconds: int) -> String:
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _update_page_focus(target: Screen) -> void:
	for key: Screen in _pages:
		_set_page_focusable(key, key == target)
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		get_viewport().gui_release_focus()
	if _pages.has(target):
		_page_unlock_ms = Time.get_ticks_msec() + PAGE_INPUT_GRACE_MS
		_focus_page.call_deferred(target)
	elif target == Screen.TITLE and screens.has_method("focus_current_screen"):
		screens.focus_current_screen.call_deferred()


func _set_page_focusable(key: Screen, focusable: bool) -> void:
	focusable = focusable and _has_gamepad()
	var mode: Control.FocusMode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	for node: Node in _pages[key].find_children("*", "BaseButton", true, false):
		(node as Control).focus_mode = mode
	if key == Screen.CONSENT and _consent_text:
		_consent_text.focus_mode = mode


func _focus_page(target: Screen) -> void:
	if screen != target or not _pages.has(target) or not _has_gamepad():
		return
	var page: Control = _pages[target]
	var control: Control = null
	match target:
		Screen.CONSENT:
			control = _consent_text
		Screen.PROFILE:
			var buttons: Array[Node] = page.find_children("*", "BaseButton", true, false)
			if not buttons.is_empty():
				control = buttons[0] as Control
		_:
			control = page.find_child(PAGE_FOCUS.get(target, ""), true, false) as Control
	if control and control.is_visible_in_tree():
		control.grab_focus()


func _page_consent_text(event: InputEvent) -> bool:
	if screen != Screen.CONSENT or _consent_text == null or not _consent_text.has_focus():
		return false
	var is_down: bool = event.is_action_pressed("ui_down", true)
	var is_up: bool = event.is_action_pressed("ui_up", true)
	if not (is_down or is_up):
		return false
	var bar: VScrollBar = _consent_text.get_v_scroll_bar()
	var last: float = maxf(bar.max_value - bar.page, 0.0)
	var step: float = maxf(bar.page * CONSENT_SCROLL_FRACTION, 1.0)
	if is_down and bar.value >= last - 1.0:
		var agree: Control = _pages[Screen.CONSENT].find_child("concordo", true, false) as Control
		if agree:
			agree.grab_focus()
	elif is_down:
		bar.value = minf(bar.value + step, last)
	else:
		bar.value = maxf(bar.value - step, 0.0)
	return true


func _has_gamepad() -> bool:
	var pad: Node = get_node_or_null("/root/GamepadInput")
	return pad != null and pad.has_gamepad()


func _on_gamepad_presence_changed(_present: bool) -> void:
	_update_page_focus(screen)


func _is_menu_back(event: InputEvent, pressed_only: bool) -> bool:
	if not InputMap.has_action(MENU_BACK_ACTION):
		return false
	if pressed_only:
		return event.is_action_pressed(MENU_BACK_ACTION)
	return event.is_action(MENU_BACK_ACTION)
