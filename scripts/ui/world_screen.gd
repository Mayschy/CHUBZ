extends MeshInstance3D
## A display standing in the world. The picture is painted once into a texture and again
## only when its state changes, so an idle terminal costs a single quad.

var view := SubViewport.new()
var canvas := Control.new()
var key: Variant = null
var paint: Callable            # paint(canvas: Control)


func _init(metres: Vector2, pixels: Vector2i, painter: Callable, glow := 1.0) -> void:
	paint = painter
	view.size = pixels
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	canvas.size = pixels
	canvas.draw.connect(func(): paint.call(canvas))
	view.add_child(canvas)
	add_child(view)
	var quad := QuadMesh.new()
	quad.size = metres
	mesh = quad
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.albedo_color = Color(glow,glow,glow)
	skin.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	material_override = skin
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ready() -> void:
	material_override.albedo_texture = view.get_texture()


func show_state(state: Variant) -> void:
	if state==key: return
	key = state
	canvas.queue_redraw()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
