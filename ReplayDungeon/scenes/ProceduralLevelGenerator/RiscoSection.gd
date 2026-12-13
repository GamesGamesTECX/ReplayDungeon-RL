extends BaseSection
class_name RiscoSection

const SHAPE_SKELETON_ARENA:	int = 0
const SHAPE_CROSSFIRE:		int = 1
const SHAPE_SAW_SLALOM:		int = 2
const SHAPE_WEB_SKELETON:	int = 3
const SHAPE_WEIGHTS: Array = [
	[SHAPE_SKELETON_ARENA, 1], [SHAPE_CROSSFIRE, 1], [SHAPE_SAW_SLALOM, 1], [SHAPE_WEB_SKELETON, 1]
]

const OVERLAY_COIN_DY:		int = 2
const OVERLAY_COIN_TRAPS:	Array = [SPIKE, SAW, WEB]

const ARENA_RING_RADIUS:	int = 3
const ARENA_ROOM_MARGIN:	int = 1
const RING_SQUARE:			int = 0
const RING_DIAMOND:			int = 1
const RING_CIRCLE:			int = 2
const ARENA_FORCE_RING:		bool = true

const GUARD_SKELETON:		int = 0
const GUARD_FIRE_CIRCLE:	int = 1
const GUARD_FIRE_HORIZ:		int = 2
const GUARD_BAT:			int = 3
const ARENA_GUARD_OFFSET:	int = 1
const NUM_FIRE_HORIZ:		int = 3
const TWO_SKELETONS_CHANCE:	float = 0.35

const ARENA_COINS_INNER:	int = 0
const ARENA_COINS_ON_SPIKES: int = 1
const ARENA_INNER_COIN_RADIUS: int = 2

const HOLE_CHANCE_ARENA:	 float = 0.18

const CROSS_BAND_HALF:		int = 3
const CROSS_PATH_HALF:		int = 2
const CROSS_BUFFER:			int = 2
const CROSS_RUN_GAPS:		Array = [2, 3, 3, 4]
const CROSS_MIN_RUNS:		int = 3
const CROSS_PATH_ATTEMPTS:	int = 40
const CROSS_PLAN_ATTEMPTS:	int = 30
const SHOOTER_SPACING_MIN:	int = 2
const SHOOTER_SPACING_MAX:	int = 3
const CROSSFIRE_DOUBLE_CHANCE: float = 0.45
const SHOOTER_MIN_DIST:		int = 2
const CROSS_MIN_SHOOTER_ROWS: int = 3
const SHOOTER_ORIENT_FROM_LEFT:		int = ORIENT_UP
const SHOOTER_ORIENT_FROM_RIGHT:	int = ORIENT_DOWN
const CROSS_VARIANT_SPIKES:	int = 0
const CROSS_VARIANT_SAWS:	int = 1
const CROSS_SPIKES_MIN:		int = 2
const CROSS_SPIKES_MAX:		int = 4
const SPIKE_COIN_CHANCE:	float = 0.7
const SAW_ORIENT_ACROSS:	int = ORIENT_RIGHT
const SAW_REACH:			int = 2
const CROSS_SAWS_MAX:		int = 2
const CROSS_SAW_SPACING:	int = 4
const CROSS_FALL_MIN:		int = 2
const CROSS_FALL_MAX:		int = 6
const CROSS_FALL_STRETCH_MAX: int = 4

const SLALOM_WIDTH:			int = 6
const SLALOM_FIRST_ROW:		int = 3
const SLALOM_SPACING:		int = 2
const SLALOM_BREATHER_CHANCE: float = 0.2
const SLALOM_CLOSED_CHANCE:	float = 0.35
const SLALOM_MIN_SAWS:		int = 4
const SLALOM_MIN_OPEN:		int = 2
const SLALOM_COIN_CHANCE:	float = 0.5
const SLALOM_ATTEMPTS:		int = 40

const WEB_GATE_SPACING:		int = 5
const WEB_TWO_GATES_MIN_DEPTH: int = 15
const WEB_PATH_MAX:			int = 2
const WEB_SIDE_CHANCE:		float = 0.25
const WEB_COIN_CHANCE:		float = 0.3
const WEB_TWO_SKELETONS_CHANCE: float = 0.5
const SKEL_PATH_DIST:		int = 2
const SKEL_TRAP_DIST:		int = 3
const WEB_ATTEMPTS:			int = 40

var shape_id: int = -1
var composition: Dictionary = {}

func _depth_min() -> int:	return 13
func _depth_max() -> int:	return 17
func _width_min() -> int:	return 5
func _width_max() -> int:	return 7
func type_name() -> String:	return "risco"

func build() -> Dictionary:
	shape_id = _weighted(SHAPE_WEIGHTS)

	match shape_id:
		SHAPE_SKELETON_ARENA:	_build_skeleton_arena()
		SHAPE_CROSSFIRE:		_build_crossfire()
		SHAPE_SAW_SLALOM:		_build_saw_slalom()
		SHAPE_WEB_SKELETON:		_build_web_skeleton()

	finalize()
	return get_result()

func get_result() -> Dictionary:
	var result: Dictionary = super.get_result()
	result["composicao"] = composition
	return result

func _add_coin_over_trap(x: int, z: int) -> bool:
	var trap_key: String = _key(Vector3i(x, floor_y + 1, z))
	if not object_cells.has(trap_key):
		return false
	if not (object_cells[trap_key]["mesh"] in OVERLAY_COIN_TRAPS):
		return false
	var coin_cell: Vector3i = Vector3i(x, floor_y + OVERLAY_COIN_DY, z)
	var coin_key: String = _key(coin_cell)
	if object_cells.has(coin_key):
		return false
	object_cells[coin_key] = {"cell": coin_cell, "mesh": COIN, "orientation": ORIENT_DOWN}
	return true

func _build_skeleton_arena() -> void:
	exit_x = entry_x

	var half_room: int = ARENA_RING_RADIUS + ARENA_ROOM_MARGIN
	var room_side: int = half_room * 2 + 1
	var corridor_total: int = depth - room_side
	var corridor_in: int = corridor_total / 2

	for step in range(corridor_in):
		carve_main(entry_x, chunk_start_z - step)

	var arena_cx: int = entry_x
	var room_first_z: int = chunk_start_z - corridor_in
	var room_last_z: int = room_first_z - room_side + 1
	var arena_cz: int = room_first_z - room_side / 2
	carve_rect(arena_cx - half_room, arena_cx + half_room, room_last_z, room_first_z)

	for z_idx in range(room_side):
		mark_main(entry_x, room_first_z - z_idx)

	var ring_shape: int = rng.randi_range(0, 2)
	var ring: Array = _ring_cells(ring_shape, arena_cx, arena_cz, ARENA_RING_RADIUS)
	for cell in ring:
		_try_add_object(cell.x, cell.y, SPIKE, ORIENT_DOWN)

	var guardian: int = rng.randi_range(0, 3)
	var guard_count: int = 1
	match guardian:
		GUARD_SKELETON:
			var sides: Array = [-1, 1]
			if rng.randf() >= TWO_SKELETONS_CHANCE:
				sides = [-1 if rng.randi_range(0, 1) == 0 else 1]
			guard_count = sides.size()
			for side in sides:
				add_hazard(arena_cx + side * ARENA_GUARD_OFFSET, arena_cz, SKELETON)
		GUARD_FIRE_CIRCLE, GUARD_BAT:
			var side: int = -1 if rng.randi_range(0, 1) == 0 else 1
			var mesh: int = FIRE_CIRCLE if guardian == GUARD_FIRE_CIRCLE else BAT_CIRCLE
			add_hazard(arena_cx + side * ARENA_GUARD_OFFSET, arena_cz, mesh)
		GUARD_FIRE_HORIZ:
			guard_count = _place_fire_horizontals(arena_cx, arena_cz)

	var coin_pattern: int = ARENA_COINS_INNER if rng.randf() < 0.5 else ARENA_COINS_ON_SPIKES
	if coin_pattern == ARENA_COINS_INNER:
		for cell in _ring_cells(ring_shape, arena_cx, arena_cz, ARENA_INNER_COIN_RADIUS):
			add_decoration(cell.x, cell.y, COIN)
	else:
		ring.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
			return atan2(a.y - arena_cz, a.x - arena_cx) < atan2(b.y - arena_cz, b.x - arena_cx))
		var start: int = rng.randi_range(0, 1)
		for k in ring.size():
			if k % 2 == start:
				_add_coin_over_trap(ring[k].x, ring[k].y)

	if ARENA_FORCE_RING:
		erase_floor(arena_cx - half_room, arena_cz)
		erase_floor(arena_cx + half_room, arena_cz)

	for dx in range(-half_room, half_room + 1):
		for dz in range(-half_room, half_room + 1):
			if max(abs(dx), abs(dz)) != half_room:
				continue
			var hx: int = arena_cx + dx
			var hz: int = arena_cz + dz
			if has_object(hx, hz):
				continue
			if rng.randf() < HOLE_CHANCE_ARENA:
				erase_floor(hx, hz)

	for step in range(corridor_in + room_side, depth):
		carve_main(exit_x, chunk_start_z - step)

	composition = {
		"forma": "arena",
		"anel": ["quadrado", "losango", "circulo"][ring_shape],
		"guardiao": ["esqueleto", "fogo_circular", "fogo_horizontal", "morcego"][guardian],
		"guardioes": guard_count,
		"moedas": ["anel_interno", "sobre_espinhos"][coin_pattern],
	}

func _ring_cells(shape: int, cx: int, cz: int, r: int) -> Array:
	var cells: Array = []
	for dx in range(-r, r + 1):
		for dz in range(-r, r + 1):
			var on_ring: bool = false
			match shape:
				RING_SQUARE:	on_ring = max(abs(dx), abs(dz)) == r
				RING_DIAMOND:	on_ring = abs(dx) + abs(dz) == r
				RING_CIRCLE:	on_ring = abs(dx * dx + dz * dz - r * r) <= 1
			if on_ring:
				cells.append(Vector2i(cx + dx, cz + dz))
	return cells

func _place_fire_horizontals(cx: int, cz: int) -> int:
	var slots: Array = []
	for dx in [-2, -1, 1, 2]:
		for dz in [-1, 0, 1]:
			slots.append({"x": cx + dx, "z": cz + dz, "orient": ORIENT_UP})
	for dx in [-1, 1]:
		for dz in [-2, -1, 0, 1, 2]:
			slots.append({"x": cx + dx, "z": cz + dz, "orient": ORIENT_RIGHT})

	_shuffle(slots)

	var placed: int = 0
	for slot in slots:
		if placed >= NUM_FIRE_HORIZ:
			break
		if add_hazard(slot["x"], slot["z"], FIRE_HORIZONTAL, slot["orient"]):
			placed += 1
	return placed

func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

func _build_crossfire() -> void:
	var exit_c: int = rng.randi_range(-1, 1)
	exit_x = entry_x + exit_c
	var variant: int = CROSS_VARIANT_SPIKES if rng.randf() < 0.5 else CROSS_VARIANT_SAWS

	var plan: Dictionary = {}
	var best: Dictionary = {}
	for attempt in range(CROSS_PLAN_ATTEMPTS * 2):
		if attempt == CROSS_PLAN_ATTEMPTS and variant == CROSS_VARIANT_SAWS:
			variant = CROSS_VARIANT_SPIKES
		var candidate: Dictionary = _plan_crossfire(exit_c, variant)
		if candidate["valid"]:
			plan = candidate
			break
		if best.is_empty() or candidate["fired"].size() > best["fired"].size():
			best = candidate
	if plan.is_empty():
		push_warning("[risco] fogo cruzado sem plano completo; usando o melhor encontrado")
		plan = best

	var order: Array = plan["order"]
	for cell in order:
		carve_main(_wx(cell.x), _wz(cell.y))

	for saw in plan["saws"]:
		var x0: int = saw.x
		var row: int = saw.y
		for d in range(-SAW_REACH, SAW_REACH + 1):
			carve_floor(_wx(x0 + d), _wz(row))
		_try_add_object(_wx(x0), _wz(row), SAW, SAW_ORIENT_ACROSS)
		for d in range(-SAW_REACH, SAW_REACH + 1):
			if d == 0:
				_add_coin_over_trap(_wx(x0), _wz(row))
			else:
				add_decoration(_wx(x0 + d), _wz(row), COIN)

	for fire in plan["fired"]:
		for side in fire["sides"]:
			var px: int = side * CROSS_BAND_HALF
			carve_floor(_wx(px), _wz(fire["row"]))
			var orient: int = SHOOTER_ORIENT_FROM_LEFT if side == -1 else SHOOTER_ORIENT_FROM_RIGHT
			add_hazard(_wx(px), _wz(fire["row"]), ONE_FIRE_SHOOTER, orient)

	for i in plan["falling"]:
		var cell: Vector2i = order[i]
		replace_floor(_wx(cell.x), _wz(cell.y), PLATFORM_FALLING)

	var coined: int = 0
	for i in plan["spikes"]:
		var cell: Vector2i = order[i]
		_try_add_object(_wx(cell.x), _wz(cell.y), SPIKE, ORIENT_DOWN)
		if rng.randf() < SPIKE_COIN_CHANCE and _add_coin_over_trap(_wx(cell.x), _wz(cell.y)):
			coined += 1
	if coined == 0 and not plan["spikes"].is_empty():
		var first: Vector2i = order[plan["spikes"][0]]
		_add_coin_over_trap(_wx(first.x), _wz(first.y))

	composition = {
		"forma": "fogo_cruzado",
		"variante": "espinhos" if variant == CROSS_VARIANT_SPIKES else "serras",
		"curvas": plan["runs"].size(),
		"linhas_de_tiro": plan["fired"].size(),
		"plataformas": plan["falling"].size(),
	}

func _plan_crossfire(exit_c: int, variant: int) -> Dictionary:
	var saw_rows: Array = []
	if variant == CROSS_VARIANT_SAWS:
		var candidates: Array = []
		for r in range(CROSS_BUFFER + 2, depth - CROSS_BUFFER - 2):
			candidates.append(r)
		_shuffle(candidates)
		var target: int = 1 if depth < 15 else rng.randi_range(1, CROSS_SAWS_MAX)
		for r in candidates:
			if saw_rows.size() >= target:
				break
			var far: bool = true
			for q in saw_rows:
				if absi(r - q) < CROSS_SAW_SPACING:
					far = false
			if far:
				saw_rows.append(r)
		saw_rows.sort()
	var reserved: Dictionary = {}
	for r in saw_rows:
		for k in [r - 1, r, r + 1]:
			reserved[k] = true

	var path: Dictionary = _plan_path(exit_c, reserved)
	var cols: Array = path["cols"]
	var runs: Array = path["runs"]
	var order: Array = _path_order(cols, runs)
	var index_of: Dictionary = {}
	for i in order.size():
		index_of[order[i]] = i
	var run_set: Dictionary = {}
	for r in runs:
		run_set[r] = true
	var danger: Dictionary = {}

	var saws: Array = []
	var saw_row_set: Dictionary = {}
	for r in saw_rows:
		var c: int = cols[r]
		var i: int = index_of[Vector2i(c, r)]
		if not _free_around(i, danger):
			continue
		var lo: int = maxi(c - SAW_REACH, -CROSS_BAND_HALF + SAW_REACH)
		var hi: int = mini(c + SAW_REACH, CROSS_BAND_HALF - SAW_REACH)
		saws.append(Vector2i(rng.randi_range(lo, hi), r))
		saw_row_set[r] = true
		danger[i] = true

	var fired: Array = []
	var side: int = -1 if rng.randf() < 0.5 else 1
	var s: int = CROSS_BUFFER + rng.randi_range(0, 1)
	while s <= depth - CROSS_BUFFER - 1:
		var c: int = cols[s]
		var cell: Vector2i = Vector2i(c, s)
		if run_set.has(s) or saw_row_set.has(s) or not index_of.has(cell) or not _free_around(index_of[cell], danger):
			s += 1
			continue
		var left_ok: bool = c + CROSS_BAND_HALF >= SHOOTER_MIN_DIST
		var right_ok: bool = CROSS_BAND_HALF - c >= SHOOTER_MIN_DIST
		var sides: Array = []
		if left_ok and right_ok and rng.randf() < CROSSFIRE_DOUBLE_CHANCE:
			sides = [-1, 1]
		else:
			var pick: int = side
			if not (left_ok if side == -1 else right_ok):
				pick = -side
			sides = [pick]
			side = -pick
		fired.append({"row": s, "sides": sides})
		danger[index_of[cell]] = true
		s += rng.randi_range(SHOOTER_SPACING_MIN, SHOOTER_SPACING_MAX) + (1 if sides.size() == 2 else 0)

	var spikes: Array = []
	if variant == CROSS_VARIANT_SPIKES:
		var target: int = rng.randi_range(CROSS_SPIKES_MIN, CROSS_SPIKES_MAX)
		var idx: Array = []
		for i in order.size():
			var row: int = order[i].y
			if row >= CROSS_BUFFER and row <= depth - CROSS_BUFFER - 1:
				idx.append(i)
		_shuffle(idx)
		for i in idx:
			if spikes.size() >= target:
				break
			if not _free_around(i, danger):
				continue
			spikes.append(i)
			danger[i] = true

	var falling: Array = _plan_falling(order, danger, spikes, saws, cols, index_of)
	var min_rows: int = CROSS_MIN_SHOOTER_ROWS
	if variant == CROSS_VARIANT_SAWS and depth < 15:
		min_rows -= 1
	var valid: bool = fired.size() >= min_rows and falling.size() >= CROSS_FALL_MIN
	if variant == CROSS_VARIANT_SPIKES and spikes.size() < 2:
		valid = false
	if variant == CROSS_VARIANT_SAWS and saws.is_empty():
		valid = false
	return {"valid": valid, "runs": runs, "order": order, "saws": saws, "fired": fired, "spikes": spikes, "falling": falling}

func _plan_falling(order: Array, danger: Dictionary, spikes: Array, saws: Array, cols: Array, index_of: Dictionary) -> Array:
	var blocked: Dictionary = {}
	for i in danger:
		blocked[i - 1] = true
	for i in spikes:
		blocked[i] = true
	for saw in saws:
		blocked[index_of[Vector2i(cols[saw.y], saw.y)]] = true
	var stretches: Array = []
	var current: Array = []
	for i in order.size():
		var row: int = order[i].y
		if row >= CROSS_BUFFER and row <= depth - CROSS_BUFFER - 1 and not blocked.has(i):
			current.append(i)
		elif not current.is_empty():
			stretches.append(current)
			current = []
	if not current.is_empty():
		stretches.append(current)
	_shuffle(stretches)
	var target: int = rng.randi_range(CROSS_FALL_MIN, CROSS_FALL_MAX)
	var falling: Array = []
	for stretch in stretches:
		if falling.size() >= target:
			break
		var n: int = mini(mini(stretch.size(), CROSS_FALL_STRETCH_MAX), target - falling.size())
		var a: int = rng.randi_range(0, stretch.size() - n)
		for k in range(a, a + n):
			falling.append(stretch[k])
	return falling

func _plan_path(exit_c: int, reserved: Dictionary) -> Dictionary:
	var last_run_row: int = depth - CROSS_BUFFER - 1
	var cols: Array = []
	var runs: Array = []
	for attempt in range(CROSS_PATH_ATTEMPTS):
		cols = []
		cols.resize(depth)
		cols.fill(0)
		runs = []
		var cur: int = 0
		var s: int = CROSS_BUFFER + rng.randi_range(0, 1)
		while s <= last_run_row:
			if reserved.has(s):
				s += 1
				continue
			var options: Array = []
			for c in range(-CROSS_PATH_HALF, CROSS_PATH_HALF + 1):
				if c != cur:
					options.append(c)
			var target: int = options[rng.randi() % options.size()]
			runs.append(s)
			for k in range(s, depth):
				cols[k] = target
			cur = target
			s += CROSS_RUN_GAPS[rng.randi() % CROSS_RUN_GAPS.size()]
		if cur != exit_c:
			s = runs[runs.size() - 1] + 2 if not runs.is_empty() else CROSS_BUFFER
			while s <= last_run_row and reserved.has(s):
				s += 1
			if s <= last_run_row:
				runs.append(s)
				for k in range(s, depth):
					cols[k] = exit_c
			elif not runs.is_empty():
				var r: int = runs[runs.size() - 1]
				if cols[r - 1] == exit_c:
					runs.pop_back()
				for k in range(r, depth):
					cols[k] = exit_c
		if runs.size() >= CROSS_MIN_RUNS and cols[depth - 1] == exit_c:
			return {"cols": cols, "runs": runs}
	return {"cols": cols, "runs": runs}

func _path_order(cols: Array, runs: Array) -> Array:
	var run_set: Dictionary = {}
	for r in runs:
		run_set[r] = true
	var order: Array = [Vector2i(cols[0], 0)]
	for s in range(1, cols.size()):
		var a: int = cols[s - 1]
		var b: int = cols[s]
		if run_set.has(s) and a != b:
			var step: int = 1 if b > a else -1
			var c: int = a
			while true:
				order.append(Vector2i(c, s))
				if c == b:
					break
				c += step
		else:
			order.append(Vector2i(b, s))
	return order

func _free_around(i: int, danger: Dictionary) -> bool:
	return not danger.has(i) and not danger.has(i - 1) and not danger.has(i + 1)

func _wx(col: int) -> int:
	return entry_x + col

func _wz(row: int) -> int:
	return chunk_start_z - row

func _weighted(pairs: Array) -> int:
	var total: int = 0
	for p in pairs:
		total += p[1]
	var roll: int = rng.randi_range(0, total - 1)
	for p in pairs:
		if roll < p[1]:
			return p[0]
		roll -= p[1]
	return pairs[pairs.size() - 1][0]

func _mark_path(cols: Array) -> void:
	for cell in _path_cells(cols):
		mark_main(_wx(cell.x), _wz(cell.y))

func _path_cells(cols: Array) -> Array:
	var cells: Array = []
	var prev: int = cols[0]
	for r in cols.size():
		var c: int = cols[r]
		if r > 0 and c != prev:
			for x in range(mini(prev, c), maxi(prev, c) + 1):
				cells.append(Vector2i(x, r))
		else:
			cells.append(Vector2i(c, r))
		prev = c
	return cells

func _build_saw_slalom() -> void:
	exit_x = entry_x
	var lo: int = -3 if rng.randi_range(0, 1) == 0 else -2
	var hi: int = lo + SLALOM_WIDTH - 1
	for r in range(depth):
		for c in range(lo, hi + 1):
			carve_floor(_wx(c), _wz(r))

	var plan: Array = _plan_slalom(lo)
	var cols: Array = []
	cols.resize(depth)
	cols.fill(0)
	for saw in plan:
		for k in range(saw["row"] - 1, depth):
			cols[k] = saw["path_col"]
	for k in range(plan[plan.size() - 1]["row"] + 1, depth):
		cols[k] = 0
	_mark_path(cols)

	var closed: int = 0
	for saw in plan:
		var row: int = saw["row"]
		var x0: int = saw["x0"]
		if saw["closed"]:
			closed += 1
			for c in range(lo, hi + 1):
				if absi(c - x0) > SAW_REACH:
					erase_floor(_wx(c), _wz(row))
		_try_add_object(_wx(x0), _wz(row), SAW, SAW_ORIENT_ACROSS)
		if rng.randf() < SLALOM_COIN_CHANCE:
			for d in range(-SAW_REACH, SAW_REACH + 1):
				if d == 0:
					_add_coin_over_trap(_wx(x0), _wz(row))
				else:
					add_decoration(_wx(x0 + d), _wz(row), COIN)

	composition = {"forma": "slalom", "serras": plan.size(), "fechadas": closed}

func _plan_slalom(lo: int) -> Array:
	var hi: int = lo + SLALOM_WIDTH - 1
	var plan: Array = []
	for attempt in range(SLALOM_ATTEMPTS):
		plan = []
		var side: int = -1 if rng.randi_range(0, 1) == 0 else 1
		var opened: int = 0
		var r: int = SLALOM_FIRST_ROW
		while r <= depth - 1 - SLALOM_FIRST_ROW:
			if rng.randf() < SLALOM_CLOSED_CHANCE:
				var x0_closed: int = lo + rng.randi_range(2, 3)
				plan.append({"row": r, "x0": x0_closed, "path_col": x0_closed, "closed": true})
			else:
				var x0: int = lo + 2 if side == 1 else lo + 3
				var gap: int = hi if side == 1 else lo
				plan.append({"row": r, "x0": x0, "path_col": gap, "closed": false})
				side = -side
				opened += 1
			r += SLALOM_SPACING + (1 if rng.randf() < SLALOM_BREATHER_CHANCE else 0)
		if plan.size() >= SLALOM_MIN_SAWS and opened >= SLALOM_MIN_OPEN:
			return plan
	plan = []
	var alt: int = -1 if rng.randi_range(0, 1) == 0 else 1
	for r in range(SLALOM_FIRST_ROW, depth - SLALOM_FIRST_ROW, SLALOM_SPACING):
		var x0: int = lo + 2 if alt == 1 else lo + 3
		var gap: int = hi if alt == 1 else lo
		plan.append({"row": r, "x0": x0, "path_col": gap, "closed": false})
		alt = -alt
	return plan

func _build_web_skeleton() -> void:
	exit_x = entry_x + rng.randi_range(-1, 1)
	var half: int = maxi(width, 5) / 2
	var cols: Array = []
	for s in range(depth):
		cols.append(interpolated_x(s) - entry_x)
	for r in range(depth):
		for d in range(-half, half + 1):
			carve_floor(_wx(cols[r] + d), _wz(r))
	_mark_path(cols)

	var plan: Dictionary = _plan_web(half, cols)
	if plan.is_empty():
		push_warning("[risco] teia e esqueleto sem plano; usando o plano fixo")
		plan = {"gates": [depth / 2], "path_webs": [], "skeletons": [Vector2i(cols[3] + half, 3)]}
	var gates: Array = plan["gates"]
	var skeletons: Array = plan["skeletons"]

	for g in gates:
		for d in range(-half, half + 1):
			add_decoration(_wx(cols[g] + d), _wz(g), WEB)
	for r in plan["path_webs"]:
		add_decoration(_wx(cols[r]), _wz(r), WEB)
	for sk in skeletons:
		add_hazard(_wx(sk.x), _wz(sk.y), SKELETON)

	for g in gates:
		var best: Vector2i = Vector2i(cols[g] - half, g)
		var best_dist: int = 1 << 30
		for d in range(-half, half + 1):
			var cell: Vector2i = Vector2i(cols[g] + d, g)
			var dist: int = 1 << 30
			for sk in skeletons:
				dist = mini(dist, absi(cell.x - sk.x) + absi(cell.y - sk.y))
			if dist < best_dist:
				best_dist = dist
				best = cell
		_add_coin_over_trap(_wx(best.x), _wz(best.y))

	var near_path_web: Dictionary = {}
	for r in plan["path_webs"]:
		for k in [r - 1, r, r + 1]:
			near_path_web[k] = true
	for r in range(2, depth - 2):
		if gates.has(r) or near_path_web.has(r):
			continue
		for d in range(-half, half + 1):
			var cell: Vector2i = Vector2i(cols[r] + d, r)
			if is_main_path(_wx(cell.x), _wz(cell.y)):
				continue
			var near_skeleton: bool = false
			for sk in skeletons:
				if maxi(absi(cell.x - sk.x), absi(cell.y - sk.y)) <= 1:
					near_skeleton = true
			if near_skeleton:
				continue
			if rng.randf() < WEB_SIDE_CHANCE and add_decoration(_wx(cell.x), _wz(cell.y), WEB):
				if rng.randf() < WEB_COIN_CHANCE:
					_add_coin_over_trap(_wx(cell.x), _wz(cell.y))

	composition = {"forma": "teia_esqueleto", "portoes": gates.size(), "esqueletos": skeletons.size()}

func _plan_web(half: int, cols: Array) -> Dictionary:
	var path_cells: Array = _path_cells(cols)
	for attempt in range(WEB_ATTEMPTS):
		var n_gates: int = 1
		if depth >= WEB_TWO_GATES_MIN_DEPTH and rng.randf() < 0.5:
			n_gates = 2
		var candidates: Array = []
		for r in range(3, depth - 3):
			candidates.append(r)
		_shuffle(candidates)
		var gates: Array = []
		for r in candidates:
			if gates.size() >= n_gates:
				break
			var far: bool = true
			for g in gates:
				if absi(r - g) < WEB_GATE_SPACING:
					far = false
			if far:
				gates.append(r)
		if gates.size() < n_gates:
			continue
		gates.sort()

		candidates = []
		for r in range(2, depth - 2):
			var ok: bool = true
			for g in gates:
				if absi(r - g) < 2:
					ok = false
			if ok:
				candidates.append(r)
		_shuffle(candidates)
		var n_path: int = rng.randi_range(1, WEB_PATH_MAX)
		var path_webs: Array = []
		for r in candidates:
			if path_webs.size() >= n_path:
				break
			var spaced: bool = true
			for q in path_webs:
				if absi(r - q) < 2:
					spaced = false
			if spaced:
				path_webs.append(r)
		path_webs.sort()

		var trap: Array = []
		for g in gates:
			for d in range(-half, half + 1):
				trap.append(Vector2i(cols[g] + d, g))
		for r in path_webs:
			trap.append(Vector2i(cols[r], r))

		var n_skeletons: int = 2 if rng.randf() < WEB_TWO_SKELETONS_CHANCE else 1
		var first_side: int = -1 if rng.randi_range(0, 1) == 0 else 1
		var skeletons: Array = []
		for k in range(n_skeletons):
			var side: int = first_side if k == 0 else -first_side
			var options: Array = []
			for r in range(3, depth - 3):
				if gates.has(r):
					continue
				var cell: Vector2i = Vector2i(cols[r] + side * half, r)
				if _too_close(cell, path_cells, SKEL_PATH_DIST, false):
					continue
				if _too_close(cell, trap, SKEL_TRAP_DIST, true):
					continue
				if _too_close(cell, skeletons, 2, false):
					continue
				options.append(cell)
			if not options.is_empty():
				skeletons.append(options[rng.randi() % options.size()])
		if skeletons.is_empty():
			continue
		return {"gates": gates, "path_webs": path_webs, "skeletons": skeletons}
	return {}

func _too_close(cell: Vector2i, cells: Array, limit: int, manhattan: bool) -> bool:
	for other in cells:
		var dx: int = absi(cell.x - other.x)
		var dz: int = absi(cell.y - other.y)
		var dist: int = dx + dz if manhattan else maxi(dx, dz)
		if dist < limit:
			return true
	return false
