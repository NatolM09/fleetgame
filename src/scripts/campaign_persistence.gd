class_name CampaignPersistence
extends RefCounted

## Saves/loads post-mission captain briefing summaries under user://
## and holds pending mission transition state across scene changes.

const DEFAULT_SAVE_PATH: String = "user://post_mission_briefing.json"

static var _pending_mission_id: String = ""
static var _pending_captains: Array[Dictionary] = []


static func save_summary(summary: Dictionary, path: String = DEFAULT_SAVE_PATH) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("CampaignPersistence: failed to open '%s' for writing." % path)
		return false
	var json_text: String = JSON.stringify(summary, "\t")
	file.store_string(json_text)
	file.close()
	return true


static func has_summary(path: String = DEFAULT_SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


static func load_summary(path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("CampaignPersistence: invalid JSON summary at '%s'." % path)
		return {}
	return parsed as Dictionary


static func set_pending_mission(mission_id: String, captains: Array[Dictionary] = []) -> void:
	_pending_mission_id = mission_id
	_pending_captains = captains.duplicate(true)


static func has_pending_mission() -> bool:
	return _pending_mission_id != ""


static func consume_pending_mission() -> Dictionary:
	var out: Dictionary = {
		"mission_id": _pending_mission_id,
		"captains": _pending_captains.duplicate(true),
	}
	_pending_mission_id = ""
	_pending_captains.clear()
	return out


static func clear_pending_mission() -> void:
	_pending_mission_id = ""
	_pending_captains.clear()
