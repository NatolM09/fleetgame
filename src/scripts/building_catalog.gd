class_name BuildingCatalog
extends RefCounted

## Loads building archetype stats from data/buildings.json so structures stay data-driven.

var _buildings: Dictionary = {}


func load_default() -> bool:
	var path := ProjectSettings.globalize_path("res://").path_join("../data/buildings.json").simplify_path()
	return load_from_path(path)


func load_from_path(path: String) -> bool:
	_buildings.clear()
	if not FileAccess.file_exists(path):
		push_error("BuildingCatalog: buildings.json not found at: %s" % path)
		return false

	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not parsed.has("buildings"):
		push_error("BuildingCatalog: invalid JSON format at: %s" % path)
		return false

	for entry in parsed["buildings"]:
		if entry is Dictionary and entry.has("id"):
			var id := String(entry["id"])
			_buildings[id] = entry

	return _buildings.size() > 0


func has_building(building_id: String) -> bool:
	return _buildings.has(building_id)


func get_building(building_id: String) -> Dictionary:
	if not _buildings.has(building_id):
		push_error("BuildingCatalog: unknown building id '%s'" % building_id)
		return {}
	return _buildings[building_id]
