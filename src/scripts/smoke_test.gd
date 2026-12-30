extends Node3D

## Stage 4 Slice 2:
## - Strictly 2D XZ-planar simulation (Y = 0) via XZMath.
## - Uniform 2D SpatialHashGrid for picking, target queries, and projectile hit checks.
## - Data-driven ship stats from data/ships.json (ShipCatalog) and waves from data/missions/act1_m01.json (MissionLoader).
## - Weapon cooldowns, XZ projectile simulation, damage, and destruction resolution.
## - Decoupled MultiMeshInstance3D batching via FleetRenderer for ships, selection rings, and active shots.

enum OrderType { NONE = 0, MOVE = 1, ATTACK = 2 }

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const MISSION_ID := "act1_m01"
const ARRIVAL_EPSILON := 0.35
const PICK_RADIUS := 3.2
const FORMATION_SPACING := 4.5
const GRID_CELL_SIZE := 20.0
const PROJECTILE_SPEED := 65.0
const PROJECTILE_MAX_LIFE := 1.6
const PROJECTILE_HIT_RADIUS := 2.2
const MAX_VISIBLE_SPAWN_EXTENT := 40.0

@onready var _camera: Camera3D = $Camera3D
@onready var _ground_plane: MeshInstance3D = $GroundPlane
@onready var _renderer: FleetRenderer = $FleetRenderer
@onready var _target_marker: MeshInstance3D = $TargetMarker

var catalog := ShipCatalog.new()
var mission := MissionLoader.new()
var spatial_grid := SpatialHashGrid.new(GRID_CELL_SIZE)

# Ship simulation state (flat parallel arrays, strictly 2D on XZ, y_offset = 0.0).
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

var hp := PackedFloat32Array()
var max_hp := PackedFloat32Array()
var speed := PackedFloat32Array()
var turn_rate := PackedFloat32Array()
var weapon_range := PackedFloat32Array()
var weapon_damage := PackedFloat32Array()
var fire_cooldown := PackedFloat32Array()
var cooldown_timer := PackedFloat32Array()

var order_type := PackedInt32Array()
var target_x := PackedFloat32Array()
var target_z := PackedFloat32Array()
var target_ship := PackedInt32Array()

var _ship_count := 0

# Projectile simulation state (flat parallel arrays, swap-remove, strictly XZ at Y = 0).
var proj_x := PackedFloat32Array()
var proj_z := PackedFloat32Array()
var proj_vx := PackedFloat32Array()
var proj_vz := PackedFloat32Array()
var proj_yaw := PackedFloat32Array()
var proj_damage := PackedFloat32Array()
var proj_team := PackedInt32Array()
var proj_life := PackedFloat32Array()
var _proj_count := 0

# Mission wave scheduler state (loaded from data/missions/act1_m01.json).
var mission_elapsed := 0.0
var starting_ore := 0
var _wave_spawned := PackedByteArray()


func _ready() -> void:
	_setup_ground_material()
	_setup_target_marker_material()

	if not catalog.load_default():
		push_error("Failed to load ship catalog from data/ships.json.")
		return

	if mission.load_mission(MISSION_ID):
		starting_ore = mission.get_starting_ore()
		var waves := mission.get_waves()
		_wave_spawned.resize(waves.size())
		_wave_spawned.fill(0)
		for trig in mission.get_triggers():
			if trig is Dictionary and String(trig.get("when", "")) == "mission_start":
				print("Mission trigger [mission_start]: %s" % String(trig.get("dialogue_id", "")))
	else:
		push_error("Failed to load mission '%s'." % MISSION_ID)

	# Player starter squadron (all three GDD silhouettes from data/ships.json).
	_spawn_ship("dir_skiff", TEAM_PLAYER, -10.0, 12.0, 0.0)
	_spawn_ship("dir_picket", TEAM_PLAYER, 0.0, 14.0, 0.0)
	_spawn_ship("dir_bastion", TEAM_PLAYER, 12.0, 16.0, 0.0)

	# Hostile starter targets for immediate combat testing.
	_spawn_ship("dir_skiff", TEAM_ENEMY, -12.0, -14.0, PI)
	_spawn_ship("dir_bastion", TEAM_ENEMY, 10.0, -16.0, PI)

	if _ship_count > 0:
		selected[0] = 1

	spatial_grid.rebuild(pos_x, pos_z, alive)
	_sync_renderer()
	print("Stage 4 Slice 2 ready (%s, ore=%d). LMB: select. RMB ground: move. RMB enemy: attack." % [mission.get_title(), starting_ore])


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
	mission_elapsed += delta
	_process_mission_waves()

	spatial_grid.rebuild(pos_x, pos_z, alive)
	_step_ships(delta)
	_step_projectiles(delta)


func _process(_delta: float) -> void:
	_sync_renderer()


func _step_ships(delta: float) -> void:
	for i in range(_ship_count):
		if alive[i] == 0:
			continue

		if cooldown_timer[i] > 0.0:
			cooldown_timer[i] = maxf(cooldown_timer[i] - delta, 0.0)

		var ot := order_type[i]
		if ot == OrderType.NONE:
			vel_x[i] = 0.0
			vel_z[i] = 0.0
			y_offset[i] = 0.0
			# Auto-engage any enemy already inside weapon_range on the XZ plane.
			var enemy_team := TEAM_ENEMY if teams[i] == TEAM_PLAYER else TEAM_PLAYER
			var auto_target := spatial_grid.find_nearest(
				pos_x[i], pos_z[i], weapon_range[i], pos_x, pos_z, teams, enemy_team
			)
			if auto_target >= 0:
				var d := XZMath.delta_xz(pos_x[i], pos_z[i], pos_x[auto_target], pos_z[auto_target])
				if d.length_squared() > 0.001:
					yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(d.x, d.y), turn_rate[i] * delta)
				_try_fire(i, auto_target)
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
				if dist > 0.001:
					var hold_yaw := XZMath.yaw_towards(delta_vec.x, delta_vec.y)
					yaw[i] = rotate_toward(yaw[i], hold_yaw, turn_rate[i] * delta)
				_try_fire(i, target_ship[i])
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
		var max_step := dist - (0.0 if ot == OrderType.MOVE else stop_dist * 0.95)
		var step := minf(move_speed * delta, maxf(max_step, 0.0))

		var clamped_vel := XZMath.clamp_velocity_xz(Vector3(fwd.x * move_speed, 0.0, fwd.y * move_speed))
		vel_x[i] = clamped_vel.x
		vel_z[i] = clamped_vel.z

		var next_pos := XZMath.clamp_to_xz(Vector3(pos_x[i] + fwd.x * step, 0.0, pos_z[i] + fwd.y * step))
		pos_x[i] = next_pos.x
		pos_z[i] = next_pos.z
		y_offset[i] = 0.0


func _try_fire(shooter_idx: int, target_idx: int) -> void:
	if cooldown_timer[shooter_idx] > 0.0:
		return
	if target_idx < 0 or target_idx >= _ship_count or alive[target_idx] == 0:
		return
	if not XZMath.in_range(pos_x[shooter_idx], pos_z[shooter_idx], pos_x[target_idx], pos_z[target_idx], weapon_range[shooter_idx]):
		return

	var dir := XZMath.direction_xz(pos_x[shooter_idx], pos_z[shooter_idx], pos_x[target_idx], pos_z[target_idx])
	if dir == Vector2.ZERO:
		return

	var spawn_x := pos_x[shooter_idx] + dir.x * 1.4
	var spawn_z := pos_z[shooter_idx] + dir.y * 1.4
	var vel := XZMath.clamp_velocity_xz(Vector3(dir.x * PROJECTILE_SPEED, 0.0, dir.y * PROJECTILE_SPEED))

	proj_x.append(spawn_x)
	proj_z.append(spawn_z)
	proj_vx.append(vel.x)
	proj_vz.append(vel.z)
	proj_yaw.append(XZMath.yaw_towards(dir.x, dir.y))
	proj_damage.append(weapon_damage[shooter_idx])
	proj_team.append(teams[shooter_idx])
	proj_life.append(PROJECTILE_MAX_LIFE)
	_proj_count += 1

	cooldown_timer[shooter_idx] = fire_cooldown[shooter_idx]


func _step_projectiles(delta: float) -> void:
	var i := _proj_count - 1
	while i >= 0:
		proj_life[i] -= delta
		if proj_life[i] <= 0.0:
			_remove_projectile(i)
			i -= 1
			continue

		var next_pos := XZMath.clamp_to_xz(Vector3(proj_x[i] + proj_vx[i] * delta, 0.0, proj_z[i] + proj_vz[i] * delta))
		proj_x[i] = next_pos.x
		proj_z[i] = next_pos.z

		var enemy_team := TEAM_ENEMY if proj_team[i] == TEAM_PLAYER else TEAM_PLAYER
		var hit_idx := spatial_grid.find_nearest(
			proj_x[i], proj_z[i], PROJECTILE_HIT_RADIUS, pos_x, pos_z, teams, enemy_team
		)
		if hit_idx >= 0:
			_apply_damage(hit_idx, proj_damage[i])
			_remove_projectile(i)
		i -= 1


func _apply_damage(ship_idx: int, dmg: float) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	hp[ship_idx] -= dmg
	if hp[ship_idx] <= 0.0:
		hp[ship_idx] = 0.0
		alive[ship_idx] = 0
		selected[ship_idx] = 0
		order_type[ship_idx] = OrderType.NONE
		target_ship[ship_idx] = -1
		vel_x[ship_idx] = 0.0
		vel_z[ship_idx] = 0.0


func _remove_projectile(index: int) -> void:
	var last := _proj_count - 1
	if index != last:
		proj_x[index] = proj_x[last]
		proj_z[index] = proj_z[last]
		proj_vx[index] = proj_vx[last]
		proj_vz[index] = proj_vz[last]
		proj_yaw[index] = proj_yaw[last]
		proj_damage[index] = proj_damage[last]
		proj_team[index] = proj_team[last]
		proj_life[index] = proj_life[last]

	proj_x.resize(last)
	proj_z.resize(last)
	proj_vx.resize(last)
	proj_vz.resize(last)
	proj_yaw.resize(last)
	proj_damage.resize(last)
	proj_team.resize(last)
	proj_life.resize(last)
	_proj_count = last


func _process_mission_waves() -> void:
	var waves := mission.get_waves()
	for w_i in range(waves.size()):
		if _wave_spawned[w_i] != 0:
			continue
		var wave: Variant = waves[w_i]
		if not (wave is Dictionary):
			continue
		if mission_elapsed >= float(wave.get("time_sec", 0.0)):
			trigger_wave_now(w_i)


func trigger_wave_now(wave_idx: int) -> int:
	var waves := mission.get_waves()
	if wave_idx < 0 or wave_idx >= waves.size():
		return 0
	if _wave_spawned[wave_idx] != 0:
		return 0

	var wave: Dictionary = waves[wave_idx]
	var edge := String(wave.get("spawn_edge", "north"))
	var ships_dict: Dictionary = wave.get("ships", {})
	var bounds := mission.get_map_bounds()
	var half_x := minf(bounds.x * 0.5, MAX_VISIBLE_SPAWN_EXTENT)
	var half_z := minf(bounds.y * 0.5, MAX_VISIBLE_SPAWN_EXTENT)

	var total_in_wave := 0
	for k in ships_dict.values():
		total_in_wave += int(k)

	var spawned := 0
	for ship_id_key in ships_dict.keys():
		var ship_id := String(ship_id_key)
		var count := int(ships_dict[ship_id_key])
		for _n in range(count):
			var frac := (float(spawned) - float(total_in_wave - 1) * 0.5)
			var sx := clampf(frac * 4.2, -half_x, half_x)
			var sz := -half_z
			var s_yaw := PI
			if edge == "south":
				sz = half_z
				s_yaw = 0.0
			elif edge == "east":
				sx = half_x
				sz = clampf(frac * 4.2, -half_z, half_z)
				s_yaw = PI * 0.5
			elif edge == "west":
				sx = -half_x
				sz = clampf(frac * 4.2, -half_z, half_z)
				s_yaw = -PI * 0.5

			var new_idx := _spawn_ship(ship_id, TEAM_ENEMY, sx, sz, s_yaw)
			if new_idx >= 0:
				issue_move_order(new_idx, sx * 0.5, 0.0)
				spawned += 1

	_wave_spawned[wave_idx] = 1
	print("Mission wave %d spawned: %d ship(s) from %s." % [wave_idx, spawned, edge])
	return spawned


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
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	var clamped := XZMath.clamp_to_xz(Vector3(dest_x, 0.0, dest_z))
	order_type[ship_idx] = OrderType.MOVE
	target_x[ship_idx] = clamped.x
	target_z[ship_idx] = clamped.z
	target_ship[ship_idx] = -1


func issue_attack_order(ship_idx: int, enemy_idx: int) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	if enemy_idx < 0 or enemy_idx >= _ship_count or alive[enemy_idx] == 0:
		return
	order_type[ship_idx] = OrderType.ATTACK
	target_ship[ship_idx] = enemy_idx
	target_x[ship_idx] = pos_x[enemy_idx]
	target_z[ship_idx] = pos_z[enemy_idx]


func get_ship_count() -> int:
	return _ship_count


func get_projectile_count() -> int:
	return _proj_count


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

	var ship_max_hp := float(stats.get("max_hp", 100.0))
	hp.append(ship_max_hp)
	max_hp.append(ship_max_hp)
	speed.append(float(stats.get("speed", 0.0)))
	turn_rate.append(float(stats.get("turn_rate", 0.0)))
	weapon_range.append(float(stats.get("weapon_range", 0.0)))
	weapon_damage.append(float(stats.get("weapon_damage", 0.0)))
	fire_cooldown.append(float(stats.get("fire_cooldown", 1.0)))
	cooldown_timer.append(0.0)

	order_type.append(OrderType.NONE)
	target_x.append(x)
	target_z.append(z)
	target_ship.append(-1)

	_ship_count += 1
	return idx


func _sync_renderer() -> void:
	_renderer.sync_ships(pos_x, pos_z, yaw, y_offset, mesh_ids, teams, alive, selected, _ship_count)
	_renderer.sync_projectiles(proj_x, proj_z, proj_yaw, proj_team, _proj_count)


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
