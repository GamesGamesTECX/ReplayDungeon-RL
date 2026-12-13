class_name SweepMarks

static func warning_value(obj: Node3D) -> float:
	if obj is Trap and obj.is_inert():
		return 1.0
	var progress: float = obj.get_phase_progress()
	if progress < 0.0:
		return 1.0
	return lerpf(VisionTuning.SWEEP_WARNING_BAND.x, VisionTuning.SWEEP_WARNING_BAND.y, progress)


static func spinner_warning(spinner: Node3D, warning_cells: Dictionary) -> void:
	var value: float = warning_value(spinner)
	if value >= 0.0:
		return
	spinner_quadrant(spinner, value, warning_cells)


static func pusher_warning(pusher: Node3D, warning_cells: Dictionary) -> void:
	var value: float = warning_value(pusher)
	if value >= 0.0:
		return
	pusher_path(pusher, value, warning_cells)


static func spinner_quadrant(spinner: Node3D, value: float, warning_cells: Dictionary) -> void:
	var shape: Node3D = spinner.get_node_or_null("Area3D/CollisionShape3D")
	if not is_instance_valid(shape):
		return
	var axis: Vector3 = shape.global_transform.basis.y.normalized()
	var arm: Vector2 = Vector2(axis.x, axis.z)
	if arm.length() < 0.001:
		return
	var centre: Vector2 = Vector2(spinner.global_position.x, spinner.global_position.z)
	var cx: int = int(floor(spinner.global_position.x))
	var cz: int = int(floor(spinner.global_position.z))
	for dz: int in range(-VisionTuning.SPINNER_SWEEP_CELLS, VisionTuning.SPINNER_SWEEP_CELLS + 1):
		for dx: int in range(-VisionTuning.SPINNER_SWEEP_CELLS, VisionTuning.SPINNER_SWEEP_CELLS + 1):
			if dx == 0 and dz == 0:
				continue
			var cell: Vector2i = Vector2i(cx + dx, cz + dz)
			var offset: Vector2 = Vector2(cell.x + 0.5, cell.y + 0.5) - centre
			if offset.length() > VisionTuning.SPINNER_SWEEP_RADIUS:
				continue
			if not is_swept_by_arm(offset, arm):
				continue
			VisionBuckets.mark_warning(warning_cells, cell, value)


static func pusher_path(pusher: Node3D, value: float, warning_cells: Dictionary) -> void:
	if not is_pusher_retracted(pusher):
		return
	var step: Vector2i = pusher_throw_step(pusher)
	if step == Vector2i.ZERO:
		return
	var origin: Vector2i = ObjectTracker.cell_key(pusher)
	for reach: int in range(1, VisionTuning.PUSHER_ARM_REACH + 1):
		VisionBuckets.mark_warning(warning_cells, origin + step * reach, value)


static func spinner_flags(spinner: Node3D, cells: Array[Vector2i], flags: Array[float]) -> void:
	if spinner is Trap and spinner.is_inert():
		return
	var shape: Node3D = spinner.get_node_or_null("Area3D/CollisionShape3D")
	if not is_instance_valid(shape):
		return
	var axis: Vector3 = shape.global_transform.basis.y.normalized()
	var arm: Vector2 = Vector2(axis.x, axis.z)
	if arm.length() < 0.001:
		return
	var progress: float = spinner.get_phase_progress()
	if progress < 0.0:
		return
	var value: float = lerpf(VisionTuning.SWEEP_MARK_MIN, VisionTuning.SWEEP_MARK_MAX, progress)
	var centre: Vector2 = Vector2(spinner.global_position.x, spinner.global_position.z)
	for i: int in range(cells.size()):
		var offset: Vector2 = Vector2(cells[i].x + 0.5, cells[i].y + 0.5) - centre
		if offset.length() > VisionTuning.SPINNER_SWEEP_RADIUS:
			continue
		if not is_swept_by_arm(offset, arm):
			continue
		flags[i] = maxf(flags[i], value)


static func is_swept_by_arm(offset: Vector2, arm: Vector2) -> bool:
	var arm_deg: float = rad_to_deg(atan2(arm.y, arm.x))
	var cell_deg: float = rad_to_deg(atan2(offset.y, offset.x))
	var delta: float = fposmod(arm_deg - cell_deg, VisionTuning.HALF_TURN_DEG)
	if delta > VisionTuning.HALF_TURN_DEG - VisionTuning.SWEEP_EDGE_TOLERANCE_DEG:
		delta -= VisionTuning.HALF_TURN_DEG
	return delta <= VisionTuning.SWEEP_ARC_DEG + VisionTuning.SWEEP_EDGE_TOLERANCE_DEG


static func pusher_flags(pusher: Node3D, cells: Array[Vector2i], flags: Array[float]) -> void:
	if pusher is Trap and pusher.is_inert():
		return
	if not is_pusher_retracted(pusher):
		return
	var progress: float = pusher.get_phase_progress()
	if progress < 0.0:
		return
	var step: Vector2i = pusher_throw_step(pusher)
	if step == Vector2i.ZERO:
		return
	var value: float = lerpf(VisionTuning.SWEEP_MARK_MIN, VisionTuning.SWEEP_MARK_MAX, progress)
	var origin: Vector2i = ObjectTracker.cell_key(pusher)
	for reach: int in range(1, VisionTuning.PUSHER_ARM_REACH + 1):
		var cell: Vector2i = origin + step * reach
		for i: int in range(cells.size()):
			if cells[i] == cell:
				flags[i] = maxf(flags[i], value)


static func is_pusher_retracted(pusher: Node3D) -> bool:
	return "trap_state" in pusher and pusher.trap_state == Trap.TrapState.HIDDEN


static func pusher_throw_step(pusher: Node3D) -> Vector2i:
	return pusher.throw_step() if pusher.has_method("throw_step") else Vector2i.ZERO
