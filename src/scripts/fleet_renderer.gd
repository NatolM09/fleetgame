class_name FleetRenderer
extends Node3D

## Decoupled MultiMeshInstance3D batch renderer for ships, selection rings, and active shots.
## One MultiMeshInstance3D per (mesh_id, team) archetype/faction and per shot team.

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const INITIAL_SHIP_CAPACITY := 32
const INITIAL_SHOT_CAPACITY := 64

var _ship_batches: Dictionary = {}
var _shot_batches: Dictionary = {}
var _building_batches: Dictionary = {}
var _ring_batch: MultiMeshInstance3D
var _mesh_cache: Dictionary = {}
var _building_mesh_cache: Dictionary = {}
var _shot_mesh: BoxMesh
var _ring_mesh: TorusMesh


func _ready() -> void:
	_setup_shared_meshes()
	_ensure_ring_batch()


func setup_ship_batch(mesh_id: String, team: int) -> void:
	var key := _batch_key(mesh_id, team)
	if _ship_batches.has(key):
		return

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Ships_%s_T%d" % [mesh_id, team]

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _get_or_build_ship_mesh(mesh_id)
	mm.instance_count = INITIAL_SHIP_CAPACITY
	mm.visible_instance_count = 0
	mmi.multimesh = mm

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.78, 1.0) if team == TEAM_PLAYER else Color(0.95, 0.36, 0.28)
	mat.roughness = 0.45
	mat.metallic = 0.15
	mmi.material_override = mat

	add_child(mmi)
	_ship_batches[key] = mmi


func setup_shot_batch(team: int) -> void:
	if _shot_batches.has(team):
		return

	if _shot_mesh == null:
		_setup_shared_meshes()

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Shots_T%d" % team

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _shot_mesh
	mm.instance_count = INITIAL_SHOT_CAPACITY
	mm.visible_instance_count = 0
	mmi.multimesh = mm

	var mat := StandardMaterial3D.new()
	var color := Color(0.45, 0.92, 1.0) if team == TEAM_PLAYER else Color(1.0, 0.55, 0.22)
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.4
	mmi.material_override = mat

	add_child(mmi)
	_shot_batches[team] = mmi


func sync_ships(
	pos_x: PackedFloat32Array,
	pos_z: PackedFloat32Array,
	yaw: PackedFloat32Array,
	y_offset: PackedFloat32Array,
	mesh_ids: PackedStringArray,
	teams: PackedInt32Array,
	alive: PackedByteArray,
	selected: PackedByteArray,
	ship_count: int
) -> void:
	var counts: Dictionary = {}
	for key in _ship_batches.keys():
		counts[key] = 0

	var ring_used := 0
	_ensure_ring_batch()

	for i in range(ship_count):
		if alive[i] == 0:
			continue

		var key := _batch_key(mesh_ids[i], teams[i])
		if not _ship_batches.has(key):
			setup_ship_batch(mesh_ids[i], teams[i])
			counts[key] = 0

		var mmi: MultiMeshInstance3D = _ship_batches[key]
		var slot: int = counts[key]
		_ensure_capacity(mmi.multimesh, slot + 1)

		var origin := Vector3(pos_x[i], y_offset[i], pos_z[i])
		mmi.multimesh.set_instance_transform(slot, Transform3D(Basis(Vector3.UP, yaw[i]), origin))
		counts[key] = slot + 1

		if selected[i] != 0:
			_ensure_capacity(_ring_batch.multimesh, ring_used + 1)
			var ring_scale := 1.0
			if mesh_ids[i] == "hex_dart":
				ring_scale = 1.25
			elif mesh_ids[i] == "brick_large":
				ring_scale = 1.75
			var ring_basis := Basis.IDENTITY.scaled(Vector3(ring_scale, 1.0, ring_scale))
			_ring_batch.multimesh.set_instance_transform(
				ring_used,
				Transform3D(ring_basis, Vector3(pos_x[i], 0.05, pos_z[i]))
			)
			ring_used += 1

	for key in _ship_batches.keys():
		var mmi: MultiMeshInstance3D = _ship_batches[key]
		mmi.multimesh.visible_instance_count = counts[key]

	_ring_batch.multimesh.visible_instance_count = ring_used


func sync_projectiles(
	proj_x: PackedFloat32Array,
	proj_z: PackedFloat32Array,
	proj_yaw: PackedFloat32Array,
	proj_team: PackedInt32Array,
	proj_count: int
) -> void:
	var counts: Dictionary = {}
	for team in _shot_batches.keys():
		counts[team] = 0

	for i in range(proj_count):
		var team := proj_team[i]
		if not _shot_batches.has(team):
			setup_shot_batch(team)
			counts[team] = 0

		var mmi: MultiMeshInstance3D = _shot_batches[team]
		var slot: int = counts[team]
		_ensure_capacity(mmi.multimesh, slot + 1)

		var origin := Vector3(proj_x[i], 0.55, proj_z[i])
		mmi.multimesh.set_instance_transform(slot, Transform3D(Basis(Vector3.UP, proj_yaw[i]), origin))
		counts[team] = slot + 1

	for team in _shot_batches.keys():
		var mmi: MultiMeshInstance3D = _shot_batches[team]
		mmi.multimesh.visible_instance_count = counts[team]


func get_ship_batch_visible_count(mesh_id: String, team: int) -> int:
	var key := _batch_key(mesh_id, team)
	if not _ship_batches.has(key):
		return 0
	var mmi: MultiMeshInstance3D = _ship_batches[key]
	return mmi.multimesh.visible_instance_count


func get_total_visible_ships() -> int:
	var total := 0
	for mmi in _ship_batches.values():
		total += (mmi as MultiMeshInstance3D).multimesh.visible_instance_count
	return total


func get_total_visible_shots() -> int:
	var total := 0
	for mmi in _shot_batches.values():
		total += (mmi as MultiMeshInstance3D).multimesh.visible_instance_count
	return total


func sync_buildings(
	bldg_x: PackedFloat32Array,
	bldg_z: PackedFloat32Array,
	bldg_radius: PackedFloat32Array,
	bldg_types: PackedStringArray,
	bldg_teams: PackedInt32Array,
	bldg_alive: PackedByteArray,
	bldg_count: int
) -> void:
	var counts: Dictionary = {}
	for key in _building_batches.keys():
		counts[key] = 0

	for i in range(bldg_count):
		if bldg_alive[i] == 0:
			continue

		var key := _batch_key(bldg_types[i], bldg_teams[i])
		if not _building_batches.has(key):
			_setup_building_batch(bldg_types[i], bldg_teams[i])
			counts[key] = 0

		var mmi: MultiMeshInstance3D = _building_batches[key]
		var slot: int = counts[key]
		_ensure_capacity(mmi.multimesh, slot + 1)

		var r := bldg_radius[i]
		var b_height := 2.4
		if bldg_types[i] == "extractor":
			b_height = 1.8
		elif bldg_types[i] == "turret":
			b_height = 1.5
		elif bldg_types[i] == "command_relay":
			b_height = 3.4
		var basis := Basis.IDENTITY.scaled(Vector3(r, b_height, r))
		var origin := Vector3(bldg_x[i], b_height * 0.5, bldg_z[i])
		mmi.multimesh.set_instance_transform(slot, Transform3D(basis, origin))
		counts[key] = slot + 1

	for key in _building_batches.keys():
		var mmi: MultiMeshInstance3D = _building_batches[key]
		mmi.multimesh.visible_instance_count = counts[key]


func get_total_visible_buildings() -> int:
	var total := 0
	for mmi in _building_batches.values():
		total += (mmi as MultiMeshInstance3D).multimesh.visible_instance_count
	return total


func _setup_building_batch(bldg_type: String, team: int) -> void:
	var key := _batch_key(bldg_type, team)
	if _building_batches.has(key):
		return

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Buildings_%s_T%d" % [bldg_type, team]

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _get_or_build_building_mesh(bldg_type)
	mm.instance_count = 8
	mm.visible_instance_count = 0
	mmi.multimesh = mm

	var mat := StandardMaterial3D.new()
	if team == TEAM_PLAYER:
		if bldg_type == "shipyard":
			mat.albedo_color = Color(0.18, 0.56, 0.85)
		elif bldg_type == "extractor":
			mat.albedo_color = Color(0.92, 0.76, 0.25)
		elif bldg_type == "turret":
			mat.albedo_color = Color(0.45, 0.85, 0.62)
		elif bldg_type == "command_relay":
			mat.albedo_color = Color(0.66, 0.56, 0.98)
		else:
			mat.albedo_color = Color(0.18, 0.56, 0.85)
	else:
		mat.albedo_color = Color(0.75, 0.22, 0.20)
	mat.roughness = 0.55
	mat.metallic = 0.2
	mmi.material_override = mat

	add_child(mmi)
	_building_batches[key] = mmi


func _get_or_build_building_mesh(bldg_type: String) -> Mesh:
	if _building_mesh_cache.has(bldg_type):
		return _building_mesh_cache[bldg_type]

	var mesh: Mesh
	if bldg_type == "extractor":
		var cm := CylinderMesh.new()
		cm.top_radius = 0.75
		cm.bottom_radius = 1.0
		cm.height = 1.0
		cm.radial_segments = 6
		mesh = cm
	elif bldg_type == "turret":
		var tm := CylinderMesh.new()
		tm.top_radius = 0.45
		tm.bottom_radius = 0.85
		tm.height = 1.0
		tm.radial_segments = 8
		mesh = tm
	elif bldg_type == "command_relay":
		var rm := CylinderMesh.new()
		rm.top_radius = 0.15
		rm.bottom_radius = 0.7
		rm.height = 1.0
		rm.radial_segments = 4
		mesh = rm
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(1.8, 1.0, 1.8)
		mesh = bm

	_building_mesh_cache[bldg_type] = mesh
	return mesh


func _batch_key(mesh_id: String, team: int) -> String:
	return "%s__%d" % [mesh_id, team]


func _ensure_capacity(mm: MultiMesh, required: int) -> void:
	if mm.instance_count >= required:
		return
	var old_count := mm.instance_count
	var old_transforms: Array[Transform3D] = []
	old_transforms.resize(old_count)
	for i in range(old_count):
		old_transforms[i] = mm.get_instance_transform(i)
	mm.instance_count = maxi(old_count * 2, required)
	for i in range(old_count):
		mm.set_instance_transform(i, old_transforms[i])


func _setup_shared_meshes() -> void:
	_shot_mesh = BoxMesh.new()
	_shot_mesh.size = Vector3(0.28, 0.22, 1.5)

	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 1.9
	_ring_mesh.outer_radius = 2.15
	_ring_mesh.rings = 24
	_ring_mesh.ring_segments = 6


func _ensure_ring_batch() -> void:
	if _ring_batch != null:
		return
	if _ring_mesh == null:
		_setup_shared_meshes()

	_ring_batch = MultiMeshInstance3D.new()
	_ring_batch.name = "SelectionRingsBatch"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _ring_mesh
	mm.instance_count = INITIAL_SHIP_CAPACITY
	mm.visible_instance_count = 0
	_ring_batch.multimesh = mm

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 1.0, 0.6)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 1.0, 0.6)
	mat.emission_energy_multiplier = 0.7
	_ring_batch.material_override = mat

	add_child(_ring_batch)


func _get_or_build_ship_mesh(mesh_id: String) -> ArrayMesh:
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
