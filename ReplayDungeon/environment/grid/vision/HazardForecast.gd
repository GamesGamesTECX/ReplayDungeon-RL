class_name HazardForecast

static func position_at(obj: Node3D, ahead: float, player: Node3D) -> Vector3:
	if "move_speed" in obj and "x_range" in obj and "direction" in obj:
		return sweep(obj, ahead)
	var follow: PathFollow3D = ObjectTracker.path_follow(obj)
	if is_instance_valid(follow):
		return along_path(obj, follow, ahead)
	if obj.has_method("move_skeleton"):
		return chase(obj, player)
	return Vector3.INF


static func chase(chaser: Node3D, player: Node3D) -> Vector3:
	if not is_instance_valid(player):
		return Vector3.INF
	if not ("turn" in chaser) or chaser.turn != 0:
		return Vector3.INF
	var step: Vector3 = Vector3.ZERO
	if chaser.position.x > player.position.x:
		step = Vector3.LEFT
	elif chaser.position.x < player.position.x:
		step = Vector3.RIGHT
	elif chaser.position.z > player.position.z:
		step = Vector3.FORWARD
	elif chaser.position.z < player.position.z:
		step = Vector3.BACK
	if step == Vector3.ZERO:
		return Vector3.INF
	return chaser.global_position + step


static func sweep(saw: Node3D, ahead: float) -> Vector3:
	var shape: Node3D = ObjectTracker.tracked_node(saw)
	if shape == saw:
		return Vector3.INF
	var limit: float = absf(saw.x_range)
	var local: Vector3 = shape.position
	var future_x: float = local.x + saw.move_speed * ahead * saw.direction
	if absf(future_x) > limit:
		future_x = signf(future_x) * (2.0 * limit - absf(future_x))
	return saw.global_transform * Vector3(future_x, local.y, local.z)


static func along_path(obj: Node3D, follow: PathFollow3D, ahead: float) -> Vector3:
	var path_node: Node3D = follow.get_parent() as Node3D
	if not is_instance_valid(path_node) or not ("speed" in path_node) or not ("direction" in path_node):
		return Vector3.INF
	var curve: Curve3D = path_node.get("curve")
	if curve == null or curve.get_baked_length() <= 0.0:
		return Vector3.INF
	var length: float = curve.get_baked_length()
	var future_progress: float = simulate_progress(path_node, follow, length, ahead)
	var predicted: Vector3 = path_node.global_transform * curve.sample_baked(future_progress)
	return predicted + (ObjectTracker.tracked_node(obj).global_position - follow.global_position)


static func simulate_progress(path_node: Node3D, follow: PathFollow3D, length: float, ahead: float) -> float:
	var progress: float = follow.progress
	if path_node.loop_mode == 0:
		return fposmod(progress + path_node.speed * ahead * path_node.direction, length)

	var direction: int = path_node.direction
	var remaining: float = ahead
	var turn_timer: Timer = path_node.get_node_or_null("Timer") as Timer
	var turn_pause: float = turn_timer.wait_time if is_instance_valid(turn_timer) else 0.0
	if is_instance_valid(turn_timer) and turn_timer.time_left > 0.0:
		remaining = maxf(remaining - turn_timer.time_left, 0.0)

	var guard: int = 0
	while remaining > 0.0 and guard < VisionTuning.FORECAST_MAX_TURNS:
		guard += 1
		var travel: float = path_node.speed * remaining * direction
		var next: float = progress + travel
		if next >= 0.0 and next <= length:
			return next
		var edge: float = length if next > length else 0.0
		var used: float = absf(edge - progress) / maxf(path_node.speed, 0.0001)
		remaining -= used
		progress = edge
		direction *= -1
		remaining -= turn_pause
	return clampf(progress, 0.0, length)


static func next_route_cell(obj: Node3D) -> Vector3:
	var follow: PathFollow3D = ObjectTracker.path_follow(obj)
	if not is_instance_valid(follow):
		return Vector3.INF
	var path_node: Node3D = follow.get_parent() as Node3D
	if not is_instance_valid(path_node) or not ("direction" in path_node) or not ("loop_mode" in path_node):
		return Vector3.INF
	var curve: Curve3D = path_node.get("curve")
	if curve == null or curve.get_baked_length() <= 0.0:
		return Vector3.INF
	var length: float = curve.get_baked_length()
	var offset: Vector3 = ObjectTracker.tracked_node(obj).global_position - follow.global_position
	var current: Vector2i = ObjectTracker.cell_key(obj)
	var progress: float = follow.progress
	var direction: int = path_node.direction
	var walked: float = 0.0
	while walked <= 2.0 * length:
		progress += VisionTuning.ROUTE_SAMPLE_STEP * direction
		walked += VisionTuning.ROUTE_SAMPLE_STEP
		if path_node.loop_mode == 0:
			progress = fposmod(progress, length)
		elif progress >= length or progress <= 0.0:
			progress = clampf(progress, 0.0, length)
			direction *= -1
		var world: Vector3 = path_node.to_global(curve.sample_baked(progress)) + offset
		if Vector2i(int(floor(world.x)), int(floor(world.z))) != current:
			return world
	return Vector3.INF


static func step_value(step: int) -> float:
	var span: int = maxi(VisionTuning.HAZARD_FORECAST_STEPS - 1, 1)
	return lerpf(VisionTuning.FORECAST_BAND_IMMINENT, VisionTuning.FORECAST_BAND_FAR, float(step - 1) / float(span))


static func route_cells(obj: Node3D) -> Array:
	var follow: PathFollow3D = ObjectTracker.path_follow(obj)
	if not is_instance_valid(follow):
		return []
	var path_node: Path3D = follow.get_parent() as Path3D
	if not is_instance_valid(path_node) or path_node.curve == null:
		return []
	var length: float = path_node.curve.get_baked_length()
	var offset: Vector3 = ObjectTracker.tracked_node(obj).global_position - follow.global_position
	var cells: Dictionary = {}
	var walked: float = 0.0
	while walked <= length:
		var world: Vector3 = path_node.to_global(path_node.curve.sample_baked(walked)) + offset
		cells[Vector2i(int(floor(world.x)), int(floor(world.z)))] = true
		walked += VisionTuning.ROUTE_SAMPLE_STEP
	return cells.keys()
