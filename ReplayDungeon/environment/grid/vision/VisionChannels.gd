class_name VisionChannels

const CHANNELS: int = 4
const ENTER_FLOOR: float = 1.0
const ENTER_PLATFORM: float = 0.5
const ENTER_VOID: float = 0.0
const ENTER_PUSHABLE: float = -0.5
const ENTER_BLOCKED: float = -1.0
const KILL_NOW: float = 1.0
const KILL_ROUTE: float = 0.5
const TIME_HORIZON_DECISIONS: float = 5.0
const TIME_SAMPLE_STEP: float = 0.05
const ROUTE_META: String = "rl_route_cells"
const SOMETIME_META: String = "rl_sometime_cells"
const BLOCKING_TRAPS: Array[int] = [MeshIds.PUSHER_MESH, MeshIds.SPINNER_DOUBLE_MESH, MeshIds.CHEST_MESH]
const LETHAL_MOVERS: Array[int] = [MeshIds.SAW_MESH, MeshIds.BAT_ON_SPOT_MESH, MeshIds.BAT_CIRCLE_MESH, MeshIds.SKELETON_MESH, MeshIds.FIRE_HORIZONTAL_MESH, MeshIds.FIRE_CIRCLE_MESH]
const RAIL_ENEMIES: Array[int] = [MeshIds.BAT_CIRCLE_MESH, MeshIds.FIRE_HORIZONTAL_MESH, MeshIds.FIRE_CIRCLE_MESH]
const SHOOTERS: Array[int] = [MeshIds.SLIME_SHOOTER_MESH, MeshIds.FIRE_SHOOTER_MESH, MeshIds.ONE_FIRE_SHOOTER_MESH, MeshIds.ONE_SLIME_SHOOTER_MESH]
const FIRE_SHOOTERS: Array[int] = [MeshIds.FIRE_SHOOTER_MESH, MeshIds.ONE_FIRE_SHOOTER_MESH]


static func collect(objects: Array, player: Node3D) -> Dictionary:
	var timing: Dictionary = {"times": {}, "kills": {}, "sometime": {}}
	for obj_data in objects:
		var obj = obj_data["instance"]
		if not is_instance_valid(obj):
			continue
		collect_object(obj, obj_data["mesh"], timing, player)
		for cell in sometime_cells(obj, obj_data["mesh"]):
			timing["sometime"][cell] = true
	return timing


static func cell_channels(cell_item: int, bucket: Array, key: Vector2i, chest_front: Dictionary, imminent: Dictionary, timing: Dictionary) -> Array[float]:
	var enter: float = enter_value(cell_item, bucket)
	var kill: float = 0.0
	if enter == ENTER_VOID or lethal_now(bucket, key) or imminent.has(key) or timing["kills"].has(key):
		kill = KILL_NOW
	elif timing["sometime"].has(key):
		kill = KILL_ROUTE
	var values: Array[float] = [enter, kill, time_value(timing["times"].get(key, -1.0)), gain_value(bucket, chest_front.has(key))]
	return values


static func sometime_cells(obj, mesh: int) -> Array:
	if obj is Trap and obj.trap_state == Trap.TrapState.DISABLED:
		return []
	if mesh in RAIL_ENEMIES:
		return route(obj)
	if mesh == MeshIds.SPIKE_MESH:
		return [ObjectTracker.cell_key(obj)]
	if not (mesh in [MeshIds.PUSHER_MESH, MeshIds.SPINNER_DOUBLE_MESH, MeshIds.SAW_MESH] or mesh in FIRE_SHOOTERS):
		return []
	if not obj.has_meta(SOMETIME_META):
		obj.set_meta(SOMETIME_META, static_hazard_cells(obj, mesh))
	return obj.get_meta(SOMETIME_META)


static func static_hazard_cells(obj, mesh: int) -> Array:
	if mesh == MeshIds.PUSHER_MESH:
		return pusher_path(obj)
	if mesh == MeshIds.SPINNER_DOUBLE_MESH:
		return spinner_disc(obj)
	if mesh == MeshIds.SAW_MESH:
		return saw_track(obj)
	return shot_line(obj)


static func pusher_path(pusher: Node3D) -> Array:
	var cells: Array = []
	var step: Vector2i = SweepMarks.pusher_throw_step(pusher)
	if step == Vector2i.ZERO:
		return cells
	var origin: Vector2i = ObjectTracker.cell_key(pusher)
	for reach: int in range(1, VisionTuning.PUSHER_ARM_REACH + 1):
		cells.append(origin + step * reach)
	return cells


static func spinner_disc(spinner: Node3D) -> Array:
	var cells: Array = []
	var centre: Vector2 = Vector2(spinner.global_position.x, spinner.global_position.z)
	var base: Vector2i = Vector2i(int(floor(centre.x)), int(floor(centre.y)))
	for dz: int in range(-VisionTuning.SPINNER_SWEEP_CELLS, VisionTuning.SPINNER_SWEEP_CELLS + 1):
		for dx: int in range(-VisionTuning.SPINNER_SWEEP_CELLS, VisionTuning.SPINNER_SWEEP_CELLS + 1):
			var cell: Vector2i = base + Vector2i(dx, dz)
			if (Vector2(cell.x + 0.5, cell.y + 0.5) - centre).length() <= VisionTuning.SPINNER_SWEEP_RADIUS:
				cells.append(cell)
	return cells


static func saw_track(saw: Node3D) -> Array:
	var shape: Node3D = ObjectTracker.tracked_node(saw)
	if shape == saw or not ("x_range" in saw):
		return [ObjectTracker.cell_key(saw)]
	var cells: Dictionary = {}
	var limit: float = absf(saw.x_range)
	var local_x: float = -limit
	while local_x <= limit:
		var world: Vector3 = saw.global_transform * Vector3(local_x, shape.position.y, shape.position.z)
		cells[Vector2i(int(floor(world.x)), int(floor(world.z)))] = true
		local_x += TIME_SAMPLE_STEP
	return cells.keys()


static func shot_line(shooter: Node3D) -> Array:
	var cells: Dictionary = {}
	var player_node: AnimationPlayer = shooter.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if not is_instance_valid(player_node) or not player_node.has_animation("shot"):
		return []
	var animation: Animation = player_node.get_animation("shot")
	var muzzle: Vector2i = ObjectTracker.cell_key(shooter)
	for projectile_name: String in VisionTuning.PROJECTILE_NAMES:
		var projectile: Node3D = shooter.get_node_or_null(projectile_name) as Node3D
		if not is_instance_valid(projectile):
			continue
		var track: int = VisionBuckets.position_track_for(animation, shooter, projectile)
		var when: float = 0.0
		while track >= 0 and when <= animation.length:
			var predicted: Vector3 = shooter.global_transform * animation.position_track_interpolate(track, when)
			var cell: Vector2i = Vector2i(int(floor(predicted.x)), int(floor(predicted.z)))
			if cell != muzzle:
				cells[cell] = true
			when += VisionTuning.PROJECTILE_SWEEP_STEP
	return cells.keys()


static func collect_object(obj, mesh: int, timing: Dictionary, player: Node3D) -> void:
	var cell: Vector2i = ObjectTracker.cell_key(obj)
	var remaining: float = phase_remaining(obj)
	var is_held: bool = obj is Trap and obj.is_suppressed()
	if is_held or (obj is Trap and obj.is_inert()):
		mark_time(timing["times"], cell, remaining)
		return
	if mesh == MeshIds.SPIKE_MESH:
		mark_danger(timing, cell, remaining)
	elif mesh == MeshIds.PUSHER_MESH:
		pusher_times(obj, cell, remaining, timing)
	elif mesh == MeshIds.SPINNER_DOUBLE_MESH:
		spinner_times(obj, remaining, timing)
	elif mesh in SHOOTERS:
		mark_time(timing["times"], cell, remaining)
		if mesh in FIRE_SHOOTERS:
			shot_times(obj, timing)
	elif mesh == MeshIds.PLATFORM_FALLING_MESH and "active" in obj and obj.active:
		mark_time(timing["times"], cell, obj.time_until_fall())
	elif mesh in LETHAL_MOVERS:
		if obj.has_method("move_skeleton"):
			chaser_times(obj, timing, player)
		else:
			arrival_times(obj, timing, player)


static func pusher_times(pusher: Node3D, cell: Vector2i, remaining: float, timing: Dictionary) -> void:
	mark_time(timing["times"], cell, remaining)
	var step: Vector2i = SweepMarks.pusher_throw_step(pusher)
	if step == Vector2i.ZERO:
		return
	var is_retracted: bool = SweepMarks.is_pusher_retracted(pusher)
	for reach: int in range(1, VisionTuning.PUSHER_ARM_REACH + 1):
		var arm_cell: Vector2i = cell + step * reach
		if is_retracted:
			mark_danger(timing, arm_cell, remaining)
		else:
			mark_time(timing["times"], arm_cell, remaining)
			timing["kills"][arm_cell] = true


static func spinner_times(spinner: Node3D, remaining: float, timing: Dictionary) -> void:
	if remaining < 0.0:
		return
	var swept: Dictionary = {}
	SweepMarks.spinner_quadrant(spinner, -1.0, swept)
	for cell: Vector2i in swept:
		mark_danger(timing, cell, remaining)


static func shot_times(shooter: Node3D, timing: Dictionary) -> void:
	var player_node: AnimationPlayer = shooter.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if not is_instance_valid(player_node) or not player_node.has_animation("shot"):
		return
	var animation: Animation = player_node.get_animation("shot")
	var is_flying: bool = player_node.is_playing() and player_node.current_animation == "shot"
	var start: float = player_node.current_animation_position if is_flying else 0.0
	var delay: float = 0.0 if is_flying else phase_remaining(shooter)
	if delay < 0.0:
		return
	var shields: Dictionary = VisionBuckets.shielding_golem_cells(shooter)
	var muzzle: Vector2i = ObjectTracker.cell_key(shooter)
	for projectile_name: String in VisionTuning.PROJECTILE_NAMES:
		var projectile: Node3D = shooter.get_node_or_null(projectile_name) as Node3D
		if not is_instance_valid(projectile):
			continue
		var track: int = VisionBuckets.position_track_for(animation, shooter, projectile)
		if track < 0:
			continue
		var when: float = start
		while when <= animation.length and delay + when - start <= horizon_seconds():
			var predicted: Vector3 = shooter.global_transform * animation.position_track_interpolate(track, when)
			var cell: Vector2i = Vector2i(int(floor(predicted.x)), int(floor(predicted.z)))
			if shields.has(cell):
				break
			if cell != muzzle:
				mark_danger(timing, cell, delay + when - start)
			when += VisionTuning.PROJECTILE_SWEEP_STEP


static func arrival_times(obj: Node3D, timing: Dictionary, player: Node3D) -> void:
	var current: Vector2i = ObjectTracker.cell_key(obj)
	var ahead: float = TIME_SAMPLE_STEP
	while ahead <= horizon_seconds():
		var future: Vector3 = HazardForecast.position_at(obj, ahead, player)
		if future == Vector3.INF:
			return
		var cell: Vector2i = Vector2i(int(floor(future.x)), int(floor(future.z)))
		if cell != current:
			mark_time(timing["times"], current, ahead)
			mark_danger(timing, cell, ahead)
		ahead += TIME_SAMPLE_STEP


static func chaser_times(chaser: Node3D, timing: Dictionary, player: Node3D) -> void:
	var future: Vector3 = HazardForecast.chase(chaser, player)
	var timer: Timer = chaser.get_node_or_null("Timer") as Timer
	if future == Vector3.INF or not is_instance_valid(timer) or timer.is_stopped():
		return
	mark_time(timing["times"], ObjectTracker.cell_key(chaser), timer.time_left)
	mark_danger(timing, Vector2i(int(floor(future.x)), int(floor(future.z))), timer.time_left)


static func phase_remaining(obj) -> float:
	if obj is Trap and obj.is_suppressed():
		return obj.suppression_left
	if obj is Trap and obj.is_inert():
		return -1.0
	if "spin_timer" in obj:
		return maxf(obj.SPIN_INTERVAL - obj.spin_timer, 0.0)
	if "switch_interval" in obj and "animation_timer" in obj:
		return maxf(obj.switch_interval - obj.animation_timer, 0.0)
	return -1.0


static func mark_danger(timing: Dictionary, cell: Vector2i, seconds: float) -> void:
	mark_time(timing["times"], cell, seconds)
	if seconds >= 0.0 and seconds <= VisionTuning.DECISION_SECONDS:
		timing["kills"][cell] = true


static func mark_time(times: Dictionary, cell: Vector2i, seconds: float) -> void:
	if seconds < 0.0 or seconds > horizon_seconds():
		return
	if not times.has(cell) or seconds < times[cell]:
		times[cell] = seconds


static func horizon_seconds() -> float:
	return VisionTuning.DECISION_SECONDS * TIME_HORIZON_DECISIONS


static func time_value(seconds: float) -> float:
	if seconds < 0.0:
		return 1.0
	return clampf(seconds / horizon_seconds(), 0.0, 1.0)


static func route(obj: Node3D) -> Array:
	if not obj.has_meta(ROUTE_META):
		obj.set_meta(ROUTE_META, HazardForecast.route_cells(obj))
	return obj.get_meta(ROUTE_META)


static func enter_value(cell_item: int, bucket: Array) -> float:
	var enter: float = ENTER_VOID if cell_item == -1 else (ENTER_PLATFORM if cell_item == MeshIds.PLATFORM_FALLING_MESH else ENTER_FLOOR)
	for obj_data in bucket:
		var obj = obj_data["instance"]
		if obj_data["mesh"] == MeshIds.GOLEM_MESH and not ObjectTracker.is_golem_falling(obj):
			return ENTER_PUSHABLE if golem_moves(obj) else ENTER_BLOCKED
		if is_blocking(obj, obj_data):
			return ENTER_BLOCKED
		if obj_data["mesh"] == MeshIds.PLATFORM_FALLING_MESH and "active" in obj and obj.active:
			var remaining: float = obj.time_until_fall() if obj.has_method("time_until_fall") else -1.0
			enter = ENTER_VOID if remaining <= VisionTuning.DECISION_SECONDS else ENTER_PLATFORM
	return enter


static func golem_moves(golem) -> bool:
	if not golem.has_method("is_blocked_by_object_toward"):
		return true
	for direction: Vector2 in VisionTuning.ACTION_DIRECTIONS:
		if not golem.is_blocked_by_object_toward(direction):
			return true
	return false


static func is_blocking(obj, obj_data: Dictionary) -> bool:
	var mesh: int = obj_data["mesh"]
	if mesh in SHOOTERS:
		return not obj_data.get("projectile", false)
	return mesh in BLOCKING_TRAPS


static func lethal_now(bucket: Array, key: Vector2i) -> bool:
	for obj_data in bucket:
		var obj = obj_data["instance"]
		var mesh: int = obj_data["mesh"]
		if obj_data.get("projectile", false):
			return true
		if obj is Trap and obj.is_inert():
			if is_back_lethal_soon(obj):
				return true
			continue
		if mesh == MeshIds.SPIKE_MESH and obj.trap_state == Trap.TrapState.ACTIVE:
			return true
		if mesh == MeshIds.PUSHER_MESH and key != ObjectTracker.cell_key(obj) and obj.trap_state == Trap.TrapState.ACTIVE:
			return true
		if mesh == MeshIds.SPINNER_DOUBLE_MESH or mesh in LETHAL_MOVERS:
			return true
	return false


static func is_back_lethal_soon(trap: Trap) -> bool:
	return trap.is_suppressed() and trap.suppressed_from == Trap.TrapState.ACTIVE and trap.suppression_left <= VisionTuning.DECISION_SECONDS


static func gain_value(bucket: Array, is_chest_paying: bool) -> float:
	var gain: float = 1.0 if is_chest_paying else 0.0
	for obj_data in bucket:
		var obj = obj_data["instance"]
		var mesh: int = obj_data["mesh"]
		if mesh == MeshIds.COIN_MESH:
			gain += 1.0
		elif mesh == MeshIds.WEB_MESH and "active" in obj and obj.active:
			gain -= 1.0
	return clampf(gain, -1.0, 1.0)
