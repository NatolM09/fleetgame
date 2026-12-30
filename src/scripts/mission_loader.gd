class_name MissionLoader
extends RefCounted

## Loads mission JSON files under data/missions/ so spawns and triggers are data-driven.

var _data: Dictionary = {}


func load_mission(mission_id: String) -> bool:
	var path := ProjectSettings.globalize_path("res://").path_join(
		"../data/missions/%s.json" % mission_id
	).simplify_path()
	return load_from_path(path)


func load_from_path(path: String) -> bool:
	_data.clear()
	if not FileAccess.file_exists(path):
		push_error("MissionLoader: mission file not found at: %s" % path)
		return false

	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("MissionLoader: invalid JSON format at: %s" % path)
		return false

	_data = parsed as Dictionary
	return true


func get_data() -> Dictionary:
	return _data


func get_id() -> String:
	return String(_data.get("id", ""))


func get_title() -> String:
	return String(_data.get("title", ""))


func get_starting_ore() -> int:
	return int(_data.get("starting_ore", 0))


func get_map_bounds() -> Vector2:
	var bounds: Variant = _data.get("map_bounds", {})
	if bounds is Dictionary:
		return Vector2(float(bounds.get("x", 200.0)), float(bounds.get("z", 200.0)))
	return Vector2(200.0, 200.0)


func get_waves() -> Array:
	var waves: Variant = _data.get("waves", [])
	if waves is Array:
		return waves
	return []


func get_objectives() -> Array:
	var objectives: Variant = _data.get("objectives", [])
	if objectives is Array:
		return objectives
	return []


func get_triggers() -> Array:
	var triggers: Variant = _data.get("triggers", [])
	if triggers is Array:
		return triggers
	return []
