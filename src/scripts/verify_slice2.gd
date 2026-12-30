extends SceneTree

## Headless verification for Stage 4 Slice 2.
## Run with: godot.exe --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice2.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_mission_loader()
	_test_combat_multimesh_and_wave()

	if _failures > 0:
		push_error("Stage 4 Slice 2 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 4 Slice 2 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _test_mission_loader() -> void:
	var ml := MissionLoader.new()
	_assert(ml.load_mission("act1_m01"), "MissionLoader should load act1_m01.json")
	_assert(ml.get_id() == "act1_m01", "Unexpected mission id")
	_assert(ml.get_starting_ore() == 300, "Expected starting_ore == 300")
	_assert(ml.get_waves().size() == 1, "Expected 1 wave in act1_m01.json")
	_assert(ml.get_triggers().size() == 1, "Expected 1 trigger in act1_m01.json")


func _test_combat_multimesh_and_wave() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	_assert(packed != null, "Failed to load smoke_test.tscn")
	var inst := packed.instantiate()
	root.add_child(inst)

	_assert(inst.get_ship_count() == 5, "Expected 5 starter ships")
	_assert(inst._renderer.get_total_visible_ships() == 5, "FleetRenderer should batch 5 visible ships")

	# Issue attack orders from all 3 player ships on enemy skiff (index 3, HP 80).
	inst.issue_attack_order(0, 3)
	inst.issue_attack_order(1, 3)
	inst.issue_attack_order(2, 3)

	var saw_shot := false
	for _t in range(420):
		inst._physics_process(1.0 / 60.0)
		inst._sync_renderer()
		if inst.get_projectile_count() > 0:
			saw_shot = true
			_assert(inst._renderer.get_total_visible_shots() == inst.get_projectile_count(), "Shot MultiMesh count mismatch")
		if inst.alive[3] == 0:
			break

	_assert(saw_shot, "Expected at least one projectile fired during combat")
	_assert(inst.alive[3] == 0, "Expected enemy skiff (index 3) to be destroyed")
	_assert(inst.hp[3] <= 0.0, "Destroyed ship HP must be <= 0")

	for i in range(inst.get_ship_count()):
		_assert(is_equal_approx(inst.y_offset[i], 0.0), "Ship %d y_offset must remain 0.0" % i)

	# Trigger mission wave 0 from act1_m01.json (10 x dir_skiff from north).
	var spawned: int = inst.trigger_wave_now(0)
	_assert(spawned == 10, "act1_m01 wave 0 should spawn 10 dir_skiff ships")
	_assert(inst.get_ship_count() == 15, "Total ships should be 15 after wave 0")

	inst._sync_renderer()
	_assert(inst._renderer.get_total_visible_ships() == 14, "14 alive ships should be rendered (1 destroyed)")

	inst.queue_free()
