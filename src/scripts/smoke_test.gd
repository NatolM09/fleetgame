extends Node3D

## Stage 4 Slice 5:
## - Strictly 2D XZ-planar simulation (Y = 0) via XZMath.
## - Uniform 2D SpatialHashGrid for picking, target queries, projectile hits, turret targeting, and separation.
## - Visual-only y_offset bypass arcs (clamped to +-bypass_height * 1.5), ignored by all sim/hit/range logic.
## - Drag-box selection projected to the XZ plane (preserving LMB click & Shift+LMB multi-select).
## - All 4 v1 buildings (Shipyard, Extractor, Turret, Command Relay) via data/buildings.json.
## - Named Captains (ID, traits, survival flag, morale, modifiers) via data/captains.json.
## - Sector Stances (ANCHOR, SCREEN, PICKET, BREACH) integrated into movement & auto-engage.
## - Win/loss evaluation driven by act1_m01.json objectives and Shipyard survival.
## - Decoupled MultiMeshInstance3D batching via FleetRenderer.

enum OrderType { NONE = 0, MOVE = 1, ATTACK = 2, ATTACK_BUILDING = 3 }
enum SectorStance { ANCHOR = 0, SCREEN = 1, PICKET = 2, BREACH = 3 }
enum MatchState { PLAYING = 0, VICTORY = 1, DEFEAT = 2 }

const TEAM_PLAYER := 0
const TEAM_ENEMY := 1
const MISSION_ID := "act1_m01"
const BRIEFING_SCENE_PATH := "res://scenes/briefing_screen.tscn"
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

# Sector Stance range multipliers (relative to ship weapon_range on XZ plane).
const SCREEN_DETECT_MULT := 1.25
const SCREEN_LEASH_MULT := 1.4
const PICKET_DETECT_MULT := 2.0
const PICKET_LEASH_MULT := 2.2

@onready var _camera: Camera3D = $Camera3D
@onready var _ground_plane: MeshInstance3D = $GroundPlane
@onready var _renderer: FleetRenderer = $FleetRenderer
@onready var _target_marker: MeshInstance3D = $TargetMarker
@onready var _box_overlay: SelectionBoxOverlay = $SelectionLayer/SelectionBoxOverlay
@onready var _hud: MinimalHUD = $HudLayer

var catalog := ShipCatalog.new()
var building_catalog := BuildingCatalog.new()
var captain_catalog := CaptainCatalog.new()
var mission := MissionLoader.new()
var spatial_grid := SpatialHashGrid.new(GRID_CELL_SIZE)
var production := ProductionQueue.new()

# Ship simulation state (flat parallel arrays, strictly 2D on XZ; y_offset is visual-only).
var ship_ids := PackedStringArray()
var ship_roles := PackedStringArray()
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

# Named Captain state (flat parallel arrays, decoupled from UI & rendering).
var captain_id := PackedStringArray()
var captain_morale := PackedFloat32Array()
var captain_survived := PackedByteArray()
var captain_damage_mult := PackedFloat32Array()
var captain_cooldown_mult := PackedFloat32Array()
var captain_range_mult := PackedFloat32Array()
var captain_speed_mult := PackedFloat32Array()

# Command Relay aura state per ship (recomputed on XZ plane each physics tick).
var in_relay_aura := PackedByteArray()
var relay_damage_mult := PackedFloat32Array()
var relay_cooldown_mult := PackedFloat32Array()

var order_type := PackedInt32Array()
var stance := PackedInt32Array()
var anchor_x := PackedFloat32Array()
var anchor_z := PackedFloat32Array()
var target_x := PackedFloat32Array()
var target_z := PackedFloat32Array()
var target_ship := PackedInt32Array()
var target_building := PackedInt32Array()

var _ship_count := 0

# Building simulation state (flat parallel arrays, strictly 2D on XZ at Y = 0).
var bldg_ids := PackedStringArray()
var bldg_types := PackedStringArray()
var bldg_teams := PackedInt32Array()
var bldg_alive := PackedByteArray()
var bldg_x := PackedFloat32Array()
var bldg_z := PackedFloat32Array()
var bldg_radius := PackedFloat32Array()
var bldg_hp := PackedFloat32Array()
var bldg_max_hp := PackedFloat32Array()
var bldg_ore_per_tick := PackedInt32Array()
var bldg_ore_tick_sec := PackedFloat32Array()
var bldg_ore_timer := PackedFloat32Array()
var bldg_rally_offset_z := PackedFloat32Array()
var bldg_weapon_damage := PackedFloat32Array()
var bldg_weapon_range := PackedFloat32Array()
var bldg_fire_cooldown := PackedFloat32Array()
var bldg_cooldown_timer := PackedFloat32Array()
var bldg_aura_radius := PackedFloat32Array()
var bldg_aura_damage_mult := PackedFloat32Array()
var bldg_aura_cooldown_mult := PackedFloat32Array()
var bldg_aura_morale_regen := PackedFloat32Array()
var _bldg_count := 0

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

# Mission & match state (loaded from data/missions/<active_mission_id>.json).
var active_mission_id: String = MISSION_ID
var mission_elapsed := 0.0
var starting_ore := 0
var match_state: int = MatchState.PLAYING
var match_end_reason := ""
var briefing_save_path: String = CampaignPersistence.DEFAULT_SAVE_PATH
var _briefing_saved := false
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

	if not building_catalog.load_default():
		push_error("Failed to load building catalog from data/buildings.json.")
		return

	if not captain_catalog.load_default():
		push_error("Failed to load captain catalog from data/captains.json.")
		return

	var carryover_captains: Array[Dictionary] = []
	if CampaignPersistence.has_pending_mission():
		var pending: Dictionary = CampaignPersistence.consume_pending_mission()
		var pending_id: String = String(pending.get("mission_id", ""))
		if pending_id != "":
			active_mission_id = pending_id
		var pending_caps: Variant = pending.get("captains", [])
		if pending_caps is Array:
			for c_entry in (pending_caps as Array):
				if c_entry is Dictionary:
					carryover_captains.append(c_entry as Dictionary)

	if mission.load_mission(active_mission_id):
		starting_ore = mission.get_starting_ore()
		production.set_ore(starting_ore)
		var waves := mission.get_waves()
		_wave_spawned.resize(waves.size())
		_wave_spawned.fill(0)
		for trig in mission.get_triggers():
			if trig is Dictionary and String(trig.get("when", "")) == "mission_start":
				print("Mission trigger [mission_start]: %s" % String(trig.get("dialogue_id", "")))
	else:
		push_error("Failed to load mission '%s'." % active_mission_id)

	# Starter buildings strictly on XZ plane (Y = 0), data-driven from data/buildings.json.
	spawn_building("dir_shipyard", TEAM_PLAYER, 0.0, 30.0)
	spawn_building("dir_extractor", TEAM_PLAYER, -20.0, 28.0)

	var objective_building_id: String = "syn_outpost_alpha"
	for obj in mission.get_objectives():
		if obj is Dictionary and String(obj.get("type", "")) == "destroy":
			var target_id: String = String(obj.get("target_id", ""))
			if target_id != "":
				objective_building_id = target_id
				break
	spawn_building(objective_building_id, TEAM_ENEMY, 0.0, -34.0)

	# Player starter squadron (all three GDD silhouettes from data/ships.json).
	_spawn_ship("dir_skiff", TEAM_PLAYER, -10.0, 12.0, 0.0)
	var picket_idx: int = _spawn_ship("dir_picket", TEAM_PLAYER, 0.0, 14.0, 0.0)
	var bastion_idx: int = _spawn_ship("dir_bastion", TEAM_PLAYER, 12.0, 16.0, 0.0)
	_apply_captain_carryover(bastion_idx, picket_idx, carryover_captains)

	# Hostile starter targets for immediate combat testing.
	_spawn_ship("dir_skiff", TEAM_ENEMY, -12.0, -14.0, PI)
	_spawn_ship("dir_bastion", TEAM_ENEMY, 10.0, -16.0, PI)

	if _ship_count > 0:
		selected[0] = 1

	spatial_grid.rebuild(pos_x, pos_z, alive)
	if _hud != null:
		_hud.ship_build_requested.connect(func(ship_id: String) -> void: queue_production(ship_id))
		_hud.building_deploy_requested.connect(func(building_id: String) -> void:
			if building_id == "dir_turret":
				deploy_building_with_ore("dir_turret", -12.0, 22.0)
			elif building_id == "dir_relay":
				deploy_building_with_ore("dir_relay", 14.0, 26.0)
		)
		_hud.debrief_requested.connect(_open_briefing_screen)
	_sync_renderer()
	_sync_hud()
	print("Stage 5 ready (%s: %s, ore=%d). LMB/Drag: select. RMB: move/attack. 1/2/3: ships. 4/5: Turret/Relay. Z/X/C/V: stances." % [active_mission_id, mission.get_title(), production.get_ore()])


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
			elif ek.keycode == KEY_4:
				deploy_building_with_ore("dir_turret", -12.0, 22.0)
			elif ek.keycode == KEY_5:
				deploy_building_with_ore("dir_relay", 14.0, 26.0)
			elif ek.keycode == KEY_Z:
				set_selected_stance(SectorStance.ANCHOR)
			elif ek.keycode == KEY_X:
				set_selected_stance(SectorStance.SCREEN)
			elif ek.keycode == KEY_C:
				set_selected_stance(SectorStance.PICKET)
			elif ek.keycode == KEY_V:
				set_selected_stance(SectorStance.BREACH)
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
	if match_state != MatchState.PLAYING:
		return

	mission_elapsed += delta
	_process_mission_waves()
	spatial_grid.rebuild(pos_x, pos_z, alive)
	_process_buildings(delta)
	_process_production(delta)

	_step_ships(delta)
	_step_projectiles(delta)
	_evaluate_match_state()


func _process(_delta: float) -> void:
	_sync_renderer()
	_sync_hud()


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
			_step_idle_with_stance(i, sep_vec, delta)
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
			stop_dist = get_effective_range(i)
		elif ot == OrderType.ATTACK_BUILDING:
			var b_idx := target_building[i]
			if b_idx < 0 or b_idx >= _bldg_count or bldg_alive[b_idx] == 0:
				order_type[i] = OrderType.NONE
				target_building[i] = -1
				vel_x[i] = 0.0
				vel_z[i] = 0.0
				continue
			goal_x = bldg_x[b_idx]
			goal_z = bldg_z[b_idx]
			stop_dist = get_effective_range(i) + bldg_radius[b_idx] * 0.5

		var delta_vec := XZMath.delta_xz(pos_x[i], pos_z[i], goal_x, goal_z)
		var dist := delta_vec.length()

		if dist <= stop_dist:
			if ot == OrderType.MOVE:
				pos_x[i] = goal_x
				pos_z[i] = goal_z
				anchor_x[i] = goal_x
				anchor_z[i] = goal_z
				order_type[i] = OrderType.NONE
			elif ot == OrderType.ATTACK:
				if dist > 0.001:
					yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(delta_vec.x, delta_vec.y), turn_rate[i] * delta)
				_try_fire(i, target_ship[i])
			elif ot == OrderType.ATTACK_BUILDING:
				if dist > 0.001:
					yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(delta_vec.x, delta_vec.y), turn_rate[i] * delta)
				_try_fire_at_point(i, goal_x, goal_z, get_effective_range(i) + bldg_radius[target_building[i]])
			var hold_vel := XZMath.clamp_velocity_xz(Vector3(sep_vec.x, 0.0, sep_vec.y))
			vel_x[i] = hold_vel.x
			vel_z[i] = hold_vel.z
			continue

		_steer_toward_xz(i, delta_vec, dist, stop_dist, ot == OrderType.MOVE, sep_vec, delta)


func _step_idle_with_stance(i: int, sep_vec: Vector2, delta: float) -> void:
	var enemy_team := TEAM_ENEMY if teams[i] == TEAM_PLAYER else TEAM_PLAYER
	var s := stance[i]

	var eff_range: float = get_effective_range(i)

	if s == SectorStance.ANCHOR:
		_apply_idle_separation(i, sep_vec, delta)
		var in_rng := spatial_grid.find_nearest(pos_x[i], pos_z[i], eff_range, pos_x, pos_z, teams, enemy_team)
		if in_rng >= 0:
			var d := XZMath.delta_xz(pos_x[i], pos_z[i], pos_x[in_rng], pos_z[in_rng])
			if d.length_squared() > 0.001:
				yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(d.x, d.y), turn_rate[i] * delta)
			_try_fire(i, in_rng)
		return

	if s == SectorStance.BREACH:
		var breach_target := _find_nearest_enemy_ship_global(pos_x[i], pos_z[i], enemy_team)
		if breach_target >= 0:
			var d := XZMath.delta_xz(pos_x[i], pos_z[i], pos_x[breach_target], pos_z[breach_target])
			var dist := d.length()
			if dist <= eff_range:
				_apply_idle_separation(i, sep_vec, delta)
				if dist > 0.001:
					yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(d.x, d.y), turn_rate[i] * delta)
				_try_fire(i, breach_target)
			else:
				_steer_toward_xz(i, d, dist, eff_range, false, sep_vec, delta)
			return
		var breach_bldg := _find_nearest_enemy_building(pos_x[i], pos_z[i], enemy_team)
		if breach_bldg >= 0:
			issue_attack_building_order(i, breach_bldg)
			return
		_apply_idle_separation(i, sep_vec, delta)
		return

	# SCREEN or PICKET: detect & intercept within leash around (anchor_x, anchor_z).
	var detect_mult := SCREEN_DETECT_MULT if s == SectorStance.SCREEN else PICKET_DETECT_MULT
	var leash_mult := SCREEN_LEASH_MULT if s == SectorStance.SCREEN else PICKET_LEASH_MULT
	var detect_radius := eff_range * detect_mult
	var leash_radius := eff_range * leash_mult

	var target_idx := spatial_grid.find_nearest(
		anchor_x[i], anchor_z[i], detect_radius, pos_x, pos_z, teams, enemy_team
	)
	if target_idx >= 0:
		var to_target := XZMath.delta_xz(pos_x[i], pos_z[i], pos_x[target_idx], pos_z[target_idx])
		var dist := to_target.length()
		if dist <= eff_range:
			_apply_idle_separation(i, sep_vec, delta)
			if dist > 0.001:
				yaw[i] = rotate_toward(yaw[i], XZMath.yaw_towards(to_target.x, to_target.y), turn_rate[i] * delta)
			_try_fire(i, target_idx)
			return
		var dist_from_anchor := XZMath.distance(pos_x[i], pos_z[i], anchor_x[i], anchor_z[i])
		if dist_from_anchor <= leash_radius:
			_steer_toward_xz(i, to_target, dist, eff_range, false, sep_vec, delta)
			return

	# No valid threat inside leash — return smoothly toward anchor if drifted outside tolerance.
	var to_anchor := XZMath.delta_xz(pos_x[i], pos_z[i], anchor_x[i], anchor_z[i])
	var anchor_dist := to_anchor.length()
	if anchor_dist > ARRIVAL_EPSILON * 4.0:
		_steer_toward_xz(i, to_anchor, anchor_dist, ARRIVAL_EPSILON, true, sep_vec, delta)
	else:
		_apply_idle_separation(i, sep_vec, delta)


func _apply_idle_separation(i: int, sep_vec: Vector2, delta: float) -> void:
	var idle_vel := XZMath.clamp_velocity_xz(Vector3(sep_vec.x, 0.0, sep_vec.y))
	vel_x[i] = idle_vel.x
	vel_z[i] = idle_vel.z
	if idle_vel.length_squared() > 0.0001:
		var nudged := XZMath.clamp_to_xz(Vector3(pos_x[i] + idle_vel.x * delta, 0.0, pos_z[i] + idle_vel.z * delta))
		pos_x[i] = nudged.x
		pos_z[i] = nudged.z


func _steer_toward_xz(i: int, delta_vec: Vector2, dist: float, stop_dist: float, exact_move: bool, sep_vec: Vector2, delta: float) -> void:
	var desired_yaw := XZMath.yaw_towards(delta_vec.x, delta_vec.y)
	var new_yaw := rotate_toward(yaw[i], desired_yaw, turn_rate[i] * delta)
	yaw[i] = new_yaw

	var fwd := XZMath.forward_xz(new_yaw)
	var dir := delta_vec / dist
	var alignment := fwd.dot(dir)
	var move_speed := get_effective_speed(i) * clampf(alignment, 0.25, 1.0)
	var max_step := dist - (0.0 if exact_move else stop_dist * 0.95)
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


func _process_buildings(delta: float) -> void:
	# Reset Command Relay aura modifiers before recalculating strictly on XZ plane (Y = 0).
	for s_i in range(_ship_count):
		in_relay_aura[s_i] = 0
		relay_damage_mult[s_i] = 1.0
		relay_cooldown_mult[s_i] = 1.0

	for i in range(_bldg_count):
		if bldg_alive[i] == 0:
			continue

		var b_type: String = bldg_types[i]
		if b_type == "extractor" and bldg_teams[i] == TEAM_PLAYER:
			if bldg_ore_per_tick[i] > 0 and bldg_ore_tick_sec[i] > 0.0:
				bldg_ore_timer[i] += delta
				while bldg_ore_timer[i] >= bldg_ore_tick_sec[i]:
					bldg_ore_timer[i] -= bldg_ore_tick_sec[i]
					production.add_ore(bldg_ore_per_tick[i])
		elif b_type == "turret":
			if bldg_cooldown_timer[i] > 0.0:
				bldg_cooldown_timer[i] = maxf(bldg_cooldown_timer[i] - delta, 0.0)
			if bldg_cooldown_timer[i] <= 0.0 and bldg_weapon_range[i] > 0.0:
				var enemy_team := TEAM_ENEMY if bldg_teams[i] == TEAM_PLAYER else TEAM_PLAYER
				var target_idx := spatial_grid.find_nearest(
					bldg_x[i], bldg_z[i], bldg_weapon_range[i], pos_x, pos_z, teams, enemy_team
				)
				if target_idx >= 0:
					_fire_projectile_xz(
						bldg_x[i],
						bldg_z[i],
						pos_x[target_idx],
						pos_z[target_idx],
						bldg_teams[i],
						bldg_weapon_damage[i],
						1.8
					)
					bldg_cooldown_timer[i] = bldg_fire_cooldown[i]
		elif b_type == "command_relay":
			var aura_r: float = bldg_aura_radius[i]
			var relay_team: int = bldg_teams[i]
			var allies := spatial_grid.query_radius(bldg_x[i], bldg_z[i], aura_r, pos_x, pos_z)
			for s_idx in allies:
				if alive[s_idx] == 0 or teams[s_idx] != relay_team:
					continue
				in_relay_aura[s_idx] = 1
				relay_damage_mult[s_idx] = maxf(relay_damage_mult[s_idx], bldg_aura_damage_mult[i])
				relay_cooldown_mult[s_idx] = minf(relay_cooldown_mult[s_idx], bldg_aura_cooldown_mult[i])
				if captain_id[s_idx] != "" and captain_survived[s_idx] != 0 and bldg_aura_morale_regen[i] > 0.0:
					adjust_captain_morale(s_idx, bldg_aura_morale_regen[i] * delta)


func _process_production(delta: float) -> void:
	var shipyard_idx := find_alive_building_by_type(TEAM_PLAYER, "shipyard")
	if shipyard_idx < 0:
		return

	var finished := production.tick(delta)
	for ship_id in finished:
		var rally_origin := _get_shipyard_rally_origin(shipyard_idx)
		var rally := _find_safe_rally_point(rally_origin.x, rally_origin.y)
		var new_idx := _spawn_ship(ship_id, TEAM_PLAYER, rally.x, rally.y, 0.0)
		if new_idx >= 0:
			print("Production complete: %s spawned at (%.1f, %.1f). Ore: %d" % [ship_id, rally.x, rally.y, production.get_ore()])


func queue_production(ship_id: String) -> bool:
	if find_alive_building_by_type(TEAM_PLAYER, "shipyard") < 0:
		print("Cannot queue %s (no alive player Shipyard)" % ship_id)
		return false
	if production.queue_ship(ship_id, catalog):
		print("Queued %s (queue=%d, ore=%d)" % [ship_id, production.get_queue_size(), production.get_ore()])
		return true
	print("Cannot queue %s (insufficient ore=%d)" % [ship_id, production.get_ore()])
	return false


func deploy_building_with_ore(building_id: String, x: float, z: float) -> int:
	var stats := building_catalog.get_building(building_id)
	if stats.is_empty():
		return -1
	var cost: int = int(stats.get("cost_ore", 0))
	if production.get_ore() < cost:
		print("Cannot deploy %s (insufficient ore=%d, need=%d)" % [building_id, production.get_ore(), cost])
		return -1
	production.set_ore(production.get_ore() - cost)
	var idx := spawn_building(building_id, TEAM_PLAYER, x, z)
	print("Deployed %s at (%.1f, %.1f). Ore: %d" % [building_id, x, z, production.get_ore()])
	return idx


func spawn_building(building_id: String, team: int, x: float, z: float) -> int:
	var stats := building_catalog.get_building(building_id)
	if stats.is_empty():
		return -1

	var clamped := XZMath.clamp_to_xz(Vector3(x, 0.0, z))
	var idx := _bldg_count
	bldg_ids.append(building_id)
	bldg_types.append(String(stats.get("type", "shipyard")))
	bldg_teams.append(team)
	bldg_alive.append(1)
	bldg_x.append(clamped.x)
	bldg_z.append(clamped.z)
	bldg_radius.append(float(stats.get("footprint_radius", 3.5)))
	var b_max_hp := float(stats.get("max_hp", 500.0))
	bldg_hp.append(b_max_hp)
	bldg_max_hp.append(b_max_hp)
	bldg_ore_per_tick.append(int(stats.get("ore_per_tick", 0)))
	bldg_ore_tick_sec.append(float(stats.get("ore_tick_sec", 0.0)))
	bldg_ore_timer.append(0.0)
	bldg_rally_offset_z.append(float(stats.get("rally_offset_z", 0.0)))
	bldg_weapon_damage.append(float(stats.get("weapon_damage", 0.0)))
	bldg_weapon_range.append(float(stats.get("weapon_range", 0.0)))
	bldg_fire_cooldown.append(float(stats.get("fire_cooldown", 1.0)))
	bldg_cooldown_timer.append(0.0)
	bldg_aura_radius.append(float(stats.get("aura_radius", 0.0)))
	bldg_aura_damage_mult.append(float(stats.get("aura_damage_mult", 1.0)))
	bldg_aura_cooldown_mult.append(float(stats.get("aura_cooldown_mult", 1.0)))
	bldg_aura_morale_regen.append(float(stats.get("aura_morale_regen", 0.0)))
	_bldg_count += 1
	return idx


func find_alive_building_by_type(team: int, bldg_type: String) -> int:
	for i in range(_bldg_count):
		if bldg_alive[i] != 0 and bldg_teams[i] == team and bldg_types[i] == bldg_type:
			return i
	return -1


func find_building_by_id(building_id: String) -> int:
	for i in range(_bldg_count):
		if bldg_ids[i] == building_id:
			return i
	return -1


func _get_shipyard_rally_origin(shipyard_idx: int) -> Vector2:
	return Vector2(bldg_x[shipyard_idx], bldg_z[shipyard_idx] + bldg_rally_offset_z[shipyard_idx])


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


func _find_nearest_enemy_ship_global(x: float, z: float, enemy_team: int) -> int:
	var best_idx := -1
	var best_dist_sq := INF
	for i in range(_ship_count):
		if alive[i] == 0 or teams[i] != enemy_team:
			continue
		var d_sq := XZMath.distance_sq(x, z, pos_x[i], pos_z[i])
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_idx = i
	return best_idx


func _find_nearest_enemy_building(x: float, z: float, enemy_team: int) -> int:
	var best_idx := -1
	var best_dist_sq := INF
	for i in range(_bldg_count):
		if bldg_alive[i] == 0 or bldg_teams[i] != enemy_team:
			continue
		var d_sq := XZMath.distance_sq(x, z, bldg_x[i], bldg_z[i])
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_idx = i
	return best_idx


func _try_fire(shooter_idx: int, target_idx: int) -> void:
	if target_idx < 0 or target_idx >= _ship_count or alive[target_idx] == 0:
		return
	_try_fire_at_point(shooter_idx, pos_x[target_idx], pos_z[target_idx], get_effective_range(shooter_idx))


func _try_fire_at_point(shooter_idx: int, tx: float, tz: float, max_range: float) -> void:
	if cooldown_timer[shooter_idx] > 0.0:
		return
	if not XZMath.in_range(pos_x[shooter_idx], pos_z[shooter_idx], tx, tz, max_range):
		return

	if _fire_projectile_xz(
		pos_x[shooter_idx],
		pos_z[shooter_idx],
		tx,
		tz,
		teams[shooter_idx],
		get_effective_damage(shooter_idx),
		1.4
	):
		cooldown_timer[shooter_idx] = get_effective_cooldown(shooter_idx)


func _fire_projectile_xz(
	from_x: float,
	from_z: float,
	tx: float,
	tz: float,
	team: int,
	damage: float,
	muzzle_offset: float
) -> bool:
	var dir := XZMath.direction_xz(from_x, from_z, tx, tz)
	if dir == Vector2.ZERO:
		return false

	var spawn_x := from_x + dir.x * muzzle_offset
	var spawn_z := from_z + dir.y * muzzle_offset
	var vel := XZMath.clamp_velocity_xz(Vector3(dir.x * PROJECTILE_SPEED, 0.0, dir.y * PROJECTILE_SPEED))

	proj_x.append(spawn_x)
	proj_z.append(spawn_z)
	proj_vx.append(vel.x)
	proj_vz.append(vel.z)
	proj_yaw.append(XZMath.yaw_towards(dir.x, dir.y))
	proj_damage.append(damage)
	proj_team.append(team)
	proj_life.append(PROJECTILE_MAX_LIFE)
	_proj_count += 1
	return true


func assign_captain(ship_idx: int, cap_id: String) -> bool:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return false
	if not captain_catalog.has_captain(cap_id):
		return false

	var data: Dictionary = captain_catalog.get_captain(cap_id)
	var eligible: Variant = data.get("eligible_roles", [])
	if eligible is Array and not (eligible as Array).is_empty():
		var role_str: String = ship_roles[ship_idx]
		var allowed := false
		for r in (eligible as Array):
			if String(r) == role_str:
				allowed = true
				break
		if not allowed:
			return false

	var mods: Dictionary = data.get("modifiers", {}) as Dictionary
	captain_id[ship_idx] = cap_id
	captain_morale[ship_idx] = clampf(float(data.get("base_morale", 75.0)), 0.0, 100.0)
	captain_survived[ship_idx] = 1 if bool(data.get("survived", true)) else 0
	captain_damage_mult[ship_idx] = float(mods.get("damage_mult", 1.0))
	captain_cooldown_mult[ship_idx] = float(mods.get("cooldown_mult", 1.0))
	captain_range_mult[ship_idx] = float(mods.get("range_mult", 1.0))
	captain_speed_mult[ship_idx] = float(mods.get("speed_mult", 1.0))
	return true


func adjust_captain_morale(ship_idx: int, delta_morale: float) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or captain_id[ship_idx] == "":
		return
	captain_morale[ship_idx] = clampf(captain_morale[ship_idx] + delta_morale, 0.0, 100.0)


func get_effective_damage(ship_idx: int) -> float:
	var morale_mult := 1.0
	if captain_id[ship_idx] != "" and captain_survived[ship_idx] != 0:
		# Subtle morale scaling: 0.9x at 0 morale up to 1.1x at 100 morale.
		morale_mult = lerpf(0.9, 1.1, captain_morale[ship_idx] / 100.0)
	return weapon_damage[ship_idx] * captain_damage_mult[ship_idx] * morale_mult * relay_damage_mult[ship_idx]


func get_effective_cooldown(ship_idx: int) -> float:
	return maxf(fire_cooldown[ship_idx] * captain_cooldown_mult[ship_idx] * relay_cooldown_mult[ship_idx], 0.05)


func get_effective_range(ship_idx: int) -> float:
	return weapon_range[ship_idx] * captain_range_mult[ship_idx]


func get_effective_speed(ship_idx: int) -> float:
	return speed[ship_idx] * captain_speed_mult[ship_idx]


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
			continue

		var hit_bldg := _find_building_hit_xz(proj_x[i], proj_z[i], enemy_team)
		if hit_bldg >= 0:
			apply_building_damage(hit_bldg, proj_damage[i])
			_remove_projectile(i)
		i -= 1


func _find_building_hit_xz(px: float, pz: float, enemy_team: int) -> int:
	for b_i in range(_bldg_count):
		if bldg_alive[b_i] == 0 or bldg_teams[b_i] != enemy_team:
			continue
		if XZMath.in_range(px, pz, bldg_x[b_i], bldg_z[b_i], bldg_radius[b_i]):
			return b_i
	return -1


func _apply_damage(ship_idx: int, dmg: float) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	hp[ship_idx] -= dmg
	if hp[ship_idx] <= 0.0:
		hp[ship_idx] = 0.0
		alive[ship_idx] = 0
		if captain_id[ship_idx] != "" and captain_survived[ship_idx] != 0:
			captain_survived[ship_idx] = 0
			print("Captain lost: %s" % captain_id[ship_idx])
		selected[ship_idx] = 0
		order_type[ship_idx] = OrderType.NONE
		target_ship[ship_idx] = -1
		target_building[ship_idx] = -1
		vel_x[ship_idx] = 0.0
		vel_z[ship_idx] = 0.0


func apply_building_damage(bldg_idx: int, dmg: float) -> void:
	if bldg_idx < 0 or bldg_idx >= _bldg_count or bldg_alive[bldg_idx] == 0:
		return
	bldg_hp[bldg_idx] -= dmg
	if bldg_hp[bldg_idx] <= 0.0:
		bldg_hp[bldg_idx] = 0.0
		bldg_alive[bldg_idx] = 0
		print("Building destroyed: %s" % bldg_ids[bldg_idx])


func _evaluate_match_state() -> void:
	if match_state != MatchState.PLAYING:
		return

	# Defeat: player flagship Shipyard destroyed (per design/GDD.md §8).
	if find_alive_building_by_type(TEAM_PLAYER, "shipyard") < 0:
		match_state = MatchState.DEFEAT
		match_end_reason = "Player Shipyard destroyed"
		_save_post_mission_briefing()
		_sync_hud()
		print("MATCH RESULT: DEFEAT (%s)" % match_end_reason)
		return

	# Victory: all mission objectives satisfied and no hostile ships remain.
	var objectives_done := true
	for obj in mission.get_objectives():
		if not (obj is Dictionary):
			continue
		if String(obj.get("type", "")) == "destroy":
			var target_id := String(obj.get("target_id", ""))
			var b_idx := find_building_by_id(target_id)
			if b_idx >= 0 and bldg_alive[b_idx] != 0:
				objectives_done = false
				break

	var enemy_ships_alive := false
	for i in range(_ship_count):
		if alive[i] != 0 and teams[i] == TEAM_ENEMY:
			enemy_ships_alive = true
			break

	if objectives_done and not enemy_ships_alive:
		match_state = MatchState.VICTORY
		match_end_reason = "Mission objectives and hostiles cleared"
		_save_post_mission_briefing()
		_sync_hud()
		print("MATCH RESULT: VICTORY (%s)" % match_end_reason)


func build_post_mission_summary() -> Dictionary:
	var captains_list: Array[Dictionary] = []
	for i in range(_ship_count):
		if captain_id[i] == "":
			continue
		captains_list.append({
			"id": captain_id[i],
			"ship_id": ship_ids[i],
			"survived": captain_survived[i] != 0,
			"morale": captain_morale[i],
		})
	var result_str: String = "PLAYING"
	if match_state == MatchState.VICTORY:
		result_str = "VICTORY"
	elif match_state == MatchState.DEFEAT:
		result_str = "DEFEAT"
	return {
		"mission_id": mission.get_id(),
		"match_result": result_str,
		"elapsed_sec": mission_elapsed,
		"remaining_ore": production.get_ore(),
		"captains": captains_list,
	}


func _open_briefing_screen() -> void:
	_save_post_mission_briefing()
	get_tree().change_scene_to_file(BRIEFING_SCENE_PATH)


func _apply_captain_carryover(bastion_idx: int, picket_idx: int, carryover: Array[Dictionary]) -> void:
	if carryover.is_empty():
		if bastion_idx >= 0 and captain_catalog.has_captain("captain_vale"):
			assign_captain(bastion_idx, "captain_vale")
		return

	var vale_handled := false
	for entry in carryover:
		var c_id: String = String(entry.get("id", ""))
		var survived: bool = bool(entry.get("survived", false))
		var morale: float = float(entry.get("morale", 75.0))
		if c_id == "captain_vale":
			vale_handled = true
			if survived and bastion_idx >= 0 and assign_captain(bastion_idx, "captain_vale"):
				captain_morale[bastion_idx] = clampf(morale, 0.0, 100.0)
		elif c_id == "captain_mercer":
			if survived and picket_idx >= 0 and assign_captain(picket_idx, "captain_mercer"):
				captain_morale[picket_idx] = clampf(morale, 0.0, 100.0)

	if not vale_handled and bastion_idx >= 0 and captain_catalog.has_captain("captain_vale"):
		assign_captain(bastion_idx, "captain_vale")


func _save_post_mission_briefing() -> void:
	if _briefing_saved:
		return
	var summary: Dictionary = build_post_mission_summary()
	if CampaignPersistence.save_summary(summary, briefing_save_path):
		_briefing_saved = true
		print("Saved post-mission briefing to %s" % briefing_save_path)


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


func set_ship_stance(ship_idx: int, new_stance: int) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	stance[ship_idx] = new_stance
	anchor_x[ship_idx] = pos_x[ship_idx]
	anchor_z[ship_idx] = pos_z[ship_idx]


func set_selected_stance(new_stance: int) -> int:
	var indices := _get_selected_indices()
	for idx in indices:
		set_ship_stance(idx, new_stance)
	if not indices.is_empty():
		var names := ["ANCHOR", "SCREEN", "PICKET", "BREACH"]
		print("Stance set to %s for %d ship(s)." % [names[clampi(new_stance, 0, 3)], indices.size()])
	return indices.size()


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

	var enemy_bldg := _find_building_hit_xz(wx, wz, TEAM_ENEMY)
	if enemy_bldg >= 0:
		for idx in selected_indices:
			issue_attack_building_order(idx, enemy_bldg)
		_show_marker(bldg_x[enemy_bldg], bldg_z[enemy_bldg], Color(1.0, 0.28, 0.24))
		return OrderType.ATTACK_BUILDING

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
	target_building[ship_idx] = -1


func issue_attack_order(ship_idx: int, enemy_idx: int) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	if enemy_idx < 0 or enemy_idx >= _ship_count or alive[enemy_idx] == 0:
		return
	order_type[ship_idx] = OrderType.ATTACK
	target_ship[ship_idx] = enemy_idx
	target_building[ship_idx] = -1
	target_x[ship_idx] = pos_x[enemy_idx]
	target_z[ship_idx] = pos_z[enemy_idx]


func issue_attack_building_order(ship_idx: int, bldg_idx: int) -> void:
	if ship_idx < 0 or ship_idx >= _ship_count or alive[ship_idx] == 0:
		return
	if bldg_idx < 0 or bldg_idx >= _bldg_count or bldg_alive[bldg_idx] == 0:
		return
	order_type[ship_idx] = OrderType.ATTACK_BUILDING
	target_building[ship_idx] = bldg_idx
	target_ship[ship_idx] = -1
	target_x[ship_idx] = bldg_x[bldg_idx]
	target_z[ship_idx] = bldg_z[bldg_idx]


func get_ship_count() -> int:
	return _ship_count


func get_building_count() -> int:
	return _bldg_count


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
	ship_roles.append(String(stats.get("role", "swarm")))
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

	captain_id.append("")
	captain_morale.append(0.0)
	captain_survived.append(0)
	captain_damage_mult.append(1.0)
	captain_cooldown_mult.append(1.0)
	captain_range_mult.append(1.0)
	captain_speed_mult.append(1.0)

	in_relay_aura.append(0)
	relay_damage_mult.append(1.0)
	relay_cooldown_mult.append(1.0)

	order_type.append(OrderType.NONE)
	stance.append(SectorStance.SCREEN)
	anchor_x.append(x)
	anchor_z.append(z)
	target_x.append(x)
	target_z.append(z)
	target_ship.append(-1)
	target_building.append(-1)

	_ship_count += 1
	return idx


func _sync_renderer() -> void:
	_renderer.sync_ships(pos_x, pos_z, yaw, y_offset, mesh_ids, teams, alive, selected, _ship_count)
	_renderer.sync_projectiles(proj_x, proj_z, proj_yaw, proj_team, _proj_count)
	_renderer.sync_buildings(bldg_x, bldg_z, bldg_radius, bldg_types, bldg_teams, bldg_alive, _bldg_count)


func get_hud_snapshot() -> Dictionary:
	var sel_indices: PackedInt32Array = _get_selected_indices()
	var stance_names: Array[String] = ["ANCHOR", "SCREEN", "PICKET", "BREACH"]
	var stance_label: String = "NONE"
	var cap_idx: int = -1

	if not sel_indices.is_empty():
		var first_idx: int = sel_indices[0]
		stance_label = stance_names[clampi(stance[first_idx], 0, 3)]
		for idx in sel_indices:
			if captain_id[idx] != "":
				cap_idx = idx
				break

	# Fallback to first captained player hull (e.g., Captain Vale on starter Bastion).
	if cap_idx < 0:
		for i in range(_ship_count):
			if teams[i] == TEAM_PLAYER and captain_id[i] != "":
				cap_idx = i
				break

	var captain_text: String = "Captain: NONE"
	if cap_idx >= 0:
		var c_data: Dictionary = captain_catalog.get_captain(captain_id[cap_idx])
		var c_name: String = String(c_data.get("name", captain_id[cap_idx]))
		var c_status: String = "ALIVE" if captain_survived[cap_idx] != 0 else "LOST"
		captain_text = "%s: %s | Morale: %d" % [c_name, c_status, int(round(captain_morale[cap_idx]))]

	return {
		"ore": production.get_ore(),
		"queue_size": production.get_queue_size(),
		"selected_count": sel_indices.size(),
		"stance_label": stance_label,
		"captain_text": captain_text,
		"match_state": match_state,
		"match_reason": match_end_reason,
	}


func _sync_hud() -> void:
	if _hud != null:
		_hud.apply_snapshot(get_hud_snapshot())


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
