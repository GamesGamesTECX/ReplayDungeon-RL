class_name MapReader

static func position_as_string(position) -> String:
	if position is Vector3 or position is Vector3i:
		return str(position.x) + "" + str(position.y) + "" + str(position.z)
	return str(position.x) + "" + str(0) + "" + str(position.y)


static func read_cells(maps_scene: PackedScene, map_name, global_max_z: int, mesh_library: MeshLibrary) -> Dictionary:
	var scene_root = maps_scene.instantiate()
	var map = scene_root.get_node(map_name)
	var cells_coord_list = map.get_used_cells()
	var cells_orientation = cell_orientation(cells_coord_list, map)
	var mesh_list = mesh_indices(map.get_meshes(), mesh_library)
	var cell_data_list: Dictionary = {"cells": {}}
	var cell_position = ""
	var cell_count: int = min(cells_coord_list.size(), mesh_list.size(), cells_orientation.size())
	var authored_max_z: int = -1
	for i in range(cell_count):
		authored_max_z = maxi(authored_max_z, cells_coord_list[i].z)
	var seam_shift: int = global_max_z + authored_max_z + 1
	for i in range(cell_count):
		cells_coord_list[i].z -= seam_shift
		cell_position = position_as_string(cells_coord_list[i])
		cell_data_list["cells"][cell_position] = [cells_coord_list[i], mesh_list[i], cells_orientation[i]]
	return {"cell_data": cell_data_list, "map_instance": map, "scene_root": scene_root}


static func cell_orientation(_coords, _map) -> Array:
	var cells_orientation_basis: Array = []
	for coord in _coords:
		cells_orientation_basis.append(_map.get_cell_item_orientation(coord))
	return cells_orientation_basis


static func mesh_indices(meshes, mesh_library: MeshLibrary) -> Array:
	var indices: Array = []
	for i in range(meshes.size()):
		if i % 2 != 0:
			var name: String = mesh_name(meshes[i])
			indices.append(find_mesh_index(mesh_library, name))
	return indices


static func mesh_name(mesh) -> String:
	return mesh.get_name()


static func find_mesh_index(mesh_library: MeshLibrary, name) -> int:
	return mesh_library.find_item_by_name(name)
