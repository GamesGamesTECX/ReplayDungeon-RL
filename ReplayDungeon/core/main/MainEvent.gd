extends "res://core/main/Main.gd"


signal run_started(run_mode: int)
signal attempt_started(attempt_number: int)
signal restart_pending(seconds: float)
signal countdown_tick(seconds_left: int)
signal run_ended(reason: String)
signal section_skipped(section: String, seq_index: int, lap: int, deaths: int)

enum Mode { NONE, LOGGED, FREE, AGENT, SHOWCASE }
enum Phase { IDLE, STARTING, COUNTDOWN, RUNNING, ENDED }

const RESTART_DELAY_FRAMES: int = 90
const COUNTDOWN_SECONDS: int = 3
const PHYSICS_HZ: int = 60
const EVENT_MAX_FPS: int = 60
const WINDOW_TITLE: String = "ReplayDungeon — Evento"
const AGENT_RUN_GAP_FRAMES: int = 120
const FREE_REPLAY_REASON: String = "game_over"

@export var event_sequence: Array[String] = []
@export var run_seconds: int = 300
@export var max_deaths_per_section: int = 3

var mode: Mode = Mode.NONE
var phase: Phase = Phase.IDLE
var attempt: int = 0
var agent_runs_left: int = 0
var _deaths_by_index: Dictionary = {}
var _is_sound_muted: bool = false
var _sound_setting: bool = false

@onready var player: Player = $Player
@onready var screens: Node = $ScreensManager
@onready var hud: CanvasLayer = $HUD
@onready var game_music: AudioStreamPlayer = $GameMusic
@onready var controller: AgentRLController = $Player/AIController3D
@onready var driver: Node = $AgentDriver


func _enter_tree() -> void:
	if not FileAccess.file_exists(Settings.settings_file):
		Settings.enable_sound = true
		Settings.enable_music = true
	Settings.button_style = Settings.ButtonStyle.CROSS


func _ready() -> void:
	super._ready()
	setup_human_presentation()
	_setup_event_window()
	_read_command_line()
	_apply_mode()
	if agent_runs_left > 0:
		start_run.call_deferred(Mode.AGENT)


func start_run(new_mode: Mode) -> void:
	if phase == Phase.STARTING or phase == Phase.COUNTDOWN:
		return
	mode = new_mode
	attempt = 0
	_reset_checkpoint()
	_apply_mode()
	if mode == Mode.FREE:
		phase = Phase.RUNNING
		screens.start_game()
		return
	phase = Phase.STARTING
	_request_episode_boundary()


func start_showcase() -> void:
	if phase != Phase.IDLE:
		return
	mode = Mode.SHOWCASE
	attempt = 0
	_apply_mode()
	phase = Phase.STARTING
	_request_episode_boundary()


func end_run(reason: String) -> void:
	if phase == Phase.IDLE or phase == Phase.ENDED:
		return
	phase = Phase.ENDED
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	controller.process_mode = Node.PROCESS_MODE_DISABLED
	player.is_game_started = false
	player.cancel_pending_move()
	run_ended.emit(reason)
	if mode == Mode.AGENT and agent_runs_left > 0:
		_continue_agent_runs()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		end_run("closed")


func return_to_title() -> void:
	if phase != Phase.IDLE and phase != Phase.ENDED:
		end_run("aborted")
	mode = Mode.NONE
	phase = Phase.IDLE
	_apply_mode()
	hud.hide()
	player.player_light_off()
	$CameraFrontal.SwitchToOriginalPos()
	screens.go_to_title()


func reset_to_title_state() -> void:
	if phase == Phase.STARTING or phase == Phase.COUNTDOWN:
		return
	if phase == Phase.RUNNING and mode != Mode.FREE:
		return
	if phase == Phase.RUNNING:
		end_run("title")
	mode = Mode.NONE
	phase = Phase.IDLE
	_apply_mode()


func is_run_live() -> bool:
	return phase == Phase.RUNNING and (mode == Mode.LOGGED or mode == Mode.AGENT)


func is_free_run_live() -> bool:
	return phase == Phase.RUNNING and mode == Mode.FREE and screens.current_screen == null


func reset_for_agent() -> void:
	if mode == Mode.NONE:
		mode = Mode.FREE
		phase = Phase.RUNNING
		attempt = 0
		_apply_mode()
	if mode == Mode.FREE:
		_close_free_run()
		await super.reset_for_agent()
		_open_free_run()
		return
	if mode == Mode.SHOWCASE:
		await _reset_showcase()
		return
	match phase:
		Phase.STARTING:
			await super.reset_for_agent()
			await _count_down_and_go()
		Phase.RUNNING:
			await _restart_after_death()


func _request_episode_boundary() -> void:
	controller.done = false
	controller.needs_reset = true
	controller.is_end_signaled = true


func _count_down_and_go() -> void:
	screens.show_gameplay()
	player.is_game_started = false
	phase = Phase.COUNTDOWN
	for seconds_left: int in range(COUNTDOWN_SECONDS, 0, -1):
		countdown_tick.emit(seconds_left)
		await _wait_physics_frames(PHYSICS_HZ)
		if phase != Phase.COUNTDOWN:
			return
	countdown_tick.emit(0)
	phase = Phase.RUNNING
	attempt = 1
	player.is_game_started = true
	if mode == Mode.AGENT:
		driver.process_mode = Node.PROCESS_MODE_INHERIT
	run_started.emit(mode)
	attempt_started.emit(attempt)


func _restart_after_death() -> void:
	_move_checkpoint()
	restart_pending.emit(float(RESTART_DELAY_FRAMES) / PHYSICS_HZ)
	await _wait_physics_frames(RESTART_DELAY_FRAMES)
	if phase != Phase.RUNNING:
		return
	await super.reset_for_agent()
	if phase != Phase.RUNNING:
		return
	attempt += 1
	hud.show()
	attempt_started.emit(attempt)


func _close_free_run() -> void:
	if mode != Mode.FREE or phase != Phase.RUNNING or attempt == 0:
		return
	run_ended.emit(FREE_REPLAY_REASON)
	attempt = 0


func _open_free_run() -> void:
	if mode != Mode.FREE or phase != Phase.RUNNING:
		return
	attempt = 1
	run_started.emit(mode)
	attempt_started.emit(attempt)


func _reset_checkpoint() -> void:
	map.sequence_start = 0
	_deaths_by_index.clear()


func _move_checkpoint() -> void:
	var sequence: Array[String] = map.fixed_sequence
	var where: Vector2i = map.get_sequence_position(player.position.z)
	if sequence.is_empty() or where.x < 0:
		return
	var index: int = where.y * sequence.size() + where.x
	var deaths: int = int(_deaths_by_index.get(index, 0)) + 1
	_deaths_by_index[index] = deaths
	map.sequence_start = index
	if max_deaths_per_section <= 0 or deaths < max_deaths_per_section:
		return
	map.sequence_start = index + 1
	section_skipped.emit(sequence[where.x], where.x, where.y, deaths)


func _reset_showcase() -> void:
	await super.reset_for_agent()
	if mode != Mode.SHOWCASE:
		_undo_late_rebuild()
		return
	if phase == Phase.STARTING:
		phase = Phase.RUNNING
		screens.show_gameplay()
	hud.show()
	driver.process_mode = Node.PROCESS_MODE_INHERIT


func _undo_late_rebuild() -> void:
	clear_world()
	player.visible = false
	player.player_light_off()


func _continue_agent_runs() -> void:
	agent_runs_left -= 1
	await _wait_physics_frames(AGENT_RUN_GAP_FRAMES)
	if agent_runs_left > 0:
		phase = Phase.IDLE
		start_run(Mode.AGENT)
	else:
		get_tree().quit()


func _stop_music() -> void:
	if phase == Phase.RUNNING and mode != Mode.FREE:
		return
	super._stop_music()


func _apply_mode() -> void:
	var is_logged: bool = mode == Mode.LOGGED or mode == Mode.AGENT
	var is_free: bool = mode == Mode.NONE or mode == Mode.FREE
	var is_agent_playing: bool = mode == Mode.AGENT or mode == Mode.SHOWCASE
	var sequence: Array[String] = []
	if is_logged:
		sequence = event_sequence.duplicate()
	map.fixed_sequence = sequence
	screens.is_game_over_enabled = is_free
	controller.process_mode = Node.PROCESS_MODE_DISABLED if is_free else Node.PROCESS_MODE_INHERIT
	driver.process_mode = Node.PROCESS_MODE_DISABLED
	player.input_component.set_process_unhandled_input(not is_agent_playing)
	_mute_game_sound(mode == Mode.SHOWCASE)
	if mode != Mode.NONE:
		Settings.is_progress_locked = mode == Mode.SHOWCASE


func _mute_game_sound(is_muted: bool) -> void:
	if is_muted == _is_sound_muted:
		return
	if is_muted:
		_sound_setting = Settings.enable_sound
		Settings.enable_sound = false
	else:
		Settings.enable_sound = _sound_setting
	_is_sound_muted = is_muted


func _setup_event_window() -> void:
	Engine.max_fps = EVENT_MAX_FPS
	if not OS.has_feature("template"):
		return
	get_window().title = WINDOW_TITLE


func _read_command_line() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args() + OS.get_cmdline_args()
	for arg: String in args:
		if arg.begins_with("--agent-runs="):
			agent_runs_left = maxi(arg.get_slice("=", 1).to_int(), 0)
		elif arg.begins_with("--run-seconds="):
			run_seconds = maxi(arg.get_slice("=", 1).to_int(), 1)
		elif arg.begins_with("--sequence="):
			event_sequence = _read_sequence_file(arg.trim_prefix("--sequence="))
		elif arg.begins_with("--max-deaths="):
			max_deaths_per_section = arg.trim_prefix("--max-deaths=").to_int()


func _read_sequence_file(path: String) -> Array[String]:
	var names: Array[String] = []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("MainEvent: cannot read the section list '%s'" % path)
		return names
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line != "":
			names.append(line)
	return names


func _wait_physics_frames(frames: int) -> void:
	for i: int in range(frames):
		await get_tree().physics_frame
