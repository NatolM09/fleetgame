extends Node3D

## Stage 4 Slice 1:
## - Strictly 2D XZ-planar simulation (Y = 0) via XZMath.
## - Uniform 2D SpatialHashGrid for nearby ship picking and target queries.
## - Data-driven ship stats from data/ships.json via ShipCatalog.
## - Ship selection (Left-click, Shift+Left-click) and Move / Attack orders (Right-click).
## - Flat parallel arrays for simulation state; plain MeshInstance3D proxies (no MultiMesh batching yet).

enum OrderType { NONE = 0, MOVE = 1, ATTACK = 2 }

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const ARRIVAL_EPSILON := 0.35
const PICK_RADIUS := 3.2
const FORMATION_SPACING := 4.5
const GRID_CELL_SIZE := 20.0

@onready var _camera: Camera3D = $Camera3D
@onready var _ground_plane: MeshInstance3D = $GroundPlane
@onready var _ship_visuals_root: Node3D = $ShipVisuals
@onready var _selection_rings_root: Node3D = $SelectionRings
@onready var _target_marker: MeshInstance3D = $TargetMarker

var catalog := ShipCatalog.new()
var spatial_grid := SpatialHashGrid.new(GRID_CELL_SIZE)

# Flat parallel arrays (SoA) for ship simulation state — strictly 2D on (x, z), y_offset = 0.0.
var ship_ids := PackedStringArray()
var mesh_ids := PackedStringArray()
var teams := PackedInt32Array()
var alive := PackedByteArray()
var selected := PackedByteArray()

var pos_x := PackedFloat32Array()
var pos_z := PackedFloat32Array()
var vel_x := PackedFloat32Array()
var vel_z := PackedFloat32Array()
var yaw := PackedFloat32Array()
var y_offset := PackedFloat32Array()

var speed := PackedFloat32Array()
var turn_rate := PackedFloat32Array()
var weapon_range := PackedFloat32Array()
var weapon_damage := PackedFloat32Array()
var fire_cooldown := PackedFloat32Array()

var order_type := PackedInt32Array()
var target_x := PackedFloat32Array()
var target_z := PackedFloat32Array()
var target_ship := PackedInt32Array()

var _ship_count := 0
var _visual_nodes: Array[MeshInstance3D] = []
var _ring_nodes: Array[MeshInstance3D] = []
var _mesh_cache: Dictionary = {}
var _ring_mesh: TorusMesh
var _ring_mat: StandardMaterial3D


func _ready() -> void:
	_setup_ground_material()
	_setup_target_marker_material()
	_setup_selection_ring_assets()

	if not catalog.load_default():
		push_error("Failed to load ship catalog from data/ships.json.")
		return

	# Player test squadron (all three GDD silhouettes driven by data/ships.json).
	_spawn_ship("dir_skiff", TEAM_PLAYER, -10.0, 12.0, 0.0)
	_spawn_ship("dir_picket", TEAM_PLAYER, 0.0, 14.0, 0.0)
	_spawn_ship("dir_bastion", TEAM_PLAYER, 12.0, 16.0, 0.0)

	# Hostile test targets (reusing data/ships.json archetypes with distinct faction tint).
	_spawn_ship("dir_skiff", TEAM_ENEMY, -12.0, -18.0, PI)
	_spawn_ship("dir_bastion", TEAM_ENEMY, 10.0, -20.0, PI)

	# Pre-select the first player ship so immediate Right-click orders work out of the box.
	if _ship_count > 0:
		selected[0] = 1

	spatial_grid.rebuild(pos_x, pos_z, alive)
	_sync_visuals()
	print("Stage 4 Slice 1 ready. LMB: select (Shift: toggle). RMB ground: move. RMB enemy: attack.")


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return

	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return

	var hit: Variant = _raycast_xz(mb.position)
	if hit == null:
		return
	var hit_pos := hit as Vector3

	if mb.button_index == MOUSE_BUTTON_LEFT:
		handle_select_at(hit_pos.x, hit_pos.z, mb.shift_pressed)
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		handle_order_at(hit_pos.x, hit_pos.z)


func _physics_process(delta: float) -> void:
	spatial_grid.rebuild(pos_x, pos_z, alive)

	for i in range(_ship_count):
		if alive[i] == 0:
			continue

		var ot := order_type[i]
		if ot == OrderType.NONE:
			vel_x[i] = 0.0
			vel_z[i] = 0.0
			y_offset[i] = 0.0
			continue

		var goal_x := target_x[i]
		var goal_z := target_z[i]
		var stop_dist := ARRIVAL_EPSILON

		if ot == OrderType.ATTACK:
			var t_idx := target_ship[i]
			if t_idx < 0 or t_idx >= _ship_count or alive[t_idx] == 0:
				order_type[i] = OrderType.NONE
				target_ship[i] = -1
				vel_x[i] = 0.0
				vel_z[i] = 0.0
				continue
			goal_x = pos_x[t_idx]
			goal_z = pos_z[t_idx]
			stop_dist = weapon_range[i]

		var delta_vec := XZMath.delta_xz(pos_x[i], pos_z[i], goal_x, goal_z)
		var dist := delta_vec.length()

		if dist <= stop_dist:
			if ot == OrderType.MOVE:
				pos_x[i] = goal_x
				pos_z[i] = goal_z
				order_type[i] = OrderType.NONE
			else:
				# Attack order: hold position at weapon_range and face target (combat comes in next slice).
				if dist > 0.001:
					var hold_yaw := XZMath.yaw_towards(delta_vec.x, delta_vec.y)
					yaw[i] = rotate_toward(yaw[i], hold_yaw, turn_rate[i] * delta)
			vel_x[i] = 0.0
			vel_z[i] = 0.0
			y_offset[i] = 0.0
			continue

		var desired_yaw := XZMath.yaw_towards(delta_vec.x, delta_vec.y)
		var new_yaw := rotate_toward(yaw[i], desired_yaw, turn_rate[i] * delta)
		yaw[i] = new_yaw

		var fwd := XZMath.forward_xz(new_yaw)
		var dir := delta_vec / dist
		var alignment := fwd.dot(dir)
		var move_speed := speed[i] * clampf(alignment, 0.25, 1.0)
		var max_step := dist - (0.0 if ot == OrderType.MOVE else stop_dist * 0.98)
		var step := minf(move_speed * delta, maxf(max_step, 0.0))

		var clamped_vel := XZMath.clamp_velocity_xz(Vector3(fwd.x * move_speed, 0.0, fwd.y * move_speed))
		vel_x[i] = clamped_vel.x
		vel_z[i] = clamped_vel.z

		var next_pos := XZMath.clamp_to_xz(Vector3(pos_x[i] + fwd.x * step, 0.0, pos_z[i] + fwd.y * step))
		pos_x[i] = next_pos.x
		pos_z[i] = next_pos.z
		y_offset[i] = 0.0


func _process(_delta: float) -> void:
	_sync_visuals()


func handle_select_at(wx: float, wz: float, additive: bool) -> int:
	spatial_grid.rebuild(pos_x, pos_z, alive)
	var picked := spatial_grid.find_nearest(wx, wz, PICK_RADIUS, pos_x, pos_z, teams, TEAM_PLAYER)
	if not additive:
		for i in range(_ship_count):
			selected[i] = 0
	if picked >= 0:
		selected[picked] = 1 if (not additive or selected[picked] == 0) else 0
	return picked


func handle_order_at(wx: float, wz: float) -> int:
	var selected_indices := _get_selected_indices()
	if selected_indices.is_empty():
		return OrderType.NONE

	spatial_grid.rebuild(pos_x, pos_z, alive)
	var enemy_idx := spatial_grid.find_nearest(wx, wz, PICK_RADIUS, pos_x, pos_z, teams, TEAM_ENEMY)

	if enemy_idx >= 0:
		for idx in selected_indices:
			issue_attack_order(idx, enemy_idx)
		_show_marker(pos_x[enemy_idx], pos_z[enemy_idx], Color(1.0, 0.28, 0.24))
		return OrderType.ATTACK

	var count := selected_indices.size()
	for k in range(count):
		var offset_x := (float(k) - float(count - 1) * 0.5) * FORMATION_SPACING
		issue_move_order(selected_indices[k], wx + offset_x, wz)
	_show_marker(wx, wz, Color(1.0, 0.72, 0.22))
	return OrderType.MOVE


func issue_move_order(ship_idx: int, dest_x: float, dest_z: float) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count:
		return
	var clamped := XZMath.clamp_to_xz(Vector3(dest_x, 0.0, dest_z))
	order_type[ship_idx] = OrderType.MOVE
	target_x[ship_idx] = clamped.x
	target_z[ship_idx] = clamped.z
	target_ship[ship_idx] = -1


func issue_attack_order(ship_idx: int, enemy_idx: int) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count:
		return
	if enemy_idx < 0 or enemy_idx >= _ship_count or alive[enemy_idx] == 0:
		return
	order_type[ship_idx] = OrderType.ATTACK
	target_ship[ship_idx] = enemy_idx
	target_x[ship_idx] = pos_x[enemy_idx]
	target_z[ship_idx] = pos_z[enemy_idx]


func get_ship_count() -> int:
	return _ship_count


func _get_selected_indices() -> PackedInt32Array:
	var indices := PackedInt32Array()
	for i in range(_ship_count):
		if alive[i] != 0 and teams[i] == TEAM_PLAYER and selected[i] != 0:
			indices.append(i)
	return indices


func _spawn_ship(ship_id: String, team: int, x: float, z: float, initial_yaw: float) -> int:
	var stats := catalog.get_ship(ship_id)
	if stats.is_empty():
		return -1

	var idx := _ship_count
	ship_ids.append(ship_id)
	mesh_ids.append(String(stats.get("mesh_id", "wedge_small")))
	teams.append(team)
	alive.append(1)
	selected.append(0)

	pos_x.append(x)
	pos_z.append(z)
	vel_x.append(0.0)
	vel_z.append(0.0)
	yaw.append(initial_yaw)
	y_offset.append(0.0)

	speed.append(float(stats.get("speed", 0.0)))
	turn_rate.append(float(stats.get("turn_rate", 0.0)))
	weapon_range.append(float(stats.get("weapon_range", 0.0)))
	weapon_damage.append(float(stats.get("weapon_damage", 0.0)))
	fire_cooldown.append(float(stats.get("fire_cooldown", 1.0)))

	order_type.append(OrderType.NONE)
	target_x.append(x)
	target_z.append(z)
	target_ship.append(-1)

	_ship_count += 1
	_create_ship_visual(idx, mesh_ids[idx], team)
	return idx


func _create_ship_visual(_idx: int, mesh_id: String, team: int) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _get_or_build_mesh(mesh_id)

	var mat := StandardMaterial3D.new()
	if team == TEAM_PLAYER:
		mat.albedo_color = Color(0.28, 0.78, 1.0)
	else:
		mat.albedo_color = Color(0.95, 0.36, 0.28)
	mat.roughness = 0.45
	mat.metallic = 0.15
	mi.material_override = mat
	_ship_visuals_root.add_child(mi)
	_visual_nodes.append(mi)

	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	ring.material_override = _ring_mat
	var ring_scale := 1.0
	if mesh_id == "hex_dart":
		ring_scale = 1.25
	elif mesh_id == "brick_large":
		ring_scale = 1.75
	ring.scale = Vector3(ring_scale, 1.0, ring_scale)
	ring.visible = false
	_selection_rings_root.add_child(ring)
	_ring_nodes.append(ring)


func _sync_visuals() -> void:
	for i in range(_ship_count):
		var origin := XZMath.to_xz(pos_x[i], pos_z[i])
		origin.y = y_offset[i]

		var mi := _visual_nodes[i]
		mi.visible = alive[i] != 0
		mi.transform = Transform3D(Basis(Vector3.UP, yaw[i]), origin)

		var ring := _ring_nodes[i]
		ring.visible = alive[i] != 0 and selected[i] != 0
		ring.position = Vector3(pos_x[i], 0.05, pos_z[i])


func _raycast_xz(screen_pos: Vector2) -> Variant:
	var ray_origin := _camera.project_ray_origin(screen_pos)
	var ray_dir := _camera.project_ray_normal(screen_pos)
	return XZMath.ray_to_xz_plane(ray_origin, ray_dir)


func _show_marker(wx: float, wz: float, color: Color) -> void:
	_target_marker.position = Vector3(wx, 0.04, wz)
	var mat := _target_marker.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = color
		mat.emission = color
	_target_marker.visible = true


func _get_or_build_mesh(mesh_id: String) -> ArrayMesh:
	if _mesh_cache.has(mesh_id):
		return _mesh_cache[mesh_id]

	var mesh: ArrayMesh
	if mesh_id == "hex_dart":
		mesh = _build_hex_dart_mesh()
	elif mesh_id == "brick_large":
		mesh = _build_brick_mesh()
	else:
		mesh = _build_wedge_mesh()

	_mesh_cache[mesh_id] = mesh
	return mesh


func _build_wedge_mesh() -> ArrayMesh:
	# Low-poly wedge (swarm), pointing along local -Z, lifted slightly above Y = 0.
	var nose := Vector3(0.0, 0.45, -1.8)
	var tl := Vector3(-1.0, 0.85, 1.1)
	var tr := Vector3(1.0, 0.85, 1.1)
	var bl := Vector3(-1.0, 0.1, 1.1)
	var br := Vector3(1.0, 0.1, 1.1)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_flat_tri(st, nose, tr, tl)
	_add_flat_tri(st, nose, bl, br)
	_add_flat_tri(st, nose, tl, bl)
	_add_flat_tri(st, nose, br, tr)
	_add_flat_tri(st, tl, tr, br)
	_add_flat_tri(st, tl, br, bl)
	return st.commit()


func _build_hex_dart_mesh() -> ArrayMesh:
	# Hexagonal dart (escort), pointing along local -Z.
	var nose := Vector3(0.0, 0.55, -2.2)
	var tail := Vector3(0.0, 0.55, 1.8)
	var ring := PackedVector3Array()
	var sides := 6
	for s in range(sides):
		var a := float(s) * TAU / float(sides)
		ring.append(Vector3(cos(a) * 1.15, 0.55 + sin(a) * 0.45, 0.25))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in range(sides):
		var curr := ring[s]
		var nxt := ring[(s + 1) % sides]
		_add_flat_tri(st, nose, curr, nxt)
		_add_flat_tri(st, tail, nxt, curr)
	return st.commit()


func _build_brick_mesh() -> ArrayMesh:
	# Faceted brick (heavy), elongated along local -Z.
	var bm := BoxMesh.new()
	bm.size = Vector3(2.8, 1.4, 4.6)
	var arrays := bm.get_mesh_arrays()
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var st := SurfaceTool.new()
	st.create_from(am, 0)
	st.set_smooth_group(-1)
	st.generate_normals()
	var offset_mesh := st.commit()
	var mdt := MeshDataTool.new()
	mdt.create_from_surface(offset_mesh, 0)
	for v_i in range(mdt.get_vertex_count()):
		var v := mdt.get_vertex(v_i)
		mdt.set_vertex(v_i, v + Vector3(0.0, 0.8, 0.0))
	var out_mesh := ArrayMesh.new()
	mdt.commit_to_surface(out_mesh)
	return out_mesh


func _add_flat_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	st.set_normal(normal)
	st.add_vertex(a)
	st.set_normal(normal)
	st.add_vertex(b)
	st.set_normal(normal)
	st.add_vertex(c)


func _setup_ground_material() -> void:
	var size := 64
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var bg := Color(0.07, 0.10, 0.15, 1.0)
	var line := Color(0.14, 0.21, 0.30, 1.0)
	img.fill(bg)
	for i in range(size):
		img.set_pixel(i, 0, line)
		img.set_pixel(0, i, line)

	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.uv1_scale = Vector3(40.0, 40.0, 1.0)
	mat.roughness = 0.9
	_ground_plane.material_override = mat


func _setup_target_marker_material() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.72, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.22)
	mat.emission_energy_multiplier = 0.6
	_target_marker.material_override = mat


func _setup_selection_ring_assets() -> void:
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 1.9
	_ring_mesh.outer_radius = 2.15
	_ring_mesh.rings = 24
	_ring_mesh.ring_segments = 6

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(0.35, 1.0, 0.6)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(0.35, 1.0, 0.6)
	_ring_mat.emission_energy_multiplier = 0.7
