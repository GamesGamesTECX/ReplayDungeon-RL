extends Node


const LOG_PATHS := preload("res://core/event/EventLogPaths.gd")
const HEATMAP: Script = preload("HeatmapRenderer.gd")
const OPEN_FOLDER_KEY: Key = KEY_F9

const MODE_LOGGED: int = 1
const MODE_FREE: int = 2
const MODE_AGENT: int = 3
const FREE_REPLAY_REASON: String = "game_over"

const STEP_SETTLE_SECONDS: float = 0.12

const CSV_HEADER: PackedStringArray = [
	"data_hora", "modo_jogo", "participante", "tentativa", "mapa", "modo_mapa",
	"seed", "versao_gerador", "x", "z", "secao_indice", "secao_nome",
	"secao_linha", "causa", "origem", "distancia", "segundos_vivo",
]

@export var player: Player
@export var generator_version: String = "2"
@export var include_free_runs: bool = false
@export var output_dir: String = ""

var _grid: Node = null
var _sections: Array = []
var _run_counter: int = 0
var _run_started_ms: int = 0
var _run_started_unix: int = 0
var _attempt: int = 0
var _logged_this_run: bool = false

func _ready() -> void:
	if Settings.ai_training_mode:
		set_process(false)
		return
	if player == null:
		player = get_parent().get_node_or_null("Player") as Player
	if player == null:
		push_warning("[mortes] sem Player: nada sera registrado")
		return
	_grid = player.grid_map
	if _grid == null or not _grid.has_signal("map_built"):
		push_warning("[mortes] sem GridMapManager: nada sera registrado")
		return
	player.state_changed.connect(_on_player_state_changed)
	_grid.map_built.connect(_on_map_built)
	_grid.maps_cleared.connect(_on_maps_cleared)
	var main: Node = get_parent()
	if main.has_signal("attempt_started"):
		main.attempt_started.connect(_on_attempt_started)
	if main.has_signal("run_ended"):
		main.run_ended.connect(_on_run_ended)
	output_dir = _resolve_output_dir()


func _resolve_output_dir() -> String:
	var dir: String = ProjectSettings.globalize_path(output_dir) if output_dir != "" else _default_output_dir()
	DirAccess.make_dir_recursive_absolute(dir.path_join(LOG_PATHS.MAP_SHAPES_FOLDER))
	return dir


func _default_output_dir() -> String:
	var root_dir: String = LOG_PATHS.root()
	if root_dir == "":
		return ProjectSettings.globalize_path("user://").path_join(LOG_PATHS.DEATHS_FOLDER)
	return LOG_PATHS.deaths_folder(root_dir)


func _input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == OPEN_FOLDER_KEY:
		render_heatmaps()
		OS.shell_open(output_dir)


func render_heatmaps() -> PackedStringArray:
	return HEATMAP.render_all(output_dir)


func _on_run_ended(reason: String) -> void:
	if reason == FREE_REPLAY_REASON:
		return
	render_heatmaps()


func _on_maps_cleared() -> void:
	_sections.clear()
	_run_counter += 1
	_run_started_ms = Time.get_ticks_msec()
	_run_started_unix = int(Time.get_unix_time_from_system())
	_logged_this_run = false


func _on_attempt_started(attempt_number: int) -> void:
	_attempt = attempt_number
	_logged_this_run = false


func _on_map_built(map_data: Dictionary) -> void:
	var cells: Array = []
	var z_min: int = 1 << 30
	var z_max: int = -(1 << 30)
	var keys: PackedStringArray = PackedStringArray()
	for value: Array in map_data["cell_data"]["cells"].values():
		var c: Vector3 = Vector3(value[0])
		var x: int = int(c.x)
		var y: int = int(c.y)
		var z: int = int(c.z)
		var mesh: int = int(value[1])
		cells.append([x, y, z, mesh])
		keys.append("%d,%d,%d,%d,%d" % [x, y, z, mesh, int(value[2])])
		z_min = mini(z_min, z)
		z_max = maxi(z_max, z)
	keys.sort()
	_sections.append({
		"name": String(map_data.get("map_name", "")),
		"cells": cells,
		"z_min": z_min,
		"z_max": z_max,
		"hash": "|".join(keys).sha1_text(),
	})


func _on_player_state_changed(new_state: int) -> void:
	if new_state != Player.State.DEAD and new_state != Player.State.FALLING:
		_logged_this_run = false
		return
	if new_state != Player.State.DEAD or _logged_this_run or not _should_log():
		return
	_logged_this_run = true
	var run: int = _run_counter
	var record: Dictionary = {
		"identity": _map_identity(),
		"cause": _cause_name(player.death_cause),
		"source": String(player.death_source),
		"distance": player.distance,
		"alive_s": (Time.get_ticks_msec() - _run_started_ms) / 1000.0,
		"position": _player_grid_position(),
		"sections": _sections.duplicate(),
	}
	await get_tree().create_timer(STEP_SETTLE_SECONDS).timeout
	if run == _run_counter and is_instance_valid(player):
		record["position"] = _player_grid_position()
	_write_death(record)


func _should_log() -> bool:
	if Settings.ai_training_mode:
		return false
	var main: Node = get_parent()
	if main == null or not ("mode" in main):
		return true
	var mode: int = main.mode
	return mode == MODE_LOGGED or (mode == MODE_FREE and include_free_runs)


func _player_grid_position() -> Vector3:
	return (_grid as Node3D).to_local(player.global_position)


func _cause_name(cause: int) -> String:
	var names: Array = Player.DeathCause.keys()
	return names[cause] if cause >= 0 and cause < names.size() else str(cause)


func _map_identity() -> Dictionary:
	var version: String = generator_version.validate_filename()
	if _grid.use_procedural:
		var s: int = _grid.procedural_seed
		return {"mode": "procedural", "seed": s, "key": "proc_s%d_v%s" % [s, version]}
	var sequence: Array = _grid.fixed_sequence if "fixed_sequence" in _grid else []
	if not sequence.is_empty():
		var start: int = _grid.sequence_start if "sequence_start" in _grid else 0
		var names: PackedStringArray = PackedStringArray()
		for n in sequence:
			names.append(String(n))
		var tag: String = ",".join(names).sha1_text().substr(0, 8)
		return {"mode": "manual", "seed": -1, "key": "manual_%s_i%d_v%s" % [tag, start, version]}
	return {"mode": "manual", "seed": -1, "key": "manual_aleatorio_%d_%d" % [_run_started_unix, _run_counter]}


func _section_of(sections: Array, x: int, z: int) -> int:
	for i in sections.size():
		for c: Array in sections[i]["cells"]:
			if c[0] == x and c[2] == z:
				return i
	for i in sections.size():
		if z >= sections[i]["z_min"] and z <= sections[i]["z_max"]:
			return i
	return -1


func _write_death(record: Dictionary) -> void:
	var identity: Dictionary = record["identity"]
	var sections: Array = record["sections"]
	var map_key: String = _store_map(identity["key"], sections)
	var pos: Vector3 = record["position"]
	var x: int = floori(pos.x)
	var z: int = floori(pos.z)
	var index: int = _section_of(sections, x, z)
	var section_name: String = sections[index]["name"] if index >= 0 else ""
	var section_row: int = sections[index]["z_max"] - z if index >= 0 else -1
	var main: Node = get_parent()
	var logger: Node = main.get_node_or_null("RunLogger") if main else null
	var row: PackedStringArray = [
		Time.get_datetime_string_from_system(false, true),
		_run_mode_name(),
		String(logger.participant_id) if logger and "participant_id" in logger else "",
		str(_attempt),
		map_key,
		identity["mode"],
		str(identity["seed"]),
		generator_version,
		str(x),
		str(z),
		str(index),
		section_name,
		str(section_row),
		record["cause"],
		record["source"],
		str(record["distance"]),
		"%.2f" % record["alive_s"],
	]
	_append_csv(output_dir.path_join(LOG_PATHS.DEATHS_FILE), row)


func _run_mode_name() -> String:
	var main: Node = get_parent()
	if main == null or not ("mode" in main):
		return "jogo"
	match int(main.mode):
		MODE_LOGGED: return "pesquisa"
		MODE_FREE: return "livre"
		MODE_AGENT: return "agente"
	return str(main.mode)


func _append_csv(path: String, row: PackedStringArray) -> void:
	var is_new: bool = not FileAccess.file_exists(path)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE if is_new else FileAccess.READ_WRITE)
	if file == null:
		push_warning("[mortes] nao consegui abrir %s (erro %d)" % [path, FileAccess.get_open_error()])
		return
	file.seek_end()
	if is_new:
		file.store_csv_line(CSV_HEADER)
	file.store_csv_line(row)
	file.close()


func _store_map(key: String, sections: Array) -> String:
	var used_key: String = key
	var stored: Array = _load_map_sections(key)
	var conflict: int = _first_conflict(stored, sections)
	if conflict >= 0:
		var run_tag: String = ""
		for s: Dictionary in sections:
			run_tag += s["hash"]
		used_key = "%s__variante_%s" % [key, run_tag.sha1_text().substr(0, 8)]
		push_warning("[mortes] secao %d difere do mapa %s ja gravado; partida gravada como %s" % [conflict, key, used_key])
		stored = _load_map_sections(used_key)
	for i in range(stored.size(), sections.size()):
		stored.append(sections[i])
	var data: Dictionary = {"mapa": used_key, "secoes": stored}
	var file: FileAccess = FileAccess.open(_map_path(used_key), FileAccess.WRITE)
	if file == null:
		push_warning("[mortes] nao consegui gravar o mapa %s" % used_key)
		return used_key
	file.store_string(JSON.stringify(data))
	file.close()
	return used_key


func _first_conflict(stored: Array, sections: Array) -> int:
	for i in mini(stored.size(), sections.size()):
		if String(stored[i]["hash"]) != String(sections[i]["hash"]):
			return i
	return -1


func _load_map_sections(key: String) -> Array:
	var path: String = _map_path(key)
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	return parsed.get("secoes", [])


func _map_path(key: String) -> String:
	return output_dir.path_join(LOG_PATHS.MAP_SHAPES_FOLDER).path_join(key + ".json")
