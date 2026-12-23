extends TextureRect
## Canvas art painted once into a texture and shown as a single picture. A drawing of a
## thousand strokes costs a thousand draw calls every frame; this pays only on change.

var key: Variant = null
var paint: Callable           # paint(canvas: Control)
var view := SubViewport.new()
var canvas: Control


func _init(painter: Control) -> void:
	canvas = painter
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	view.transparent_bg = true
	view.disable_3d = true
	view.size_2d_override_stretch = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	canvas.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	canvas.draw.connect(func(): if paint.is_valid(): paint.call())
	view.add_child(canvas)
	add_child(view)
	# Strokes blended over nothing are premultiplied by their own alpha.
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	material = blend


## Show `area` of the canvas. Painted again only when `state` or the pixel size differ.
func put(area: Rect2, state: Variant, painter: Callable) -> void:
	show()
	position = area.position
	size = area.size
	var pixels := Vector2i((area.size*get_viewport().get_final_transform().get_scale()).ceil())
	if state==key and pixels==view.size: return
	key = state
	paint = painter
	view.size = pixels
	view.size_2d_override = Vector2i(area.size)
	canvas.queue_redraw()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	if texture==null: texture = view.get_texture()
