class_name LoadingReel
extends Control
## Full-screen loading animation (black background, 2D chubz cartoon).
## STUB from coordinator: agent B replaces the drawing, keeps this API.

var kind: StringName = &"boot"   # &"boot" | &"hangar" | &"launch"
var progress: float = 0.0
var caption: String = ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)


func set_caption(text: String) -> void:
	caption = text


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	draw_rect(Rect2(size.x*.3, size.y*.85, size.x*.4*progress, 6), Color("#f39230"))
