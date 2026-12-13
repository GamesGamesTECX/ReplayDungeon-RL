extends GridMap

signal map_built(map_data: Dictionary)
signal map_removed(map_data: Dictionary)
signal maps_cleared


const PLATFORM_FALLING_MESH: int = MeshIds.PLATFORM_FALLING_MESH
const COIN_MESH: int = MeshIds.COIN_MESH
const COIN_OVERLAY_DY: int = 2
const WEB_MESH: int = MeshIds.WEB_MESH
const CHEST_MESH: int = MeshIds.CHEST_MESH
const SAW_MESH: int = MeshIds.SAW_MESH
const SPINNER_DOUBLE_MESH: int = MeshIds.SPINNER_DOUBLE_MESH
const SLIME_SHOOTER_MESH: int = MeshIds.SLIME_SHOOTER_MESH
const SPIKE_MESH: int = MeshIds.SPIKE_MESH
const PUSHER_MESH: int = MeshIds.PUSHER_MESH
const BAT_ON_SPOT_MESH: int = MeshIds.BAT_ON_SPOT_MESH
const BAT_CIRCLE_MESH: int = MeshIds.BAT_CIRCLE_MESH
const SKELETON_MESH: int = MeshIds.SKELETON_MESH
const FIRE_HORIZONTAL_MESH: int = MeshIds.FIRE_HORIZONTAL_MESH
const FIRE_CIRCLE_MESH: int = MeshIds.FIRE_CIRCLE_MESH
const GOLEM_MESH: int = MeshIds.GOLEM_MESH
const FIRE_SHOOTER_MESH: int = MeshIds.FIRE_SHOOTER_MESH
const ONE_FIRE_SHOOTER_MESH: int = MeshIds.ONE_FIRE_SHOOTER_MESH
const ONE_SLIME_SHOOTER_MESH: int = MeshIds.ONE_SLIME_SHOOTER_MESH
const VisionChannelsScript = preload("res://environment/grid/vision/VisionChannels.gd")

const HAZARD_WARNING: float = VisionTuning.HAZARD_WARNING
const HAZARD_IMMINENT: float = VisionTuning.HAZARD_IMMINENT
const HAZARD_FORECAST_STEPS: int = VisionTuning.HAZARD_FORECAST_STEPS
const FORECAST_BAND_IMMINENT: float = VisionTuning.FORECAST_BAND_IMMINENT
const FORECAST_BAND_FAR: float = VisionTuning.FORECAST_BAND_FAR
const LETHAL_CELL: float = VisionTuning.LETHAL_CELL
const PUSHER_ARM_REACH: int = VisionTuning.PUSHER_ARM_REACH
const DECISION_SECONDS: float = VisionTuning.DECISION_SECONDS
const GOLEM_ALL_FREE: float = VisionTuning.GOLEM_ALL_FREE
const GOLEM_NONE_FREE: float = VisionTuning.GOLEM_NONE_FREE
const SPIKE_ACTIVE_BAND: Vector2 = VisionTuning.SPIKE_ACTIVE_BAND
const SPIKE_HIDDEN_BAND: Vector2 = VisionTuning.SPIKE_HIDDEN_BAND
const PLATFORM_FALLING_BAND: Vector2 = VisionTuning.PLATFORM_FALLING_BAND
const SHOOTER_BAND: Vector2 = VisionTuning.SHOOTER_BAND
const SPINNER_ARM_BAND: Vector2 = VisionTuning.SPINNER_ARM_BAND
const SWEEP_WARNING_BAND: Vector2 = VisionTuning.SWEEP_WARNING_BAND
const SUPPRESSED_SAFE: float = VisionTuning.SUPPRESSED_SAFE
const ACTION_STEPS = VisionTuning.ACTION_STEPS
const ACTION_DIRECTIONS = VisionTuning.ACTION_DIRECTIONS

const MapSection = MapsCategories.MapSection
const FIRST_MAP: String = "Base"


@export var force_single_map: String = ""
@export var curriculum_categories: Array[int] = []
@export var curriculum_sections: Array[String] = []
@export var fixed_sequence: Array[String] = []

@export var use_procedural: bool = false
@export var procedural_seed: int = 51257
@export var procedural_floor_y: int = 0
@export var procedural_floor_mesh: int = 1

const PROCEDURAL_FLAG: String = "--procedural"
const PORT_FLAG: String = "--port="
const SEED_BANK_FIRST_PORT: int = 11008
const SEED_BANK_GAMES: int = 4
const SEED_BANK: Array[int] = [
	1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
	21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40,
	41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60
]


@onready var gridmap = $"."
@onready var player  = $"../Player"
@onready var maps_scene 				= preload("res://environment/grid/maps/Maps.tscn")
@onready var coin_scene 				= preload("res://environment/objects/coin/Coin.tscn")
@onready var plataform_falling_scene 	= preload("res://environment/traps/platforms/PlatformFalling.tscn")
@onready var spike_scene 				= preload("res://environment/traps/spike/Spike.tscn")
@onready var web_scene 					= preload("res://environment/traps/web/Web.tscn")
@onready var saw_scene 					= preload("res://environment/traps/saw/Saw.tscn")
@onready var spinner_double_scene 		= preload("res://environment/traps/spinner/SpinnerDouble.tscn")
@onready var chest_scene 				= preload("res://environment/objects/chest/chest.tscn")
@onready var slime_shooter_scene 		= preload("res://environment/traps/Slime/SlimeShooter.tscn")
@onready var pusher_scene 				= preload("res://environment/traps/pusher/Pusher.tscn")
@onready var bat_circle_scene 			= preload("res://entities/enemies/bat/BatCircle.tscn")
@onready var bat_on_spot_scene 			= preload("res://entities/enemies/bat/BatOnSpot.tscn")
@onready var skeleton_scene 			= preload("res://entities/enemies/skeleton/skeleton.tscn")
@onready var esquentadinho_h_scene 		= preload("res://entities/enemies/esquentadinho/EsquentadinhoHorizontal.tscn")
@onready var esquentadinho_c_scene 		= preload("res://entities/enemies/esquentadinho/EsquentadinhoCircle.tscn")
@onready var golem_scene 				= preload("res://entities/enemies/golem/golem.tscn")
@onready var fire_shooter_scene 		= preload("res://environment/traps/shooter/FireShooter.tscn")
@onready var one_fire_shooter_scene 	= preload("res://environment/traps/shooter/OneFireShooter.tscn")
@onready var one_slime_shooter_scene 	= preload("res://environment/traps/Slime/OneSlimeShooter.tscn")

const MAP_SETTINGS = preload("res://core/global/MapSettings.gd")

@onready var section_factory_script = preload("res://scenes/ProceduralLevelGenerator/SectionFactory.gd")
@onready var section_selector: SectionSelector = SectionSelector.new()


var maps_names:Array 			= []
var maps_data_list:Array 		= []
var objects_instances:Array 	= []
var count: 			int = 0
var global_max_z: 	int = 0
var EASY:			bool = true
var MID:			bool = false
var HARD:			bool = false
var level:          int = 0
var map_index:		int = 0
var previous_map:	int = 0
var _last_chosen_map: String = ""
var _fixed_index: int = 0
var sequence_start: int = 0

var section_factory
var procedural_last_exit_x: int = 22
var next_chunk_id: int = 0
var is_seed_bank_run: bool = has_procedural_flag(_cmdline())
var seed_bank_start: int = seed_bank_start_for(_cmdline())
var seed_bank_episodes: int = 0


func Init():
	_apply_map_settings()
	_take_seed_from_bank()
	level = 0
	EASY = true
	MID = false
	HARD = false
	CreateMapsNamesList()
	curriculum_sections = _drop_unknown_sections(curriculum_sections)
	fixed_sequence = _drop_unknown_sections(fixed_sequence)
	if use_procedural:
		procedural_last_exit_x = 22
		section_factory = section_factory_script.new()
		if section_selector.get_parent() == null:
			add_child(section_selector)
		_reset_section_selector()
		CreateMap(GetGridValues("Base"))
		return
	CreateMap(GetGridValues(FIRST_MAP))
	GenerateMap()

func ResetMap():
	_apply_map_settings()
	for object in objects_instances:
		if object["instance"] != null and !object["instance"].is_queued_for_deletion():
			object["instance"].queue_free()
	objects_instances = []
	gridmap.clear()
	maps_cleared.emit()
	global_max_z = 0
	count = 0
	maps_data_list = []
	_last_chosen_map = ""
	_fixed_index = sequence_start
	if use_procedural:
		next_chunk_id = 0
		procedural_last_exit_x = 22
		if section_selector != null:
			_reset_section_selector()

func RemoveDistantMap():
	var oldest_map = maps_data_list[0]
	map_removed.emit(oldest_map)
	for cell in oldest_map["cell_data"]["cells"]:
		var obj_pos = Vector3(oldest_map["cell_data"]["cells"][cell][0].x + 0.5,oldest_map["cell_data"]["cells"][cell][0].y, oldest_map["cell_data"]["cells"][cell][0].z + 0.5)
		var object_to_remove = GetObjectInstance(obj_pos)
		if object_to_remove != null:
			gridmap.set_cell_item(oldest_map["cell_data"]["cells"][cell][0], -1)
			object_to_remove.queue_free()
		gridmap.set_cell_item(oldest_map["cell_data"]["cells"][cell][0], -1)
	maps_data_list.pop_front()
	count = count - 1


func GenerateMap(map_name: String = "") -> void:
	if use_procedural:
		CreateProceduralChunk()
		return
	if force_single_map != "":
		CreateMap(GetGridValues(force_single_map))
	elif map_name != "":
		CreateMap(GetGridValues(map_name))
	elif not fixed_sequence.is_empty():
		_create_next_in_sequence()
	elif not curriculum_sections.is_empty():
		CreateMap(GetGridValues(_choose_from_sections()))
	elif not curriculum_categories.is_empty():
		CreateMap(GetGridValues(_choose_from_categories()))
	else:
		CreateMap(GetGridValues(ChooseRandomMap()))


func CreateProceduralChunk() -> void:
	if section_factory == null:
		section_factory = section_factory_script.new()
	if section_selector.get_parent() == null:
		add_child(section_selector)
	var section_type: String = section_selector.choose_and_register_category()
	var chunk_start_z: int = 0
	if maps_data_list.size() > 0:
		chunk_start_z = -(global_max_z + 1)

	var section_data: Dictionary = section_factory.build_section(
		section_type,
		procedural_last_exit_x,
		chunk_start_z,
		procedural_seed,
		next_chunk_id,
		procedural_floor_y,
		procedural_floor_mesh
	)

	procedural_last_exit_x = section_data["exit_x"]

	var cell_data_list: Dictionary = {"cells": {}}
	for cell_data in section_data["cells"]:
		var cell: Vector3i = cell_data["cell"]
		var mesh: int = cell_data["mesh"]
		var orientation: int = cell_data["orientation"]
		cell_data_list["cells"][GetPositionAsString(cell)] = [cell, mesh, orientation]

	maps_data_list.append({
		"map_id": count,
		"map_name": "ProceduralSection_" + str(next_chunk_id) + "_" + section_type + "_s" + str(procedural_seed),
		"cell_data": cell_data_list,
		"map_instance": null
	})
	count += 1
	next_chunk_id += 1
	CreateMap(maps_data_list)

func _reset_section_selector() -> void:
	section_selector.reset()
	if section_selector.has_method("seed_with"):
		section_selector.call("seed_with", procedural_seed)
	else:
		push_warning("[mapas] SectionSelector sem seed_with(): a sequencia de tipos nao segue a seed")


func _apply_map_settings() -> void:
	if _is_agent_or_headless_run():
		return
	var choice: Dictionary = MAP_SETTINGS.next_run()
	if choice.is_empty():
		return
	use_procedural = choice["use_procedural"]
	if use_procedural:
		procedural_seed = choice["seed"]
		print("[mapas] partida procedural, seed %d" % procedural_seed)


func _take_seed_from_bank() -> void:
	if not is_seed_bank_run or not _is_agent_or_headless_run():
		return
	use_procedural = true
	procedural_seed = SEED_BANK[(seed_bank_start + seed_bank_episodes) % SEED_BANK.size()]
	seed_bank_episodes += 1


func _is_agent_or_headless_run() -> bool:
	return Settings.ai_training_mode or DisplayServer.get_name() == "headless"


static func _cmdline() -> PackedStringArray:
	return OS.get_cmdline_args() + OS.get_cmdline_user_args()


static func has_procedural_flag(args: PackedStringArray) -> bool:
	for arg: String in args:
		if arg == PROCEDURAL_FLAG:
			return true
		if arg.begins_with(PROCEDURAL_FLAG + "="):
			return not ["false", "0"].has(arg.get_slice("=", 1).to_lower())
	return false


static func seed_bank_start_for(args: PackedStringArray) -> int:
	var stride: int = SEED_BANK.size() / SEED_BANK_GAMES
	for arg: String in args:
		if arg.begins_with(PORT_FLAG) and arg.get_slice("=", 1).is_valid_int():
			return posmod((arg.get_slice("=", 1).to_int() - SEED_BANK_FIRST_PORT) * stride, SEED_BANK.size())
	return 0


func CreateMapsNamesList() -> void:
	var maps_scene_temp = maps_scene.instantiate()
	for map in maps_scene_temp.get_children():
		maps_names.append(map.get_name())
	maps_scene_temp.queue_free()

func GetGridValues(map_name) -> Array:
	var read: Dictionary = MapReader.read_cells(maps_scene, map_name, global_max_z, mesh_library)
	maps_data_list.append({"map_id": count, "map_name": map_name, "cell_data": read["cell_data"], "map_instance": read["map_instance"]})
	count += 1
	read["scene_root"].queue_free()
	return maps_data_list

func CreateMap(map_value) -> void:
	var map_id = map_value[count-1]["map_id"]
	var cells_position_list = map_value[count-1]["cell_data"]["cells"].keys()

	for i in range(0, len(cells_position_list)):

		var cell: 		 Vector3 = map_value[count-1]["cell_data"]["cells"][cells_position_list[i]][0]
		var mesh: 		 int = map_value[count-1]["cell_data"]["cells"][cells_position_list[i]][1]
		var orientation: int = map_value[count-1]["cell_data"]["cells"][cells_position_list[i]][2]

		match mesh:
			PLATFORM_FALLING_MESH:
				InstantiateObject(cell.x + 0.5 , cell.y, cell.z  + 0.5, mesh)
				gridmap.set_cell_item(Vector3(cell.x, cell.y, cell.z  ), mesh, orientation)
			WEB_MESH:
				InstantiateObject(cell.x + 0.5 , cell.y, cell.z  + 0.5, mesh)
				gridmap.set_cell_item(Vector3(cell.x, cell.y , cell.z  ), mesh, orientation)
			CHEST_MESH:
				InstantiateObject(cell.x + 0.5 , cell.y, cell.z  + 0.5, mesh, orientation)
				gridmap.set_cell_item(Vector3(cell.x, cell.y , cell.z  ), mesh, orientation)
			SPIKE_MESH:
				InstantiateObject(cell.x + 0.5, cell.y + 0.2, cell.z  + 0.5, mesh)
				gridmap.set_cell_item(Vector3(cell.x, cell.y , cell.z  ), mesh, orientation)

			COIN_MESH:
				var coin_y: float = cell.y - 0.2
				if use_procedural and int(cell.y) == procedural_floor_y + COIN_OVERLAY_DY:
					coin_y -= 1.0
				InstantiateObject(cell.x + 0.5, coin_y, cell.z + 0.5, mesh)
			SAW_MESH: 			  InstantiateObject(cell.x + 0.5, cell.y - 0.75, cell.z + 0.5, mesh, orientation)
			FIRE_HORIZONTAL_MESH: InstantiateObject(cell.x + 0.5, cell.y, cell.z + 0.5, mesh, orientation)
			SPINNER_DOUBLE_MESH:  InstantiateObject(cell.x + 0.5, cell.y -0.75, cell.z  + 0.5, mesh)
			SLIME_SHOOTER_MESH:   InstantiateObject(cell.x + 0.5, cell.y + 0.6, cell.z + 0.5, mesh, orientation)
			PUSHER_MESH: 		  InstantiateObject(cell.x + 0.5, cell.y, cell.z + 0.5, mesh, orientation)
			FIRE_CIRCLE_MESH: 	  InstantiateObject(cell.x + 0.5, cell.y, cell.z + 0.5, mesh, orientation)
			BAT_ON_SPOT_MESH: 	  InstantiateObject(cell.x + 0.5, cell.y - 1, cell.z + 0.5, mesh)
			BAT_CIRCLE_MESH: 	  InstantiateObject(cell.x + 0.5, cell.y - 1, cell.z + 0.5, mesh)
			SKELETON_MESH: 		  InstantiateObject(cell.x + 0.5, cell.y - 1, cell.z + 0.5, mesh)	
			GOLEM_MESH: 		  InstantiateObject(cell.x + 0.5, cell.y - 0.3, cell.z + 0.5, mesh)
			FIRE_SHOOTER_MESH: 	  InstantiateObject(cell.x + 0.5, cell.y + 0.6, cell.z + 0.5, mesh, orientation)
			ONE_FIRE_SHOOTER_MESH:  InstantiateObject(cell.x + 0.5, cell.y, cell.z + 0.5, mesh, orientation)
			ONE_SLIME_SHOOTER_MESH: InstantiateObject(cell.x + 0.5, cell.y + 0.6, cell.z + 0.5, mesh, orientation)
			_:
				gridmap.set_cell_item(Vector3(cell.x, cell.y , cell.z ), mesh, orientation)
	global_max_z = FindMaxZ()
	map_built.emit(map_value[count-1])

func FindMaxZ() -> int:
	var last_map = maps_data_list[(maps_data_list.size() - 1)]["cell_data"]["cells"]
	var keys_arr = last_map.keys()
	var max_z: int = 0
	for i in range(len(keys_arr)):
		var cell_value = last_map[keys_arr[i]][0]
		if abs(cell_value.z) > max_z:
			max_z = abs(cell_value.z)
	return max_z

func _erase_dirt_under(platform_position: Vector3) -> void:
	if Settings.ai_training_mode or DisplayServer.get_name() == "headless":
		return
	var below: Vector3i = Vector3i(floor(platform_position)) + Vector3i(0, -1, 0)
	if gridmap.get_cell_item(below) == MeshIds.DIRT_MESH:
		gridmap.set_cell_item(below, -1)


func ChooseRandomMap():
	verify(level)

	if EASY == true:
		level += 1
		while map_index == previous_map:
			map_index = randi_range(1, 20)
		previous_map = map_index
		return String(maps_names[map_index + 1])
	if MID == true:
		level += 1
		while map_index == previous_map:
			map_index = randi_range(21, 44)
		previous_map = map_index
		return String(maps_names[map_index + 1])
	if HARD == true:
		level += 1
		while map_index == previous_map:
			map_index = randi_range(45, 64)
		previous_map = map_index
		return String(maps_names[map_index + 1])

func verify(_n):
	if level == 2:
		EASY = false
		MID = true
	if level == 5:
		MID = false
		HARD = true
	if level == 7:
		HARD = false
		EASY = true
		level = 0

func _choose_from_categories() -> String:
	var candidates: Array[String] = []
	for map_name: String in MapsCategories.BY_MAP_NAME:
		if curriculum_categories.has(int(MapsCategories.BY_MAP_NAME[map_name])):
			candidates.append(map_name)
	if candidates.is_empty():
		return "Base3"
	var choice: String = candidates[randi() % candidates.size()]
	if candidates.size() > 1:
		while choice == _last_chosen_map:
			choice = candidates[randi() % candidates.size()]
	_last_chosen_map = choice
	return choice

func _create_next_in_sequence() -> void:
	var seq_index: int = _fixed_index % fixed_sequence.size()
	var lap: int = floori(float(_fixed_index) / float(fixed_sequence.size()))
	_fixed_index += 1
	var data: Array = GetGridValues(fixed_sequence[seq_index])
	data[data.size() - 1]["seq_index"] = seq_index
	data[data.size() - 1]["lap"] = lap
	CreateMap(data)

func _choose_from_sections() -> String:
	if curriculum_sections.is_empty():
		return "Base3"
	var choice: String = curriculum_sections[randi() % curriculum_sections.size()]
	if curriculum_sections.size() > 1:
		while choice == _last_chosen_map:
			choice = curriculum_sections[randi() % curriculum_sections.size()]
	_last_chosen_map = choice
	return choice

func _drop_unknown_sections(names: Array[String]) -> Array[String]:
	var known: Array[String] = []
	for map_name: Variant in maps_names:
		known.append(String(map_name))
	var valid: Array[String] = []
	for map_name: String in names:
		if known.has(map_name):
			valid.append(map_name)
		else:
			push_error("GridMapManager: section '%s' is not a GridMap in Maps.tscn; dropped from the list" % map_name)
	return valid


func InstantiateObject(_x, _y, _z, mesh_index, mesh_orientation = null):
	var orientation_data: Dictionary = {

		0: 	{"rotation":	-90},
		22: {"rotation":	180},
		10: {"rotation":	 90},
		16: {"rotation":	  0}

	}
	var scenes: Dictionary = {
		PLATFORM_FALLING_MESH: plataform_falling_scene,
		WEB_MESH: web_scene,
		CHEST_MESH: chest_scene,
		COIN_MESH: coin_scene,
		SAW_MESH: saw_scene,
		SPIKE_MESH: spike_scene,
		SPINNER_DOUBLE_MESH: spinner_double_scene,
		SLIME_SHOOTER_MESH: slime_shooter_scene,
		PUSHER_MESH: pusher_scene,
		BAT_ON_SPOT_MESH: bat_on_spot_scene,
		BAT_CIRCLE_MESH: bat_circle_scene,
		SKELETON_MESH: skeleton_scene,
		FIRE_HORIZONTAL_MESH: esquentadinho_h_scene,
		FIRE_CIRCLE_MESH: esquentadinho_c_scene,
		GOLEM_MESH: golem_scene,
		FIRE_SHOOTER_MESH: fire_shooter_scene,
		ONE_FIRE_SHOOTER_MESH: one_fire_shooter_scene,
		ONE_SLIME_SHOOTER_MESH: one_slime_shooter_scene
	}
	var instance = InstantiateAndAdd(scenes[mesh_index], _x, _y, _z, mesh_index, orientation_data.get(mesh_orientation))
	if mesh_index == PLATFORM_FALLING_MESH:
		instance.connect("erase_platform_falling", PlatformFallingTimerTimeout.bind(instance.position, 0))
	
	return instance

func InstantiateAndAdd(mesh_scene, _x, _y, _z, mesh_index, orientation_data = null):
	var instance = mesh_scene.instantiate()

	if DisplayServer.get_name() == "headless":
		_make_lightweight(instance)

	instance.transform.origin = Vector3(_x, _y, _z)
	if orientation_data:
		instance.transform.basis = Basis(Vector3(0, 1, 0), deg_to_rad(orientation_data["rotation"]))
	add_child(instance)
	objects_instances.append({"position": Vector3(_x, _y, _z), "instance": instance, "mesh": mesh_index})
	return instance

func _make_lightweight(node: Node) -> void:
	var is_visual: bool = node is VisualInstance3D or node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is CPUParticles3D or node is GPUParticles3D
	if is_visual and node.get_child_count() == 0:
		node.queue_free()
		return
	for child in node.get_children():
		_make_lightweight(child)
	if is_visual:
		_drop_visual_payload(node)

func _drop_visual_payload(node: Node) -> void:
	if node is GeometryInstance3D:
		node.layers = 0
	if node is MeshInstance3D:
		node.mesh = null
	elif node is CPUParticles3D or node is GPUParticles3D:
		node.emitting = false
	elif node is AudioStreamPlayer or node is AudioStreamPlayer3D:
		node.stream = null


func CheckNextPlayerPosition(_position) -> Array:
	var cell_found: bool = false
	var cell
	var object: Object
	var position_string = GetPositionAsString(floor(_position))

	for i in range(len(maps_data_list)):
		if position_string in maps_data_list[i]["cell_data"]["cells"]:
			object = GetObjectInstance(Vector3(_position))
			cell_found = true
			cell = maps_data_list[i]["cell_data"]["cells"][position_string][1]
	if cell_found:
		return [cell_found, cell, object]
	else:
		return [cell_found, null, null]

func EraseCell(_position, _index) -> void:
	var key: String = GetPositionAsString(floor(_position))
	for i in range(len(maps_data_list)):
		if key in maps_data_list[i]["cell_data"]["cells"]:
			var cell_coord: Vector3 = maps_data_list[i]["cell_data"]["cells"][key][0]
			maps_data_list[i]["cell_data"]["cells"].erase(key)
			gridmap.set_cell_item(Vector3i(cell_coord), -1)

func PlatformFallingTimerTimeout(_position, index) -> void:
	EraseCell(_position, index)
	_erase_dirt_under(_position)

func GetObjectInstance(_position):
	var object_to_return = null
	for object in objects_instances:
		if object["position"].x == _position.x and object["position"].z == _position.z:
			if object["instance"] != null and !object["instance"].is_queued_for_deletion():
				if is_instance_of(object["instance"], Golem): return object["instance"]
				object_to_return = object["instance"]
	return object_to_return

func UpdateObjectInstancePositionOnMapData(old_pos, new_pos):
	var obj_instance = GetObjectInstance(old_pos)
	for obj in objects_instances:
		if obj["instance"] == obj_instance:
			obj["position"] = new_pos
			return


func get_current_map_name(player_z: float) -> String:
	var z_int: int = int(floor(player_z))
	var nearest: String = ""
	for map_data in maps_data_list:
		var span: Vector2i = _map_z_span(map_data)
		if z_int >= span.x and z_int <= span.y:
			return map_data["map_name"]
		if nearest == "" and z_int >= span.x - 1 and z_int <= span.y + 1:
			nearest = map_data["map_name"]
	return nearest


func get_sequence_position(player_z: float) -> Vector2i:
	var z_int: int = int(floor(player_z))
	for map_data in maps_data_list:
		var span: Vector2i = _map_z_span(map_data)
		if z_int >= span.x and z_int <= span.y:
			if map_data.has("seq_index"):
				return Vector2i(map_data["seq_index"], map_data["lap"])
			return Vector2i(-1, -1)
	return Vector2i(-1, -1)


func _map_z_span(map_data: Dictionary) -> Vector2i:
	if map_data.has("z_span"):
		return map_data["z_span"]
	var lowest: int = 1 << 30
	var highest: int = -(1 << 30)
	for cell in map_data["cell_data"]["cells"].values():
		lowest = mini(lowest, int(cell[0].z))
		highest = maxi(highest, int(cell[0].z))
	map_data["z_span"] = Vector2i(lowest, highest)
	return map_data["z_span"]

func get_section_id_by_map_name(map_name: String) -> int:
	return MapsCategories.get_section_id(map_name)

func get_current_section_id(player_z: float) -> int:
	return get_section_id_by_map_name(get_current_map_name(player_z))


func get_agent_vision(player_pos: Vector3, lateral: int = 2, forward: int = 7, back: int = 1) -> Array[float]:
	return _read_vision(player_pos, lateral, forward, back, false)["vision"]


func get_agent_vision_channels(player_pos: Vector3, lateral: int = 2, forward: int = 7, back: int = 1) -> Dictionary:
	return _read_vision(player_pos, lateral, forward, back, true)


func _read_vision(player_pos: Vector3, lateral: int, forward: int, back: int, with_channels: bool) -> Dictionary:
	var vision: Array[float] = []
	var channels: Array[float] = []
	var px = int(floor(player_pos.x))
	var pz = int(floor(player_pos.z))

	var objects_by_cell: Dictionary = {}
	var chest_front_cells: Dictionary = {}
	var warning_cells: Dictionary = {}
	var imminent_cells: Dictionary = {}
	_fill_buckets(objects_by_cell, chest_front_cells, warning_cells, imminent_cells)
	var timing: Dictionary = VisionChannelsScript.collect(objects_instances, player) if with_channels else {}
	var blocks: Array = [[], [], [], []]

	for dz in range(-forward, back + 1):
		for dx in range(-lateral, lateral + 1):
			var key: Vector2i = Vector2i(px + dx, pz + dz)
			var cell_item: int = get_cell_item(Vector3i(key.x, 0, key.y))
			var bucket: Array = objects_by_cell.get(key, [])
			vision.append(_vision_cell(key, cell_item, bucket, chest_front_cells, warning_cells, imminent_cells))
			if with_channels:
				var values: Array[float] = VisionChannelsScript.cell_channels(cell_item, bucket, key, chest_front_cells, imminent_cells, timing)
				for channel: int in range(VisionChannelsScript.CHANNELS):
					blocks[channel].append(values[channel])
	for block: Array in blocks:
		channels.append_array(block)
	return {"vision": vision, "channels": channels}


func _vision_cell(key: Vector2i, cell_item: int, bucket: Array, chest_front_cells: Dictionary, warning_cells: Dictionary, imminent_cells: Dictionary) -> float:
	var resolved: Dictionary = VisionBuckets.resolve_cell(VisionBuckets.base_cell_value(cell_item), bucket)
	var cell_value: float = resolved["value"]

	var is_reward_here: bool = resolved["reward"] or chest_front_cells.has(key)
	if is_reward_here and not resolved["threat"] and cell_value != -1.0:
		cell_value = 1.0

	if warning_cells.has(key) and cell_value > warning_cells[key]:
		cell_value = warning_cells[key]
	if imminent_cells.has(key) and cell_value > VisionTuning.HAZARD_IMMINENT:
		cell_value = VisionTuning.HAZARD_IMMINENT
	return cell_value

func _fill_buckets(objects_by_cell: Dictionary, chest_front_cells: Dictionary, warning_cells: Dictionary, imminent_cells: Dictionary) -> void:
	for obj_data in objects_instances:
		var obj = obj_data["instance"]
		if not is_instance_valid(obj): continue
		if obj_data["mesh"] == SPINNER_DOUBLE_MESH:
			VisionBuckets.spinner_cells(obj, obj_data, objects_by_cell)
			SweepMarks.spinner_warning(obj, warning_cells)
			continue
		if obj_data["mesh"] == PUSHER_MESH:
			VisionBuckets.pusher_cells(obj, obj_data, objects_by_cell)
			SweepMarks.pusher_warning(obj, warning_cells)
			continue
		if obj_data["mesh"] == CHEST_MESH:
			VisionBuckets.chest_front(obj, chest_front_cells)
		if obj_data["mesh"] in [FIRE_SHOOTER_MESH, ONE_FIRE_SHOOTER_MESH]:
			VisionBuckets.projectile_cells(obj, obj_data, objects_by_cell, warning_cells)
		if obj_data["mesh"] in [BAT_CIRCLE_MESH, FIRE_HORIZONTAL_MESH, FIRE_CIRCLE_MESH]:
			VisionBuckets.route_cells(obj, warning_cells)
			VisionBuckets.next_cell(obj, imminent_cells)
		elif obj_data["mesh"] in [SAW_MESH, SKELETON_MESH]:
			VisionBuckets.hazard_forecast(obj, warning_cells, player)
		var obj_key: Vector2i = ObjectTracker.cell_key(obj)
		if not objects_by_cell.has(obj_key):
			objects_by_cell[obj_key] = []
		objects_by_cell[obj_key].append(obj_data)

func get_sweep_flags(player_pos: Vector3) -> Array[float]:
	var flags: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var here: Vector2i = Vector2i(int(floor(player_pos.x)), int(floor(player_pos.z)))
	var cells: Array[Vector2i] = []
	for step: Vector2i in VisionTuning.ACTION_STEPS:
		cells.append(here + step)
	cells.append(here)
	for obj_data in objects_instances:
		var obj = obj_data["instance"]
		if not is_instance_valid(obj):
			continue
		if obj_data["mesh"] == SPINNER_DOUBLE_MESH:
			SweepMarks.spinner_flags(obj, cells, flags)
		elif obj_data["mesh"] == PUSHER_MESH:
			SweepMarks.pusher_flags(obj, cells, flags)
	return flags

func get_golem_push_flags(player_pos: Vector3) -> Array[float]:
	var flags: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var golems: Dictionary = _golem_by_cell()
	if golems.is_empty():
		return flags
	var here: Vector2i = Vector2i(int(floor(player_pos.x)), int(floor(player_pos.z)))
	for action: int in range(VisionTuning.ACTION_STEPS.size()):
		var target: Vector2i = here + VisionTuning.ACTION_STEPS[action]
		if not golems.has(target):
			continue
		if not golems[target].is_blocked_toward(VisionTuning.ACTION_DIRECTIONS[action]):
			flags[action] = 1.0
	return flags

func get_suppressed_cells() -> Dictionary:
	var cells: Dictionary = {}
	for obj_data in objects_instances:
		var obj = obj_data["instance"]
		if not is_instance_valid(obj) or not (obj is Trap) or not obj.is_suppressed():
			continue
		var bucket: Dictionary = {}
		if obj_data["mesh"] == SPINNER_DOUBLE_MESH:
			VisionBuckets.spinner_cells(obj, obj_data, bucket)
		elif obj_data["mesh"] == PUSHER_MESH:
			VisionBuckets.pusher_cells(obj, obj_data, bucket)
		else:
			bucket[ObjectTracker.cell_key(obj)] = true
		for key in bucket:
			cells[key] = true
	return cells

func get_spike_phases(cells: Array[Vector2i]) -> Array[float]:
	var phases: Array[float] = []
	phases.resize(cells.size())
	phases.fill(-1.0)
	for obj_data in objects_instances:
		if obj_data["mesh"] != SPIKE_MESH:
			continue
		var spike = obj_data["instance"]
		if not is_instance_valid(spike) or not ("switch_interval" in spike):
			continue
		if spike is Trap and spike.is_inert():
			continue
		var idx: int = cells.find(ObjectTracker.cell_key(spike))
		if idx == -1:
			continue
		phases[idx] = maxf(spike.switch_interval - spike.animation_timer, 0.0)
	return phases

func get_nearest_coin_lateral_offset(from_pos: Vector3) -> float:
	var nearest_dist: float = -1.0
	var lateral: float = -1.0
	for obj in objects_instances:
		if obj["mesh"] != COIN_MESH:
			continue
		if not is_instance_valid(obj["instance"]):
			continue
		var coin_pos: Vector3 = obj["position"]
		var d: float = abs(from_pos.x - coin_pos.x) + abs(from_pos.z - coin_pos.z)
		if nearest_dist < 0.0 or d < nearest_dist:
			nearest_dist = d
			lateral = abs(from_pos.x - coin_pos.x)
	return lateral

func _golem_by_cell() -> Dictionary:
	var golems: Dictionary = {}
	for obj_data in objects_instances:
		var obj = obj_data["instance"]
		if obj_data["mesh"] == GOLEM_MESH and is_instance_valid(obj) and not ObjectTracker.is_golem_falling(obj):
			golems[ObjectTracker.cell_key(obj)] = obj
	return golems


func GetPositionAsString(position):
	return MapReader.position_as_string(position)

func GetCellOrientation(_coords, _map) -> Array:
	return MapReader.cell_orientation(_coords, _map)

func GetMeshIndex(meshes) -> Array:
	return MapReader.mesh_indices(meshes, mesh_library)

func GetMeshName(mesh) -> String:
	return MapReader.mesh_name(mesh)

func FindMeshIndex(mesh) -> int:
	return MapReader.find_mesh_index(mesh_library, mesh)

func telegraph_value(obj: Node, band: Vector2) -> float:
	return VisionTuning.telegraph_value(obj, band)

func is_pusher_retracted(pusher: Node3D) -> bool:
	return SweepMarks.is_pusher_retracted(pusher)

func _object_cell_key(obj: Node3D) -> Vector2i:
	return ObjectTracker.cell_key(obj)

func _tracked_node(obj: Node3D) -> Node3D:
	return ObjectTracker.tracked_node(obj)

func _is_projectile_live(projectile: Node3D) -> bool:
	return ObjectTracker.is_projectile_live(projectile)

func _compute_route_cells(obj: Node3D) -> Array:
	return HazardForecast.route_cells(obj)

func _simulate_progress(path: Node3D, path_follow: PathFollow3D, length: float, ahead: float) -> float:
	return HazardForecast.simulate_progress(path, path_follow, length, ahead)

func _bucket_chest_front(chest: Node3D, front_cells: Dictionary) -> void:
	VisionBuckets.chest_front(chest, front_cells)

func _bucket_spinner_cells(spinner: Node3D, obj_data: Dictionary, objects_by_cell: Dictionary) -> void:
	VisionBuckets.spinner_cells(spinner, obj_data, objects_by_cell)

func _bucket_projectile_forecast(shooter: Node3D, projectile: Node3D, current: Vector2i, warning_cells: Dictionary) -> void:
	VisionBuckets.projectile_forecast(shooter, projectile, current, warning_cells)

func _pusher_throw_step(pusher: Node3D) -> Vector2i:
	return SweepMarks.pusher_throw_step(pusher)
