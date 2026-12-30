extends SceneTree

## Headless verification for Stage 4 Wrap-up / Stage 5 Entry (Slice 6).
## Run with:
## & "C:\Users\micha\Desktop\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice6.gd

const TEST_BRIEFING_PATH: String = "user://verify_slice6_briefing.json"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_hud_sync_and_buttons()
	_test_stance_and_captain_readout()
	_test_victory_banner_and_persistence()
	_cleanup_test_file()

	if _failures > 0:
		push_error("Stage 5 Entry (Slice 6) verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 5 Entry (Slice 6) verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _cleanup_test_file() -> void:
	if FileAccess.file_exists(TEST_BRIEFING_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BRIEFING_PATH))


func _test_hud_sync_and_buttons() -> void:
	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	_assert(packed != null, "Failed to load smoke_test.tscn")
	var inst: Node = packed.instantiate()
	inst.briefing_save_path = TEST_BRIEFING_PATH
	root.add_child(inst)

	var hud: MinimalHUD = inst._hud as MinimalHUD
	_assert(hud != null, "HudLayer (MinimalHUD) should exist")
	_assert(not hud.result_banner.visible, "ResultBanner must stay hidden during PLAYING")
	_assert(hud.ore_label.text.contains("300"), "OreLabel should show starting ore 300")
	_assert(hud.captain_label.text.contains("Captain Vale"), "CaptainLabel should show Captain Vale status")

	# Production button emits signal wired to queue_production (same as hotkey 1).
	hud.btn_skiff.pressed.emit()
	inst._sync_hud()
	_assert(int(inst.production.get_ore()) == 260, "Skiff button should deduct 40 ore (got %d)" % int(inst.production.get_ore()))
	_assert(int(inst.production.get_queue_size()) == 1, "Skiff button should queue 1 ship")
	_assert(hud.ore_label.text.contains("260"), "OreLabel should sync to 260")

	# Building deploy button emits signal wired to deploy_building_with_ore (same as hotkey 4).
	hud.btn_turret.pressed.emit()
	inst._sync_hud()
	_assert(int(inst.production.get_ore()) == 180, "Turret button should deduct 80 ore (got %d)" % int(inst.production.get_ore()))
	_assert(int(inst.get_building_count()) == 4, "Turret button should deploy 1 new building")

	inst.queue_free()


func _test_stance_and_captain_readout() -> void:
	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var inst: Node = packed.instantiate()
	inst.briefing_save_path = TEST_BRIEFING_PATH
	root.add_child(inst)

	var hud: MinimalHUD = inst._hud as MinimalHUD
	inst.set_selected_stance(inst.SectorStance.BREACH)
	inst._sync_hud()
	_assert(hud.selection_label.text.contains("BREACH"), "SelectionLabel should show BREACH stance")

	inst.adjust_captain_morale(2, -25.0)
	inst._sync_hud()
	_assert(hud.captain_label.text.contains("Morale: 60"), "CaptainLabel should reflect updated morale (got '%s')" % hud.captain_label.text)

	inst.queue_free()


func _test_victory_banner_and_persistence() -> void:
	_cleanup_test_file()

	var packed: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var inst: Node = packed.instantiate()
	inst.briefing_save_path = TEST_BRIEFING_PATH
	root.add_child(inst)

	var hud: MinimalHUD = inst._hud as MinimalHUD
	var outpost_idx: int = inst.find_building_by_id("syn_outpost_alpha")
	inst.apply_building_damage(outpost_idx, 9999.0)
	for i in range(int(inst.get_ship_count())):
		if int(inst.teams[i]) == int(inst.TEAM_ENEMY):
			inst._apply_damage(i, 9999.0)

	inst._physics_process(1.0 / 60.0)
	_assert(int(inst.match_state) == int(inst.MatchState.VICTORY), "Match should transition to VICTORY")
	_assert(hud.result_banner.visible, "ResultBanner must be visible on VICTORY")
	_assert(hud.result_label.text.contains("VICTORY"), "ResultBanner text should contain VICTORY")

	_assert(CampaignPersistence.has_summary(TEST_BRIEFING_PATH), "Post-mission JSON summary should be saved")
	var loaded: Dictionary = CampaignPersistence.load_summary(TEST_BRIEFING_PATH)
	_assert(String(loaded.get("mission_id", "")) == "act1_m01", "Loaded mission_id mismatch")
	_assert(String(loaded.get("match_result", "")) == "VICTORY", "Loaded match_result mismatch")
	_assert(int(loaded.get("remaining_ore", -1)) == int(inst.production.get_ore()), "Loaded remaining_ore mismatch")

	var captains_var: Variant = loaded.get("captains", [])
	_assert(captains_var is Array and (captains_var as Array).size() >= 1, "Loaded summary should include captain snapshot")
	var first_cap: Dictionary = (captains_var as Array)[0] as Dictionary
	_assert(String(first_cap.get("id", "")) == "captain_vale", "First saved captain should be captain_vale")
	_assert(bool(first_cap.get("survived", false)), "captain_vale should be marked survived")

	inst.queue_free()
