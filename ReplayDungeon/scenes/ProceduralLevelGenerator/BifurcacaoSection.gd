extends BaseSection
class_name BifurcacaoSection


const BUFFER_STEPS:			int = 2
const MAX_SPAN:				int = 7

const THREE_BRANCH_CHANCE:	float = 0.60
const DEAD_END_CHANCE_TWO:	float = 0.50
const COMPOSE_ATTEMPTS:		int = 32
const FORCE_CONTRAST_3:		bool = false

const DEAD_GAP_MIN:			int = 1
const DEAD_GAP_MAX:			int = 2
const DEAD_MIMIC_HAZARDS:	bool = true

const LOOK_WINDING:	int = 0
const LOOK_WEBS:	int = 1
const LOOK_SPIKES:	int = 2
const LOOK_SPINNER:	int = 3
const LOOK_FIRE:	int = 4
const LOOK_FALLING:	int = 5
const SAFE_LOOK_WEIGHTS:	Array = [[LOOK_WINDING, 3], [LOOK_WEBS, 2]]
const RISKY_LOOK_WEIGHTS:	Array = [[LOOK_SPIKES, 3], [LOOK_SPINNER, 3], [LOOK_FIRE, 2], [LOOK_FALLING, 3]]

const WIND_RUN_CHANCE:		float = 0.75
const WIND_ATTEMPTS:		int = 12
const SAFE_MIN_EXTRA:		int = 2
const WEBS_MIN:				int = 1
const WEBS_MAX:				int = 2
const WEB_SPACING:			int = 2

const RISKY_SPIKES_MIN:		int = 1
const RISKY_SPIKES_MAX:		int = 3
const SPIKE_SPACING:		int = 2
const EDGE_MARGIN:			int = 1
const RISKY_COIN_DENSITY:	float = 0.5

const DISK_REACH:			int = 2
const MAX_DISK_LANES:		int = 1

const DEAD_FALL_REACH:		int = 2
const MIN_TIP_INDEX:		int = 5
const FALL_MIN_START:		int = MIN_TIP_INDEX - DEAD_FALL_REACH
const FALL_LONG:			bool = true
const GOLEM_CHANCE:			float = 0.45

const TYPE_SAFE:	int = 0
const TYPE_RISKY:	int = 1
const TYPE_DEAD:	int = 2

var fork_row:	int
var merge_row:	int
var span_lo:	int
var span_hi:	int
var branches:	Array = []


func _depth_min() -> int:	return 14
func _depth_max() -> int:	return 18
func _width_min() -> int:	return 1
func _width_max() -> int:	return 1
func type_name() -> String:	return "bifurcacao"


func build() -> Dictionary:
	fork_row = BUFFER_STEPS
	merge_row = depth - BUFFER_STEPS - 1

	_compose_and_layout()
	_generate_branches()

	var exit_c: int = _pick_exit_column()
	exit_x = entry_x + exit_c

	_carve_all(exit_c)
	_mark_reference_route(exit_c)
	_place_content()

	finalize()
	return get_result()


func _compose_and_layout() -> void:
	var fits: bool = false
	for _attempt in range(COMPOSE_ATTEMPTS):
		branches = _compose()
		if _fits():
			fits = true
			break
	if not fits:
		branches = [_new_branch(TYPE_SAFE, LOOK_WINDING), _new_branch(TYPE_RISKY, LOOK_SPIKES)]
		_shuffle(branches)

	for b in branches:
		b["lane_w"] = _lane_width(b["look"], 3)
	while _span_from_lanes() > MAX_SPAN:
		var wide: Array = []
		for b in branches:
			if _is_winding(b["look"]) and b["lane_w"] == 3:
				wide.append(b)
		if wide.is_empty():
			push_warning("[bifurcacao] composicao nao cabe em MAX_SPAN=%d" % MAX_SPAN)
			break
		wide[rng.randi() % wide.size()]["lane_w"] = 2

	var span: int = _span_from_lanes()
	span_lo = -((span - 1) / 2)
	span_hi = span_lo + span - 1
	var col: int = span_lo
	for b in branches:
		b["lo"] = col
		b["hi"] = col + b["lane_w"] - 1
		col = b["hi"] + 2


func _compose() -> Array:
	var n: int = 3 if rng.randf() < THREE_BRANCH_CHANCE else 2
	var types: Array = []
	if n == 3 and FORCE_CONTRAST_3:
		types = [TYPE_SAFE, TYPE_RISKY, TYPE_DEAD]
	elif n == 3:
		types = [_rand_viable(), _rand_viable(), TYPE_DEAD]
	elif rng.randf() < DEAD_END_CHANCE_TWO:
		types = [_rand_viable(), TYPE_DEAD]
	else:
		types = [TYPE_SAFE, TYPE_RISKY]
	_shuffle(types)

	var result: Array = []
	for t in types:
		var cat: int = _rand_viable() if t == TYPE_DEAD else t
		var look: int = _weighted_look(SAFE_LOOK_WEIGHTS if cat == TYPE_SAFE else RISKY_LOOK_WEIGHTS)
		result.append(_new_branch(t, look))
	return result


func _new_branch(t: int, look: int) -> Dictionary:
	return {
		"type":		t,
		"look":		look,
		"lane_w":	1,
		"lo":		0,
		"hi":		0,
		"tip_row":	0,
		"cells":	[],
		"spikes":	[],
		"coins":	[],
		"webs":		[],
		"disks":	[],
		"fall_start":	-1,
		"fall_end":		-1,
		"golem":		-1
	}


func _fits() -> bool:
	var span: int = branches.size() - 1
	var disk_lanes: int = 0
	for b in branches:
		span += _lane_width(b["look"], 2)
		if _is_disk(b["look"]):
			disk_lanes += 1
	return span <= MAX_SPAN and disk_lanes <= MAX_DISK_LANES


func _span_from_lanes() -> int:
	var total: int = branches.size() - 1
	for b in branches:
		total += b["lane_w"]
	return total


func _lane_width(look: int, winding_w: int) -> int:
	if _is_winding(look):
		return winding_w
	if _is_disk(look):
		return 3
	return 1


func _rand_viable() -> int:
	return TYPE_SAFE if rng.randf() < 0.5 else TYPE_RISKY


func _weighted_look(pairs: Array) -> int:
	var total: int = 0
	for p in pairs:
		total += p[1]
	var roll: int = rng.randi_range(0, total - 1)
	for p in pairs:
		if roll < p[1]:
			return p[0]
		roll -= p[1]
	return pairs[pairs.size() - 1][0]


func _is_winding(look: int) -> bool:
	return look == LOOK_WINDING or look == LOOK_WEBS


func _is_disk(look: int) -> bool:
	return look == LOOK_SPINNER or look == LOOK_FIRE


func _generate_branches() -> void:
	var first_row: int = fork_row + 1
	var last_row: int = merge_row - 1

	for b in branches:
		_gen_branch(b, first_row, last_row)

		b["tip_row"] = last_row
		if b["type"] == TYPE_DEAD:
			if b["look"] == LOOK_FALLING:
				b["tip_row"] = b["cells"][b["fall_start"]].y + DEAD_FALL_REACH
			else:
				b["tip_row"] = last_row - rng.randi_range(DEAD_GAP_MIN, DEAD_GAP_MAX)
			var tip: int = b["tip_row"]
			var keep: int = 0
			for cell in b["cells"]:
				if cell.y <= tip:
					keep += 1
			b["cells"] = b["cells"].slice(0, keep)
			b["spikes"] = b["spikes"].filter(func(i): return i < keep)
			b["coins"] = b["coins"].filter(func(i): return i < keep)
			b["webs"] = b["webs"].filter(func(i): return i < keep)
			b["disks"] = b["disks"].filter(func(p): return p.y <= tip)
			if b["golem"] >= keep:
				b["golem"] = -1
			b["fall_end"] = mini(b["fall_end"], keep - 1)
			if not DEAD_MIMIC_HAZARDS:
				b["spikes"] = []
				b["disks"] = []


func _gen_branch(b: Dictionary, first_row: int, last_row: int) -> void:
	var look: int = b["look"]
	var cells: Array = []

	match look:
		LOOK_WINDING, LOOK_WEBS:
			cells = _gen_winding(b["lo"], b["hi"], first_row, last_row)
			if look == LOOK_WEBS:
				b["webs"] = _pick_spaced(cells.size(), WEBS_MIN, WEBS_MAX, WEB_SPACING)

		LOOK_SPIKES:
			for r in range(first_row, last_row + 1):
				cells.append(Vector2i(b["lo"], r))
			b["spikes"] = _pick_spaced(cells.size(), RISKY_SPIKES_MIN, RISKY_SPIKES_MAX, SPIKE_SPACING)

		LOOK_FALLING:
			for r in range(first_row, last_row + 1):
				cells.append(Vector2i(b["lo"], r))
			b["fall_start"] = rng.randi_range(FALL_MIN_START, cells.size() - 2 - DEAD_FALL_REACH)
			b["fall_end"] = (cells.size() - 1) if FALL_LONG else (b["fall_start"] + DEAD_FALL_REACH)
			if rng.randf() < GOLEM_CHANCE:
				b["golem"] = b["fall_start"] + 1

		_:
			var edge: int = b["lo"] if rng.randf() < 0.5 else b["hi"]
			for r in range(first_row, last_row + 1):
				cells.append(Vector2i(edge, r))
			var lo_r: int = first_row + DISK_REACH
			var hi_r: int = last_row - DEAD_GAP_MAX - DISK_REACH - 1
			b["disks"] = [Vector2i(b["lo"] + 1, rng.randi_range(lo_r, hi_r))]

	if not _is_winding(look):
		for i in range(cells.size()):
			if i in b["spikes"] or i == b["golem"]:
				continue
			if rng.randf() < RISKY_COIN_DENSITY:
				b["coins"].append(i)

	b["cells"] = cells

func _gen_winding(lo: int, hi: int, r0: int, r1: int) -> Array:
	var straight_len: int = r1 - r0 + 1
	var best: Array = []
	var best_extra: int = -1
	for _attempt in range(WIND_ATTEMPTS):
		var cells: Array = _try_winding(lo, hi, r0, r1)
		var extra: int = cells.size() - straight_len
		if extra > best_extra:
			best_extra = extra
			best = cells
		if extra >= SAFE_MIN_EXTRA:
			return cells
	return best


func _try_winding(lo: int, hi: int, r0: int, r1: int) -> Array:
	var cur: int = rng.randi_range(lo, hi)
	var cells: Array = []
	var last_run: int = -99

	for r in range(r0, r1 + 1):
		cells.append(Vector2i(cur, r))
		var can_run: bool = r != r0 and r != r1 and r - last_run >= 2 and hi > lo
		if can_run and rng.randf() < WIND_RUN_CHANCE:
			var opts: Array = []
			for c in range(lo, hi + 1):
				if c != cur:
					opts.append(c)
			var target: int = opts[rng.randi() % opts.size()]
			var step: int = 1 if target > cur else -1
			var walk: int = cur + step
			while true:
				cells.append(Vector2i(walk, r))
				if walk == target:
					break
				walk += step
			cur = target
			last_run = r
	return cells

func _pick_spaced(n: int, kmin: int, kmax: int, spacing: int) -> Array:
	var idx: Array = []
	for i in range(EDGE_MARGIN, n - EDGE_MARGIN):
		idx.append(i)
	_shuffle(idx)

	var target: int = rng.randi_range(kmin, kmax)
	var used: Array = []
	for i in idx:
		if used.size() >= target:
			break
		var too_close: bool = false
		for j in used:
			if absi(i - j) < spacing:
				too_close = true
				break
		if too_close:
			continue
		used.append(i)
	used.sort()
	return used


func _pick_exit_column() -> int:
	var forbidden: Dictionary = {}
	for b in branches:
		if b["golem"] >= 0:
			forbidden[b["cells"][b["cells"].size() - 1].x] = true

	var options: Array = []
	for c in [-1, 0, 1]:
		var cc: int = clampi(c, span_lo, span_hi)
		if not forbidden.has(cc) and not options.has(cc):
			options.append(cc)
	if options.is_empty():
		for c in range(span_lo, span_hi + 1):
			if not forbidden.has(c):
				options.append(c)
	return options[rng.randi() % options.size()]


func _carve_all(exit_c: int) -> void:
	for r in range(0, fork_row):
		carve_floor(_wx(0), _wz(r))
	for c in range(span_lo, span_hi + 1):
		carve_floor(_wx(c), _wz(fork_row))
		carve_floor(_wx(c), _wz(merge_row))
	for r in range(merge_row + 1, depth):
		carve_floor(_wx(exit_c), _wz(r))
	for b in branches:
		for cell in b["cells"]:
			carve_floor(_wx(cell.x), _wz(cell.y))
		for p in b["disks"]:
			carve_floor(_wx(p.x), _wz(p.y))
		if b["fall_start"] >= 0:
			for i in range(b["fall_start"], b["fall_end"] + 1):
				var fc: Vector2i = b["cells"][i]
				replace_floor(_wx(fc.x), _wz(fc.y), PLATFORM_FALLING)

func _mark_reference_route(exit_c: int) -> void:
	var ref: Dictionary = {}
	for b in branches:
		if b["type"] == TYPE_SAFE:
			ref = b
			break
	if ref.is_empty():
		for b in branches:
			if b["type"] == TYPE_RISKY:
				ref = b
				break

	for r in range(0, fork_row):
		mark_main(_wx(0), _wz(r))

	var start_c: int = ref["cells"][0].x
	for c in range(mini(0, start_c), maxi(0, start_c) + 1):
		mark_main(_wx(c), _wz(fork_row))

	for cell in ref["cells"]:
		mark_main(_wx(cell.x), _wz(cell.y))

	var end_c: int = ref["cells"][ref["cells"].size() - 1].x
	for c in range(mini(end_c, exit_c), maxi(end_c, exit_c) + 1):
		mark_main(_wx(c), _wz(merge_row))

	for r in range(merge_row + 1, depth):
		mark_main(_wx(exit_c), _wz(r))


func _place_content() -> void:
	for b in branches:
		if b["golem"] >= 0:
			var gc: Vector2i = b["cells"][b["golem"]]
			add_pushable(_wx(gc.x), _wz(gc.y))
		for p in b["disks"]:
			add_hazard(_wx(p.x), _wz(p.y), _disk_mesh(b["look"]), ORIENT_DOWN)
		for i in b["spikes"]:
			var cell: Vector2i = b["cells"][i]
			_try_add_object(_wx(cell.x), _wz(cell.y), SPIKE, ORIENT_DOWN)
		for i in b["webs"]:
			var cell: Vector2i = b["cells"][i]
			add_decoration(_wx(cell.x), _wz(cell.y), WEB)
		for i in b["coins"]:
			var cell: Vector2i = b["cells"][i]
			add_decoration(_wx(cell.x), _wz(cell.y), COIN)


func _disk_mesh(look: int) -> int:
	return SPINNER_DOUBLE if look == LOOK_SPINNER else FIRE_CIRCLE

func get_result() -> Dictionary:
	var result: Dictionary = super.get_result()
	var meta: Array = []
	for b in branches:
		var world_cells: Array = []
		for cell in b["cells"]:
			world_cells.append(Vector3i(_wx(cell.x), floor_y, _wz(cell.y)))
		var world_disks: Array = []
		for p in b["disks"]:
			world_disks.append(Vector3i(_wx(p.x), floor_y, _wz(p.y)))
		var world_golem: Array = []
		if b["golem"] >= 0:
			var gc: Vector2i = b["cells"][b["golem"]]
			world_golem.append(Vector3i(_wx(gc.x), floor_y, _wz(gc.y)))
		meta.append({
			"type":		_type_label(b["type"]),
			"look":		_look_label(b["look"]),
			"cells":	world_cells,
			"disks":	world_disks,
			"golem":	world_golem,
			"fall":		[b["fall_start"], b["fall_end"]]
		})
	result["branches"] = meta
	return result


func _type_label(t: int) -> String:
	match t:
		TYPE_SAFE:	return "seguro"
		TYPE_RISKY:	return "arriscado"
	return "beco"


func _look_label(look: int) -> String:
	match look:
		LOOK_WINDING:	return "sinuoso"
		LOOK_WEBS:		return "teias"
		LOOK_SPIKES:	return "espinhos"
		LOOK_SPINNER:	return "girador"
		LOOK_FALLING:	return "plataformas"
	return "fogo"


func _wx(c: int) -> int:
	return entry_x + c

func _wz(r: int) -> int:
	return chunk_start_z - r

func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
