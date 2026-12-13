extends Node

const FLOOR_PALETTE: String = "res://assets/Platform Kit/Textures/colormap.png"
const FLOOR_TOP_UV: Vector3 = Vector3(0.094, 0.975, 0.0)
const WALKABLE: Array[int] = [MeshIds.PLATFORM_FALLING_MESH, 1, MeshIds.WEB_MESH, MeshIds.SPIKE_MESH]
const PLATFORM_ITEM: int = 1
const RING_TOP_Y: float = 0.25
const TRIM_WIDTH: float = 0.105
const SEAM_WIDTH: float = 0.22
const SEAM_THICKNESS: float = 0.004
const SATURATION_SOFT: float = 1.3
const GLOW_STRENGTH_SOFT: float = 0.8
const GLOW_BLOOM_SOFT: float = 0.15

var grid: Node3D = null
var environment: Environment = null
var original_look: Dictionary = {}
var seam_material: StandardMaterial3D = null


func _ready() -> void:
	grid = get_parent().get_node_or_null("GridMap")
	var world: WorldEnvironment = get_parent().get_node_or_null("WorldEnvironment")
	if grid == null or world == null:
		return
	environment = world.environment
	_remember_look()
	_create_seam_material()
	grid.connect("map_built", _on_map_built)
	grid.connect("map_removed", _on_map_removed)
	grid.connect("maps_cleared", _on_maps_cleared)
	Settings.settings_changed.connect(_on_settings_changed)
	for map_data: Dictionary in grid.get("maps_data_list"):
		_on_map_built(map_data)
	_apply_look()


func _on_map_built(map_data: Dictionary) -> void:
	var seams: Node3D = _build_seams(_walkable_cells(map_data["cell_data"]["cells"]))
	add_child(seams)
	map_data["decor_root"] = seams


func _on_map_removed(map_data: Dictionary) -> void:
	var root: Variant = map_data.get("decor_root")
	if root is Node and is_instance_valid(root):
		root.queue_free()


func _on_maps_cleared() -> void:
	for child: Node in get_children():
		child.queue_free()


func _walkable_cells(cells: Dictionary) -> Dictionary:
	var ground: Dictionary = {}
	for key in cells:
		var cell: Vector3i = Vector3i(cells[key][0])
		var item: int = int(cells[key][1])
		if cell.y == 0 and WALKABLE.has(item):
			ground[Vector2i(cell.x, cell.z)] = item
	return ground


func _build_seams(ground: Dictionary) -> Node3D:
	var group: Node3D = Node3D.new()
	for column: Vector2i in ground.keys():
		if ground[column] != PLATFORM_ITEM:
			continue
		var x: int = column.x
		var z: int = column.y
		if ground.get(Vector2i(x + 1, z), -1) == PLATFORM_ITEM:
			var start: float = z + _end_gap(ground, Vector2i(x + 1, z))
			var end: float = z + 1 - _end_gap(ground, Vector2i(x + 1, z + 1))
			group.add_child(_seam(Vector3(x + 1.0, RING_TOP_Y, (start + end) * 0.5), Vector3(SEAM_WIDTH, SEAM_THICKNESS, end - start)))
		if ground.get(Vector2i(x, z + 1), -1) == PLATFORM_ITEM:
			var start: float = x + _end_gap(ground, Vector2i(x, z + 1))
			var end: float = x + 1 - _end_gap(ground, Vector2i(x + 1, z + 1))
			group.add_child(_seam(Vector3((start + end) * 0.5, RING_TOP_Y, z + 1.0), Vector3(end - start, SEAM_THICKNESS, SEAM_WIDTH)))
	return group


func _end_gap(ground: Dictionary, corner: Vector2i) -> float:
	for offset: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		if ground.get(corner + offset, -1) != PLATFORM_ITEM:
			return TRIM_WIDTH
	return 0.0


func _seam(center: Vector3, size: Vector3) -> MeshInstance3D:
	var plate: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	box.material = seam_material
	plate.mesh = box
	plate.position = grid.to_global(center + Vector3(0.0, size.y * 0.5, 0.0))
	return plate


func _create_seam_material() -> void:
	seam_material = StandardMaterial3D.new()
	seam_material.albedo_texture = load(FLOOR_PALETTE)
	seam_material.uv1_scale = Vector3.ZERO
	seam_material.uv1_offset = FLOOR_TOP_UV


func _remember_look() -> void:
	for property: String in ["adjustment_saturation", "glow_strength", "glow_bloom"]:
		original_look[property] = environment.get(property)


func _apply_look() -> void:
	var soft: bool = Settings.soft_colors
	environment.adjustment_saturation = SATURATION_SOFT if soft else original_look["adjustment_saturation"]
	environment.glow_strength = GLOW_STRENGTH_SOFT if soft else original_look["glow_strength"]
	environment.glow_bloom = GLOW_BLOOM_SOFT if soft else original_look["glow_bloom"]


func _on_settings_changed(_enable_music: bool, _enable_sound: bool) -> void:
	_apply_look()
