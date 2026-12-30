class_name TitleScreen
extends Control

## Minimal title / mission-select entry scene (no art/audio/shaders yet).
## Leaves project.godot untouched; launches combat via CampaignPersistence handoff.

const COMBAT_SCENE_PATH: String = "res://scenes/smoke_test.tscn"
const BRIEFING_SCENE_PATH: String = "res://scenes/briefing_screen.tscn"

var briefing_path: String = CampaignPersistence.DEFAULT_SAVE_PATH

var title_label: Label
var btn_start: Button
var btn_m01: Button
var btn_m02: Button
var btn_continue: Button


func _ready() -> void:
	_build_ui()
	refresh_continue_state()


func _build_ui() -> void:
	if title_label != null:
		return

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "TitlePanel"
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -220.0
	panel.offset_right = 220.0
	panel.offset_top = -170.0
	panel.offset_bottom = 170.0
	add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.name = "Layout"
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	title_label = Label.new()
	title_label.name = "TitleLabel"
	title_label.text = "Fleetgame — The Cinder Reach"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)

	btn_start = Button.new()
	btn_start.name = "BtnStartCampaign"
	btn_start.text = "Start Campaign (act1_m01)"
	btn_start.pressed.connect(_on_start_pressed)
	vbox.add_child(btn_start)

	var select_label: Label = Label.new()
	select_label.name = "MissionSelectLabel"
	select_label.text = "Mission Select"
	select_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(select_label)

	btn_m01 = Button.new()
	btn_m01.name = "BtnMission01"
	btn_m01.text = "act1_m01 — Relay Sweep"
	btn_m01.pressed.connect(_on_m01_pressed)
	vbox.add_child(btn_m01)

	btn_m02 = Button.new()
	btn_m02.name = "BtnMission02"
	btn_m02.text = "act1_m02 — Foundry Wake"
	btn_m02.pressed.connect(_on_m02_pressed)
	vbox.add_child(btn_m02)

	btn_continue = Button.new()
	btn_continue.name = "BtnContinueDebrief"
	btn_continue.text = "Continue / Debrief"
	btn_continue.pressed.connect(_on_continue_pressed)
	vbox.add_child(btn_continue)


func refresh_continue_state() -> bool:
	_build_ui()
	var has_save: bool = CampaignPersistence.has_summary(briefing_path)
	btn_continue.disabled = not has_save
	return has_save


func prepare_start_campaign() -> String:
	return prepare_mission("act1_m01")


func prepare_mission(mission_id: String) -> String:
	CampaignPersistence.set_pending_mission(mission_id, [])
	return mission_id


func _on_start_pressed() -> void:
	prepare_start_campaign()
	get_tree().change_scene_to_file(COMBAT_SCENE_PATH)


func _on_m01_pressed() -> void:
	prepare_mission("act1_m01")
	get_tree().change_scene_to_file(COMBAT_SCENE_PATH)


func _on_m02_pressed() -> void:
	prepare_mission("act1_m02")
	get_tree().change_scene_to_file(COMBAT_SCENE_PATH)


func _on_continue_pressed() -> void:
	if refresh_continue_state():
		get_tree().change_scene_to_file(BRIEFING_SCENE_PATH)
