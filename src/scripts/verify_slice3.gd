extends SceneTree

## Headless verification for Stage 4 Slice 3.
## Run with: godot.exe --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice3.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_drag_box_selection()
	_test_separation_and_visual_bypass()
	_test_economy_and_production()

	if _failures > 0:
		push_error("Stage 4 Slice 3 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 4 Slice 3 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _test_drag_box_selection() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	_assert(packed != null, "Failed to load smoke_test.tscn")
	var inst := packed.instantiate()
	root.add_child(inst)

	# Quad covering player ships 0 (-10, 12) and 1 (0, 14), excluding ship 2 (12, 16) and enemies.
	var quad := PackedVector2Array([
		Vector2(-15.0, 8.0),
		Vector2(4.0, 8.0),
		Vector2(4.0, 18.0),
		Vector2(-15.0, 18.0),
	])
	var count: int = inst.handle_box_select_xz_quad(quad, false)
	_assert(count == 2, "Expected drag box to select 2 player ships, got %d" % count)
	_assert(inst.selected[0] == 1 and inst.selected[1] == 1, "Ships 0 and 1 should be selected")
	_assert(inst.selected[2] == 0, "Ship 2 should remain unselected")
	_assert(inst.selected[3] == 0 and inst.selected[4] == 0, "Enemy ships must never be selected")

	# Additive Shift+box selects ship 2 without clearing 0 and 1.
	var quad2 := PackedVector2Array([
		Vector2(8.0, 12.0),
		Vector2(16.0, 12.0),
		Vector2(16.0, 20.0),
		Vector2(8.0, 20.0),
	])
	var added: int = inst.handle_box_select_xz_quad(quad2, true)
	_assert(added == 1, "Expected additive box to add 1 ship")
	_assert(inst.selected[0] == 1 and inst.selected[1] == 1 and inst.selected[2] == 1, "All 3 player ships should be selected")

	inst.queue_free()


func _test_separation_and_visual_bypass() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	# Place two friendly skiffs very close on XZ to trigger separation + visual y_offset bypass.
	inst.pos_x[0] = -1.0
	inst.pos_z[0] = 10.0
	inst.pos_x[1] = 0.0
	inst.pos_z[1] = 10.0
	var initial_dist := XZMath.distance(inst.pos_x[0], inst.pos_z[0], inst.pos_x[1], inst.pos_z[1])

	var saw_nonzero_y := false
	var saw_opposite_signs := false
	var max_allowed_0: float = inst.bypass_height[0] * 1.5 + 0.001
	var max_allowed_1: float = inst.bypass_height[1] * 1.5 + 0.001

	for _t in range(180):
		inst._physics_process(1.0 / 60.0)
		if absf(inst.y_offset[0]) > 0.05 or absf(inst.y_offset[1]) > 0.05:
			saw_nonzero_y = true
		if inst.y_offset[0] * inst.y_offset[1] < -0.001:
			saw_opposite_signs = true
		_assert(absf(inst.y_offset[0]) <= max_allowed_0, "Ship 0 y_offset exceeded clamp")
		_assert(absf(inst.y_offset[1]) <= max_allowed_1, "Ship 1 y_offset exceeded clamp")

	var final_dist := XZMath.distance(inst.pos_x[0], inst.pos_z[0], inst.pos_x[1], inst.pos_z[1])
	_assert(final_dist > initial_dist + 2.0, "Ships should separate on the XZ plane")
	_assert(saw_nonzero_y, "Expected visual-only y_offset bypass during congestion")
	_assert(saw_opposite_signs, "Expected opposing bypass arcs (over/under)")

	# Once clear, y_offset should spring back toward 0.0.
	_assert(absf(inst.y_offset[0]) < 0.25 and absf(inst.y_offset[1]) < 0.25, "y_offset should spring back toward 0.0 once clear")

	inst.queue_free()


func _test_economy_and_production() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	_assert(inst.production.get_ore() == 300, "Expected starting_ore == 300 from act1_m01.json")
	# Queue dir_skiff (40) + dir_picket (90) = 130 ore -> 170 remaining.
	_assert(inst.queue_production("dir_skiff"), "Should afford dir_skiff (40 ore)")
	_assert(inst.queue_production("dir_picket"), "Should afford dir_picket (90 ore)")
	_assert(inst.production.get_ore() == 170, "Ore should be 170 after queuing skiff + picket")
	_assert(not inst.queue_production("dir_bastion"), "Should NOT afford dir_bastion (220 ore) with 170 ore")

	# Advance 3.1s: dir_skiff (3.0s) finishes and spawns at a safe XZ rally point.
	for _t in range(186):
		inst._physics_process(1.0 / 60.0)
	_assert(inst.get_ship_count() == 6, "Expected 6 total ships after dir_skiff completes")
	_assert(inst.ship_ids[5] == "dir_skiff", "Spawned ship should be dir_skiff")
	_assert(inst.production.get_queue_size() == 1, "dir_picket should still be building")

	# Advance another 6.1s: dir_picket (6.0s) finishes.
	for _t in range(366):
		inst._physics_process(1.0 / 60.0)
	_assert(inst.get_ship_count() == 7, "Expected 7 total ships after dir_picket completes")
	_assert(inst.ship_ids[6] == "dir_picket", "Spawned ship should be dir_picket")
	_assert(inst.production.get_queue_size() == 0, "Production queue should be empty")

	inst._sync_renderer()
	var visible_ships: int = inst._renderer.get_total_visible_ships()
	var alive_count := 0
	for a in inst.alive:
		if a != 0:
			alive_count += 1
	_assert(
		visible_ships == alive_count,
		"FleetRenderer should render all alive ships (got %d, ship_count=%d, alive=%d)" % [visible_ships, inst.get_ship_count(), alive_count]
	)

	inst.queue_free()
