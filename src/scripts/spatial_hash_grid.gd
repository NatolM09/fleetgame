class_name SpatialHashGrid
extends RefCounted

## Lightweight uniform 2D spatial hash grid on the XZ plane (Y = 0).
## Avoids O(n^2) pairwise checks for picking, separation, and targeting.

var cell_size: float
var _inv_cell_size: float
var _cells: Dictionary = {}


func _init(p_cell_size: float = 20.0) -> void:
	cell_size = maxf(p_cell_size, 0.1)
	_inv_cell_size = 1.0 / cell_size


func clear() -> void:
	_cells.clear()


func _cell_coord(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x * _inv_cell_size)), int(floor(z * _inv_cell_size)))


func insert(ship_idx: int, x: float, z: float) -> void:
	var key := _cell_coord(x, z)
	if _cells.has(key):
		var bucket: PackedInt32Array = _cells[key]
		bucket.append(ship_idx)
		_cells[key] = bucket
	else:
		var bucket := PackedInt32Array()
		bucket.append(ship_idx)
		_cells[key] = bucket


func rebuild(pos_x: PackedFloat32Array, pos_z: PackedFloat32Array, alive: PackedByteArray) -> void:
	clear()
	var count := pos_x.size()
	for i in range(count):
		if alive[i] != 0:
			insert(i, pos_x[i], pos_z[i])


func query_radius(
	cx: float,
	cz: float,
	radius: float,
	pos_x: PackedFloat32Array,
	pos_z: PackedFloat32Array,
	exclude_idx: int = -1
) -> PackedInt32Array:
	var results := PackedInt32Array()
	if radius < 0.0:
		return results

	var min_x := int(floor((cx - radius) * _inv_cell_size))
	var max_x := int(floor((cx + radius) * _inv_cell_size))
	var min_z := int(floor((cz - radius) * _inv_cell_size))
	var max_z := int(floor((cz + radius) * _inv_cell_size))
	var radius_sq := radius * radius

	for gx in range(min_x, max_x + 1):
		for gz in range(min_z, max_z + 1):
			var key := Vector2i(gx, gz)
			if not _cells.has(key):
				continue
			var bucket: PackedInt32Array = _cells[key]
			for idx in bucket:
				if idx == exclude_idx:
					continue
				if XZMath.distance_sq(cx, cz, pos_x[idx], pos_z[idx]) <= radius_sq:
					results.append(idx)

	return results


func find_nearest(
	cx: float,
	cz: float,
	radius: float,
	pos_x: PackedFloat32Array,
	pos_z: PackedFloat32Array,
	teams: PackedInt32Array = PackedInt32Array(),
	team_filter: int = -1,
	exclude_idx: int = -1
) -> int:
	var candidates := query_radius(cx, cz, radius, pos_x, pos_z, exclude_idx)
	var best_idx := -1
	var best_dist_sq := radius * radius + 0.0001
	var filter_by_team := team_filter >= 0 and teams.size() == pos_x.size()

	for idx in candidates:
		if filter_by_team and teams[idx] != team_filter:
			continue
		var d_sq := XZMath.distance_sq(cx, cz, pos_x[idx], pos_z[idx])
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_idx = idx

	return best_idx
