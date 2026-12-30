class_name SelectionBoxOverlay
extends Control

## Minimal screen-space drag rectangle for box selection (no HUD polish).

var _active := false
var _rect := Rect2()


func set_box(start_pos: Vector2, end_pos: Vector2) -> void:
	_active = true
	var min_p := Vector2(minf(start_pos.x, end_pos.x), minf(start_pos.y, end_pos.y))
	var max_p := Vector2(maxf(start_pos.x, end_pos.x), maxf(start_pos.y, end_pos.y))
	_rect = Rect2(min_p, max_p - min_p)
	queue_redraw()


func clear_box() -> void:
	if _active:
		_active = false
		queue_redraw()


func _draw() -> void:
	if not _active:
		return
	draw_rect(_rect, Color(0.35, 1.0, 0.6, 0.12), true)
	draw_rect(_rect, Color(0.35, 1.0, 0.6, 0.85), false, 1.5)
