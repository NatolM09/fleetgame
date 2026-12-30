class_name BriefingScreen
extends Control

## Minimal post-mission captain debrief scene reading CampaignPersistence.
## Transitions to act1_m02 (on VICTORY) with surviving captains or retries current mission.

const COMBAT_SCENE_PATH: String = "res://scenes/smoke_test.tscn"
const NEXT_MISSION_BY_ID: Dictionary = {
	"act1_m01": "act1_m02",
}

var briefing_path: String = CampaignPersistence.DEFAULT_SAVE_PATH
var summary: Dictionary = {}

var title_label: Label
var mission_label: Label
var stats_label: Label
var captains_label: Label
var btn_continue: Button
var btn_retry: Button


func _ready() -> void:
	_build_ui()
	load_briefing(briefing_path)


func _build_ui() -> void:
	if title_label != null:
		return

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "BriefingPanel"
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -260.0
	panel.offset_right = 260.0
	panel.offset_top = -170.0
	panel.offset_bottom = 170.0
	add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "Layout"
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	title_label = Label.new()
	title_label.name = "TitleLabel"
	title_label.text = "Post-Mission Debrief"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	mission_label = Label.new()
	mission_label.name = "MissionLabel"
	mission_label.text = "Mission: -"
	vbox.add_child(mission_label)

	stats_label = Label.new()
	stats_label.name = "StatsLabel"
	stats_label.text = "Elapsed: 0.0s | Remaining Ore: 0"
	vbox.add_child(stats_label)

	captains_label = Label.new()
	captains_label.name = "CaptainsLabel"
	captains_label.text = "Captains: none"
	vbox.add_child(captains_label)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	vbox.add_child(buttons)

	btn_continue = Button.new()
	btn_continue.name = "BtnContinue"
	btn_continue.text = "Continue to Next Mission"
	btn_continue.pressed.connect(_on_continue_pressed)
	buttons.add_child(btn_continue)

	btn_retry = Button.new()
	btn_retry.name = "BtnRetry"
	btn_retry.text = "Retry Mission"
	btn_retry.pressed.connect(_on_retry_pressed)
	buttons.add_child(btn_retry)


func load_briefing(path: String = CampaignPersistence.DEFAULT_SAVE_PATH) -> bool:
	_build_ui()
	briefing_path = path
	summary = CampaignPersistence.load_summary(path)
	if summary.is_empty():
		mission_label.text = "Mission: No summary found"
		stats_label.text = "Elapsed: 0.0s | Remaining Ore: 0"
		captains_label.text = "Captains: none"
		btn_continue.visible = false
		btn_continue.disabled = true
		return false

	var m_id: String = String(summary.get("mission_id", "act1_m01"))
	var result: String = String(summary.get("match_result", "DEFEAT"))
	var elapsed: float = float(summary.get("elapsed_sec", 0.0))
	var ore: int = int(summary.get("remaining_ore", 0))

	mission_label.text = "Mission: %s — %s" % [m_id, result]
	stats_label.text = "Elapsed: %.1fs | Remaining Ore: %d" % [elapsed, ore]

	var cap_lines: PackedStringArray = PackedStringArray()
	var raw_caps: Variant = summary.get("captains", [])
	if raw_caps is Array:
		for entry in (raw_caps as Array):
			if entry is Dictionary:
				var c: Dictionary = entry as Dictionary
				var c_id: String = String(c.get("id", "unknown"))
				var status: String = "ALIVE" if bool(c.get("survived", false)) else "LOST"
				var morale: int = int(round(float(c.get("morale", 0.0))))
				cap_lines.append("%s: %s (Morale %d)" % [c_id, status, morale])
	if cap_lines.is_empty():
		captains_label.text = "Captains: none"
	else:
		captains_label.text = "Captains:\n" + "\n".join(cap_lines)

	var next_id: String = get_next_mission_id()
	var can_continue: bool = (result == "VICTORY") and (next_id != "")
	btn_continue.visible = can_continue
	btn_continue.disabled = not can_continue
	if can_continue:
		btn_continue.text = "Continue to %s" % next_id

	return true


func get_next_mission_id() -> String:
	var m_id: String = String(summary.get("mission_id", ""))
	if NEXT_MISSION_BY_ID.has(m_id):
		return String(NEXT_MISSION_BY_ID[m_id])
	return ""


func get_carryover_captains() -> Array[Dictionary]:
	var carryover: Array[Dictionary] = []
	var raw_caps: Variant = summary.get("captains", [])
	if raw_caps is Array:
		for entry in (raw_caps as Array):
			if entry is Dictionary:
				var c: Dictionary = entry as Dictionary
				if bool(c.get("survived", false)):
					carryover.append(c.duplicate(true))
				else:
					# Preserve fallen flag so the next mission knows not to re-assign.
					carryover.append({
						"id": String(c.get("id", "")),
						"survived": false,
						"morale": 0.0,
					})
	return carryover


func prepare_continue_mission() -> String:
	var next_id: String = get_next_mission_id()
	if next_id == "":
		return ""
	CampaignPersistence.set_pending_mission(next_id, get_carryover_captains())
	return next_id


func prepare_retry_mission() -> String:
	var retry_id: String = String(summary.get("mission_id", "act1_m01"))
	if retry_id == "":
		retry_id = "act1_m01"
	CampaignPersistence.set_pending_mission(retry_id, [])
	return retry_id


func _on_continue_pressed() -> void:
	if prepare_continue_mission() != "":
		get_tree().change_scene_to_file(COMBAT_SCENE_PATH)


func _on_retry_pressed() -> void:
	prepare_retry_mission()
	get_tree().change_scene_to_file(COMBAT_SCENE_PATH)
