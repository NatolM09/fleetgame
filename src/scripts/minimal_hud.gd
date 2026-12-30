class_name MinimalHUD
extends CanvasLayer

## Minimal playable HUD decoupled from simulation math.
## Emits build/deploy requests and renders plain state snapshots.

signal ship_build_requested(ship_id: String)
signal building_deploy_requested(building_id: String)
signal debrief_requested()

var ore_label: Label
var selection_label: Label
var captain_label: Label
var result_banner: PanelContainer
var result_label: Label
var btn_debrief: Button

var btn_skiff: Button
var btn_picket: Button
var btn_bastion: Button
var btn_turret: Button
var btn_relay: Button


func _ready() -> void:
	_build_ui()


func _build_ui() -> void:
	if ore_label != null:
		return

	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.name = "TopBar"
	top_bar.position = Vector2(16.0, 12.0)
	top_bar.add_theme_constant_override("separation", 24)
	add_child(top_bar)

	ore_label = Label.new()
	ore_label.name = "OreLabel"
	ore_label.text = "Ore: 0 | Queue: 0"
	top_bar.add_child(ore_label)

	selection_label = Label.new()
	selection_label.name = "SelectionLabel"
	selection_label.text = "Selected: 0 | Stance: NONE"
	top_bar.add_child(selection_label)

	captain_label = Label.new()
	captain_label.name = "CaptainLabel"
	captain_label.text = "Captain: NONE"
	top_bar.add_child(captain_label)

	var bottom_bar: HBoxContainer = HBoxContainer.new()
	bottom_bar.name = "ProductionBar"
	bottom_bar.anchor_top = 1.0
	bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_left = 16.0
	bottom_bar.offset_top = -48.0
	bottom_bar.offset_right = 760.0
	bottom_bar.offset_bottom = -12.0
	bottom_bar.add_theme_constant_override("separation", 8)
	add_child(bottom_bar)

	btn_skiff = _make_button("BtnSkiff", "1: Skiff (40)")
	btn_skiff.pressed.connect(func() -> void: ship_build_requested.emit("dir_skiff"))
	bottom_bar.add_child(btn_skiff)

	btn_picket = _make_button("BtnPicket", "2: Picket (90)")
	btn_picket.pressed.connect(func() -> void: ship_build_requested.emit("dir_picket"))
	bottom_bar.add_child(btn_picket)

	btn_bastion = _make_button("BtnBastion", "3: Bastion (220)")
	btn_bastion.pressed.connect(func() -> void: ship_build_requested.emit("dir_bastion"))
	bottom_bar.add_child(btn_bastion)

	btn_turret = _make_button("BtnTurret", "4: Turret (80)")
	btn_turret.pressed.connect(func() -> void: building_deploy_requested.emit("dir_turret"))
	bottom_bar.add_child(btn_turret)

	btn_relay = _make_button("BtnRelay", "5: Relay (150)")
	btn_relay.pressed.connect(func() -> void: building_deploy_requested.emit("dir_relay"))
	bottom_bar.add_child(btn_relay)

	result_banner = PanelContainer.new()
	result_banner.name = "ResultBanner"
	result_banner.visible = false
	result_banner.anchor_left = 0.5
	result_banner.anchor_right = 0.5
	result_banner.anchor_top = 0.25
	result_banner.anchor_bottom = 0.25
	result_banner.offset_left = -220.0
	result_banner.offset_right = 220.0
	result_banner.offset_top = -32.0
	result_banner.offset_bottom = 32.0
	add_child(result_banner)

	var banner_box: VBoxContainer = VBoxContainer.new()
	banner_box.name = "BannerBox"
	banner_box.add_theme_constant_override("separation", 8)
	result_banner.add_child(banner_box)

	result_label = Label.new()
	result_label.name = "ResultLabel"
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner_box.add_child(result_label)

	btn_debrief = _make_button("BtnDebrief", "Continue / Debrief")
	btn_debrief.pressed.connect(func() -> void: debrief_requested.emit())
	banner_box.add_child(btn_debrief)


func _make_button(node_name: String, label_text: String) -> Button:
	var btn: Button = Button.new()
	btn.name = node_name
	btn.text = label_text
	return btn


func apply_snapshot(snapshot: Dictionary) -> void:
	_build_ui()

	var ore: int = int(snapshot.get("ore", 0))
	var queue_size: int = int(snapshot.get("queue_size", 0))
	var selected_count: int = int(snapshot.get("selected_count", 0))
	var stance_label: String = String(snapshot.get("stance_label", "NONE"))
	var captain_text: String = String(snapshot.get("captain_text", "Captain: NONE"))
	var m_state: int = int(snapshot.get("match_state", 0))
	var m_reason: String = String(snapshot.get("match_reason", ""))

	ore_label.text = "Ore: %d | Queue: %d" % [ore, queue_size]
	selection_label.text = "Selected: %d | Stance: %s" % [selected_count, stance_label]
	captain_label.text = captain_text

	if m_state == 0:
		result_banner.visible = false
	else:
		var title: String = "VICTORY" if m_state == 1 else "DEFEAT"
		result_label.text = "%s — %s" % [title, m_reason]
		result_banner.visible = true
