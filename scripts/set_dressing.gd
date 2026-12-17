class_name SetDressing
extends RefCounted
## Shares environment setup, scene props and UI styles across the game.

const WARNING := Color("#ffc574")
const READY := Color("#81ead8")
const BLOCKED := Color("#ff8a70")
const PROMPT := Color("#ffbc60")
const DARK_TEXT := Color("#09252b")
const PANEL_EDGE := Color("#48727c")
const FRAME_EDGE := Color("#58bcba")
const HOLD_RING := Color("#4df0df")
const SIGN_TEXT := Color("#94ffdf")
const HATCH_OPEN := Color("#5dff9a")
const PANEL_FILL := Color("#091c27e9")
const PRIMARY := Color("#167e77")
const PRIMARY_ACTIVE := Color("#289993")
const BUTTON_COLORS := {
	"normal": Color("#203d49"), "hover": Color("#296069"),
	"pressed": Color("#147a77"), "disabled": Color("#172933")
}


static func surface(fill: Color, radius: int, edge := Color.BLACK, width := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	if width > 0:
		style.border_color = edge
		style.set_border_width_all(width)
	return style


static func sky(parent: Node3D, indoor: bool, hall_scale := 1.0, hall_model := "") -> Node:
	if not parent.get_viewport() is SubViewport and parent.get_script()!=null:
		var site := preload("res://scripts/daylight.gd").new()
		site.indoor = indoor
		site.hall_scale = hall_scale
		site.hall_model = hall_model
		parent.add_child(site)
		if not indoor and parent.scene_file_path.ends_with("menu.tscn"):
			box(parent,Vector3(4000,1,4000),Vector3.DOWN*.5,Color("#6d824d"))
		return site
	var environment := Environment.new()
	var atmosphere := ProceduralSkyMaterial.new()
	atmosphere.sky_top_color = Color("#132f48") if indoor else Color("#2677b3")
	atmosphere.sky_horizon_color = Color("#a6c8cb")
	var dome := Sky.new()
	dome.sky_material = atmosphere
	environment.background_mode = Environment.BG_SKY
	environment.sky = dome
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b6d5e8")
	environment.ambient_light_energy = 0.46
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_color = Color("#fff1d6")
	sun.light_energy = 0.72 if indoor else 1.25
	sun.shadow_enabled = true
	parent.add_child(sun)
	return world


static func box(parent: Node3D, dimensions: Vector3, origin: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var panel := MeshInstance3D.new()
	panel.mesh = mesh
	panel.position = origin
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.44
	paint.metallic = 0.21
	panel.material_override = paint
	parent.add_child(panel)


static func ground(parent: Node3D, width: float, color: Color) -> void:
	var size := Vector3(width, 1, width)
	var origin := Vector3.DOWN * 0.5
	box(parent, size, origin, color)
	var body := StaticBody3D.new()
	body.position = origin
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)


static func console(parent: Node3D, offset: Vector2) -> VBoxContainer:
	var canvas := CanvasLayer.new()
	parent.add_child(canvas)
	var panel := PanelContainer.new()
	panel.position = offset
	var style := surface(PANEL_FILL,13,PANEL_EDGE,1)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", style)
	canvas.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 13)
	rows.add_theme_font_size_override("font_size", 23)
	panel.add_child(rows)
	return rows


static func label(rows: BoxContainer, title: String, size: int) -> Label:
	var field := Label.new()
	field.text = title
	field.add_theme_font_size_override("font_size", size)
	rows.add_child(field)
	return field


static func button(rows: BoxContainer, title: String, action: Callable) -> Button:
	var control := Button.new()
	control.focus_mode = Control.FOCUS_NONE
	control.text = title
	control.add_theme_font_size_override("font_size", 23)
	control.custom_minimum_size.y = 43
	for state in ["normal","hover","pressed","disabled"]:
		var fill: Color = BUTTON_COLORS[state]
		if state!="disabled" and (title.begins_with("Go to") or title.begins_with("Stage ")):
			fill = PRIMARY if state=="normal" else PRIMARY_ACTIVE
		control.add_theme_stylebox_override(state,surface(fill,6))
	control.pressed.connect(action)
	rows.add_child(control)
	return control


static func lights(model: Node,id: StringName) -> void:
	if not id in ["capsule","lamp"]:
		return
	var assembly := preload("res://scripts/worklight.gd").new()
	if id=="lamp":
		assembly.mount(Vector3(.155,0,0),Vector3(1,-.42,0))
	else:
		for side in [-1,1]:
			assembly.mount(Vector3(side*.252,-.241,.652),Vector3(side*.25,-.65,1))
	model.add_child(assembly)
