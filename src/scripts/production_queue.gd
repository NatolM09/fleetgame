class_name ProductionQueue
extends RefCounted

## Data-driven ore economy and FIFO ship production queue.
## Costs and build times are read from ShipCatalog (data/ships.json).

var ore: int = 0
var _queue: Array[Dictionary] = []


func _init(initial_ore: int = 0) -> void:
	ore = maxi(initial_ore, 0)


func set_ore(amount: int) -> void:
	ore = maxi(amount, 0)


func add_ore(amount: int) -> void:
	ore = maxi(ore + amount, 0)


func get_ore() -> int:
	return ore


func get_queue_size() -> int:
	return _queue.size()


func get_front_remaining() -> float:
	if _queue.is_empty():
		return 0.0
	return float(_queue[0]["remaining"])


func queue_ship(ship_id: String, catalog: ShipCatalog) -> bool:
	var stats := catalog.get_ship(ship_id)
	if stats.is_empty():
		return false

	var cost := int(stats.get("cost_ore", 0))
	var build_time := maxf(float(stats.get("build_time_sec", 0.1)), 0.0)
	if ore < cost:
		return false

	ore -= cost
	_queue.append({
		"id": ship_id,
		"remaining": build_time,
		"total": build_time,
	})
	return true


func tick(delta: float) -> PackedStringArray:
	var completed := PackedStringArray()
	if _queue.is_empty() or delta <= 0.0:
		return completed

	var time_left := delta
	while not _queue.is_empty() and time_left > 0.0:
		var front: Dictionary = _queue[0]
		var rem := float(front["remaining"])
		if rem <= time_left:
			time_left -= rem
			completed.append(String(front["id"]))
			_queue.remove_at(0)
		else:
			front["remaining"] = rem - time_left
			_queue[0] = front
			time_left = 0.0

	return completed
