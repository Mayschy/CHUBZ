extends Control
## One painted layer of an instrument. The painter gets the canvas and the shown
## state, nothing else, and runs again only when that state changes: draw calls
## are the most expensive script work of a flight frame.

var painter: Callable
var shown: Array = []


static func add(parent: Control, area: Vector2, paint: Callable) -> Control:
	var layer := new()
	layer.painter = paint
	layer.size = area
	layer.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(layer)
	return layer


func show_state(state: Array) -> void:
	if state!=shown:
		shown = state
		queue_redraw()


func _draw() -> void:
	if not shown.is_empty():
		painter.callv([self]+shown)
