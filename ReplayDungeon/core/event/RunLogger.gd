extends Node


const LOG_PATHS := preload("res://core/event/EventLogPaths.gd")
const SAMPLE_EVERY_FRAMES: int = 24
const MODE_LOGGED: int = 1
const MODE_FREE: int = 2
const MODE_AGENT: int = 3
const MODE_NAMES: Dictionary = {MODE_LOGGED: "logged", MODE_FREE: "free", MODE_AGENT: "agent"}
const ID_PREFIXES: Dictionary = {MODE_LOGGED: "p_", MODE_FREE: "free_", MODE_AGENT: "agent_"}
const STATE_MOVING: int = 1
const STATE_FALLING: int = 2
const STATE_DEAD: int = 3
const STATE_NAMES: Array[String] = ["IDLE", "MOVING", "FALLING", "DEAD", "WAITING"]
const KEY_ACTIONS: Array[String] = ["up", "down", "left", "right", "ability"]
const RUN_FIELDS: Array[String] = ["frame", "t", "attempt", "lap", "seq_index", "pos_x", "pos_z", "state", "input"]
const INFO_FIELDS: Array[String] = ["map_name", "section_id", "died", "death_cause", "death_source", "trauma",
	"coins", "pickups", "chests_opened", "completed", "distance", "pushed_depth", "ability_uses", "ability_useful",
	"ability_charge", "ability_wave", "hazard", "spike_dt", "can_move", "web", "prev_action", "step_penalty",
	"step_target", "web_arrow"]
const STEP_FIELDS: Array[String] = ["frame_start", "t_start", "frame_end", "t_end", "attempt", "lap", "seq_index",
	"section", "from_x", "from_z", "to_x", "to_z", "depth", "pushed_by", "hazard_before", "target_before",
	"spike_dt_to"]
const COUNTER_EVENTS: Dictionary = {"pickups": "pickup", "chests_opened": "chest", "ability_uses": "ability_used"}

@export var log_root: String = ""
@export var build_id: String = "evento-2026-10-19"

var participant_id: String = ""
var profile: Dictionary = {}
var has_consented: bool = false
var run_dir: String = ""
var is_logging: bool = false

var _samples: FileAccess = null
var _events: FileAccess = null
var _steps: FileAccess = null
var _session: Dictionary = {}
var _inputs: Array[String] = []
var _section_key: String = ""
var _is_attempt_open: bool = false
var _last_sample_frame: int = -1
var _was_in_web: bool = false
var _last_counters: Dictionary = {}
var _totals: Dictionary = {}
var _is_wave_unclaimed: bool = false
var _useful_this_attempt: int = 0
var _push_by: String = ""
var _push_time: float = 0.0
var _step_frame: int = -1
var _step_time: float = 0.0
var _step_from: Vector2i = Vector2i.ZERO
var _step_vision: Array[float] = []

@onready var main: Node = get_parent()
@onready var clock: Node = main.get_node("RunController")
@onready var player: Player = main.get_node("Player")
@onready var grid: Node = main.get_node("GridMap")
@onready var controller: AgentRLController = main.get_node("Player/AIController3D")
@onready var driver: AgentDriver = main.get_node("AgentDriver")


func _ready() -> void:
	main.run_started.connect(_on_run_started)
	main.attempt_started.connect(_on_attempt_started)
	main.run_ended.connect(_on_run_ended)
	main.section_skipped.connect(_on_section_skipped)
	player.state_changed.connect(_on_player_state_changed)
	player.player_moved.connect(_on_player_moved)
	driver.decided.connect(_on_agent_decided)


func _physics_process(_delta: float) -> void:
	if not is_logging:
		return
	if _is_attempt_open:
		_track_section()
		_track_counters()
		_track_web()
	if clock.frames_elapsed == _last_sample_frame:
		return
	if clock.frames_elapsed > 0 and clock.frames_elapsed % SAMPLE_EVERY_FRAMES == 0:
		_write_sample()


func _input(event: InputEvent) -> void:
	if not is_logging or main.mode == MODE_AGENT:
		return
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	_write_event("key", {"key": OS.get_keycode_string(key.physical_keycode)})
	for action: String in KEY_ACTIONS:
		if key.is_action_pressed(action):
			_inputs.append(action.to_upper())


static func new_anonymous_id(prefix: String) -> String:
	return prefix + Crypto.new().generate_random_bytes(5).hex_encode()


func get_totals() -> Dictionary:
	return _totals


func run_dir_absolute() -> String:
	return ProjectSettings.globalize_path(run_dir) if run_dir != "" else ""


func _on_run_started(run_mode: int) -> void:
	if not MODE_NAMES.has(run_mode):
		return
	if participant_id == "":
		participant_id = new_anonymous_id(ID_PREFIXES[run_mode])
	run_dir = _open_run_dir(run_mode)
	if run_dir == "":
		push_error("RunLogger: no writable folder for the event log; this run is NOT logged")
		return
	_samples = FileAccess.open(run_dir.path_join(LOG_PATHS.SAMPLES_FILE), FileAccess.WRITE)
	_events = FileAccess.open(run_dir.path_join(LOG_PATHS.EVENTS_FILE), FileAccess.WRITE)
	_steps = FileAccess.open(run_dir.path_join(LOG_PATHS.STEPS_FILE), FileAccess.WRITE)
	_samples.store_line(",".join(PackedStringArray(RUN_FIELDS + INFO_FIELDS)))
	_samples.flush()
	_steps.store_line(",".join(PackedStringArray(STEP_FIELDS)))
	_steps.flush()
	_totals = {"attempts": 0, "deaths": {}, "pickups": 0, "chests_opened": 0, "ability_uses": 0,
		"ability_useful": 0, "ability_useful_controller": 0, "max_distance": 0, "max_lap": 0, "section_exits": 0,
		"sections_skipped": 0}
	_session = _new_session(run_mode)
	_write_session()
	_last_sample_frame = -1
	is_logging = true
	_write_event("run_start", {"mode": _session["mode"], "run_seconds": _session["run_seconds"]})


func _on_attempt_started(attempt_number: int) -> void:
	if not is_logging:
		return
	_section_key = ""
	_last_counters = {}
	_was_in_web = false
	_is_wave_unclaimed = false
	_useful_this_attempt = 0
	_push_by = ""
	_step_frame = -1
	_is_attempt_open = true
	_totals["attempts"] = attempt_number
	_write_event("attempt_start", {})


func _on_section_skipped(section: String, seq_index: int, lap: int, deaths: int) -> void:
	if not is_logging:
		return
	_totals["sections_skipped"] = int(_totals["sections_skipped"]) + 1
	_write_event("section_skipped", {"section": section, "seq_index": seq_index, "lap": lap, "deaths": deaths})


func _on_run_ended(reason: String) -> void:
	if not is_logging:
		return
	_write_sample()
	_write_event("run_end", {"reason": reason})
	is_logging = false
	_is_attempt_open = false
	_session["ended_at"] = Time.get_datetime_string_from_system(false, true)
	_session["end_reason"] = reason
	_session["frames"] = clock.frames_elapsed
	_session["seconds_played"] = clock.seconds_elapsed()
	_session["totals"] = _totals
	_session["status"] = "ended"
	_write_session()
	_samples.close()
	_events.close()
	_steps.close()
	participant_id = ""
	profile = {}
	has_consented = false


func _on_player_state_changed(new_state: int) -> void:
	if not is_logging or not _is_attempt_open:
		return
	if new_state == STATE_MOVING:
		_note_push()
		_begin_step()
	elif new_state == STATE_FALLING or new_state == STATE_DEAD:
		_write_death()


func _note_push() -> void:
	_push_by = player.push_source
	if _push_by != "":
		_push_time = clock.seconds_elapsed()


func _write_death() -> void:
	_is_attempt_open = false
	var cause: String = String(controller.get_info()["death_cause"])
	_totals["deaths"][cause] = int(_totals["deaths"].get(cause, 0)) + 1
	var fields: Dictionary = _where()
	fields.merge({"cause": cause, "source": player.death_source, "depth": player.distance,
		"trauma": snappedf(player.trauma_value, 0.0001), "state": STATE_NAMES[player.current_state],
		"pos_x": snappedf(player.position.x, 0.001), "pos_z": snappedf(player.position.z, 0.001),
		"hazard": _vision_around(), "pushed_by": _push_by,
		"seconds_since_push": snappedf(clock.seconds_elapsed() - _push_time, 0.001) if _push_by != "" else -1.0})
	_write_event("death", fields)


func _on_agent_decided(action: int) -> void:
	if is_logging:
		_inputs.append(AgentRLController.ACTION_NAMES[action] if action < AgentRLController.ACTION_COUNT else "?")


func _track_section() -> void:
	var where: Dictionary = _where()
	var key: String = "%s|%d|%d" % [where["section"], where["seq_index"], where["lap"]]
	if key == _section_key:
		return
	if _section_key != "":
		_totals["section_exits"] += 1
		_write_event("section_exit", {"from": _section_key, "to": key})
	_section_key = key
	_totals["max_lap"] = maxi(int(_totals["max_lap"]), int(where["lap"]))
	_write_event("section_enter", where)


func _track_counters() -> void:
	var now: Dictionary = {"pickups": player.pickups, "chests_opened": player.chests_opened,
		"ability_uses": player.ability_uses, "ability_useful_controller": controller.ability_useful_uses}
	for counter: String in now:
		var gained: int = int(now[counter]) - int(_last_counters.get(counter, 0))
		if gained <= 0:
			continue
		_totals[counter] = int(_totals[counter]) + gained
		if counter == "ability_uses":
			_is_wave_unclaimed = true
		if not COUNTER_EVENTS.has(counter):
			continue
		var fields: Dictionary = _where()
		fields.merge({counter: now[counter], "coins": player.coins})
		_write_event(COUNTER_EVENTS[counter], fields)
	_last_counters = now
	_totals["max_distance"] = maxi(int(_totals["max_distance"]), player.distance)


func _on_player_moved(_direction: Vector2) -> void:
	if not is_logging:
		return
	_write_step()
	if _is_attempt_open:
		_claim_wave()


func _begin_step() -> void:
	_step_frame = clock.frames_elapsed
	_step_time = clock.seconds_elapsed()
	_step_from = _cell_of(player.position)
	_step_vision = _full_vision()


func _claim_wave() -> void:
	if not _is_wave_unclaimed:
		return
	if not grid.get_suppressed_cells().has(_cell_of(player.position)):
		return
	_is_wave_unclaimed = false
	_useful_this_attempt += 1
	_totals["ability_useful"] = int(_totals["ability_useful"]) + 1
	var fields: Dictionary = _where()
	fields.merge({"ability_useful": _useful_this_attempt})
	_write_event("ability_useful", fields)


func _track_web() -> void:
	var is_in_web: bool = is_instance_valid(player.active_web_puzzle)
	if is_in_web == _was_in_web:
		return
	_was_in_web = is_in_web
	_write_event("web_start" if is_in_web else "web_end", _where())


func _where() -> Dictionary:
	var position: Vector2i = grid.get_sequence_position(player.position.z)
	return {"section": grid.get_current_map_name(player.position.z), "seq_index": position.x, "lap": position.y}


func _vision_around() -> Array[float]:
	return _probe(_full_vision())


func _probe(vision: Array[float]) -> Array[float]:
	var probe: Array[float] = []
	for index: int in AgentRLController.PROBE_VISION_INDEX:
		probe.append(vision[index])
	return probe


func _full_vision() -> Array[float]:
	return grid.get_agent_vision(player.position, AgentRLController.VISION_LATERAL,
		AgentRLController.VISION_FORWARD, AgentRLController.VISION_BEHIND)


func _value_before_step(to: Vector2i) -> Variant:
	var dx: int = to.x - _step_from.x
	var dz: int = to.y - _step_from.y
	if absi(dx) > AgentRLController.VISION_LATERAL or dz < -AgentRLController.VISION_FORWARD \
			or dz > AgentRLController.VISION_BEHIND:
		return null
	return _step_vision[(dz + AgentRLController.VISION_FORWARD) * AgentRLController.VISION_WIDTH
		+ dx + AgentRLController.VISION_LATERAL]


func _cell_of(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x), floori(position.z))


func _write_sample() -> void:
	_last_sample_frame = clock.frames_elapsed
	var info: Dictionary = controller.get_info()
	info["hazard"] = _vision_around()
	info["ability_useful"] = _useful_this_attempt
	var position: Vector2i = grid.get_sequence_position(player.position.z)
	var row: Array[String] = [str(clock.frames_elapsed), "%.3f" % clock.seconds_elapsed(), str(main.attempt),
		str(position.y), str(position.x), "%.3f" % player.position.x, "%.3f" % player.position.z,
		STATE_NAMES[player.current_state], "|".join(PackedStringArray(_inputs)) if not _inputs.is_empty() else "NONE"]
	_inputs.clear()
	for field: String in INFO_FIELDS:
		row.append(_csv_value(info.get(field, "")))
	_samples.store_line(",".join(PackedStringArray(row)))
	_samples.flush()


func _write_step() -> void:
	if _step_frame < 0:
		return
	var to: Vector2i = _cell_of(player.position)
	var where: Dictionary = _where()
	var target: Variant = _value_before_step(to)
	var landing: Array[Vector2i] = [to]
	var spike: float = grid.get_spike_phases(landing)[0]
	var row: Array[String] = [str(_step_frame), "%.3f" % _step_time, str(clock.frames_elapsed),
		"%.3f" % clock.seconds_elapsed(), str(main.attempt), str(where["lap"]), str(where["seq_index"]),
		_csv_value(where["section"]), str(_step_from.x), str(_step_from.y), str(to.x), str(to.y),
		str(player.distance), _push_by, _csv_value(_probe(_step_vision)),
		"" if target == null else "%.4f" % float(target), "%.4f" % spike]
	_steps.store_line(",".join(PackedStringArray(row)))
	_steps.flush()
	_step_frame = -1


func _write_event(kind: String, fields: Dictionary) -> void:
	var record: Dictionary = {"event": kind, "frame": clock.frames_elapsed,
		"t": snappedf(clock.seconds_elapsed(), 0.001), "attempt": main.attempt}
	record.merge(fields)
	_events.store_line(JSON.stringify(record))
	_events.flush()


func _write_session() -> void:
	var file: FileAccess = FileAccess.open(run_dir.path_join(LOG_PATHS.SESSION_FILE), FileAccess.WRITE)
	file.store_string(JSON.stringify(_session, "  "))
	file.close()


func _new_session(run_mode: int) -> Dictionary:
	var is_free: bool = run_mode == MODE_FREE
	var sequence: Array[String] = []
	if not is_free:
		sequence = main.event_sequence
	var session: Dictionary = {
		"build_id": build_id,
		"session_id": participant_id,
		"mode": MODE_NAMES[run_mode],
		"status": "running",
		"started_at": Time.get_datetime_string_from_system(false, true),
		"consent": has_consented,
		"profile": profile,
		"event_sequence": sequence,
		"max_deaths_per_section": 0 if is_free else main.max_deaths_per_section,
		"run_seconds": 0 if is_free else main.run_seconds,
		"procedural": grid.use_procedural,
		"procedural_seed": grid.procedural_seed,
		"physics_hz": Engine.physics_ticks_per_second,
		"sample_every_frames": SAMPLE_EVERY_FRAMES,
		"items_per_section": _items_per_section(sequence),
		"log_dir": run_dir_absolute(),
	}
	if run_mode == MODE_AGENT:
		session["policy_weights"] = driver.weights_path
		session["policy_weights_sha256"] = FileAccess.get_sha256(driver.weights_path)
	return session


func _items_per_section(names: Array[String]) -> Dictionary:
	var catalog: Dictionary = {}
	for section: String in names:
		if catalog.has(section):
			continue
		var read: Dictionary = MapReader.read_cells(grid.maps_scene, section, 0, grid.mesh_library)
		var coins: int = 0
		var chests: int = 0
		for cell: Array in read["cell_data"]["cells"].values():
			if cell[1] == MeshIds.COIN_MESH:
				coins += 1
			elif cell[1] == MeshIds.CHEST_MESH:
				chests += 1
		read["scene_root"].queue_free()
		catalog[section] = {"coins": coins, "chests": chests}
	return catalog


func _open_run_dir(run_mode: int) -> String:
	var root_dir: String = log_root if log_root != "" else LOG_PATHS.root()
	if root_dir == "":
		return ""
	var stamp: String = Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var path: String = LOG_PATHS.run_folder(root_dir, run_mode).path_join("%s_%s" % [stamp, participant_id])
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		return ""
	return path


func _csv_value(value: Variant) -> String:
	var text: String = ""
	match typeof(value):
		TYPE_FLOAT:
			text = "%.4f" % value
		TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			var parts: PackedStringArray = []
			for item: Variant in value:
				parts.append("%.4f" % item if typeof(item) == TYPE_FLOAT else str(item))
			text = ";".join(parts)
		_:
			text = str(value)
	if text.contains(",") or text.contains("\""):
		text = "\"" + text.replace("\"", "\"\"") + "\""
	return text
