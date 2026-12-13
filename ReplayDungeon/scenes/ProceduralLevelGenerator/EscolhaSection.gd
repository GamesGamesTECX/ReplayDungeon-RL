extends BaseSection
class_name EscolhaSection

const CHEST_FACE_BACK:	int = ORIENT_UP
const CHEST_FACE_FRONT:	int = ORIENT_DOWN
const CHEST_FACE_LEFT:	int = ORIENT_LEFT
const CHEST_FACE_RIGHT:	int = ORIENT_RIGHT

const BUFFER_STEPS:		int = 2

const TRAIL_COUNT_MIN:	int = 1
const TRAIL_COUNT_MAX:	int = 2
const TRAIL_LEN_MIN:	int = 3
const TRAIL_LEN_MAX:	int = 3
const TRAIL_MAX_COL:	int = 2
const TRAIL_MAX_DZ:	int = 2
const TRAIL_MIN_GAP:	int = 6
const OUTWARD_BIAS:	float = 0.65
const TRAIL_ATTEMPTS:	int = 30

const CHEST_CHANCE:		float = 0.60
const COIN_CHANCE:		float = 0.50
const COIN_DENSITY:		float = 0.40

const DIRS: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


func _depth_min() -> int:	return 14
func _depth_max() -> int:	return 18
func _width_min() -> int:	return 1
func _width_max() -> int:	return 1
func type_name() -> String:	return "escolha"


func build() -> Dictionary:
	exit_x = entry_x

	for step in range(depth):
		carve_main(entry_x, chunk_start_z - step)

	_build_trails()

	finalize()
	return get_result()


func _build_trails() -> void:
	var rows: Array = []
	for r in range(BUFFER_STEPS + TRAIL_MAX_DZ, depth - BUFFER_STEPS - TRAIL_MAX_DZ):
		rows.append(r)
	_shuffle(rows)

	var target: int = rng.randi_range(TRAIL_COUNT_MIN, TRAIL_COUNT_MAX)
	var used_rows: Array = []
	var taken: Dictionary = {}

	for row in rows:
		if used_rows.size() >= target:
			break

		var too_close: bool = false
		for u in used_rows:
			if abs(row - u) < TRAIL_MIN_GAP:
				too_close = true
				break
		if too_close:
			continue

		var side: int = -1 if rng.randi_range(0, 1) == 0 else 1
		if _try_build_trail(row, side, taken):
			used_rows.append(row)


func _try_build_trail(row: int, side: int, taken: Dictionary) -> bool:
	var length: int = rng.randi_range(TRAIL_LEN_MIN, TRAIL_LEN_MAX)
	var result: Dictionary = _gen_trail(length)
	if result.is_empty():
		return false

	var path: Array = result["path"]
	var chest_local: Vector2i = result["chest"]

	var world_path: Array = []
	for local in path:
		var w: Vector2i = _to_world(local, side, row)
		if w.y > chunk_start_z or w.y <= chunk_start_z - depth:
			return false
		if taken.has(w):
			return false
		world_path.append(w)

	var chest_world: Vector2i = _to_world(chest_local, side, row)
	if chest_world.y > chunk_start_z or chest_world.y <= chunk_start_z - depth:
		return false
	if taken.has(chest_world):
		return false

	for w in world_path:
		carve_floor(w.x, w.y)
		replace_floor(w.x, w.y, PLATFORM_FALLING)
		taken[w] = true

	var roll: float = rng.randf()
	if roll < CHEST_CHANCE:
		carve_floor(chest_world.x, chest_world.y)
		add_chest(chest_world.x, chest_world.y, _facing_towards(chest_local, path[path.size() - 1], side))
		taken[chest_world] = true
	elif roll < CHEST_CHANCE + COIN_CHANCE * (1.0 - CHEST_CHANCE):
		for w in world_path:
			if rng.randf() < COIN_DENSITY:
				add_decoration(w.x, w.y, COIN)

	return true

func _gen_trail(length: int) -> Dictionary:
	for attempt in range(TRAIL_ATTEMPTS):
		var start: Vector2i = Vector2i(1, 0)
		var path: Array = [start]
		var used: Dictionary = {start: true}
		var failed: bool = false

		while path.size() < length:
			var cur: Vector2i = path[path.size() - 1]
			var options: Array = _valid_steps(cur, used, start)
			if options.is_empty():
				failed = true
				break
			if rng.randf() < OUTWARD_BIAS:
				options = _keep_outermost(options)
			path.append(options[rng.randi() % options.size()])
			used[path[path.size() - 1]] = true

		if failed:
			continue

		var last: Vector2i = path[path.size() - 1]
		var chest_opts: Array = _valid_steps(last, used, start, true)
		if chest_opts.is_empty():
			continue
		if rng.randf() < OUTWARD_BIAS:
			chest_opts = _keep_outermost(chest_opts)

		return {"path": path, "chest": chest_opts[rng.randi() % chest_opts.size()]}
	return {}

func _valid_steps(cur: Vector2i, used: Dictionary, start: Vector2i, is_chest: bool = false) -> Array:
	var max_col: int = TRAIL_MAX_COL + (1 if is_chest else 0)
	var options: Array = []

	for d in DIRS:
		var n: Vector2i = cur + d
		if n.x < 2 and n != start:
			continue
		if n.x < 1 or n.x > max_col:
			continue
		if abs(n.y) > TRAIL_MAX_DZ:
			continue
		if used.has(n):
			continue

		var bad: bool = false
		for dd in DIRS:
			var m: Vector2i = n + dd
			if m == cur:
				continue
			if used.has(m) or m.x == 0:
				bad = true
				break
		if bad:
			continue

		options.append(n)
	return options


func _keep_outermost(options: Array) -> Array:
	var mx: int = -999
	for o in options:
		if o.x > mx:
			mx = o.x
	var outer: Array = []
	for o in options:
		if o.x == mx:
			outer.append(o)
	return outer

func _to_world(local: Vector2i, side: int, row: int) -> Vector2i:
	return Vector2i(entry_x + side * local.x, chunk_start_z - (row + local.y))

func _facing_towards(chest_local: Vector2i, nb_local: Vector2i, side: int) -> int:
	var cx: int = side * chest_local.x
	var nx: int = side * nb_local.x
	if nx < cx:
		return CHEST_FACE_LEFT
	if nx > cx:
		return CHEST_FACE_RIGHT
	if nb_local.y > chest_local.y:
		return CHEST_FACE_BACK
	return CHEST_FACE_FRONT


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
