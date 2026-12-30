extends Node3D

## Stage 4 smoke test:
## - Simulation state lives in flat parallel arrays strictly on (x, z) at Y = 0.
## - Visual bypass verticality is stored in y_offset (placeholder 0.0).
## - Ship stats are loaded from ../data/ships.json (never hard-coded).
## - Rendering uses MultiMeshInstance3D.

const SHIP_ID := "dir_skiff"
const ARRIVAL_EPSILON := 0.25
const PLANE_Y := 0.0

@onready var _camera: Camera3D = $Camera3D
@onready var _ground_plane: MeshInstance3D = $GroundPlane
@onready var _ships_multimesh: MultiMeshInstance3D = $ShipsMultiMesh
@onready var _target_marker: MeshInstance3D = $TargetMarker

# Flat parallel arrays (SoA) for ship simulation state (strictly 2D XZ + y_offset placeholder).
var pos_x := PackedFloat32Array()
var pos_z := PackedFloat32Array()
var yaw := PackedFloat32Array()
var y_offset := PackedFloat32Array()
var target_x := PackedFloat32Array()
var target_z := PackedFloat32Array()
var has_target := PackedByteArray()
var speed := PackedFloat32Array()
var turn_rate := PackedFloat32Array()

var _ship_count := 0
var _xz_plane := Plane(Vector3.UP, PLANE_Y)


func _ready() -> void:
	_setup_ground_material()
	_setup_target_marker_material()

	var ship_data := _load_ship_stats(SHIP_ID)
	_spawn_ship(0.0, 0.0, 0.0, float(ship_data["speed"]), float(ship_data["turn_rate"]))
	_setup_multimesh()
	_sync_multimesh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_issue_move_order_at_screen_pos(mb.position)


func _physics_process(delta: float) -> void:
	for i in range(_ship_count):
		if has_target[i] == 0:
			continue

		var dx := target_x[i] - pos_x[i]
		var dz := target_z[i] - pos_z[i]
		var dist := sqrt(dx * dx + dz * dz)

		if dist <= ARRIVAL_EPSILON:
			pos_x[i] = target_x[i]
			pos_z[i] = target_z[i]
			has_target[i] = 0
			_target_marker.visible = false
			continue

		# Forward vector for local -Z mesh rotated around +Y by yaw is (-sin(yaw), -cos(yaw)).
		var desired_yaw := atan2(-dx, -dz)
		var new_yaw := rotate_toward(yaw[i], desired_yaw, turn_rate[i] * delta)
		yaw[i] = new_yaw

		var fwd_x := -sin(new_yaw)
		var fwd_z := -cos(new_yaw)
		var dir_x := dx / dist
		var dir_z := dz / dist

		# Slow gently while turning sharply so the ship curves smoothly toward clicks.
		var alignment := fwd_x * dir_x + fwd_z * dir_z
		var step := speed[i] * clampf(alignment, 0.25, 1.0) * delta
		step = minf(step, dist)

		pos_x[i] += fwd_x * step
		pos_z[i] += fwd_z * step
		# y_offset remains 0.0 placeholder until traffic bypass is added.
		y_offset[i] = 0.0


func _process(_delta: float) -> void:
	_sync_multimesh()


func _issue_move_order_at_screen_pos(screen_pos: Vector2) -> void:
	var ray_origin := _camera.project_ray_origin(screen_pos)
	var ray_dir := _camera.project_ray_normal(screen_pos)
	var hit: Variant = _xz_plane.intersects_ray(ray_origin, ray_dir)
	if hit == null:
		return

	var hit_pos := hit as Vector3
	for i in range(_ship_count):
		target_x[i] = hit_pos.x
		target_z[i] = hit_pos.z
		has_target[i] = 1

	_target_marker.position = Vector3(hit_pos.x, 0.04, hit_pos.z)
	_target_marker.visible = true


func _spawn_ship(x: float, z: float, initial_yaw: float, ship_speed: float, ship_turn_rate: float) -> void:
	pos_x.append(x)
	pos_z.append(z)
	yaw.append(initial_yaw)
	y_offset.append(0.0)
	target_x.append(x)
	target_z.append(z)
	has_target.append(0)
	speed.append(ship_speed)
	turn_rate.append(ship_turn_rate)
	_ship_count += 1


func _sync_multimesh() -> void:
	var mm := _ships_multimesh.multimesh
	if mm == null:
		return

	for i in range(_ship_count):
		var basis := Basis(Vector3.UP, yaw[i])
		var origin := Vector3(pos_x[i], y_offset[i], pos_z[i])
		mm.set_instance_transform(i, Transform3D(basis, origin))


func _setup_multimesh() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = _ship_count
	mm.mesh = _build_wedge_mesh()

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.78, 1.0)
	mat.roughness = 0.45
	mat.metallic = 0.15
	_ships_multimesh.material_override = mat
	_ships_multimesh.multimesh = mm


func _build_wedge_mesh() -> ArrayMesh:
	# Low-poly wedge pointing along local -Z with flat shading, lifted above Y = 0 plane.
	var nose := Vector3(0.0, 0.45, -1.8)
	var tl := Vector3(-1.0, 0.85, 1.1)
	var tr := Vector3(1.0, 0.85, 1.1)
	var bl := Vector3(-1.0, 0.1, 1.1)
	var br := Vector3(1.0, 0.1, 1.1)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# CW front-face winding in Godot.
	_add_flat_tri(st, nose, tr, tl)
	_add_flat_tri(st, nose, bl, br)
	_add_flat_tri(st, nose, tl, bl)
	_add_flat_tri(st, nose, br, tr)
	_add_flat_tri(st, tl, tr, br)
	_add_flat_tri(st, tl, br, bl)

	return st.commit()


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


func _load_ship_stats(ship_id: String) -> Dictionary:
	var path := ProjectSettings.globalize_path("res://").path_join("../data/ships.json").simplify_path()
	if not FileAccess.file_exists(path):
		push_error("ships.json not found at: %s" % path)
		return {"speed": 0.0, "turn_rate": 0.0}

	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not parsed.has("ships"):
		push_error("Invalid ships.json format at: %s" % path)
		return {"speed": 0.0, "turn_rate": 0.0}

	for entry in parsed["ships"]:
		if entry is Dictionary and entry.get("id", "") == ship_id:
			return entry

	push_error("Ship id '%s' not found in %s" % [ship_id, path])
	return {"speed": 0.0, "turn_rate": 0.0}
