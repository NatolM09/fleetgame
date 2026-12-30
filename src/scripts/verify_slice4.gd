extends SceneTree

## Headless verification for Stage 4 Slice 4.
## Run with:
## & "C:\Users\micha\Desktop\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice4.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_building_catalog()
	_test_shipyard_and_extractor()
	_test_sector_stances()
	_test_victory_condition()
	_test_defeat_condition()

	if _failures > 0:
		push_error("Stage 4 Slice 4 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 4 Slice 4 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _test_building_catalog() -> void:
	var bc := BuildingCatalog.new()
	_assert(bc.load_default(), "BuildingCatalog should load ../data/buildings.json")
	_assert(bc.has_building("dir_shipyard"), "Missing dir_shipyard")
	_assert(bc.has_building("dir_extractor"), "Missing dir_extractor")
	_assert(bc.has_building("syn_outpost_alpha"), "Missing syn_outpost_alpha")


func _test_shipyard_and_extractor() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	_assert(inst.get_building_count() == 3, "Expected 3 starter buildings")
	_assert(inst._renderer.get_total_visible_buildings() == 3, "FleetRenderer should batch 3 visible buildings")
	_assert(inst._renderer.get_total_visible_ships() == 5, "Ship batch count must remain separate from buildings")

	# Extractor (15 ore every 4.0s) feeds ProductionQueue.
	var start_ore: int = inst.production.get_ore()
	for _t in range(250): # ~4.16s
		inst._physics_process(1.0 / 60.0)
	_assert(inst.production.get_ore() == start_ore + 15, "Extractor should add 15 ore after 4s (got %d)" % inst.production.get_ore())

	# Destroying Extractor stops further ore income.
	var ext_idx: int = inst.find_building_by_id("dir_extractor")
	inst.apply_building_damage(ext_idx, 9999.0)
	var ore_after_loss: int = inst.production.get_ore()
	for _t in range(300):
		inst._physics_process(1.0 / 60.0)
	_assert(inst.production.get_ore() == ore_after_loss, "Destroyed Extractor must not generate ore")

	# Verify Shipyard gates production.
	_assert(inst.queue_production("dir_skiff"), "Should queue while Shipyard is alive")
	var sy_idx: int = inst.find_building_by_id("dir_shipyard")
	inst.apply_building_damage(sy_idx, 9999.0)
	_assert(not inst.queue_production("dir_skiff"), "Should block production when Shipyard is destroyed")

	inst.queue_free()


func _test_sector_stances() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	# Move enemy skiff (index 3) to a controlled distance from player skiff (index 0, weapon_range=18).
	# Distance = 28.0: beyond SCREEN (22.5) and weapon_range (18), inside PICKET (36.0) and BREACH (infinite).
	inst.pos_x[0] = -10.0
	inst.pos_z[0] = 10.0
	inst.pos_x[3] = -10.0
	inst.pos_z[3] = -18.0
	inst.pos_x[4] = 80.0
	inst.pos_z[4] = -80.0
	inst.pos_x[1] = 80.0
	inst.pos_z[1] = 80.0
	inst.pos_x[2] = 90.0
	inst.pos_z[2] = 80.0
	for s_i in range(inst.get_ship_count()):
		inst.anchor_x[s_i] = inst.pos_x[s_i]
		inst.anchor_z[s_i] = inst.pos_z[s_i]

	# ANCHOR: stays put (does not chase enemy at dist 28).
	inst.set_ship_stance(0, inst.SectorStance.ANCHOR)
	var z_anchor: float = inst.pos_z[0]
	for _t in range(40):
		inst._physics_process(1.0 / 60.0)
	_assert(absf(inst.pos_z[0] - z_anchor) < 0.1, "ANCHOR stance must hold position")

	# SCREEN: detect radius 1.25 * 18 = 22.5 < 28, so does not chase yet.
	inst.set_ship_stance(0, inst.SectorStance.SCREEN)
	var z_screen: float = inst.pos_z[0]
	for _t in range(40):
		inst._physics_process(1.0 / 60.0)
	_assert(absf(inst.pos_z[0] - z_screen) < 0.1, "SCREEN stance must ignore enemies outside detect radius")

	# PICKET: detect radius 2.0 * 18 = 36 > 28, so intercepts!
	inst.set_ship_stance(0, inst.SectorStance.PICKET)
	var z_picket: float = inst.pos_z[0]
	for _t in range(40):
		inst._physics_process(1.0 / 60.0)
	_assert(inst.pos_z[0] < z_picket - 2.0, "PICKET stance must intercept enemies inside extended radius")

	# BREACH: chases distant enemy well beyond PICKET range.
	inst.pos_x[0] = -10.0
	inst.pos_z[0] = 10.0
	inst.pos_x[3] = -10.0
	inst.pos_z[3] = -60.0
	inst.set_ship_stance(0, inst.SectorStance.BREACH)
	var z_breach: float = inst.pos_z[0]
	for _t in range(40):
		inst._physics_process(1.0 / 60.0)
	_assert(inst.pos_z[0] < z_breach - 2.0, "BREACH stance must advance aggressively toward distant enemies")

	inst.queue_free()


func _test_victory_condition() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	_assert(inst.match_state == inst.MatchState.PLAYING, "Match should start in PLAYING state")

	var outpost_idx: int = inst.find_building_by_id("syn_outpost_alpha")
	_assert(outpost_idx >= 0, "act1_m01 objective syn_outpost_alpha should exist")
	inst.apply_building_damage(outpost_idx, 9999.0)
	for i in range(inst.get_ship_count()):
		if inst.teams[i] == inst.TEAM_ENEMY:
			inst._apply_damage(i, 9999.0)

	inst._physics_process(1.0 / 60.0)
	_assert(inst.match_state == inst.MatchState.VICTORY, "Destroying objective + enemies must trigger VICTORY")

	inst.queue_free()


func _test_defeat_condition() -> void:
	var packed := load("res://scenes/smoke_test.tscn") as PackedScene
	var inst := packed.instantiate()
	root.add_child(inst)

	var sy_idx: int = inst.find_building_by_id("dir_shipyard")
	inst.apply_building_damage(sy_idx, 9999.0)
	inst._physics_process(1.0 / 60.0)
	_assert(inst.match_state == inst.MatchState.DEFEAT, "Destroying player Shipyard must trigger DEFEAT")

	inst.queue_free()
