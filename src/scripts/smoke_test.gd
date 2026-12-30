extends Node3D

## Stage 4 Slice 3:
## - Strictly 2D XZ-planar simulation (Y = 0) via XZMath.
## - Uniform 2D SpatialHashGrid for picking, target queries, projectile hits, and local separation.
## - Visual-only y_offset bypass arcs (clamped to +-bypass_height * 1.5), ignored by all sim/hit/range logic.
## - Drag-box selection projected to the XZ plane (preserving LMB click & Shift+LMB multi-select).
## - Data-driven economy/production queue using data/ships.json and act1_m01.json starting_ore.
## - Decoupled MultiMeshInstance3D batching via FleetRenderer.

enum OrderType { NONE = 0, MOVE = 1, ATTACK = 2 }

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const MISSION_ID := "act1_m01"
const ARRIVAL_EPSILON := 0.35
const PICK_RADIUS := 3.2
const DRAG_THRESHOLD_PX := 8.0
const FORMATION_SPACING := 4.5
const GRID_CELL_SIZE := 20.0
const PROJECTILE_SPEED := 65.0
const PROJECTILE_MAX_LIFE := 1.6
const PROJECTILE_HIT_RADIUS := 2.2
const MAX_VISIBLE_SPAWN_EXTENT := 40.0

# Separation operates strictly on XZ; visual bypass arc is y_offset-only.
const SEPARATION_RADIUS := 5.5
const SEPARATION_STRENGTH := 10.0
const BYPASS_TRIGGER_RADIUS := 5.0
const BYPASS_CLAMP_FACTOR := 1.5
const BYPASS_SPRING_SPEED := 6.0

const RALLY_ORIGIN := Vector2(0.0, 22.0)

@onready var _camera: Camera3D = $Camera3D
@onready var _ground_plane: MeshInstance3D = $GroundPlane
@onready var _renderer: FleetRenderer = $FleetRenderer
@onready var _target_marker: MeshInstance3D = $TargetMarker
@onready var _box_overlay: SelectionBoxOverlay = $SelectionLayer/SelectionBoxOverlay

var catalog := ShipCatalog.new()
var mission := MissionLoader.new()
var spatial_grid := SpatialHashGrid.new(GRID_CELL_SIZE)
var production := ProductionQueue.new()

# Ship simulation state (flat parallel arrays, strictly 2D on XZ; y_offset is visual-only).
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
var bypass_height := PackedFloat32Array()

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

# Drag-box selection state (screen-space start/current projected to XZ on release).
var _is_dragging := false
var _drag_shift := false
var _drag_start_screen := Vector2.ZERO
var _drag_current_screen := Vector2.ZERO


func _ready() -> void:
	_setup_ground_material()
	_setup_target_marker_material()

	if not catalog.load_default():
		push_error("Failed to load ship catalog from data/ships.json.")
		return

	if mission.load_mission(MISSION_ID):
		starting_ore = mission.get_starting_ore()
		production.set_ore(starting_ore)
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
	print("Stage 4 Slice 3 ready (%s, ore=%d). LMB/Drag: select. RMB: move/attack. Keys 1/2/3: build skiff/picket/bastion." % [mission.get_title(), production.get_ore()])


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo:
			if ek.keycode == KEY_1:
				queue_production("dir_skiff")
			elif ek.keycode == KEY_2:
				queue_production("dir_picket")
			elif ek.keycode == KEY_3:
				queue_production("dir_bastion")
		return

	if event is InputEventMouseMotion and _is_dragging:
		var mm := event as InputEventMouseMotion
		_drag_current_screen = mm.position
		if _drag_start_screen.distance_to(_drag_current_screen) >= DRAG_THRESHOLD_PX:
			_box_overlay.set_box(_drag_start_screen, _drag_current_screen)
		return

	if not (event is InputEventMouseButton):
		return

	var mb := event as InputEventMouseButton
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_is_dragging = true
			_drag_shift = mb.shift_pressed
			_drag_start_screen = mb.position
			_drag_current_screen = mb.position
		elif _is_dragging:
			_is_dragging = false
			_box_overlay.clear_box()
			if _drag_start_screen.distance_to(mb.position) >= DRAG_THRESHOLD_PX:
				handle_box_select_screen(_drag_start_screen, mb.position, _drag_shift)
			else:
				var hit: Variant = _raycast_xz(mb.position)
				if hit != null:
					var hit_pos := hit as Vector3
					handle_select_at(hit_pos.x, hit_pos.z, _drag_shift)
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		var hit: Variant = _raycast_xz(mb.position)
		if hit != null:
			var hit_pos := hit as Vector3
			handle_order_at(hit_pos.x, hit_pos.z)


func _physics_process(delta: float) -> void:
	mission_elapsed += delta
	_process_mission_waves()
	_process_production(delta)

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

		# Local XZ separation query and visual-only y_offset bypass calculation.
		var sep_vec := Vector2.ZERO
		var nearest_dist := INF
		var nearest_idx := -1
		var neighbors := spatial_grid.query_radius(pos_x[i], pos_z[i], SEPARATION_RADIUS, pos_x, pos_z, i)
		for n_idx in neighbors:
			if alive[n_idx] == 0:
				continue
			var to_self := XZMath.delta_xz(pos_x[n_idx], pos_z[n_idx], pos_x[i], pos_z[i])
			var d := to_self.length()
			if d < nearest_dist:
				nearest_dist = d
				nearest_idx = n_idx
			if d < SEPARATION_RADIUS:
				var push_dir := Vector2.RIGHT if d < 0.001 else (to_self / d)
				if d < 0.001 and i % 2 == 1:
					push_dir = Vector2.LEFT
				var weight := 1.0 - (d / SEPARATION_RADIUS)
				sep_vec += push_dir * (SEPARATION_STRENGTH * weight)

		var target_y := 0.0
		if nearest_idx >= 0 and nearest_dist < BYPASS_TRIGGER_RADIUS:
			var bypass_sign := 1.0 if i < nearest_idx else -1.0
			var congestion := clampf(1.0 - (nearest_dist / BYPASS_TRIGGER_RADIUS), 0.0, 1.0)
			var max_bypass := bypass_height[i] * BYPASS_CLAMP_FACTOR
			target_y = clampf(bypass_sign * max_bypass * congestion, -max_bypass, max_bypass)
		y_offset[i] = move_toward(y_offset[i], target_y, BYPASS_SPRING_SPEED * delta)

		var ot := order_type[i]
		if ot == OrderType.NONE:
			var idle_vel := XZMath.clamp_velocity_xz(Vector3(sep_vec.x, 0.0, sep_vec.y))
			vel_x[i] = idle_vel.x
			vel_z[i] = idle_vel.z
			if idle_vel.length_squared() > 0.0001:
				var nudged := XZMath.clamp_to_xz(Vector3(pos_x[i] + idle_vel.x * delta, 0.0, pos_z[i] + idle_vel.z * delta))
				pos_x[i] = nudged.x
				pos_z[i] = nudged.z

			# Auto-engage any enemy already inside weapon_range on the XZ plane (ignores y_offset).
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
			var hold_vel := XZMath.clamp_velocity_xz(Vector3(sep_vec.x, 0.0, sep_vec.y))
			vel_x[i] = hold_vel.x
			vel_z[i] = hold_vel.z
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

		var clamped_vel := XZMath.clamp_velocity_xz(
			Vector3(fwd.x * move_speed + sep_vec.x, 0.0, fwd.y * move_speed + sep_vec.y)
		)
		vel_x[i] = clamped_vel.x
		vel_z[i] = clamped_vel.z

		var next_pos := XZMath.clamp_to_xz(Vector3(
			pos_x[i] + fwd.x * step + sep_vec.x * delta,
			0.0,
			pos_z[i] + fwd.y * step + sep_vec.y * delta
		))
		pos_x[i] = next_pos.x
		pos_z[i] = next_pos.z


func _process_production(delta: float) -> void:
	var finished := production.tick(delta)
	for ship_id in finished:
		var rally := _find_safe_rally_point(RALLY_ORIGIN.x, RALLY_ORIGIN.y)
		var new_idx := _spawn_ship(ship_id, TEAM_PLAYER, rally.x, rally.y, 0.0)
		if new_idx >= 0:
			print("Production complete: %s spawned at (%.1f, %.1f). Ore: %d" % [ship_id, rally.x, rally.y, production.get_ore()])


func queue_production(ship_id: String) -> bool:
	if production.queue_ship(ship_id, catalog):
		print("Queued %s (queue=%d, ore=%d)" % [ship_id, production.get_queue_size(), production.get_ore()])
		return true
	print("Cannot queue %s (insufficient ore=%d)" % [ship_id, production.get_ore()])
	return false


func _find_safe_rally_point(base_x: float, base_z: float) -> Vector2:
	spatial_grid.rebuild(pos_x, pos_z, alive)
	var candidate := Vector2(base_x, base_z)
	if spatial_grid.find_nearest(candidate.x, candidate.y, SEPARATION_RADIUS, pos_x, pos_z) < 0:
		return candidate
	for ring in range(1, 6):
		var radius := float(ring) * SEPARATION_RADIUS
		for step_i in range(8):
			var angle := float(step_i) * TAU / 8.0
			var cx := base_x + cos(angle) * radius
			var cz := base_z + sin(angle) * radius
			if spatial_grid.find_nearest(cx, cz, SEPARATION_RADIUS * 0.9, pos_x, pos_z) < 0:
				return Vector2(cx, cz)
	return candidate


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


func handle_box_select_screen(start_screen: Vector2, end_screen: Vector2, additive: bool) -> int:
	var min_x := minf(start_screen.x, end_screen.x)
	var max_x := maxf(start_screen.x, end_screen.x)
	var min_y := minf(start_screen.y, end_screen.y)
	var max_y := maxf(start_screen.y, end_screen.y)

	var screen_corners := [
		Vector2(min_x, min_y),
		Vector2(max_x, min_y),
		Vector2(max_x, max_y),
		Vector2(min_x, max_y),
	]
	var quad := PackedVector2Array()
	for sc in screen_corners:
		var hit: Variant = _raycast_xz(sc)
		if hit == null:
			return 0
		var v := hit as Vector3
		quad.append(Vector2(v.x, v.z))

	return handle_box_select_xz_quad(quad, additive)


func handle_box_select_xz_quad(quad: PackedVector2Array, additive: bool) -> int:
	if not additive:
		for i in range(_ship_count):
			selected[i] = 0

	var selected_count := 0
	for i in range(_ship_count):
		if alive[i] == 0 or teams[i] != TEAM_PLAYER:
			continue
		if XZMath.point_in_convex_quad_xz(pos_x[i], pos_z[i], quad):
			selected[i] = 1
			selected_count += 1
	return selected_count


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
	bypass_height.append(float(stats.get("bypass_height", 2.5)))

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
