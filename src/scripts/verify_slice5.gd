extends SceneTree

## Headless verification for Stage 4 Slice 5.
## Run with:
## & "C:\Users\micha\Desktop\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice5.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_captain_catalog()
	_test_captain_attachment_and_modifiers()
	_test_turret_defensive_firing()
	_test_command_relay_aura()

	if _failures > 0:
		push_error("Stage 4 Slice 5 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 4 Slice 5 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _test_captain_catalog() -> void:
	var cc: CaptainCatalog = CaptainCatalog.new()
	_assert(cc.load_default(), "CaptainCatalog should load ../data/captains.json")
	_assert(cc.has_captain("captain_vale"), "Missing captain_vale")
	_assert(cc.has_captain("captain_mercer"), "Missing captain_mercer")
	var vale: Dictionary = cc.get_captain("captain_vale")
	_assert(String(vale.get("name", "")) == "Captain Vale", "Unexpected captain_vale name")


func _test_captain_attachment_and_modifiers() -> void:
	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	_assert(packed != null, "Failed to load smoke_test.tscn")
	var inst: Node = packed.instantiate()
	root.add_child(inst)

	# Bastion (index 2, heavy) should start with captain_vale attached.
	_assert(String(inst.captain_id[2]) == "captain_vale", "Bastion should start with captain_vale")
	_assert(int(inst.captain_survived[2]) == 1, "captain_vale should start alive")

	# Skiff (index 0, swarm) is ineligible for captain_vale (heavy/escort only).
	var bad_assign: bool = inst.assign_captain(0, "captain_vale")
	_assert(not bad_assign, "captain_vale should not be eligible for swarm skiff")

	# Skiff IS eligible for captain_mercer (escort/swarm).
	var good_assign: bool = inst.assign_captain(0, "captain_mercer")
	_assert(good_assign, "captain_mercer should be eligible for swarm skiff")
	var eff_range: float = inst.get_effective_range(0)
	_assert(eff_range > float(inst.weapon_range[0]), "captain_mercer range_mult should increase weapon range")

	# Effective damage scales with morale.
	var high_dmg: float = inst.get_effective_damage(2)
	inst.adjust_captain_morale(2, -60.0)
	var low_dmg: float = inst.get_effective_damage(2)
	_assert(low_dmg < high_dmg, "Lower morale should reduce effective damage")

	# Destroying captained hull clears captain_survived flag.
	inst._apply_damage(2, 9999.0)
	_assert(int(inst.captain_survived[2]) == 0, "Destroying captained hull must set survived=0")

	inst.queue_free()


func _test_turret_defensive_firing() -> void:
	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var inst: Node = packed.instantiate()
	root.add_child(inst)

	var bc: BuildingCatalog = inst.building_catalog as BuildingCatalog
	_assert(bc.has_building("dir_turret"), "BuildingCatalog missing dir_turret")

	var t_idx: int = inst.spawn_building("dir_turret", inst.TEAM_PLAYER, -12.0, -4.0)
	_assert(t_idx >= 0, "Failed to spawn dir_turret")

	# Place enemy skiff (index 3) within turret range (24.0) on XZ.
	inst.pos_x[3] = -12.0
	inst.pos_z[3] = -16.0
	inst.anchor_x[3] = -12.0
	inst.anchor_z[3] = -16.0
	var start_hp: float = inst.hp[3]

	var saw_shot: bool = false
	for _t in range(180):
		inst._physics_process(1.0 / 60.0)
		if int(inst.get_projectile_count()) > 0:
			saw_shot = true
		if float(inst.hp[3]) < start_hp:
			break

	_assert(saw_shot, "Turret should fire projectile at enemy within XZ range")
	_assert(float(inst.hp[3]) < start_hp, "Turret shot should damage enemy ship")

	inst._sync_renderer()
	_assert(int(inst._renderer.get_total_visible_buildings()) == 4, "FleetRenderer should batch 4 visible buildings")

	inst.queue_free()


func _test_command_relay_aura() -> void:
	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var inst: Node = packed.instantiate()
	root.add_child(inst)

	var bc: BuildingCatalog = inst.building_catalog as BuildingCatalog
	_assert(bc.has_building("dir_relay"), "BuildingCatalog missing dir_relay")

	# Spawn Command Relay right next to Bastion (index 2, captained by Vale).
	var r_idx: int = inst.spawn_building("dir_relay", inst.TEAM_PLAYER, 14.0, 16.0)
	_assert(r_idx >= 0, "Failed to spawn dir_relay")

	inst.adjust_captain_morale(2, -30.0)
	var morale_before: float = inst.captain_morale[2]
	var dmg_before: float = inst.get_effective_damage(2)
	var cd_before: float = inst.get_effective_cooldown(2)

	# Run 1.0s of physics ticks: Command Relay aura should boost damage, reduce cooldown, and regen morale.
	for _t in range(60):
		inst._physics_process(1.0 / 60.0)

	_assert(int(inst.in_relay_aura[2]) == 1, "Bastion should be inside Command Relay aura")
	_assert(float(inst.get_effective_damage(2)) > dmg_before, "Command Relay aura should boost effective damage")
	_assert(float(inst.get_effective_cooldown(2)) < cd_before, "Command Relay aura should reduce effective cooldown")
	_assert(float(inst.captain_morale[2]) > morale_before, "Command Relay aura should regenerate captain morale")

	inst.queue_free()
