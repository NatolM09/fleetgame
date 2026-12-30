extends SceneTree

## Headless verification for Stage 5 Slice 8 (minimal title / mission-select entry scene).
## Run with:
## & "C:\Users\micha\Desktop\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path C:\Dev\Fleetgame\src --script res://scripts/verify_slice8.gd

const TEST_BRIEFING_PATH: String = "user://verify_slice8_briefing.json"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	_test_title_buttons_and_handoff()
	_test_continue_gating()
	_cleanup()

	if _failures > 0:
		push_error("Stage 5 Slice 8 verification FAILED (%d failure(s))." % _failures)
		quit(1)
	else:
		print("Stage 5 Slice 8 verification PASSED.")
		quit(0)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _cleanup() -> void:
	CampaignPersistence.clear_pending_mission()
	if FileAccess.file_exists(TEST_BRIEFING_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_BRIEFING_PATH))


func _test_title_buttons_and_handoff() -> void:
	_cleanup()
	var title_scene: PackedScene = load("res://scenes/title_screen.tscn") as PackedScene
	_assert(title_scene != null, "Failed to load title_screen.tscn")
	var ts: TitleScreen = title_scene.instantiate() as TitleScreen
	ts.briefing_path = TEST_BRIEFING_PATH
	root.add_child(ts)

	_assert(ts.btn_start != null, "Start Campaign button should exist")
	_assert(ts.btn_m01 != null, "Mission 1 button should exist")
	_assert(ts.btn_m02 != null, "Mission 2 button should exist")
	_assert(ts.btn_continue != null, "Continue / Debrief button should exist")

	var start_id: String = ts.prepare_start_campaign()
	_assert(start_id == "act1_m01", "Start Campaign should prepare act1_m01")
	_assert(CampaignPersistence.has_pending_mission(), "Pending mission should be set")
	var p1: Dictionary = CampaignPersistence.consume_pending_mission()
	_assert(String(p1.get("mission_id", "")) == "act1_m01", "Consumed Start Campaign mission should be act1_m01")

	var m2_id: String = ts.prepare_mission("act1_m02")
	_assert(m2_id == "act1_m02", "Mission Select should prepare act1_m02")
	var p2: Dictionary = CampaignPersistence.consume_pending_mission()
	_assert(String(p2.get("mission_id", "")) == "act1_m02", "Consumed Mission Select should be act1_m02")

	ts.queue_free()


func _test_continue_gating() -> void:
	_cleanup()
	var title_scene: PackedScene = load("res://scenes/title_screen.tscn") as PackedScene
	var ts: TitleScreen = title_scene.instantiate() as TitleScreen
	ts.briefing_path = TEST_BRIEFING_PATH
	root.add_child(ts)

	# Without a saved briefing, Continue / Debrief must be disabled.
	_assert(not ts.refresh_continue_state(), "refresh_continue_state should return false without save")
	_assert(ts.btn_continue.disabled, "Continue button must be disabled without saved briefing")

	# With a saved briefing, Continue / Debrief must become enabled.
	var summary: Dictionary = {
		"mission_id": "act1_m01",
		"match_result": "VICTORY",
		"elapsed_sec": 25.0,
		"remaining_ore": 180,
		"captains": [],
	}
	_assert(CampaignPersistence.save_summary(summary, TEST_BRIEFING_PATH), "Failed to save test briefing")
	_assert(ts.refresh_continue_state(), "refresh_continue_state should return true with save")
	_assert(not ts.btn_continue.disabled, "Continue button must be enabled when saved briefing exists")

	ts.queue_free()
