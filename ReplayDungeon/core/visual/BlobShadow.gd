extends MeshInstance3D

const FLOOR_TOP_Y: float = 0.285
const FADE_HEIGHT: float = 1.0
const RAISED_SIZE: float = 0.55
const RAISED_TRANSPARENCY: float = 0.6

@export var follow: Node3D
@export var diameter: float = 0.7

var grid: GridMap = null
var rest_y: float = NAN


func _ready() -> void:
	if Settings.ai_training_mode or DisplayServer.get_name() == "headless":
		queue_free()
		return
	if follow == null:
		follow = get_parent() as Node3D
	grid = _find_grid()


func _process(_delta: float) -> void:
	if not is_instance_valid(follow) or grid == null:
		visible = false
		return
	var spot: Vector3 = follow.global_position
	visible = _has_floor(spot)
	if not visible:
		return
	if is_nan(rest_y):
		rest_y = spot.y
	var lift: float = clampf((spot.y - rest_y) / FADE_HEIGHT, 0.0, 1.0)
	var size: float = diameter * lerpf(1.0, RAISED_SIZE, lift)
	global_transform = Transform3D(Basis.from_scale(Vector3(size, 1.0, size)), Vector3(spot.x, FLOOR_TOP_Y, spot.z))
	transparency = lift * RAISED_TRANSPARENCY


func _has_floor(spot: Vector3) -> bool:
	var cell: Vector3i = grid.local_to_map(grid.to_local(spot))
	cell.y = 0
	return grid.get_cell_item(cell) != GridMap.INVALID_CELL_ITEM


func _find_grid() -> GridMap:
	var node: Node = get_parent()
	while node:
		if node is GridMap:
			return node as GridMap
		var sibling: GridMap = node.get_node_or_null("GridMap") as GridMap
		if sibling:
			return sibling
		node = node.get_parent()
	return null
