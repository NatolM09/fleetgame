class_name CaptainCatalog
extends RefCounted

## Loads Named Captain definitions from data/captains.json.

var _captains: Dictionary = {}


func load_default() -> bool:
	var path := ProjectSettings.globalize_path("res://").path_join("../data/captains.json").simplify_path()
	return load_from_path(path)


func load_from_path(path: String) -> bool:
	_captains.clear()
	if not FileAccess.file_exists(path):
		push_error("CaptainCatalog: captains.json not found at: %s" % path)
		return false

	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not (parsed as Dictionary).has("captains"):
		push_error("CaptainCatalog: invalid JSON format at: %s" % path)
		return false

	var entries: Variant = (parsed as Dictionary)["captains"]
	if not (entries is Array):
		push_error("CaptainCatalog: 'captains' must be an array at: %s" % path)
		return false

	for entry in (entries as Array):
		if entry is Dictionary and (entry as Dictionary).has("id"):
			var entry_dict: Dictionary = entry as Dictionary
			var id: String = String(entry_dict["id"])
			_captains[id] = entry_dict

	return _captains.size() > 0


func has_captain(captain_id: String) -> bool:
	return _captains.has(captain_id)


func get_captain(captain_id: String) -> Dictionary:
	if not _captains.has(captain_id):
		push_error("CaptainCatalog: unknown captain id '%s'" % captain_id)
		return {}
	return _captains[captain_id] as Dictionary


func get_all_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for k in _captains.keys():
		ids.append(String(k))
	return ids
