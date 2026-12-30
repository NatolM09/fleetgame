class_name ShipCatalog
extends RefCounted

## Loads ship archetype stats from data/ships.json so simulation stays data-driven.

var _ships: Dictionary = {}


func load_default() -> bool:
	var path := ProjectSettings.globalize_path("res://").path_join("../data/ships.json").simplify_path()
	return load_from_path(path)


func load_from_path(path: String) -> bool:
	_ships.clear()
	if not FileAccess.file_exists(path):
		push_error("ShipCatalog: ships.json not found at: %s" % path)
		return false

	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not parsed.has("ships"):
		push_error("ShipCatalog: invalid JSON format at: %s" % path)
		return false

	for entry in parsed["ships"]:
		if entry is Dictionary and entry.has("id"):
			var id := String(entry["id"])
			_ships[id] = entry

	return _ships.size() > 0


func has_ship(ship_id: String) -> bool:
	return _ships.has(ship_id)


func get_ship(ship_id: String) -> Dictionary:
	if not _ships.has(ship_id):
		push_error("ShipCatalog: unknown ship id '%s'" % ship_id)
		return {}
	return _ships[ship_id]


func get_all_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in _ships.keys():
		ids.append(String(k))
	return ids
