class_name ObjectTracker

static func cell_key(obj: Node3D) -> Vector2i:
	var obj_pos: Vector3 = tracked_node(obj).global_position
	return Vector2i(int(floor(obj_pos.x)), int(floor(obj_pos.z)))


static func tracked_node(obj: Node3D) -> Node3D:
	if obj.has_meta("rl_tracked_node"):
		var cached: Variant = obj.get_meta("rl_tracked_node")
		if is_instance_valid(cached):
			return cached as Node3D
	var resolved: Node3D = obj
	var follow: PathFollow3D = path_follow(obj)
	if follow and follow.get_child_count() > 0:
		resolved = descend_to_collision(follow.get_child(0))
	elif obj.has_node("CollisionShape3D"):
		resolved = obj.get_node("CollisionShape3D")
	elif "collision_shape" in obj and is_instance_valid(obj.collision_shape):
		resolved = obj.collision_shape
	obj.set_meta("rl_tracked_node", resolved)
	return resolved


static func descend_to_collision(model: Node3D) -> Node3D:
	var shape: CollisionShape3D = model.find_child("CollisionShape3D", true, false) as CollisionShape3D
	return shape if is_instance_valid(shape) else model


static func path_follow(obj: Node3D) -> PathFollow3D:
	if obj.has_meta("rl_path_follow"):
		var cached: Variant = obj.get_meta("rl_path_follow")
		return (cached as PathFollow3D) if is_instance_valid(cached) else null
	var found: PathFollow3D = obj.find_child("PathFollow3D", true, false) as PathFollow3D
	obj.set_meta("rl_path_follow", found)
	return found


static func is_golem_falling(golem: Node) -> bool:
	return is_instance_valid(golem) and "is_falling" in golem and golem.is_falling


static func is_projectile_live(projectile: Node3D) -> bool:
	var shape: CollisionShape3D = projectile.get_node_or_null("CollisionShape3D") as CollisionShape3D
	return is_instance_valid(shape) and not shape.disabled
