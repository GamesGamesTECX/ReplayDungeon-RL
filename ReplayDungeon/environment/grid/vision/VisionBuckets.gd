class_name VisionBuckets

static func mark_warning(warning_cells: Dictionary, cell: Vector2i, value: float) -> void:
	if not warning_cells.has(cell) or value < warning_cells[cell]:
		warning_cells[cell] = value


static func append_object_cell(objects_by_cell: Dictionary, obj_data: Dictionary, x: int, z: int) -> void:
	var key: Vector2i = Vector2i(x, z)
	if not objects_by_cell.has(key):
		objects_by_cell[key] = []
	objects_by_cell[key].append(obj_data)


static func chest_front(chest: Node3D, front_cells: Dictionary) -> void:
	if "opened" in chest and chest.opened:
		return
	if "temp_body" in chest and chest.temp_body != null:
		front_cells[ObjectTracker.cell_key(chest)] = true
		return
	if not chest.has_method("get_front_direction"):
		return
	var direction: Vector3 = chest.get_front_direction()
	if direction == Vector3.ZERO:
		return
	var step: Vector2i = Vector2i(int(round(direction.x)), int(round(direction.z)))
	if step == Vector2i.ZERO:
		return
	front_cells[ObjectTracker.cell_key(chest) + step] = true


static func projectile_cells(shooter: Node3D, obj_data: Dictionary, objects_by_cell: Dictionary, warning_cells: Dictionary) -> void:
	for projectile_name: String in VisionTuning.PROJECTILE_NAMES:
		var projectile: Node3D = shooter.get_node_or_null(projectile_name) as Node3D
		if not is_instance_valid(projectile) or not ObjectTracker.is_projectile_live(projectile):
			continue
		var projectile_data: Dictionary = obj_data.duplicate()
		projectile_data["projectile"] = true
		var cell: Vector2i = ObjectTracker.cell_key(projectile)
		append_object_cell(objects_by_cell, projectile_data, cell.x, cell.y)
		projectile_forecast(shooter, projectile, cell, warning_cells)


static func projectile_forecast(shooter: Node3D, projectile: Node3D, current: Vector2i, warning_cells: Dictionary) -> void:
	var player_node: AnimationPlayer = shooter.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if not is_instance_valid(player_node) or not player_node.is_playing():
		return
	var animation: Animation = player_node.get_animation(player_node.current_animation)
	if animation == null:
		return
	var track: int = position_track_for(animation, shooter, projectile)
	if track < 0:
		return
	var horizon: float = player_node.current_animation_position + VisionTuning.DECISION_SECONDS * VisionTuning.HAZARD_FORECAST_STEPS
	var when: float = player_node.current_animation_position
	var shields: Dictionary = shielding_golem_cells(shooter)
	while when <= minf(horizon, animation.length):
		var local: Vector3 = animation.position_track_interpolate(track, when)
		var predicted: Vector3 = shooter.global_transform * local
		var cell: Vector2i = Vector2i(int(floor(predicted.x)), int(floor(predicted.z)))
		if shields.has(cell):
			break
		if cell != current:
			mark_warning(warning_cells, cell, VisionTuning.HAZARD_WARNING)
		when += VisionTuning.PROJECTILE_SWEEP_STEP


static func shielding_golem_cells(shooter: Node3D) -> Dictionary:
	var cells: Dictionary = {}
	var grid: Node = shooter.get_parent()
	if grid == null or not ("objects_instances" in grid):
		return cells
	for obj: Dictionary in grid.objects_instances:
		if obj["mesh"] != MeshIds.GOLEM_MESH or not is_instance_valid(obj["instance"]):
			continue
		var golem: Node = obj["instance"]
		if ObjectTracker.is_golem_falling(golem) or golem.get_hit_count() <= 0:
			continue
		cells[ObjectTracker.cell_key(golem)] = true
	return cells


static func position_track_for(animation: Animation, shooter: Node3D, projectile: Node3D) -> int:
	for track: int in range(animation.get_track_count()):
		if animation.track_get_type(track) != Animation.TYPE_POSITION_3D:
			continue
		var path: NodePath = animation.track_get_path(track)
		var resolved: Node = shooter.get_node_or_null(NodePath(String(path).get_slice(":", 0)))
		if resolved == projectile:
			return track
	return -1


static func pusher_cells(pusher: Node3D, obj_data: Dictionary, objects_by_cell: Dictionary) -> void:
	var origin: Vector2i = ObjectTracker.cell_key(pusher)
	append_object_cell(objects_by_cell, obj_data, origin.x, origin.y)
	var tip: Node3D = pusher.get_node_or_null("TipMesh") as Node3D
	if not is_instance_valid(tip):
		return
	var tip_cell: Vector2i = Vector2i(int(floor(tip.global_position.x)), int(floor(tip.global_position.z)))
	var step: Vector2i = Vector2i(signi(tip_cell.x - origin.x), signi(tip_cell.y - origin.y))
	if step == Vector2i.ZERO:
		return
	for reach: int in range(1, VisionTuning.PUSHER_ARM_REACH + 1):
		var cell: Vector2i = origin + step * reach
		append_object_cell(objects_by_cell, obj_data, cell.x, cell.y)
		if cell == tip_cell:
			return


static func route_cells(obj: Node3D, warning_cells: Dictionary) -> void:
	if not obj.has_meta("rl_route_cells"):
		obj.set_meta("rl_route_cells", HazardForecast.route_cells(obj))
	for cell in obj.get_meta("rl_route_cells"):
		mark_warning(warning_cells, cell, VisionTuning.HAZARD_WARNING)


static func next_cell(obj: Node3D, imminent_cells: Dictionary) -> void:
	var future: Vector3 = HazardForecast.next_route_cell(obj)
	if future == Vector3.INF:
		return
	imminent_cells[Vector2i(int(floor(future.x)), int(floor(future.z)))] = true


static func hazard_forecast(obj: Node3D, warning_cells: Dictionary, player: Node3D) -> void:
	if obj is Trap and obj.is_inert():
		return
	var current: Vector2i = ObjectTracker.cell_key(obj)
	for step: int in range(1, VisionTuning.HAZARD_FORECAST_STEPS + 1):
		var future: Vector3 = HazardForecast.position_at(obj, VisionTuning.DECISION_SECONDS * step, player)
		if future == Vector3.INF:
			return
		var cell: Vector2i = Vector2i(int(floor(future.x)), int(floor(future.z)))
		if cell == current:
			continue
		mark_warning(warning_cells, cell, HazardForecast.step_value(step))


static func spinner_cells(spinner: Node3D, obj_data: Dictionary, objects_by_cell: Dictionary) -> void:
	const ARM_REACH: int = 2
	var center: Vector3 = spinner.global_position
	var cx: int = int(floor(center.x))
	var cz: int = int(floor(center.z))
	var shape: Node3D = spinner.get_node_or_null("Area3D/CollisionShape3D")
	if not is_instance_valid(shape):
		append_object_cell(objects_by_cell, obj_data, cx, cz)
		return
	var axis: Vector3 = shape.global_transform.basis.y.normalized()
	var tip: Vector2i = Vector2i(int(round(axis.x)), int(round(axis.z)))
	append_object_cell(objects_by_cell, obj_data, cx, cz)
	for r in range(1, ARM_REACH + 1):
		append_object_cell(objects_by_cell, obj_data, cx + tip.x * r, cz + tip.y * r)
		append_object_cell(objects_by_cell, obj_data, cx - tip.x * r, cz - tip.y * r)


static func golem_cell_value(golem: Node3D) -> float:
	if not is_instance_valid(golem) or not golem.has_method("is_blocked_by_object_toward"):
		return VisionTuning.GOLEM_ALL_FREE
	var free_ways: int = 0
	for direction: Vector2 in VisionTuning.ACTION_DIRECTIONS:
		if not golem.is_blocked_by_object_toward(direction):
			free_ways += 1
	return VisionTuning.GOLEM_NONE_FREE + (VisionTuning.GOLEM_ALL_FREE - VisionTuning.GOLEM_NONE_FREE) * (float(free_ways) / VisionTuning.ACTION_DIRECTIONS.size())


static func base_cell_value(cell_item: int) -> float:
	if cell_item == -1:
		return -1.0
	if cell_item == MeshIds.PLATFORM_FALLING_MESH:
		return 0.5
	if cell_item == MeshIds.GOLEM_MESH:
		return VisionTuning.GOLEM_ALL_FREE
	if cell_item == MeshIds.WEB_MESH:
		return -0.3
	return 0.0


static func resolve_cell(base_value: float, bucket: Array) -> Dictionary:
	var cell_value: float = base_value
	var is_threat_here: bool = false
	var is_reward_here: bool = false

	for obj_data in bucket:
		var mesh_type = obj_data["mesh"]
		if mesh_type in [MeshIds.COIN_MESH]:
			is_reward_here = true
		elif mesh_type == MeshIds.CHEST_MESH:
			cell_value = 0.2
		elif mesh_type == MeshIds.GOLEM_MESH:
			if not ObjectTracker.is_golem_falling(obj_data["instance"]):
				cell_value = golem_cell_value(obj_data["instance"])
				is_threat_here = true
		elif mesh_type == MeshIds.SPIKE_MESH:
			var spike = obj_data["instance"]
			if "trap_state" in spike:
				var spike_state: int = VisionTuning.restoring_state(spike)
				if spike_state == Trap.TrapState.ACTIVE:
					cell_value = VisionTuning.suppressed_value(spike, VisionTuning.telegraph_value(spike, VisionTuning.SPIKE_ACTIVE_BAND))
					is_threat_here = true
				elif spike_state == Trap.TrapState.HIDDEN:
					cell_value = VisionTuning.suppressed_value(spike, VisionTuning.telegraph_value(spike, VisionTuning.SPIKE_HIDDEN_BAND))
		elif mesh_type == MeshIds.PLATFORM_FALLING_MESH:
			var platform = obj_data["instance"]
			if "active" in platform and platform.active:
				var remaining: float = platform.time_until_fall() if platform.has_method("time_until_fall") else -1.0
				if remaining <= VisionTuning.DECISION_SECONDS:
					cell_value = -1.0
				else:
					cell_value = VisionTuning.telegraph_value(platform, VisionTuning.PLATFORM_FALLING_BAND)
				is_threat_here = true
		elif mesh_type == MeshIds.PUSHER_MESH:
			var pusher = obj_data["instance"]
			var is_extended: bool = VisionTuning.restoring_state(pusher) == Trap.TrapState.ACTIVE
			cell_value = VisionTuning.suppressed_value(pusher,
				VisionTuning.telegraph_value(pusher, VisionTuning.PUSHER_EXTENDED_BAND if is_extended else VisionTuning.PUSHER_RETRACTED_BAND))
			is_threat_here = true
		elif mesh_type in [MeshIds.SLIME_SHOOTER_MESH, MeshIds.FIRE_SHOOTER_MESH, MeshIds.ONE_FIRE_SHOOTER_MESH, MeshIds.ONE_SLIME_SHOOTER_MESH]:
			cell_value = -0.8 if obj_data.get("projectile", false) else VisionTuning.suppressed_value(
				obj_data["instance"], VisionTuning.telegraph_value(obj_data["instance"], VisionTuning.SHOOTER_BAND))
			is_threat_here = true
		elif mesh_type == MeshIds.SPINNER_DOUBLE_MESH:
			var spinner = obj_data["instance"]
			cell_value = VisionTuning.suppressed_value(spinner, VisionTuning.telegraph_value(spinner, VisionTuning.SPINNER_ARM_BAND))
			is_threat_here = true
		elif mesh_type == MeshIds.WEB_MESH:
			var web = obj_data["instance"]
			if "active" in web and not web.active:
				cell_value = 0.0
		elif mesh_type in [MeshIds.SAW_MESH, MeshIds.BAT_ON_SPOT_MESH, MeshIds.BAT_CIRCLE_MESH, MeshIds.SKELETON_MESH, MeshIds.FIRE_HORIZONTAL_MESH, MeshIds.FIRE_CIRCLE_MESH]:
			cell_value = VisionTuning.suppressed_value(obj_data["instance"], -0.8)
			is_threat_here = true

	return {"value": cell_value, "threat": is_threat_here, "reward": is_reward_here}
