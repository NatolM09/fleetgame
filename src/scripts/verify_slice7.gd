extends SceneTree

## Headless verification for Stage 5 Slice 7.
## Run with:
## & "C:\Users\micha\Desktop\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice7.gd

const TEST_BRIEFING_PATH: String = "user://verify_slice7_briefing.json"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_mission_m02_schema()
	_test_briefing_victory_and_carryover()
	_test_briefing_defeat_and_fallen_captain()
	_cleanup()

	if _failures > 0:
		push_error("Stage 5 Slice 7 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 5 Slice 7 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _cleanup() -> void:
	CampaignPersistence.clear_pending_mission()
	if FileAccess.file_exists(TEST_BRIEFING_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BRIEFING_PATH))


func _test_mission_m02_schema() -> void:
	var ml: MissionLoader = MissionLoader.new()
	_assert(ml.load_mission("act1_m02"), "MissionLoader should load act1_m02.json")
	_assert(ml.get_id() == "act1_m02", "Expected mission id act1_m02")
	_assert(ml.get_title() == "Foundry Wake", "Expected mission title Foundry Wake")
	_assert(ml.get_starting_ore() == 420, "Expected starting_ore == 420")
	_assert(ml.get_waves().size() == 2, "Expected 2 waves in act1_m02.json")

	var objectives: Array = ml.get_objectives()
	_assert(objectives.size() == 1, "Expected 1 objective in act1_m02.json")
	var obj0: Dictionary = objectives[0] as Dictionary
	_assert(String(obj0.get("target_id", "")) == "syn_outpost_beta", "Expected objective syn_outpost_beta")


func _test_briefing_victory_and_carryover() -> void:
	_cleanup()
	var summary: Dictionary = {
		"mission_id": "act1_m01",
		"match_result": "VICTORY",
		"elapsed_sec": 34.5,
		"remaining_ore": 210,
		"captains": [
			{
				"id": "captain_vale",
				"ship_id": "dir_bastion",
				"survived": true,
				"morale": 62.0,
			}
		],
	}
	_assert(CampaignPersistence.save_summary(summary, TEST_BRIEFING_PATH), "Failed to save test summary")

	var briefing_scene: PackedScene = load("res://scenes/briefing_screen.tscn") as PackedScene
	_assert(briefing_scene != null, "Failed to load briefing_screen.tscn")
	var bs: BriefingScreen = briefing_scene.instantiate() as BriefingScreen
	bs.briefing_path = TEST_BRIEFING_PATH
	root.add_child(bs)

	_assert(bs.mission_label.text.contains("act1_m01"), "Briefing should display mission id")
	_assert(bs.mission_label.text.contains("VICTORY"), "Briefing should display VICTORY")
	_assert(bs.captains_label.text.contains("captain_vale"), "Briefing should display captain_vale")
	_assert(bs.btn_continue.visible and not bs.btn_continue.disabled, "Continue button must be enabled on VICTORY")

	var next_id: String = bs.prepare_continue_mission()
	_assert(next_id == "act1_m02", "prepare_continue_mission should select act1_m02")
	_assert(CampaignPersistence.has_pending_mission(), "Pending mission should be queued")
	bs.queue_free()

	# Load combat scene and verify it consumed act1_m02 and carried over Vale's morale.
	var combat_scene: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var combat: Node = combat_scene.instantiate()
	root.add_child(combat)

	_assert(String(combat.active_mission_id) == "act1_m02", "Combat scene should load pending act1_m02")
	_assert(int(combat.starting_ore) == 420, "act1_m02 starting_ore should be 420")
	_assert(int(combat.find_building_by_id("syn_outpost_beta")) >= 0, "act1_m02 should spawn syn_outpost_beta")
	_assert(String(combat.captain_id[2]) == "captain_vale", "Surviving captain_vale should carry over to Bastion")
	_assert(is_equal_approx(float(combat.captain_morale[2]), 62.0), "captain_vale morale should carry over as 62.0")
	_assert(not CampaignPersistence.has_pending_mission(), "Pending mission must be cleared after consumption")

	combat.queue_free()


func _test_briefing_defeat_and_fallen_captain() -> void:
	_cleanup()
	var summary: Dictionary = {
		"mission_id": "act1_m01",
		"match_result": "DEFEAT",
		"elapsed_sec": 18.0,
		"remaining_ore": 45,
		"captains": [
			{
				"id": "captain_vale",
				"ship_id": "dir_bastion",
				"survived": false,
				"morale": 0.0,
			}
		],
	}
	_assert(CampaignPersistence.save_summary(summary, TEST_BRIEFING_PATH), "Failed to save defeat summary")

	var briefing_scene: PackedScene = load("res://scenes/briefing_screen.tscn") as PackedScene
	var bs: BriefingScreen = briefing_scene.instantiate() as BriefingScreen
	bs.briefing_path = TEST_BRIEFING_PATH
	root.add_child(bs)

	_assert(bs.mission_label.text.contains("DEFEAT"), "Briefing should display DEFEAT")
	_assert(not bs.btn_continue.visible or bs.btn_continue.disabled, "Continue button must be hidden/disabled on DEFEAT")
	_assert(bs.btn_retry.visible, "Retry button must be visible on DEFEAT")
	bs.queue_free()

	# Confirm a fallen captain carryover is NOT re-assigned on mission load.
	var fallen_carryover: Array[Dictionary] = [{ "id": "captain_vale", "survived": false, "morale": 0.0 }]
	CampaignPersistence.set_pending_mission("act1_m02", fallen_carryover)
	var combat_scene: PackedScene = load("res://scenes/smoke_test.tscn") as PackedScene
	var combat: Node = combat_scene.instantiate()
	root.add_child(combat)

	_assert(String(combat.captain_id[2]) == "", "Fallen captain_vale must not be reassigned in next mission")
	combat.queue_free()
