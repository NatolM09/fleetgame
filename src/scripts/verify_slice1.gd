extends SceneTree

## Headless verification for Stage 4 Slice 1.
## Run with: godot --headless --path src --script res://scripts/verify_slice1.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_ship_catalog()
	_test_xz_math()
	_test_spatial_hash_grid()
	_test_scene_orders_and_y_clamp()

	if _failures > 0:
		push_error("Stage 4 Slice 1 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 4 Slice 1 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _test_ship_catalog() -> void:
	var cat := ShipCatalog.new()
	_assert(cat.load_default(), "ShipCatalog should load ../data/ships.json")
	_assert(cat.has_ship("dir_skiff"), "Missing dir_skiff")
	_assert(cat.has_ship("dir_picket"), "Missing dir_picket")
	_assert(cat.has_ship("dir_bastion"), "Missing dir_bastion")
	var skiff := cat.get_ship("dir_skiff")
	_assert(is_equal_approx(float(skiff.get("speed", 0.0)), 26.0), "dir_skiff speed mismatch")
	_assert(is_equal_approx(float(skiff.get("weapon_range", 0.0)), 18.0), "dir_skiff range mismatch")


func _test_xz_math() -> void:
	var p := XZMath.clamp_to_xz(Vector3(3.0, 99.0, -4.0))
	_assert(p == Vector3(3.0, 0.0, -4.0), "clamp_to_xz must zero Y")

	var v := XZMath.clamp_velocity_xz(Vector3(5.0, -12.0, 8.0))
	_assert(v == Vector3(5.0, 0.0, 8.0), "clamp_velocity_xz must zero Y")

	var d := XZMath.distance_vec3(Vector3(0.0, 50.0, 0.0), Vector3(3.0, -25.0, 4.0))
	_assert(is_equal_approx(d, 5.0), "distance_vec3 must ignore Y")
	_assert(XZMath.in_range(0.0, 0.0, 3.0, 4.0, 5.0), "in_range boundary check failed")
	_assert(not XZMath.in_range(0.0, 0.0, 3.0, 4.0, 4.9), "in_range outside check failed")

	var hit: Variant = XZMath.ray_to_xz_plane(Vector3(2.0, 10.0, 5.0), Vector3(0.0, -1.0, 0.0))
	_assert(hit != null and (hit as Vector3) == Vector3(2.0, 0.0, 5.0), "ray_to_xz_plane must hit Y=0")


func _test_spatial_hash_grid() -> void:
	var grid := SpatialHashGrid.new(10.0)
	var px := PackedFloat32Array([0.0, 4.0, 50.0])
	var pz := PackedFloat32Array([0.0, 3.0, 50.0])
	var alive := PackedByteArray([1, 1, 1])
	var teams := PackedInt32Array([0, 1, 1])
	grid.rebuild(px, pz, alive)

	var near := grid.query_radius(0.0, 0.0, 6.0, px, pz)
	_assert(near.size() == 2, "query_radius should find indices 0 and 1")

	var enemy := grid.find_nearest(0.0, 0.0, 10.0, px, pz, teams, 1)
	_assert(enemy == 1, "find_nearest should return enemy index 1")


func _test_scene_orders_and_y_clamp() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	_assert(packed != null, "Failed to load smoke_test.tscn")
	var inst := packed.instantiate()
	root.add_child(inst)

	# Verify initial ships loaded from data/ships.json and strictly on Y = 0.
	_assert(inst.get_ship_count() == 5, "Expected 5 ships spawned in smoke_test")
	for i in range(inst.get_ship_count()):
		_assert(is_equal_approx(inst.y_offset[i], 0.0), "Ship %d y_offset must start at 0.0" % i)

	# Issue MOVE order to ship 0 and advance 120 physics ticks (2 seconds at 60 Hz).
	inst.issue_move_order(0, 20.0, 0.0)
	for _t in range(120):
		inst._physics_process(1.0 / 60.0)
	_assert(XZMath.distance(inst.pos_x[0], inst.pos_z[0], 20.0, 0.0) < 1.0, "Ship 0 should reach move target")
	_assert(is_equal_approx(inst.y_offset[0], 0.0), "Ship 0 y_offset must stay 0.0 after move")

	# Issue ATTACK order on enemy ship 3 and verify ship 0 stops inside weapon_range.
	inst.issue_attack_order(0, 3)
	for _t in range(180):
		inst._physics_process(1.0 / 60.0)
	var dist_to_enemy := XZMath.distance(inst.pos_x[0], inst.pos_z[0], inst.pos_x[3], inst.pos_z[3])
	_assert(dist_to_enemy <= inst.weapon_range[0] + 0.5, "Ship 0 should close to within weapon_range")
	_assert(is_equal_approx(inst.y_offset[0], 0.0), "Ship 0 y_offset must stay 0.0 during attack order")

	# Verify selection picking via spatial hash grid.
	var picked: int = inst.handle_select_at(inst.pos_x[1], inst.pos_z[1], false)
	_assert(picked == 1, "handle_select_at should pick ship 1")

	inst.queue_free()
